import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/models/miao_account.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Mac retries unreadable wallpaper without deleting the session preview',
      () async {
    const channel = MethodChannel('org.rustdesk.rustdesk/host');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(channel, null);
    });
    final account = MiaoAccount();
    Uint8List? data;
    messenger.setMockMethodCallHandler(channel, (call) async => data);
    expect(await account.wallpaperUpdate(), isEmpty);
    expect(account.wallpaperUnavailable, isTrue);
    data = Uint8List.fromList([255, 216, 255, 224, 255, 217]);
    expect(await account.wallpaperUpdate(), {'wallpaper': '/9j/4P/Z'});
    expect(account.wallpaperUnavailable, isFalse);
    data = null;
    expect(await account.wallpaperUpdate(), isEmpty);
    account.clear();
    expect(account.wallpaperUnavailable, isFalse);
    account.signIn('https://example.invalid', 'one', 'demo', () {});
    addTearDown(account.clear);
    expect(await account.authorizeWallpaper('select'), isNull);
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'authorizeWallpaperThumbnail');
      account.clear();
      return Uint8List.fromList([255, 216, 255, 224, 255, 217]);
    });
    expect(await account.authorizeWallpaper('select'), isNull);
  });

  test('only a confirmed expired or revoked session clears saved login', () {
    bool expired(int code, String message) =>
        miaoSessionExpired(http.Response(message, code));
    expect(expired(401, '{"error":"Unauthenticated"}'), isTrue);
    expect(expired(401, '{"error":"Device mismatch"}'), isFalse);
    expect(expired(401, '<html>gateway</html>'), isFalse);
    expect(expired(503, '{"error":"Unauthenticated"}'), isFalse);
  });

  test('membership reads the sync state and real timestamp', () {
    AccountMembership parse(Object? field) => AccountDirectory.fromJson({
          'owner': 'demo',
          'revision': 1,
          'devices': [],
          'favorites': [],
          if (field != null) 'membership': field,
        }).membership;

    expect(parse(null).state, MembershipState.unknown);
    expect(parse({'state': 'permanent'}).state, MembershipState.permanent);
    expect(parse({'state': 'expired', 'expires_at': 0}).state,
        MembershipState.unknown);
    for (final state in [MembershipState.active, MembershipState.expired]) {
      final result = parse({'state': state.name, 'expires_at': 1800000000});
      expect(result.state, state);
      expect(result.expiresAt, DateTime.utc(2027, 1, 15, 8));
    }
  });

  test('online directory drops both self IDs, offline rows and duplicate IDs',
      () {
    final data = AccountDirectory.fromJson({
      'owner': 'demo',
      'revision': 1,
      'current_device_id': '1000001',
      'devices': [
        {'id': '1000001', 'online': true},
        {'id': '1000002', 'online': true},
        {'id': '1000003', 'online': false, 'name': 'Stale row'},
        {'id': '1000003', 'online': true, 'name': 'Office desktop'},
        {'id': '1000003', 'online': true, 'name': 'Duplicate row'},
        {'id': null, 'online': true},
        {'id': '1000004', 'online': false},
      ],
      'favorites': [
        {'id': '1000005'}
      ],
    });
    expect(data.savedDevices('demo', '1 000 002').map((d) => d['id']),
        ['1000003', '1000004']);
    expect(data.savedDevices('another', '1 000 002'), isEmpty);
    final rows = data.onlineDevices('demo', '1 000 002');
    expect(rows.single['name'], 'Office desktop');
    expect(data.onlineDevices('another', '1 000 002'), isEmpty);
  });

  test('uses configured HTTPS for the derived rendezvous API', () {
    expect(
        resolveMiaoAccountOrigin('http://example.test:21114',
            'https://example.test', 'example.test'),
        'https://example.test');
    expect(
        resolveMiaoAccountOrigin(
            'https://example.test', 'https://example.test', 'example.test'),
        'https://example.test');
  });

  test('rejects untrusted hosts and insecure configuration', () {
    expect(
        resolveMiaoAccountOrigin(
            'https://other.test', 'https://example.test', 'example.test'),
        isNull);
    expect(
        resolveMiaoAccountOrigin(
            'http://example.test:21114', 'http://example.test', 'example.test'),
        isNull);
    expect(
        resolveMiaoAccountOrigin(
            'https://example.test:444', 'https://example.test', 'example.test'),
        isNull);
  });

  test('credentials cannot be posted to HTTP', () async {
    await expectLater(
        miaoRequest('http://example.test', '/api/login', {'password': 'test'}),
        throwsFormatException);
  });
}
