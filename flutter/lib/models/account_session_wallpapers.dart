import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';

class AccountSessionWallpapers {
  AccountSessionWallpapers(String origin, String owner, String token,
      {Future<Directory> Function() directory = getApplicationSupportDirectory})
      : _scope = sha256.convert(utf8.encode(jsonEncode([origin, owner, token]))),
        _directory = directory;

  final Digest _scope;
  final Future<Directory> Function() _directory;
  static Future<void> _pending = Future.value();
  static final _validKey = RegExp(r'^[a-f0-9]{32}$');
  final _files = <String, File>{};
  bool _active = true;
  Set<String> _allowed = {};

  File? operator [](String key) => _active && _allowed.contains(key) ? _files[key] : null;

  Future<Directory> _root() async => Directory(
      '${(await _directory()).path}/account-session-wallpapers/$_scope');

  Future<void> _enqueue(Future<void> Function() action) {
    _pending = _pending.then((_) async {
      try {
        await action();
      } catch (error) {
        debugPrint('Session wallpaper cache unavailable: ${error.runtimeType}');
      }
    });
    return _pending;
  }

  Future<void> retain(Iterable<String> keys, {Set<String> invalidated = const {}}) {
    if (!_active) return Future.value();
    _allowed = keys.where(_validKey.hasMatch).toSet();
    _files.removeWhere((key, _) => !_allowed.contains(key) || invalidated.contains(key));
    return _enqueue(() async {
      if (!_active) return;
      final directory = await _root();
      if (!await directory.exists()) return;
      await for (final item in directory.list(followLinks: false)) {
        if (!_active) return;
        if (item is! File) continue;
        final name = item.uri.pathSegments.last;
        final key = name.endsWith('.jpg') ? name.substring(0, name.length - 4) : '';
        if (!_allowed.contains(key) || invalidated.contains(key)) {
          if (invalidated.contains(key)) {
            _files.remove(key);
            await FileImage(item).evict();
          }
          await item.delete();
        } else {
          _files[key] = item;
        }
      }
    });
  }

  Future<void> store(String key, String encoded) {
    if (!_active || !_allowed.contains(key) || encoded.isEmpty ||
        encoded.length > 699052) return Future.value();
    return _enqueue(() async {
      if (!_active || !_allowed.contains(key)) return;
      final data = base64Decode(encoded);
      if (data.length < 4 || data.length > 512 * 1024 ||
          data[0] != 0xff || data[1] != 0xd8 ||
          data[data.length - 2] != 0xff || data.last != 0xd9) return;
      final buffer = await ui.ImmutableBuffer.fromUint8List(data);
      try {
        final descriptor = await ui.ImageDescriptor.encoded(buffer);
        try {
          if (descriptor.width < 1 || descriptor.width > 1600 ||
              descriptor.height < 1 || descriptor.height > 1600) return;
        } finally {
          descriptor.dispose();
        }
      } finally {
        buffer.dispose();
      }
      if (!_active || !_allowed.contains(key)) return;
      final directory = await _root();
      await directory.create(recursive: true);
      final file = File('${directory.path}/$key.jpg');
      final pending = File('${file.path}.tmp');
      await pending.writeAsBytes(data, flush: true);
      if (!_active || !_allowed.contains(key)) {
        await pending.delete();
        return;
      }
      await pending.rename(file.path);
      await FileImage(file).evict();
      if (_active && _allowed.contains(key)) _files[key] = file;
    });
  }

  Future<void> clear() {
    _active = false;
    _allowed.clear();
    for (final file in _files.values) {
      unawaited(FileImage(file).evict());
    }
    _files.clear();
    return _enqueue(() async {
      final directory = await _root();
      if (await directory.exists()) await directory.delete(recursive: true);
    });
  }

}
