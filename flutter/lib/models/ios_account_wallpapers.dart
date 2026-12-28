import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' show JpegDecoder;
import 'package:path_provider/path_provider.dart';

typedef _Preview = ({String jpeg, int seen, Uint8List bytes});

/// Only thumbnails returned by authenticated account sync. Remote session
/// frames and legacy covers keyed just by peer ID are not an ownership proof.
class IosAccountWallpapers {
  IosAccountWallpapers(String origin, String owner, String token,
      {Future<Directory> Function() cacheDirectory = getTemporaryDirectory})
      : _scope =
            sha256.convert(utf8.encode(jsonEncode([origin, owner, token]))),
        _cacheDirectory = cacheDirectory;

  final Digest _scope;
  final Future<Directory> Function() _cacheDirectory;
  static const _maxAge = Duration(hours: 24);
  static const _maxEntries = 64;
  static final _deviceKey = RegExp(r'^[a-f0-9]{32}$');
  static Future<void> _pending = Future.value();
  Map<String, _Preview>? _saved;
  final _visible = <(String, String?), _Preview>{};

  static bool _fresh(int at, int now) =>
      at <= now && now - at < _maxAge.inMilliseconds;

  Uint8List? wallpaperFor(String id, String? deviceKey) {
    final item = _visible[(id, deviceKey)];
    return item != null &&
            _fresh(item.seen, DateTime.now().millisecondsSinceEpoch)
        ? item.bytes
        : null;
  }

  static _Preview? _decode(Object? value, int at) {
    if (value is! String || value.isEmpty || value.length > 43692) return null;
    try {
      final bytes = base64Decode(value);
      if (bytes.length < 4 ||
          bytes.length > 32768 ||
          bytes[0] != 0xff ||
          bytes[1] != 0xd8 ||
          bytes[bytes.length - 2] != 0xff ||
          bytes.last != 0xd9) {
        return null;
      }
      final decoder = JpegDecoder();
      final info = decoder.startDecode(bytes);
      if (info == null ||
          info.width > 512 ||
          info.height > 512 ||
          decoder.decodeFrame(0) == null) return null;
      return (jpeg: value, seen: at, bytes: bytes);
    } catch (_) {
      return null;
    }
  }

  Future<File> _file() async => File(
      '${(await _cacheDirectory()).path}/miaodesk-account-wallpapers-v1.json');

  Future<Map<String, _Preview>> _restore(int now) async {
    final saved = <String, _Preview>{};
    try {
      final file = await _file();
      if (!await file.exists() || await file.length() > _maxEntries * 44000) {
        return saved;
      }
      final data = jsonDecode(await file.readAsString());
      if (data is Map &&
          data['scope'] == _scope.toString() &&
          data['items'] is Map) {
        for (final entry in (data['items'] as Map).entries.take(_maxEntries)) {
          final row = entry.value;
          if (row is! List ||
              row.length != 2 ||
              row[0] is! int ||
              !_fresh(row[0], now)) continue;
          final preview = _decode(row[1], row[0]);
          if (preview != null) saved[entry.key] = preview;
        }
      }
    } catch (_) {
      debugPrint('Device wallpaper cache unavailable');
    }
    return saved;
  }

  Future<void> _save(Map<String, _Preview> items) async {
    try {
      final file = await _file();
      final tmp = File('${file.path}.tmp');
      if (items.isEmpty) {
        if (await file.exists()) await file.delete();
        if (await tmp.exists()) await tmp.delete();
        return;
      }
      await tmp.writeAsString(jsonEncode({
        'scope': _scope.toString(),
        'items': items.map((k, v) => MapEntry(k, [v.seen, v.jpeg]))
      }));
      await tmp.rename(file.path);
    } catch (_) {
      debugPrint('Could not save device wallpaper cache');
    }
  }

  // Serialize cache I/O so logout cannot be undone by a pending refresh.
  Future<void> clear() => _pending = _pending.then((_) async {
        _visible.clear();
        _saved = {};
        await _save({});
      });

  Future<void> sync(List<Map<String, dynamic>> devices,
          {bool offlinePreviews = false,
          bool targetOnly = false,
          Future<void> Function(Set<String> invalidated, Set<String> revoked)? beforeSave}) =>
      _pending = _pending.then((_) async {
        final now = DateTime.now().millisecondsSinceEpoch;
        final old = _saved ?? await _restore(now);
        final keep = targetOnly ? Map<String, _Preview>.of(old) : <String, _Preview>{};
        final invalidated = <String>{};
        final revoked = <String>{};
        if (targetOnly) {
          final keys = devices.map((d) => d['device_key']).toSet();
          _visible.removeWhere((key, _) => keys.contains(key.$2));
        } else {
          _visible.clear();
        }
        for (final device in devices) {
          if (device['route_conflict'] == true) continue;
          final id = device['id'];
          if (id is! String || id.isEmpty) continue;
          final key = device['device_key'];
          final eligible = key is String && _deviceKey.hasMatch(key);
          final slot = eligible
              ? sha256.convert(utf8.encode('$key:$id')).toString()
              : null;
          final prior = old[slot];
          if (targetOnly && slot != null) keep.remove(slot);
          // Explicit deletion takes precedence over either image field.
          if (device.containsKey('wallpaper') && device['wallpaper'] == null) {
            if (eligible) {
              invalidated.add(key);
              if (offlinePreviews) revoked.add(key);
            }
            continue;
          }
          final image = device['online'] == true
              ? device['wallpaper']
              : offlinePreviews && device['online'] == false && eligible
                  ? device['offline_wallpaper']
                  : null;
          var preview = prior;
          if (image is String) {
            if (prior == null || image != prior.jpeg) {
              final decoded = _decode(image, now);
              if (eligible && prior != null && decoded != null) {
                invalidated.add(key);
              }
              preview = decoded ?? prior;
            } else if (now < prior.seen ||
                now - prior.seen >= const Duration(hours: 1).inMilliseconds) {
              // Do not rewrite an unchanged thumbnail on every heartbeat.
              preview = (jpeg: image, seen: now, bytes: prior.bytes);
            }
          }
          if (preview == null || !_fresh(preview.seen, now)) continue;
          _visible[(id, key is String ? key : null)] = preview;
          if (slot != null && keep.length < _maxEntries) keep[slot] = preview;
        }
        // Retire old session images before persisting the new comparison baseline.
        if (beforeSave != null) await beforeSave(invalidated, revoked);
        if (_saved == null || !mapEquals(old, keep)) await _save(keep);
        _saved = keep;
      });
}
