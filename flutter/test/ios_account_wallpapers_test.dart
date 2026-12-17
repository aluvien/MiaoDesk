import 'dart:convert';
import 'dart:io';

import 'package:flutter_hbb/models/ios_account_wallpapers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('ios_account_previews');
  });
  tearDown(() => root.delete(recursive: true));

  IosAccountWallpapers cache(
          {String origin = 'https://test.invalid',
          String owner = 'demo',
          String session = 'one'}) =>
      IosAccountWallpapers(origin, owner, session,
          cacheDirectory: () async => root);
  const id = '123456';
  const key = '0123456789abcdef0123456789abcdef';
  final a = image.encodeJpg(image.Image(width: 40, height: 20));
  final b = image.encodeJpg(image.Image(width: 52, height: 32));
  Map<String, dynamic> device(
          {String? jpeg, bool online = true, String? deviceKey = key}) =>
      {
        'id': id,
        'online': online,
        'device_key': deviceKey,
        if (jpeg != null) 'wallpaper': jpeg
      };
  final fresh = device(jpeg: base64Encode(a));
  final offline = device(online: false);

  test(
      'authorized cover survives a transient miss, offline status and restart; new live JPEG wins',
      () async {
    final first = cache();
    await first.sync([fresh]);
    expect(first.wallpaperFor(id), a);
    for (final row in [device(), device(jpeg: 'broken'), offline]) {
      await first.sync([row]);
      expect(first.wallpaperFor(id), a);
    }
    final restored = cache();
    expect(restored.wallpaperFor(id), isNull);
    await restored.sync([offline]);
    expect(restored.wallpaperFor(id), a);
    await restored.sync([device(jpeg: base64Encode(b))]);
    expect(restored.wallpaperFor(id), b);
  });

  test(
      'restoring requires the same origin, owner, session ID and device registration',
      () async {
    for (final other in [
      cache(owner: 'second'),
      cache(origin: 'https://other.invalid'),
      cache(session: 'new')
    ]) {
      await cache().sync([fresh]);
      await other.sync([offline]);
      expect(other.wallpaperFor(id), isNull);
    }
    final list = cache();
    for (final row in [device(deviceKey: null), device(deviceKey: 'a' * 32)]) {
      await list.sync([fresh]);
      await list.sync([row]);
      expect(list.wallpaperFor(id), isNull);
    }
  });

  test(
      'removal, explicit clear and sign out discard images, including pending writes',
      () async {
    final list = cache();
    await list.sync([fresh]);
    await list.sync([]);
    await list.sync([offline]);
    expect(list.wallpaperFor(id), isNull);
    await list.sync([fresh]);
    await list.sync([
      {...offline, 'wallpaper': null}
    ]);
    expect(list.wallpaperFor(id), isNull);
    await Future.wait([
      list.sync([fresh]),
      list.clear()
    ]);
    final restored = cache();
    await restored.sync([offline]);
    expect(restored.wallpaperFor(id), isNull);
    expect(await root.list().isEmpty, isTrue);
  });
}
