import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:image/image.dart' as image;
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../common.dart';
import '../common/formatter/id_formatter.dart';
import '../models/platform_model.dart';

class MobileDeviceCover {
  const MobileDeviceCover(this.file, this.capturedAt);

  final File file;
  final DateTime capturedAt;
}

final mobileDeviceCovers = MobileDeviceCovers(wallpapersOnly: isIOS);
// The old opt-in and frames are retained only for explicit removal.
final legacyIosCovers = MobileDeviceCovers();

class MobileDeviceCovers extends ChangeNotifier {
  MobileDeviceCovers({
    Future<Directory> Function()? supportDirectory,
    Future<Directory> Function()? cacheDirectory,
    String Function()? scope,
    int? maxLongEdge,
    this.wallpapersOnly = false,
  })  : _supportDirectory = supportDirectory ?? getApplicationSupportDirectory,
        _cacheDirectory = cacheDirectory ?? getTemporaryDirectory,
        _scope = scope ?? _currentScope,
        _maxLongEdge = maxLongEdge;

  final Future<Directory> Function() _supportDirectory;
  final Future<Directory> Function() _cacheDirectory;
  final String Function() _scope;
  final int? _maxLongEdge;
  final bool wallpapersOnly;
  String get _folder =>
      wallpapersOnly ? 'ios_device_wallpapers' : 'mobile_device_covers';
  final Set<String> _enabled = {};
  final Map<String, MobileDeviceCover> _covers = {};
  final Map<String, int> _generations = {};
  Future<void>? _loading;
  Future<void> _pending = Future.value();

  static String _currentScope() => jsonEncode([
        bind.mainGetOptionSync(key: 'custom-rendezvous-server').trim(),
        bind.mainGetOptionSync(key: 'api-server').trim(),
        gFFI.userModel.userName.value.trim(),
      ]);

  String scopeFor(String peerId) => jsonEncode([_scope(), trimID(peerId)]);

  bool isEnabled(String peerId) => _enabled.contains(scopeFor(peerId));
  MobileDeviceCover? coverFor(String peerId) => _covers[scopeFor(peerId)];

  Future<File> _metadataFile() async =>
      File(path.join((await _supportDirectory()).path, '$_folder.json'));

