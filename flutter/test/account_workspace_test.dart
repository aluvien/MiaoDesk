import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/pages/desktop_home_page.dart';
import 'package:flutter_hbb/desktop/widgets/home_workspace.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/mobile/pages/account_page.dart';
import 'package:flutter_hbb/models/miao_account.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _AccountBinding extends Fake implements RustdeskImpl {
  late final api = Completer<String>();
  String localId = '700001';
  String migration = '';
  String? choice;

  @override
  bool mainIsInstalled({dynamic hint}) => true;
  @override
  String mainGetUnlockPin({dynamic hint}) => 'test-pin';
  @override
  Future<void> mainSetLocalOption({required String key, required String value, dynamic hint}) async {
    if (key == 'miaodesk-legacy-owner') {
      choice = value;
      migration = 'restart';
    }
  }

  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;
  @override
  String mainGetLocalOption({required String key, dynamic hint}) =>
      key == 'mac-dismiss-guide' ? 'Y' : key == 'miaodesk-legacy-owner' ? migration : '';
  @override
  String getLocalFlutterOption({required String k, dynamic hint}) => '';
  @override
  String mainGetBuildinOption({required String key, dynamic hint}) => '';
  @override
  String mainGetOptionSync({required String key, dynamic hint}) => '';
  @override
  Future<String> mainGetOption({required String key, dynamic hint}) async => '';
  @override
  bool isCustomClient({dynamic hint}) => false;
  @override
  bool isOutgoingOnly({dynamic hint}) => false;
  @override
  bool isIncomingOnly({dynamic hint}) => false;
  @override
  bool isDisableAccount({dynamic hint}) => false;
  @override
  bool isDisableSettings({dynamic hint}) => false;
  @override
  bool isDisableAb({dynamic hint}) => true;
  @override
  bool isDisableGroupPanel({dynamic hint}) => true;
  @override
  bool mainIsInstalledDaemon({required bool prompt, dynamic hint}) => false;
  @override
  bool mainIsOptionFixed({required String key, dynamic hint}) => false;
  @override
  Future<void> mainLoadRecentPeers({dynamic hint}) async {}
  @override
  Future<void> mainLoadFavPeers({dynamic hint}) async {}
  @override
  Future<void> mainLoadLanPeers({dynamic hint}) async {}
  @override
  Future<List<String>> mainGetFav({dynamic hint}) async => [];
  @override
  Future<String> mainGetMyId({dynamic hint}) async => localId;
  @override
  Future<String> mainGetError({dynamic hint}) async => '';
  @override
  Future<String> mainGetApiServer({dynamic hint}) => api.future;
  @override
  Future<String> mainGetCommon({required String key, dynamic hint}) async =>
      'true';
  @override
  String mainResolveAvatarUrl({required String avatar, dynamic hint}) => '';
}

void _loadFixture({String state = 'active', bool withComputer = false, bool withPhone = true}) {
  gFFI.userModel.userName.value = 'fixture-account';
  gFFI.userModel.displayName.value = 'Demo account';
  miaoAccount.signIn(
      'https://example.invalid', 'mock-token', 'fixture-account', () {});
  miaoAccount.directory = AccountDirectory.fromJson({
    'owner': 'fixture-account',
    'revision': 1,
    'current_device_id': '700001',
    'membership': {
      'state': state,
      'expires_at': state == 'active' ? 1800000000 : null,
    },
    'devices': [
      {'id': '700001', 'name': 'Demo local desktop', 'online': true},
      if (withPhone) {'id': '700002', 'name': 'Demo iPhone', 'os': 'iOS', 'online': true},
      if (withPhone) {'id': '700002', 'name': 'Duplicate iPhone', 'os': 'iOS', 'online': true},
      {
        'id': '700003',
        'name': 'Offline laptop',
        'seen': 1780000000,
        'os': 'macos',
        'online': false
      },
      if (withComputer)
        {
          'id': '700004',
          'name': 'Demo desktop with a deliberately long device name',
          'os': 'Windows',
          'online': true,
        },
    ],
    'favorites': [],
  });
}

