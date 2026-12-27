import 'package:flutter_hbb/models/miao_account.dart';
import 'dart:convert';
import 'dart:io' show File;
import 'dart:typed_data' show Uint8List;
import 'dart:ui' show SemanticsFlag;

import 'package:flutter/gestures.dart' show PointerDeviceKind, kDoubleTapTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/peer_card.dart';
import 'package:flutter_hbb/common/widgets/peers_view.dart';
import 'package:flutter_hbb/common/widgets/gestures.dart';
import 'package:flutter_hbb/common/widgets/remote_input.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:dash_chat_2/dash_chat_2.dart';
import 'package:flutter_hbb/mobile/pages/devices_page.dart';
import 'package:flutter_hbb/mobile/pages/home_page.dart';
import 'package:flutter_hbb/mobile/pages/remote_page.dart' show KeyHelpTools;
import 'package:flutter_hbb/models/chat_model.dart';
import 'package:flutter_hbb/models/peer_tab_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:provider/provider.dart';
import 'package:flutter_hbb/desktop/pages/mac_workspace_style.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/common/widgets/apple_device_badge.dart';
import 'package:flutter_hbb/mobile/widgets/ios_workspace_style.dart';
import 'package:flutter_hbb/mobile/widgets/floating_mouse_widgets.dart';
import 'package:flutter_hbb/mobile/widgets/floating_mouse.dart' show FloatingMouse;
import 'package:flutter_test/flutter_test.dart' hide isAndroid, isIOS;

class _Labels extends Fake implements RustdeskImpl {
  final mouseEvents = <String>[];
  final localOptions = <String, String>{};
  bool fixedTab = false;

  @override
  int versionToNumber({required String v, dynamic hint}) =>
      v.split('.').fold<int>(0, (n, part) => n * 1000 + (int.tryParse(part) ?? 0));
  @override
  bool mainCurrentIsWayland({dynamic hint}) => false;

  @override
  Future<void> sessionSendPointer(
      {required SessionID sessionId, required String msg, dynamic hint}) async {}

  @override
  Future<void> sessionSendMouse(
      {required SessionID sessionId, required String msg, dynamic hint}) async {
    final event = jsonDecode(msg);
    mouseEvents.add('${event['type']} ${event['buttons'] ?? event['y']}');
  }

  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;
  @override
  String mainGetLocalOption({required String key, dynamic hint}) => '';
  @override
  String getLocalFlutterOption({required String k, dynamic hint}) =>
      localOptions[k] ?? '';
  @override
  String mainGetBuildinOption({required String key, dynamic hint}) => '';
  @override
  String mainGetOptionSync({required String key, dynamic hint}) => '';
  @override
  Future<void> setLocalFlutterOption(
      {required String k, required String v, dynamic hint}) async {
    localOptions[k] = v;
  }
  @override
  Future<void> mainLoadRecentPeers({dynamic hint}) async {}
  @override
  Future<bool> mainPeerHasPassword({required String id, dynamic hint}) async =>
      false;
  @override
  Future<String> mainGetPeerOption(
          {required String id, required String key, dynamic hint}) async =>
      '';
  @override
  Future<void> mainLoadFavPeers({dynamic hint}) async {}
  @override
  Future<List<String>> mainGetFav({dynamic hint}) async => ['100004'];
  @override
  Future<void> mainLoadLanPeers({dynamic hint}) async {}
  @override
  Future<bool> mainIsUsingPublicServer({dynamic hint}) async => true;
  @override
  Future<void> queryOnlines({required List<String> ids, dynamic hint}) async {}
  @override
  bool mainIsOptionFixed({required String key, dynamic hint}) =>
      fixedTab && key == kOptionPeerTabIndex;
  @override
  bool isDisableAb({dynamic hint}) => true;
  @override
  bool isDisableGroupPanel({dynamic hint}) => true;
  @override
  bool isDisableAccount({dynamic hint}) => true;
}