  Future<File> _coverFile(String key) async {
    final encoded = base64Url.encode(utf8.encode(key)).replaceAll('=', '');
    var directory = path.join((await _cacheDirectory()).path, _folder);
    for (var i = 0; i < encoded.length; i += 100) {
      directory = path.join(
          directory, encoded.substring(i, math.min(i + 100, encoded.length)));
    }
    return File(path.join(directory, 'cover.jpg'));
  }

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final file = await _metadataFile();
      if (!await file.exists()) return;
      final values = jsonDecode(await file.readAsString());
      if (values is! List) return;
      for (final value in values.whereType<String>()) {
        _enabled.add(value);
        final cover = await _coverFile(value);
        if (await cover.exists()) {
          _covers[value] =
              MobileDeviceCover(cover, (await cover.stat()).modified);
        }
      }
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to load device covers: $e');
    }
  }

  Future<void> _enqueue(Future<void> Function() action) {
    final result = _pending.then((_) => action());
    _pending = result.catchError((Object e) {
      debugPrint('Failed to update device cover: $e');
    });
    return result;
  }

  Future<void> _writeMetadata() async {
    final file = await _metadataFile();
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(_enabled.toList()), flush: true);
    await temp.rename(file.path);
  }

  Future<void> setEnabled(String peerId, bool enabled) async {
    await load();
    final key = scopeFor(peerId);
    if (trimID(peerId).isEmpty) return;
    final wasEnabled = _enabled.contains(key);
    final oldCover = _covers[key];
    if (enabled) {
      _enabled.add(key);
    } else {
      _enabled.remove(key);
      _invalidate(key);
    }
    final generation = _generations[key] ?? 0;
    notifyListeners();
    await _enqueue(() async {
      var metadataWritten = false;
      try {
        await _writeMetadata();
        metadataWritten = true;
        if (!enabled) await _removeFile(key);
      } catch (_) {
        if ((_generations[key] ?? 0) == generation) {
          if (wasEnabled) {
            _enabled.add(key);
          } else {
            _enabled.remove(key);
          }
          if (oldCover != null && await oldCover.file.exists()) {
            _covers[key] = oldCover;
          }
          notifyListeners();
          if (metadataWritten) await _writeMetadata();
        }
        rethrow;
      }
    });
  }

  Future<void> clear(String peerId) async {
    await load();
    final key = scopeFor(peerId);
    final oldCover = _covers[key];
    _invalidate(key);
    final generation = _generations[key];
    notifyListeners();
    await _enqueue(() async {
      try {
        await _removeFile(key);
      } catch (_) {
        if (_generations[key] == generation &&
            oldCover != null &&
            await oldCover.file.exists()) {
          _covers[key] = oldCover;
          notifyListeners();
        }
        rethrow;
      }
    });
  }

  void _invalidate(String key) {
    _generations[key] = (_generations[key] ?? 0) + 1;
    final old = _covers.remove(key);
    if (old != null) unawaited(FileImage(old.file).evict());
  }

  Future<void> _removeFile(String key) async {
    final file = await _coverFile(key);
    if (await file.exists()) await file.delete();
  }

  Future<void> updateWallpaper(
      String peerId, String encoded, String expectedScope) async {
    if (!wallpapersOnly || trimID(peerId).isEmpty) return;
    await load();
    final key = scopeFor(peerId);
    if (expectedScope != key) return;
    final generation = _generations[key] ?? 0;
    bool current() =>
        scopeFor(peerId) == key && (_generations[key] ?? 0) == generation;
    await _enqueue(() async {
      if (!current()) return;
      final data = base64Decode(encoded);
      if (data.isEmpty) {
        _invalidate(key);
        notifyListeners();
        await _removeFile(key);
        return;
      }
      if (data.length > 256 * 1024 ||
          data.length < 4 ||
          data[0] != 0xff ||
          data[1] != 0xd8 ||
          data[data.length - 2] != 0xff ||
          data.last != 0xd9) return;
      final buffer = await ui.ImmutableBuffer.fromUint8List(data);
      try {
        final descriptor = await ui.ImageDescriptor.encoded(buffer);
        try {
          if (descriptor.width > 960 || descriptor.height > 960) return;
        } finally {
          descriptor.dispose();
        }
      } finally {
        buffer.dispose();
      }
      if (!current()) return;
      final file = await _coverFile(key);
      if (await file.exists() && listEquals(await file.readAsBytes(), data)) {
        return;
      }
      await file.parent.create(recursive: true);
      final temp = File('${file.path}.tmp');
      await temp.writeAsBytes(data, flush: true);
      if (!current()) {
        await temp.delete();
        return;
      }
      if (_enabled.add(key)) {
        try {
          await _writeMetadata();
        } catch (_) {
          _enabled.remove(key);
          await temp.delete();
          rethrow;
        }
      }
      await temp.rename(file.path);
      await FileImage(file).evict();
      if ((_generations[key] ?? 0) != generation) return;
      _covers[key] = MobileDeviceCover(file, DateTime.now());
      notifyListeners();
    });
  }

  Future<void> save(String peerId, ui.Image frame, {String? expectedScope}) {
    if (wallpapersOnly) return Future.value();
    final key = scopeFor(peerId);
    if (trimID(peerId).isEmpty ||
        !_enabled.contains(key) ||
        (expectedScope != null && expectedScope != key)) {
      return Future.value();
    }
    final generation = _generations[key] ?? 0;
    final copy = frame.clone();
    return _enqueue(() async {
      try {
        final bytes = await _jpegThumbnail(copy, _maxLongEdge);
        if (bytes == null ||
            !_enabled.contains(key) ||
            (_generations[key] ?? 0) != generation) return;
        final file = await _coverFile(key);
        await file.parent.create(recursive: true);
        final temp = File('${file.path}.tmp');
        await temp.writeAsBytes(bytes, flush: true);
        if (!_enabled.contains(key) || (_generations[key] ?? 0) != generation) {
          await temp.delete();
          return;
        }
        await FileImage(file).evict();
        await temp.rename(file.path);
        if (!_enabled.contains(key) || (_generations[key] ?? 0) != generation) {
          return;
        }
        _covers[key] = MobileDeviceCover(file, DateTime.now());
        notifyListeners();
      } finally {
        copy.dispose();
      }
    }).catchError((Object _) {});
  }
}

Future<Uint8List?> _jpegThumbnail(ui.Image source, int? maxLongEdge) async {
  final scale = math.min(
      1.0,
      math.min((maxLongEdge ?? 640) / source.width,
          (maxLongEdge ?? 400) / source.height));
  final width = math.max(1, (source.width * scale).round());
  final height = math.max(1, (source.height * scale).round());
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawImageRect(
      source,
      ui.Rect.fromLTWH(0, 0, source.width.toDouble(), source.height.toDouble()),
      ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      ui.Paint()
        ..filterQuality = maxLongEdge == null
            ? ui.FilterQuality.none
            : ui.FilterQuality.medium);
  final picture = recorder.endRecording();
  late final ui.Image thumbnail;
  try {
    thumbnail = await picture.toImage(width, height);
  } finally {
    picture.dispose();
  }
  try {
    final data = await thumbnail.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return null;
    return compute(
        _encodeJpeg, _Pixels(width, height, data.buffer.asUint8List()));
  } finally {
    thumbnail.dispose();
  }
}

class _Pixels {
  const _Pixels(this.width, this.height, this.bytes);
  final int width;
  final int height;
  final Uint8List bytes;
}

Uint8List _encodeJpeg(_Pixels pixels) => Uint8List.fromList(image.encodeJpg(
    image.Image.fromBytes(
        width: pixels.width,
        height: pixels.height,
        bytes: pixels.bytes.buffer,
        numChannels: 4),
    quality: 75));
