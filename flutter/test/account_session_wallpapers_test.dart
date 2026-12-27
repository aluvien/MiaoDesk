import 'dart:convert';
import 'dart:io';

import 'package:flutter_hbb/models/account_session_wallpapers.dart';
import 'package:flutter_hbb/models/ios_account_wallpapers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a changed account preview after restart retires only that device’s HD file',
      () async {
    final root = await Directory.systemTemp.createTemp('session-wallpaper-test');
    addTearDown(() => root.delete(recursive: true));
    const key = '0123456789abcdef0123456789abcdef';
    const other = '101234567890abcdef0123456789abcd';
    IosAccountWallpapers previews() =>
        IosAccountWallpapers('https://example.invalid', 'test', 'first',
            cacheDirectory: () async => root);
    AccountSessionWallpapers sessions() =>
        AccountSessionWallpapers('https://example.invalid', 'test', 'first',
            directory: () async => root);
    String jpeg(int width) => base64Encode(image.encodeJpg(image.Image(width: width, height: 20)));
    Future<void> sync(IosAccountWallpapers cache, AccountSessionWallpapers session,
        String? thumbnail, {bool online = true}) =>
        cache.sync([
          {'id': '123456', 'device_key': key, 'online': online,
            if (online) 'wallpaper': thumbnail else 'offline_wallpaper': thumbnail},
          {'id': '123457', 'device_key': other, 'online': false},
        ], offlinePreviews: true, beforeSave: (changed, revoked) =>
            session.retain([key, other].where((k) => !revoked.contains(k)),
                invalidated: changed));

    final initial = sessions();
    await sync(previews(), initial, jpeg(40));
    await initial.store(key, jpeg(800));
    await initial.store(other, jpeg(900));
    final old = initial[key]!;
    final resumed = sessions();
    final cache = previews();
    await sync(cache, resumed, jpeg(52), online: false);
    expect(resumed[key], isNull);
    expect(await old.exists(), isFalse);
    expect(resumed[other], isNotNull);
    expect(cache.wallpaperFor('123456', key), base64Decode(jpeg(52)));
    await resumed.store(key, jpeg(1000));
    await sync(cache, resumed, jpeg(52));
    expect(resumed[key], isNotNull);
    await sync(cache, resumed, null);
    expect(resumed[key], isNull);
    await resumed.store(key, jpeg(1000));
    expect(resumed[key], isNull);
    expect(resumed[other], isNotNull);
  });

  test('only a registered device in the current signed-in scope retains its wallpaper', () async {
    final directory = await Directory.systemTemp.createTemp('session-wallpaper-test');
    addTearDown(() => directory.delete(recursive: true));
    const device = '0123456789abcdef0123456789abcdef';
    const another = '101234567890abcdef1234567890abcd';
    AccountSessionWallpapers scope(String account, String token) =>
        AccountSessionWallpapers('https://example.invalid', account, token,
            directory: () async => directory);
    final account = scope('test', 'first');
    await account.retain([device]);
    final jpeg = base64Encode(image.encodeJpg(image.Image(width: 1550, height: 400)));
    await account.store(device, jpeg);
    expect(account[device], isNotNull);
    await account.store(another, jpeg);
    expect(account[another], isNull);

    final resumed = scope('test', 'first');
    await resumed.retain([device]);
    expect(resumed[device], isNotNull);
    for (final separate in [scope('other', 'first'), scope('test', 'second')]) {
      await separate.retain([device]);
      expect(separate[device], isNull);
    }
    await resumed.retain([]);
    expect(resumed[device], isNull);
    await account.clear();
    await account.store(device, jpeg);
    expect(account[device], isNull);
  });
}
