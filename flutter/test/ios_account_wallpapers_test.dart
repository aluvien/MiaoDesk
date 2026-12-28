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

  test('offline previews require opt-in, an explicit offline row and a device key',
      () async {
    final row = {...offline, 'offline_wallpaper': base64Encode(a)};
    final list = cache();
    await list.sync([row]);
    expect(list.wallpaperFor(id, key), isNull);
    for (final invalid in [
      {...row, 'online': true},
      {...row}..remove('online'),
      {...row, 'device_key': null},
      {...row, 'device_key': 'invalid'},
      {...row, 'route_conflict': true},
    ]) {
      await list.sync([invalid], offlinePreviews: true);
      expect(list.wallpaperFor(id, invalid['device_key'] as String?), isNull);
    }
    await list.sync([row], offlinePreviews: true);
    expect(list.wallpaperFor(id, key), a);
    await list.sync([{...row, 'offline_wallpaper': 'broken'}], offlinePreviews: true);
    expect(list.wallpaperFor(id, key), a);
    await list.sync([{...row, 'wallpaper': null}], offlinePreviews: true);
    expect(list.wallpaperFor(id, key), isNull);
    await cache().sync([offline], offlinePreviews: true);
    expect(await root.list().isEmpty, isTrue);
  });

  test(
      'authorized cover survives a transient miss, offline status and restart; new live JPEG wins',
      () async {
    final first = cache();
    await first.sync([fresh]);
    expect(first.wallpaperFor(id, key), a);
    expect(first.wallpaperFor(id, 'a' * 32), isNull);
    expect(first.wallpaperFor(id, null), isNull);
    for (final row in [fresh, device(), device(jpeg: 'broken'), offline]) {
      await first.sync([row], beforeSave: (changed, revoked) async {
        expect(changed, isEmpty);
        expect(revoked, isEmpty);
      });
      expect(first.wallpaperFor(id, key), a);
    }
    final restored = cache();
    expect(restored.wallpaperFor(id, key), isNull);
    await restored.sync([offline]);
    expect(restored.wallpaperFor(id, key), a);
    await restored.sync([device(jpeg: base64Encode(b))],
        beforeSave: (changed, revoked) async => expect(changed, {key}));
    expect(restored.wallpaperFor(id, key), b);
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
      expect(other.wallpaperFor(id, key), isNull);
    }
    final list = cache();
    for (final row in [device(deviceKey: null), device(deviceKey: 'a' * 32)]) {
      await list.sync([fresh]);
      await list.sync([row]);
      expect(list.wallpaperFor(id, key), isNull);
    }
  });

  test('single device refresh preserves the other device preview', () async {
    const otherKey = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    const otherId = '234567';
    final other = {'id': otherId, 'device_key': otherKey, 'online': true,
      'wallpaper': base64Encode(b)};
    final list = cache();
    await list.sync([fresh, other]);
    await list.sync([{...offline, 'wallpaper': null}],
        offlinePreviews: true, targetOnly: true);
    expect(list.wallpaperFor(id, key), isNull);
    expect(list.wallpaperFor(otherId, otherKey), b);
    final restored = cache();
    await restored.sync([other]);
    expect(restored.wallpaperFor(otherId, otherKey), b);
  });

  test(
      'removal, explicit clear and sign out discard images, including pending writes',
      () async {
    final list = cache();
    await list.sync([fresh]);
    await list.sync([]);
    await list.sync([offline]);
    expect(list.wallpaperFor(id, key), isNull);
    await list.sync([fresh]);
    await list.sync([
      {...offline, 'wallpaper': null}
    ]);
    expect(list.wallpaperFor(id, key), isNull);
    await Future.wait([
      list.sync([fresh]),
      list.clear()
    ]);
    final restored = cache();
    await restored.sync([offline]);
    expect(restored.wallpaperFor(id, key), isNull);
    expect(await root.list().isEmpty, isTrue);
  });
}