void main() {
  testWidgets('Phone input method leaves the remote screen clear by default',
      (tester) async {
    final mobile = isMobile, testing = isTest;
    addTearDown(() {
      isMobile = mobile;
      isTest = testing;
    });
    isMobile = isTest = true;
    platformFFI.setBindingForTesting(_Labels());
    await initGlobalFFI();
    Future<void> showKeyboard({bool shortcuts = false, bool visible = true}) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: KeyHelpTools(
              keyboardIsVisible: visible,
              showGestureHelp: false,
              showInputShortcuts: shortcuts),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 500));
    }
    await showKeyboard();
    expect(find.text('Ctrl '), findsNothing);
    expect(find.text('Esc'), findsNothing);
    await showKeyboard(shortcuts: true);
    expect(find.text('Esc'), findsOneWidget);
    await showKeyboard(shortcuts: true, visible: false);
    expect(find.text('Esc'), findsNothing);

    await showKeyboard(shortcuts: true);
    await tester.tap(find.byIcon(Icons.push_pin));
    await showKeyboard(visible: false);
    expect(find.text('Esc'), findsOneWidget);
    final permissions = gFFI.ffiModel.permissions;
    final previous = permissions['keyboard'];
    addTearDown(() {
      if (previous == null) {
        permissions.remove('keyboard');
      } else {
        permissions['keyboard'] = previous;
      }
    });
    permissions['keyboard'] = false;
    await showKeyboard(visible: false);
    expect(find.text('Esc'), findsNothing);
    expect(find.text('Ctrl '), findsNothing);
    permissions['keyboard'] = true;
    await showKeyboard(visible: false);
    expect(find.text('Esc'), findsOneWidget);
  });

  testWidgets(
      'Desktop toolbar reveals a label on hover and keeps a 32pt target',
      (tester) async {
    platformFFI.setBindingForTesting(_Labels());
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
        home: Material(
            child: Center(
      child: macTool(Icons.menu_rounded, 'Menu', () => taps++),
    ))));
    final button = find.byType(IconButton);
    expect(tester.getSize(button), const Size.square(32));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(button));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Menu'), findsOneWidget);
    await tester.tap(button);
    expect(taps, 1);
    await mouse.removePointer();
    await tester.pumpAndSettle();
  });

  testWidgets('Device filter aligns to the card edge and keeps a 44pt tap area',
      (tester) async {
    var taps = 0;
    Widget page(bool devices) => MaterialApp(
        home: Scaffold(
            body: Center(
                child: SizedBox(
                    width: 420,
                    child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: IosWorkspaceStyle.gutter),
                        child: ListView(children: [
                          IosWorkspaceHeader(devices ? '可控设备' : '开始协助',
                              trailing: devices
                                  ? IosDeviceFilterButton(
                                      label: '全部设备', onTap: () => taps++)
                                  : null),
                          const SizedBox(
                              key: Key('card'),
                              width: double.infinity,
                              height: 79),
                        ]))))));
    await tester.pumpWidget(page(true));
    expect(find.bySemanticsLabel('可控设备'), findsOneWidget);
    expect(find.bySemanticsLabel('全部设备'), findsOneWidget);
    final title = tester.getTopLeft(find.text('可控设备'));
    final button = tester.getRect(find.byType(IosDeviceFilterButton));
    expect(button.right, tester.getRect(find.byKey(const Key('card'))).right);
    expect(button.height, 44);
    final pill = tester.getRect(find
        .descendant(
            of: find.byType(IosDeviceFilterButton),
            matching: find.byType(Container))
        .last);
    expect(pill.right, button.right);
    expect(pill.size, const Size(97, 27));
    expect(pill.center.dy, button.center.dy);
    expect(tester.widget<Text>(find.text('全部设备')).style!.fontSize, 13);
    await tester.tapAt(button.bottomRight - const Offset(4, 3));
    expect(taps, 1);
    await tester.pumpWidget(page(false));
    expect(tester.getTopLeft(find.text('开始协助')), title);
  });

  testWidgets('Platform badges expose the actual system even for offline peers',
      (tester) async {
    const systems = ['Mac OS', 'Windows', 'iOS', 'Android', 'Linux', 'unknown'];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Row(children: [
      for (final system in systems)
        AppleDeviceBadge(platform: system, online: false),
    ]))));
    for (final system in systems) {
      expect(find.bySemanticsLabel(system), findsOneWidget);
    }
    expect(find.byIcon(Icons.devices_other_outlined), findsOneWidget);
  });

  testWidgets('Fixed mobile tabs explain why switching is unavailable',
      (tester) async {
    final mobile = isMobile;
    final testing = isTest;
    final portrait = stateGlobal.isPortrait.value;
    addTearDown(() {
      isMobile = mobile;
      isTest = testing;
      stateGlobal.isPortrait.value = portrait;
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    isMobile = isTest = true;
    stateGlobal.isPortrait.value = true;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 760);
    final labels = _Labels()..fixedTab = true;
    platformFFI.setBindingForTesting(labels);
    await initGlobalFFI();
    addTearDown(gFFI.recentPeersModel.dispose);
    addTearDown(gFFI.favoritePeersModel.dispose);
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: gFFI.peerTabModel,
      child: MaterialApp(
        theme: MyTheme.lightTheme,
        home: Builder(
            builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => openMobilePeerList(context),
                    child: const Text('Open'),
                  ),
                )),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final favorite = find.text('Favorite devices');
    final semantics = tester.getSemantics(favorite);
    expect(semantics.hasFlag(SemanticsFlag.hasEnabledState), isTrue);
    expect(semantics.hasFlag(SemanticsFlag.isEnabled), isFalse);
    expect(semantics.getSemanticsData().tooltip, 'Settings · Read-only');
    expect(tester.widget<Text>(favorite).style!.color,
        MyTheme.lightTheme.disabledColor);
    await tester.tap(favorite);
    await tester.pumpAndSettle();
    expect(find.text('Settings · Read-only'), findsOneWidget);
    expect(gFFI.peerTabModel.currentTab, PeerTabIndex.recent.index);
    await tester.pageBack();
    await tester.pumpAndSettle();
    labels.fixedTab = false;
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(favorite);
    await tester.pumpAndSettle();
    expect(gFFI.peerTabModel.currentTab, PeerTabIndex.fav.index);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('Mobile selection stays on the list and search ends on return',
      (tester) async {
    final mobile = isMobile;
    final testing = isTest;
    final portrait = stateGlobal.isPortrait.value;
    addTearDown(() {
      isMobile = mobile;
      isTest = testing;
      stateGlobal.isPortrait.value = portrait;
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    isMobile = isTest = true;
    stateGlobal.isPortrait.value = true;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 760);
    platformFFI.setBindingForTesting(_Labels());
    await initGlobalFFI();
    addTearDown(gFFI.recentPeersModel.dispose);
    addTearDown(gFFI.favoritePeersModel.dispose);
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: gFFI.peerTabModel,
      child: MaterialApp(
        theme: MyTheme.lightTheme,
        home: Builder(
            builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () =>
                        openMobilePeerList(context, PeerTabIndex.recent),
                    child: const Text('Open'),
                  ),
                )),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await platformFFI.tryHandle({
      'name': LoadEvent.recent,
      'peers': '[{"id":"100001","hostname":"Office","platform":"Windows"}]'
    });
    await tester.pumpAndSettle();
    expect(find.text('Office'), findsOneWidget);
    expect(find.byTooltip('Offline'), findsNothing);
    await platformFFI.tryHandle({
      'name': 'callback_query_onlines',
      'onlines': '',
      'offlines': '100001',
    });
    await tester.pumpAndSettle();
    expect(find.byTooltip('Offline'), findsOneWidget);
    await platformFFI.tryHandle({
      'name': 'callback_query_onlines',
      'onlines': '100001',
      'offlines': '',
    });
    await tester.pumpAndSettle();
    expect(find.byTooltip('Online'), findsOneWidget);
    expect(find.byTooltip('Offline'), findsNothing);
    final position = tester.getTopLeft(find.text('Office'));
    await tester.tap(find.byTooltip('Select'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Select All'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Office')), position);
    // The gap between the thumbnail and its title belongs to the same card.
    await tester.tapAt(position + const Offset(-7, 8));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_box), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Office'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), '100 001');
    await tester.pumpAndSettle();
    expect(find.text('Office'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'NoMatch');
    await tester.pumpAndSettle();
    expect(find.text('Office'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Office'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('Favorite menu recognizes a phone from recent connections',
      (tester) async {
    final mobile = isMobile;
    final testing = isTest;
    final portrait = stateGlobal.isPortrait.value;
    addTearDown(() {
      isMobile = mobile;
      isTest = testing;
      stateGlobal.isPortrait.value = portrait;
    });
    isMobile = isTest = true;
    stateGlobal.isPortrait.value = true;
    platformFFI.setBindingForTesting(_Labels());
    await initGlobalFFI();
    addTearDown(gFFI.recentPeersModel.dispose);
    addTearDown(gFFI.favoritePeersModel.dispose);
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: gFFI.peerTabModel,
      child: MaterialApp(
          theme: MyTheme.lightTheme, home: Scaffold(body: FavoritePeersView())),
    ));
    await platformFFI.tryHandle({
      'name': LoadEvent.favorite,
      'peers': '[{"id":"100004","alias":"Work"}]'
    });
    await tester.pumpAndSettle();
    await platformFFI.tryHandle({
      'name': LoadEvent.recent,
      'peers': '[{"id":"100004","platform":"Android"}]'
    });
    await tester.pumpAndSettle();
    expect(find.text('Work'), findsOneWidget);
    expect(find.byIcon(Icons.phone_android_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(find.text('Terminal (beta) · Unsupported on this device'),
        findsOneWidget);
    expect(find.text('View camera · Unsupported on this device'),
        findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('Favorite search follows visible sources as device info arrives',
      (tester) async {
    final mobile = isMobile;
    final testing = isTest;
    final portrait = stateGlobal.isPortrait.value;
    addTearDown(() {
      isMobile = mobile;
      isTest = testing;
      stateGlobal.isPortrait.value = portrait;
      peerSearchText.value = '';
    });
    isMobile = isTest = true;
    stateGlobal.isPortrait.value = true;
    platformFFI.setBindingForTesting(_Labels());
    await initGlobalFFI();
    addTearDown(gFFI.recentPeersModel.dispose);
    addTearDown(gFFI.favoritePeersModel.dispose);
    addTearDown(gFFI.lanPeersModel.dispose);
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: gFFI.peerTabModel,
      child: MaterialApp(
          theme: MyTheme.lightTheme, home: Scaffold(body: FavoritePeersView())),
    ));
    gFFI.lanPeersModel.peers = [
      Peer.fromJson({'id': '100004', 'platform': 'Android'})..online = true,
    ];
    await platformFFI.tryHandle({
      'name': LoadEvent.favorite,
      'peers': '[{"id":"100004"}]'
    });
    await tester.pumpAndSettle();
    peerSearchText.value = 'office';
    await tester.pumpAndSettle();
    expect(find.text('Clear'), findsOneWidget);
    await platformFFI.tryHandle({
      'name': LoadEvent.recent,
      'peers': '[{"id":"100004","hostname":"Office"}]'
    });
    await tester.pumpAndSettle();
    expect(find.text('Office'), findsOneWidget);
    expect(find.byIcon(Icons.phone_android_rounded), findsOneWidget);
    expect(find.byTooltip('Online'), findsOneWidget);
    gFFI.peerTabModel.setTabVisible(PeerTabIndex.recent.index, false);
    await tester.pumpAndSettle();
    expect(find.text('Clear'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('Signed out home ignores recent, favorite and online events',
      (tester) async {
    final mobile = isMobile;
    final testing = isTest;
    addTearDown(() {
      isMobile = mobile;
      isTest = testing;
    });
    isMobile = isTest = true;
    platformFFI.setBindingForTesting(_Labels());
    await initGlobalFFI();
    addTearDown(gFFI.recentPeersModel.dispose);
    addTearDown(gFFI.favoritePeersModel.dispose);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: MobileDevicesPage(onAssist: () {}))));
    await platformFFI.tryHandle({
      'name': LoadEvent.recent,
      'peers': '[{"id":"100004","hostname":"Office","platform":"Windows"}]'
    });
    await tester.pumpAndSettle();
    await platformFFI.tryHandle({
      'name': 'callback_query_onlines',
      'onlines': '100004',
      'offlines': '',
    });
    await platformFFI.tryHandle({
      'name': LoadEvent.favorite,
      'peers': '[{"id":"100004","alias":"Work"}]'
    });
    await tester.pumpAndSettle();
    expect(find.text('Office'), findsNothing);
    expect(find.text('Work'), findsNothing);
    expect(find.text('Online (1)'), findsNothing);
  });

  testWidgets('Device cards and details use the available account and session previews',
      (tester) async {
    final thumb = Uint8List.fromList([1, 2, 3]);
    final session = File('fixture-session.jpg');
    Future<void> render(Uint8List? small, File? hd, {bool detail = false}) =>
        tester.pumpWidget(MaterialApp(home: mobileDevicePreview(
            small, hd, const Icon(Icons.computer), detail: detail)));
    ImageProvider preview() => tester.widget<Image>(find.byType(Image)).image;

    await render(null, session);
    expect(preview(), FileImage(session));
    await render(thumb, session);
    expect(preview(), MemoryImage(thumb));
    await render(thumb, session, detail: true);
    expect(preview(), FileImage(session));
    await render(thumb, null, detail: true);
    expect(preview(), MemoryImage(thumb));
    await render(null, null);
    expect(find.byIcon(Icons.computer), findsOneWidget);
  });

  testWidgets('Conflicting devices retain distinct actions and never switch details',
      (tester) async {
    final mobile = isMobile, testing = isTest;
    addTearDown(() {
      isMobile = mobile;
      isTest = testing;
    });
    isMobile = isTest = true;
    platformFFI.setBindingForTesting(_Labels());
    await initGlobalFFI();
    addTearDown(gFFI.recentPeersModel.dispose);
    addTearDown(miaoAccount.clear);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: MobileDevicesPage(onAssist: () {}))));
    gFFI.userModel.userName.value = 'test';
    miaoAccount.signIn('https://example.invalid', 'test', 'test', () {});
    miaoAccount.directory = AccountDirectory.fromJson({
      'owner': 'test', 'revision': 1, 'favorites': [],
      'current_device_id': '100001', 'current_device_key': 'local',
      'devices': [
        {'id': '100001', 'device_key': 'local'},
        {'id': '100003', 'device_key': 'installation-first', 'name': 'Office',
          'online': true, 'os': 'macOS', 'cpu': 'Desk processor'},
        {'id': '100003', 'device_key': 'installation-second', 'name': 'Laptop',
          'online': true, 'os': 'Windows', 'cpu': 'Travel processor'},
      ],
    });
    miaoAccount.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('Office'), findsOneWidget);
    expect(find.text('Laptop'), findsOneWidget);
    expect(find.textContaining('Device ID conflict'), findsNWidgets(2));
    await tester.tap(find.text('Laptop'));
    await tester.pumpAndSettle();
    expect(find.text('Enter desktop'), findsNothing);
    expect(find.text('More'), findsNothing);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove device'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Laptop (100003 · …second)'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Device details'));
    await tester.pumpAndSettle();
    expect(find.text('Travel processor'), findsOneWidget);
    expect(find.text('Desk processor'), findsNothing);
    await tester.tap(find.text('Rename device'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(find.byType(TextFormField)).initialValue, 'Laptop');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    miaoAccount.directory!.devices.removeLast();
    miaoAccount.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('Device not found'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Device not found'), findsOneWidget);
    expect(find.text('Office'), findsNothing);
    miaoAccount.clear();
  });

  testWidgets('Open device details follow a refreshed peer and its capabilities',
      (tester) async {
    final mobile = isMobile;
    final testing = isTest;
    addTearDown(() {
      isMobile = mobile;
      isTest = testing;
    });
    isMobile = isTest = true;
    platformFFI.setBindingForTesting(_Labels());
    await initGlobalFFI();
    addTearDown(gFFI.recentPeersModel.dispose);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: MobileDevicesPage(onAssist: () {}))));
    gFFI.userModel.userName.value = 'test';
    addTearDown(miaoAccount.clear);
    Future<void> load(String name, String platform, bool online) async {
      miaoAccount.signIn('https://example.invalid', 'test', 'test', () {});
      miaoAccount.directory = AccountDirectory.fromJson({
        'owner': 'test', 'revision': 0, 'favorites': [],
        'current_device_id': '100001',
        'devices': [
          {
            'id': '100003', 'name': name, 'os': platform, 'online': online,
            'device_key': '1234567890abcdef1234567890abcdef',
            'hardware': {
              'cpu': 'Fixture processor', 'gpu': 'Fixture graphics',
              'nic': 'Ethernet', 'os_version': '10.0.22000', 'memory_mb': 24576,
            },
          },
          {'id': '100003', 'name': 'Duplicate', 'online': true},
          {'id': '100001', 'name': 'This fixture device', 'online': true},
          {'id': '100004', 'name': 'Offline peer', 'online': false}
        ]
      });
      await tester.pumpAndSettle();
      expect(find.text('Offline peer'), findsOneWidget);
    }

    await load('Computer', 'Windows', true);
    expect(find.text(isIOS || isAndroid ? 'Online devices 1' : 'Online (1)'),
        findsOneWidget);
    expect(find.text('Duplicate'), findsNothing);
    expect(find.text('This fixture device'), findsNothing);
    await tester.tap(find.text('Computer').first);
    await tester.pumpAndSettle();
    expect(find.text('Online'), findsOneWidget);
    final badge = find.descendant(
        of: find.byType(AppBar), matching: find.byType(AppleDeviceBadge));
    expect(tester.widget<AppleDeviceBadge>(badge).platform, 'Windows');
    expect(tester.getTopLeft(badge).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(find.text('Computer')).dy));
    expect(find.byTooltip('More'), findsOneWidget);
    expect(find.text('Remove device'), findsNothing);
    expect(find.text('More'), findsOneWidget);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove device'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Sign this account out on 100003'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Remove device'), findsNothing);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Device details'));
    await tester.pumpAndSettle();
    for (final label in ['Name', 'Fixture processor', 'Ethernet', '24576 MB',
        'Windows · 10.0.22000', 'Fixture graphics']) {
      expect(find.text(label), findsOneWidget);
    }
    final row = miaoAccount.directory!.devices.first;
    row.addAll(<String, Object>{
      'custom_name': 'Renamed fixture',
      'cpu': 'Updated processor',
      'gpu': 'Updated graphics',
      'memory': '32 GB',
      'os_version': '11.0',
      'network_interfaces': [{'type': 'Ethernet', 'mac': '02:00:00:00:00:01'}],
      'last_sync': 1760000000,
    });
    miaoAccount.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('Renamed fixture'), findsOneWidget);
    expect(find.text('Updated processor'), findsOneWidget);
    expect(find.text('Ethernet · 02:00:00:00:00:01'), findsOneWidget);
    row['name'] = 'Computer';
    for (final key in ['custom_name', 'cpu', 'gpu', 'memory', 'os_version',
        'network_interfaces', 'last_sync']) {
      row.remove(key);
    }
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('View camera'), findsOneWidget);
    await tester.tap(find.text('Device information'));
    await tester.pumpAndSettle();
    expect(find.text('Fixture processor'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    final terminal = find.ancestor(
        of: find.text('Terminal'), matching: find.byType(InkWell));
    expect(tester.widget<InkWell>(terminal.first).onTap, isNotNull);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    miaoAccount.clear();
    await tester.pumpAndSettle();
    expect(find.text('Computer'), findsNothing);
    expect(find.text('Device not found'), findsOneWidget);
  });

  testWidgets('Message center replaces the empty state with the first chat',
      (tester) async {
    final testing = isTest;
    isTest = true;
    addTearDown(() => isTest = testing);
    platformFFI.setBindingForTesting(_Labels());
    await initGlobalFFI();
    await tester.pumpWidget(MaterialApp(
      home: MobileMessageCenter(conversationTitle: () => const Text('Office')),
    ));
    expect(find.text('Message center'), findsOneWidget);
    expect(find.text('No messages yet'), findsOneWidget);
    expect(find.byIcon(Icons.group), findsNothing);

    final key = MessageKey('100003', 42);
    gFFI.chatModel.insertMessage(key, ChatMessage(
        text: 'Connected', user: ChatUser(id: key.peerId), createdAt: DateTime.now()));
    gFFI.chatModel.changeCurrentKey(key);
    await tester.pumpAndSettle();
    expect(find.text('No messages yet'), findsNothing);
    expect(find.text('Office'), findsOneWidget);
    expect(find.text('Connected', findRichText: true), findsOneWidget);
  });

  testWidgets('Cancelling a started double-tap drag ends it exactly once',
      (tester) async {
    final events = <String>[];
    await tester.pumpWidget(RawGestureDetector(
      gestures: {
        HoldTapMoveGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<HoldTapMoveGestureRecognizer>(
                HoldTapMoveGestureRecognizer.new,
                (gesture) => gesture
                  ..onHoldDragStart = ((_) => events.add('start'))
                  ..onHoldDragEnd = (_) => events.add('end')),
      },
      child: const ColoredBox(color: Colors.black),
    ));
    const point = Offset(240, 200);
    await (await tester.startGesture(point)).cancel();
    expect(events, isEmpty);
    await tester.tapAt(point);
    await tester.pump(const Duration(milliseconds: 100));
    final second = await tester.startGesture(point);
    await second.moveBy(const Offset(45, 0));
    await second.cancel();
    await tester.pump(const Duration(milliseconds: 500));
    expect(events, ['start', 'end']);
  });

  testWidgets('Virtual mouse hold-drag sends relative finger movement',
      (tester) async {
    final mobile = isMobile, testing = isTest;
    isMobile = isTest = true;
    final labels = _Labels();
    platformFFI.setBindingForTesting(labels);
    await initGlobalFFI();
    final pi = gFFI.ffiModel.pi;
    final previous = (pi.platform, pi.version);
    addTearDown(() {
      isMobile = mobile;
      isTest = testing;
      isSpecialHoldDragActive = false;
      gFFI.inputModel.relativeMouseMode.value = false;
      pi.platform = previous.$1;
      pi.version = previous.$2;
    });
    pi.platform = kPeerPlatformWindows;
    pi.version = kMinVersionForRelativeMouseMode;
    gFFI.inputModel.relativeMouseMode.value = true;
    await tester.pumpWidget(MaterialApp(
        home: RawTouchGestureDetectorRegion(
            ffi: gFFI,
            child: Stack(fit: StackFit.expand, children: [
              const ColoredBox(color: Colors.black),
              FloatingLeftRightButton(
                  isLeft: true,
                  inputModel: gFFI.inputModel,
                  cursorModel: gFFI.cursorModel),
            ]))));
    await tester.pump();
    for (final cancel in [false, true]) {
      labels.mouseEvents.clear();
      final hold = await tester.startGesture(
          tester.getCenter(find.byType(FloatingLeftRightButton)));
      await tester.pump(const Duration(milliseconds: 370));
      final drag = await tester.startGesture(const Offset(360, 200));
      if (!cancel) {
        await drag.moveBy(const Offset(3, 0));
        await tester.pump(const Duration(milliseconds: 150));
      }
      await drag.moveBy(const Offset(100, 0));
      await drag.moveBy(const Offset(0, 24));
      if (cancel) {
        await hold.cancel();
        await drag.cancel();
      } else {
        await drag.up();
        await hold.up();
      }
      await tester.pump(const Duration(milliseconds: 500));
      expect(labels.mouseEvents, ['down left', 'move_relative 24', 'up left']);
    }
  });

  testWidgets('Android accessibility distinguishes single and two-finger taps',
      (tester) async {
    final mobile = isMobile, testing = isTest;
    isMobile = isTest = true;
    addTearDown(() {
      isMobile = mobile;
      isTest = testing;
    });
    final labels = _Labels();
    platformFFI.setBindingForTesting(labels);
    await initGlobalFFI();
    await tester.pumpWidget(MaterialApp(
        home: AccessibilityListener(
            child: RawTouchGestureDetectorRegion(
                ffi: gFFI, child: const ColoredBox(color: Colors.black)))));
    const point = Offset(230, 220);
    await tester.sendEventToBinding(
        const PointerDownEvent(pointer: 8, size: 1, position: point));
    await tester.sendEventToBinding(
        const PointerCancelEvent(pointer: 8, size: 1, position: point));
    await tester.pump(const Duration(milliseconds: 500));
    labels.mouseEvents.clear();
    await tester.sendEventToBinding(
        const PointerDownEvent(pointer: 1, size: 1, position: point));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.sendEventToBinding(
        const PointerUpEvent(pointer: 1, size: 1, position: point));
    await tester.pump(const Duration(milliseconds: 500));
    final clicks = labels.mouseEvents.where(
        (event) => event.endsWith('left') || event.endsWith('right'));
    expect(clicks, ['down left', 'up left']);

    labels.mouseEvents.clear();
    final first = await tester.startGesture(point, pointer: 2);
    final second = await tester.startGesture(point + const Offset(60, 0),
        pointer: 3);
    await second.up();
    await first.up();
    await tester.pump(const Duration(milliseconds: 500));
    expect(clicks, ['down right', 'up right']);
  });

  testWidgets('A mouse click and the next touch are not a double tap',
      (tester) async {
    final mobile = isMobile, testing = isTest;
    isMobile = isTest = true;
    addTearDown(() {
      isMobile = mobile;
      isTest = testing;
    });
    final labels = _Labels();
    platformFFI.setBindingForTesting(labels);
    await initGlobalFFI();
    await tester.pumpWidget(MaterialApp(
        home: RawTouchGestureDetectorRegion(
            ffi: gFFI, child: const ColoredBox(color: Colors.black))));
    const point = Offset(230, 220);
    await tester.tapAt(point, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(point);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 200));
    // Physical clicks travel on the separate raw pointer path.
    expect(labels.mouseEvents.where((e) => e.endsWith('left')),
        ['down left', 'up left']);
  });

  testWidgets('Touch long press releases only the button sent to the peer',
      (tester) async {
    final testing = isTest;
    isTest = true;
    addTearDown(() => isTest = testing);
    final labels = _Labels();
    platformFFI.setBindingForTesting(labels);
    await initGlobalFFI();
    final pi = gFFI.ffiModel.pi;
    final previous = pi.platform;
    addTearDown(() => pi.platform = previous);
    await tester.pumpWidget(MaterialApp(
        home: RawTouchGestureDetectorRegion(
            ffi: gFFI, child: const ColoredBox(color: Colors.black))));
    final clicks = labels.mouseEvents.where(
        (event) => event.endsWith('left') || event.endsWith('right'));
    pi.platform = kPeerPlatformMacOS;
    await tester.longPressAt(const Offset(230, 220));
    await tester.pumpAndSettle();
    expect(clicks, ['down right', 'up right']);

    labels.mouseEvents.clear();
    pi.platform = kPeerPlatformAndroid;
    await tester.longPressAt(const Offset(230, 220));
    await tester.pumpAndSettle();
    expect(clicks, ['down left', 'up left']);
  });

  testWidgets('Touch mouse exposes collapse and expand to screen readers',
      (tester) async {
    final testing = isTest;
    isTest = true;
    addTearDown(() => isTest = testing);
    final labels = _Labels();
    platformFFI.setBindingForTesting(labels);
    await initGlobalFFI();
    final mouse = gFFI.ffiModel.virtualMouseMode;
    mouse.setShowVirtualMouse(true);
    addTearDown(() => mouse.setShowVirtualMouse(false));
    await tester.pumpWidget(MaterialApp(
        home: ChangeNotifierProvider.value(
            value: gFFI.cursorModel, child: FloatingMouse(ffi: gFFI))));
    await tester.pump();
    for (final action in ['Collapse virtual mouse', 'Expand virtual mouse']) {
      tester.semantics.tap(find.semantics.byLabel(action));
      await tester.pump();
    }
    expect(find.bySemanticsLabel('Collapse virtual mouse'), findsOneWidget);
    expect(labels.mouseEvents, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Android accessibility taps fold and click the mouse once',
      (tester) async {
    final mobile = isMobile;
    final testing = isTest;
    isMobile = isTest = true;
    addTearDown(() {
      isMobile = mobile;
      isTest = testing;
    });
    final labels = _Labels();
    platformFFI.setBindingForTesting(labels);
    await initGlobalFFI();
    final mouse = gFFI.ffiModel.virtualMouseMode;
    mouse.setShowVirtualMouse(true);
    addTearDown(() => mouse.setShowVirtualMouse(false));
    await tester.pumpWidget(MaterialApp(
        home: AccessibilityListener(
            child: RawTouchGestureDetectorRegion(
                ffi: gFFI, child: FloatingMouseWidgets(ffi: gFFI)))));
    await tester.pumpAndSettle();
    Future<void> tapAt(Offset position) async {
      await tester.sendEventToBinding(
          PointerDownEvent(pointer: 1, size: 1, position: position));
      await tester.sendEventToBinding(
          PointerUpEvent(pointer: 1, size: 1, position: position));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
    }

    await tapAt(tester.getCenter(find.byIcon(Icons.close)));
    expect(find.byType(FloatingWheel), findsNothing);
    await tester.tap(find.byIcon(Icons.mouse));
    await tester.pumpAndSettle();
    expect(find.byType(FloatingWheel), findsOneWidget);
    final buttons = find.byType(FloatingLeftRightButton);
    expect(buttons, findsNWidgets(2));
    final toolbarTop =
        tester.getSize(find.byType(FloatingMouseWidgets)).height - 52;
    expect(tester.getBottomLeft(buttons.first).dy, lessThan(toolbarTop));
    expect(labels.mouseEvents, isEmpty);
    await tapAt(tester.getCenter(buttons.first));
    await tapAt(tester.getCenter(find.byType(FloatingWheel)));
    expect(labels.mouseEvents, ['down left', 'up left', 'down wheel', 'up wheel']);
  });

  testWidgets('wheel follows the held arrow after the other finger lifts',
      (tester) async {
    final testing = isTest;
    isTest = true;
    addTearDown(() => isTest = testing);
    final labels = _Labels();
    platformFFI.setBindingForTesting(labels);
    await initGlobalFFI();
    await tester.pumpWidget(MaterialApp(
        home: Stack(children: [
      FloatingWheel(inputModel: gFFI.inputModel, cursorModel: gFFI.cursorModel),
    ])));
    final up = await tester.startGesture(
        tester.getCenter(find.byIcon(Icons.keyboard_arrow_up)));
    final down = await tester.startGesture(
        tester.getCenter(find.byIcon(Icons.keyboard_arrow_down)));
    expect(labels.mouseEvents, ['wheel 1', 'wheel -1']);
    await up.up();
    labels.mouseEvents.clear();
    await tester.pump(const Duration(milliseconds: 300));
    expect(labels.mouseEvents, isNotEmpty);
    expect(labels.mouseEvents, everyElement('wheel -1'));
    await down.cancel();
    labels.mouseEvents.clear();
    await tester.pump(const Duration(milliseconds: 300));
    expect(labels.mouseEvents, isEmpty);
  });

  testWidgets('right mouse button remains clickable after narrowing and reopening',
      (tester) async {
    final mobile = isMobile;
    final testing = isTest;
    isMobile = isTest = true;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(844, 390);
    addTearDown(() {
      tester.view.reset();
      isMobile = mobile;
      isTest = testing;
    });
    final labels = _Labels();
    platformFFI.setBindingForTesting(labels);
    await initGlobalFFI();
    final mouse = gFFI.ffiModel.virtualMouseMode;
    mouse.setShowVirtualMouse(true);
    addTearDown(() => mouse.setShowVirtualMouse(false));
    const padding = EdgeInsets.symmetric(horizontal: 44);
    final app = MaterialApp(
        home: Builder(builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(padding: padding),
            child: Padding(
                padding: padding, child: FloatingMouseWidgets(ffi: gFFI)))));
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    final right = find.byType(FloatingLeftRightButton).last;
    await tester.drag(right, const Offset(340, 0));
    await tester.pumpAndSettle();
    final old = tester.getRect(right).shift(const Offset(-44, 0));
    expect(old.right, lessThanOrEqualTo(844 - padding.horizontal));
    final saved = labels.localOptions['rl-mouse-btn-pos']!;
    tester.view.physicalSize = const Size(600, 390);
    for (final reopen in [false, true]) {
      if (reopen) {
        await tester.pumpWidget(const SizedBox.shrink());
        labels.localOptions['rl-mouse-btn-pos'] = saved;
        await tester.pumpWidget(app);
      }
      await tester.pumpAndSettle();
      final rect = tester.getRect(right).shift(const Offset(-44, 0));
      expect(rect.right, lessThanOrEqualTo(600 - padding.horizontal));
      expect(gFFI.cursorModel.blockedRects, isNot(contains(old)));
      expect(gFFI.cursorModel.blockedRects, contains(rect));
      await tester.tap(right);
      await tester.pump(const Duration(milliseconds: 100));
      expect(labels.mouseEvents, ['down right', 'up right']);
      labels.mouseEvents.clear();
    }
  });

  testWidgets('landscape mouse buttons and wheel stay above the keyboard',
      (tester) async {
    final mobile = isMobile;
    final testing = isTest;
    isMobile = isTest = true;
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.reset();
      isMobile = mobile;
      isTest = testing;
    });
    final labels = _Labels();
    platformFFI.setBindingForTesting(labels);
    await initGlobalFFI();
    final mouse = gFFI.ffiModel.virtualMouseMode;
    mouse.setShowVirtualMouse(true);
    addTearDown(() => mouse.setShowVirtualMouse(false));
    Future<void> show(Rect? area) async {
      await tester.pumpWidget(MaterialApp(
          home: MobileMouseViewport(
              bounds: area, child: FloatingMouseWidgets(ffi: gFFI))));
      await tester.pumpAndSettle();
    }

    await show(null);
    final buttons = find.byType(FloatingLeftRightButton);
    final wheel = find.byType(FloatingWheel);
    final original = tester.getRect(buttons.last);
    const visible = Rect.fromLTWH(0, 121, 844, 148);
    await show(visible);
    for (final item in [wheel, buttons.first, buttons.last]) {
      final rect = tester.getRect(item);
      expect(rect.intersect(visible), rect);
      expect(gFFI.cursorModel.blockedRects, contains(rect));
    }
    expect(tester.getRect(wheel).overlaps(tester.getRect(find.byIcon(Icons.close))),
        isFalse);
    await tester.tap(buttons.last);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(wheel);
    await tester.pumpAndSettle();
    expect(labels.mouseEvents, ['down right', 'up right', 'down wheel', 'up wheel']);
    await show(null);
    expect(tester.getRect(buttons.last), original);
  });

  testWidgets(
      'Mobile address book keeps the system below the name in each layout',
      (tester) async {
    final mobile = isMobile;
    final testing = isTest;
    final portrait = stateGlobal.isPortrait.value;
    final layout = peerCardUiType.value;
    addTearDown(() {
      isMobile = mobile;
      isTest = testing;
      stateGlobal.isPortrait.value = portrait;
      peerCardUiType.value = layout;
    });
    isMobile = isTest = true;
    platformFFI.setBindingForTesting(_Labels());
    await initGlobalFFI();
    final peer = Peer.fromJson({
      'id': '100002',
      'alias': 'Office',
      'hostname': 'workstation',
      'username': 'admin',
      'note': 'Lab',
      'platform': 'Linux',
    });
    for (final (type, size) in [
      (PeerUiType.tile, const Size(320, 80)),
      (PeerUiType.tile, const Size(220, 42)),
      (PeerUiType.list, const Size(640, 45)),
      (PeerUiType.grid, const Size(220, 140)),
    ]) {
      stateGlobal.isPortrait.value = size.width == 320;
      peerCardUiType.value = type;
      await tester.pumpWidget(ChangeNotifierProvider.value(
          value: gFFI.peerTabModel,
          child: MaterialApp(
              home: Scaffold(
                  body: Center(
                      child: SizedBox.fromSize(
                          size: size,
                          child: AddressBookPeerCard(peer: peer)))))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Lab'), findsOneWidget);
      expect(find.textContaining('admin@workstation'), findsOneWidget);
      expect(tester.getTopLeft(find.byType(AppleDeviceBadge)).dy,
          greaterThanOrEqualTo(tester.getBottomLeft(find.text('Office')).dy));
    }
  });
}
