import 'dart:convert';
import 'dart:math';

import 'package:flutter_hbb/common/widgets/member_avatar.dart';
import 'package:flutter_hbb/models/miao_account.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('camera photo becomes a bounded square JPEG and clears on sign out', () {
    final photo = img.Image(width: 720, height: 560);
    final random = Random(21);
    for (final p in photo) {
      p.setRgb(random.nextInt(256), random.nextInt(256), random.nextInt(256));
    }
    final encoded = prepareMemberAvatar(img.encodePng(photo));
    final decoded = img.decodeJpg(encoded)!;
    expect(decoded.width, decoded.height);
    expect(decoded.width, lessThanOrEqualTo(512));
    expect(encoded.length, lessThanOrEqualTo(32768));
    final account = MiaoAccount()
      ..signIn('https://example.invalid', 'a', 'first', () {});
    account.directory = AccountDirectory.fromJson({
      'owner': 'first',
      'revision': 0,
      'favorites': [],
      'devices': [],
      'avatar_jpeg': base64Encode(encoded),
    });
    expect(account.directoryFor('first')!.avatar, encoded);
    account.signIn('https://example.invalid', 'b', 'second', () {});
    expect(account.directoryFor('first'), isNull);
    expect(account.directoryFor('second'), isNull);
    account.clear();
  });
}