void main() {
  late _AccountBinding binding;
  setUp(() async {
    final wasTest = isTest;
    final wasMobile = isMobile;
    isTest = true;
    binding = _AccountBinding();
    platformFFI.setBindingForTesting(binding);
    await initGlobalFFI();
    addTearDown(() {
      miaoAccount.clear();
      gFFI.recentPeersModel.dispose();
      isTest = wasTest;
      isMobile = wasMobile;
    });
  });

  testWidgets('device row keeps its session image when the account thumbnail is missing',
      (tester) async {
    const badge = Icon(Icons.computer);
    final file = File('session.jpg');
    Future<void> render(Uint8List? thumb, File? session) =>
        tester.pumpWidget(MaterialApp(home: workspaceDevicePreview(thumb, session, badge)));

    await render(null, file);
    expect(tester.widget<Image>(find.byType(Image)).image, FileImage(file));
    final thumb = Uint8List.fromList([1, 2, 3]);
    await render(thumb, file);
    expect(tester.widget<Image>(find.byType(Image)).image, MemoryImage(thumb));
    await render(null, null);
    expect(find.byIcon(Icons.computer), findsOneWidget);
  });

  testWidgets('mobile account shows the online count and actual expiry',
      (tester) async {
    isMobile = true;
    _loadFixture();
    await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: MobileAccountPage())));
    await tester.tap(find.text('My account'));
    await tester.pumpAndSettle();
    expect(find.text('Membership expiry'), findsOneWidget);
    expect(find.textContaining('2027'), findsOneWidget);
    expect(find.text('Online devices (excluding this device)'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('Demo iPhone'), findsOneWidget);
    expect(find.text('Demo local desktop'), findsNothing);
    expect(find.text('Offline laptop'), findsNothing);
    expect(find.text('Duplicate iPhone'), findsNothing);

    binding.api.complete('');
    await tester.pumpAndSettle();
    expect(find.text('Could not load'), findsNWidgets(2));
    expect(find.text('Demo iPhone'), findsNothing);

    miaoAccount.clear();
    gFFI.userModel.userName.value = '';
    await tester.pumpAndSettle();
    expect(find.text('Membership expiry'), findsNothing);
    expect(find.text('Demo iPhone'), findsNothing);
  });

  testWidgets('macOS legacy split is explicit and the workspace PIN blocks access', (tester) async {
    isMobile = false;
    final messenger = tester.binding.defaultBinaryMessenger;
    const menus = MethodChannel('me.aluvien.miaodesk/workspace-menus');
    double? moreCenter;
    messenger.setMockMethodCallHandler(menus, (call) async {
      moreCenter = call.arguments['x'] as double;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(menus, null));
    const links = MethodChannel('uni_links/events');
    const status = MethodChannel('me.aluvien.miaodesk/status-menu');
    messenger.setMockMethodCallHandler(links, (_) async => null);
    messenger.setMockMethodCallHandler(status, (_) async => false);
    addTearDown(() {
      messenger.setMockMethodCallHandler(links, null);
      messenger.setMockMethodCallHandler(status, null);
    });
    _loadFixture();
    binding.localId = '1234567890';
    binding.migration = 'conflict';
    gFFI.serverModel.serverId.text = '1234 567 890';
    await tester.pumpWidget(MaterialApp(navigatorKey: globalKey,
        home: const Scaffold(body: DesktopHomePage())));
    await tester.pumpAndSettle();
    Future<void> tap(String text) async {
      await tester.tap(find.text(text).last);
      await tester.pumpAndSettle();
    }
    await tap('Review');
    expect(find.text('Keep my ID'), findsNothing);
    await tap('Cancel');
    expect(binding.choice, isNull);
    await tap('Review');
    await tap('New profile');
    expect(binding.choice, 'separate:1234567890');
    expect(find.textContaining('Independent profile ready'), findsOneWidget);
    final avatarCenter = tester.getCenter(find.byTooltip('Account')).dx;
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(moreCenter! + 70, closeTo(avatarCenter + 120, .5));
    await tap('Lock main window');
    expect(find.text('All devices'), findsNothing);
    await tap('Unlock with PIN');
    await tester.enterText(find.byType(TextField), 'wrong');
    await tester.pump();
    await tap('OK');
    expect(find.text('Wrong PIN'), findsOneWidget);
    await tap('Cancel');
    expect(find.text('Main window locked'), findsOneWidget);
    await tap('Unlock with PIN');
    await tester.enterText(find.byType(TextField), 'test-pin');
    await tester.pump();
    await tap('OK');
    expect(find.text('All devices'), findsWidgets);
    miaoAccount.clear();
    binding.api.complete('');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }, skip: !Platform.isMacOS);

  testWidgets('desktop device groups and rows align at narrow and wide scales',
      (tester) async {
    isMobile = false;
    final messenger = tester.binding.defaultBinaryMessenger;
    const profile = MethodChannel('miao/profile_popover');
    messenger.setMockMethodCallHandler(profile, (_) async => 'unavailable');
    addTearDown(() => messenger.setMockMethodCallHandler(profile, null));
    const menus = MethodChannel('me.aluvien.miaodesk/workspace-menus');
    messenger.setMockMethodCallHandler(menus, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(menus, null));
    const links = MethodChannel('uni_links/events');
    const status = MethodChannel('me.aluvien.miaodesk/status-menu');
    messenger.setMockMethodCallHandler(links, (_) async => null);
    messenger.setMockMethodCallHandler(status, (_) async => false);
    addTearDown(() {
      messenger.setMockMethodCallHandler(links, null);
      messenger.setMockMethodCallHandler(status, null);
    });
    _loadFixture(state: 'permanent', withComputer: true);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    void verifyActions() {
      if (Platform.isMacOS) {
        expect(find.byTooltip('Refresh'), findsNothing);
        expect(find.byKey(const ValueKey('workspace-title-menu')), findsOneWidget);
      } else {
        expect(tester.getCenter(find.byTooltip('Refresh')).dy,
            closeTo(tester.getCenter(find.text('Computers')).dy, 1));
      }
    }

    for (final (width, scale, pixelRatio) in [
      (940.0, 1.0, 1.0),
      (610.0, 1.7, 2.0)
    ]) {
      tester.view.devicePixelRatio = pixelRatio;
      tester.view.physicalSize = Size(width, 530) * pixelRatio;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: DesktopHomePage())));
      await tester.pumpAndSettle();
      verifyActions();
      expect(find.text('Demo local desktop'), findsOneWidget);
      final local = find.byKey(const ValueKey('own-device'));
      expect(local, findsOneWidget);
      expect(find.descendant(of: local, matching: find.byTooltip('Open device')), findsNothing);
      expect(find.descendant(of: local, matching: find.byTooltip('Details')), findsOneWidget);
      expect(find.text('Duplicate iPhone'), findsNothing);
      expect(find.text('Offline laptop'), findsAtLeastNWidgets(1));
      final list =
          tester.getRect(find.byKey(const ValueKey(HomeDestination.devices)));
      final title = tester.getRect(find.text('All devices').last);
      expect(title.left - list.left, width < 850 ? 18 : Platform.isMacOS ? 32 : 40);
      if (Platform.isMacOS && scale > 1) {
        final close = find.descendant(
            of: find.byKey(const ValueKey(HomeDestination.devices)),
            matching: find.byTooltip('Close'));
        expect(tester.getCenter(close).dy,
            closeTo(tester.getCenter(find.text('Add device')).dy, 2));
      }
      final details = find.byTooltip('Details');
      expect(details, findsAtLeastNWidgets(2));
      expect(tester.getRect(details.first).right,
          tester.getRect(details.last).right);
      final deviceList = find.descendant(
          of: find.byKey(const ValueKey(HomeDestination.devices)),
          matching: find.byType(Scrollable));
      await tester.scrollUntilVisible(find.text('Demo iPhone'), 85, scrollable: deviceList);
      expect(find.text('Demo iPhone'), findsOneWidget);
      await tester.drag(deviceList, const Offset(0, 1250));
      await tester.pumpAndSettle();
      if (Platform.isMacOS) {
        final offline = find.byKey(const ValueKey('device-row-700003'));
        await tester.ensureVisible(offline);
        await tester.pumpAndSettle();
        final info = find.descendant(of: offline, matching: find.byTooltip('Details'));
        expect(tester.getSize(info), const Size.square(32));
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(info));
        await tester.pump(const Duration(milliseconds: 650));
        await tester.pumpAndSettle();
        expect(find.text('Details'), findsNothing);
        await mouse.removePointer();
        await tester.pumpAndSettle();
        await tester.tap(info);
        await tester.pumpAndSettle();
        expect(find.text('Last online'), findsOneWidget);
        expect(find.text('macOS'), findsOneWidget);
        expect(find.text('Not reported'), findsNothing);
        expect(find.text('Done').hitTestable(), findsOneWidget);
        final panel = find.ancestor(of: find.text('Done'), matching: find.byType(Column)).first;
        expect(tester.getSize(panel), Size(width < 672 ? width - 32 : 640, 460));
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
        await tester.tap(offline);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('device-tools')), findsOneWidget);
        expect(find.text('Enter desktop'), findsNothing);
        await tester.tap(find.text('All devices').first);
        await tester.pumpAndSettle();
      }
      final onlineComputer = find.byKey(const ValueKey('device-sidebar-700004'));
      expect(onlineComputer, findsOneWidget);
      await tester.tap(onlineComputer);
      await tester.pumpAndSettle();
      expect(find.text('Enter desktop'), findsOneWidget);
      expect(find.byKey(const ValueKey('own-device')), findsNothing);
      await tester.tap(find.text('All devices').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('own-device')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    for (final computer in [true, false]) {
      _loadFixture(withPhone: false, withComputer: computer);
      await tester.pumpAndSettle();
      expect(find.text('Phones and tablets'), findsNothing);
      if (!Platform.isMacOS) expect(find.byTooltip('Refresh'), findsOneWidget);
      expect(find.text('Computers'), findsOneWidget);
      if (computer) {
        verifyActions();
      }
    }
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(940, 720);
    tester.platformDispatcher.textScaleFactorTestValue = 1;
    _loadFixture(state: 'permanent');
    await tester.pumpAndSettle();
    expect(find.text('Computers'), findsOneWidget);
    expect(find.text('Phones and tablets'), findsOneWidget);

    verifyActions();
    if (Platform.isMacOS) {
      await tester.tap(find.byKey(const ValueKey('workspace-title-menu')));
      await tester.pumpAndSettle();
      expect(find.text('Manage devices'), findsOneWidget);
      expect(find.text('Refresh'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('device-sidebar-700003')));
      await tester.pumpAndSettle();
      expect(find.text('Offline'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('device-actions')));
      await tester.pumpAndSettle();
      expect(find.text('Rename'), findsOneWidget);
      expect(find.text('Remove device'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All devices').first);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byTooltip('Account'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Permanent'), findsOneWidget);
    expect(find.textContaining('Online devices (excluding this device)  1'), findsOneWidget);
    expect(find.text('Demo account'), findsOneWidget);
    miaoAccount.clear();
    await tester.pumpAndSettle();
    expect(find.text('Permanent'), findsNothing);
    expect(find.text('Demo account'), findsNothing);
    binding.api.complete('');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }, skip: !(Platform.isMacOS || Platform.isWindows));
}
