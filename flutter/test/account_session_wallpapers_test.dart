import 'dart:convert';
import 'dart:io';

import 'package:flutter_hbb/models/account_session_wallpapers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
