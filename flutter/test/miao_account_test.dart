import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/models/miao_account.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const remoteKey = '0123456789abcdef0123456789abcdef';
  AccountDirectory directory({bool conflict = false}) => AccountDirectory.fromJson({
        'owner': 'test', 'revision': 1, 'favorites': [],
        'current_device_id': '100001', 'current_device_key': 'local',
        'devices': [
          {'id': '100001', 'device_key': 'local'},
          {'id': '100002', 'device_key': remoteKey, 'route_conflict': conflict},
        ],
      });

  test('Device refresh reports an account mismatch instead of success', () async {
    final account = MiaoAccount()
      ..signIn('https://example.invalid', 'token', 'test', () {})
      ..directory = directory();
    addTearDown(account.clear);
    expect(await account.refreshDevices('other'), isFalse);
    expect(account.failed, isFalse);
  });

  test('Session wallpaper scope waits only for an in-flight first account sync', () async {
    final account = MiaoAccount();
    addTearDown(account.clear);
    expect(await account.verifiedSessionWallpaperScope('100002'), isNull);
    account.signIn('https://example.invalid', 'first', 'test', () {});
    expect(await account.verifiedSessionWallpaperScope('100002'), isNull);
    account.busy = true;
    final pending = account.verifiedSessionWallpaperScope('100002');
    account.directory = directory();
    account.busy = false;
    account.notifyListeners();
    expect(await pending, {'key': remoteKey, 'generation': account.generation});
    expect(await account.verifiedSessionWallpaperScope('100001'), isNull);
    account.directory = directory(conflict: true);
    expect(await account.verifiedSessionWallpaperScope('100002'), isNull);
  });

  test('Session wallpaper scope rejects an account change or a failed sync', () async {
    final account = MiaoAccount();
    addTearDown(account.clear);
    account.signIn('https://example.invalid', 'first', 'test', () {});
    account.busy = true;
    final previous = account.verifiedSessionWallpaperScope('100002');
    account.signIn('https://example.invalid', 'second', 'test', () {});
    account.directory = directory();
    expect(await previous, isNull);

    account.directory = null;
    account.busy = true;
    final failed = account.verifiedSessionWallpaperScope('100002');
    account.busy = false;
    account.failed = true;
    account.notifyListeners();
    expect(await failed, isNull);
  });

  testWidgets('Session wallpaper scope times out when the directory never arrives',
      (tester) async {
    final account = MiaoAccount()
      ..signIn('https://example.invalid', 'first', 'test', () {})
      ..busy = true;
    try {
      final pending = account.verifiedSessionWallpaperScope('100002');
      await tester.pump(const Duration(seconds: 6));
      expect(await pending, isNull);
    } finally {
      account.clear();
    }
  });

  test('Desktop retries unreadable wallpaper without deleting the session preview',
      () async {
    const channel = MethodChannel('org.rustdesk.rustdesk/host');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(channel, null);
    });
    final account = MiaoAccount();
    Uint8List? data;
    messenger.setMockMethodCallHandler(channel, (call) async => data);
    for (final platform in [TargetPlatform.macOS, TargetPlatform.windows]) {
      debugDefaultTargetPlatformOverride = platform;
      expect(await account.wallpaperUpdate(), isEmpty);
      data = Uint8List.fromList([255, 216, 255, 224, 255, 217]);
      expect(await account.wallpaperUpdate(), {'wallpaper': '/9j/4P/Z'});
      data = null;
      expect(await account.wallpaperUpdate(), isEmpty);
    }
  });

  test('distinct instances sharing a route stay visible but cannot connect', () {
    final directory = AccountDirectory.fromJson({
      'owner': 'test', 'revision': 1, 'current_device_id': '123456789',
      'current_device_key': 'local', 'favorites': [],
      'devices': [
        for (final key in ['local', 'a', 'b'])
          {'device_key': key, 'id': '123456789', 'online': true,
            'wallpaper': 'x', 'offline_wallpaper': 'y'},
      ],
    });
    final rows = directory.savedDevices('test', '');
    expect(rows.map((row) => row['device_key']), ['a', 'b']);
    expect(rows.every((row) => row['online'] == false &&
        !row.containsKey('wallpaper') && !row.containsKey('offline_wallpaper')), isTrue);
    expect(directory.deviceFor('123 456 789'), isNull);
    expect(directory.routeConflict('123456789'), isTrue);
  });

  test('an invalid device key cannot address a cached preview', () {
    final account = MiaoAccount()..directory = directory();
    account.directory!.devices.last['device_key'] = 42;
    expect(account.wallpaperDeviceKey('100002'), isNull);
    expect(account.sessionWallpaperFor('100002'), isNull);
  });

  test('manual names win and network endpoints are never default names', () {
    const original = {'id': '1000000001', 'system_name': '小林的 Mac Studio'};
    expect(AccountDirectory.deviceName(original), original['system_name']);
    expect(AccountDirectory.deviceName({...original, 'custom_name': '192.0.2.1'}), '192.0.2.1');
    for (final bad in ['', ' ', 'localhost', '192.0.2.1', '192.0.2.1:3344',
      '::1', '[2001:db8::1]:1234', 'fe80::1%en0']) {
      expect(AccountDirectory.deviceName({...original, 'system_name': bad}), original['id']);
      expect(AccountDirectory.deviceName({...original, 'system_name': bad, 'name': 'Test Mac'}), 'Test Mac');
    }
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
