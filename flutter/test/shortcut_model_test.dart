import 'dart:async';
import 'dart:convert';

import 'package:dash_chat_2/dash_chat_2.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/common.dart' show DesktopType, SessionID, desktopType;
import 'package:flutter_hbb/common/shared_state.dart' show BlockInputState;
import 'package:flutter_hbb/common/widgets/keyboard_shortcuts/shortcut_constants.dart';
import 'package:flutter_hbb/common/widgets/toolbar.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/chat_model.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/local_flutter_shortcuts.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/shortcut_model.dart';
import 'package:uuid/uuid.dart';

class _ChatBinding extends Fake implements RustdeskImpl {
  final sent = <(SessionID, String)>[];
  final cmSent = <(int, String)>[];

  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;

  @override
  Future<void> sessionSendChat(
      {required SessionID sessionId,
      required String text,
      dynamic hint}) async {
    sent.add((sessionId, text));
  }

  @override
  Future<void> cmSendChat(
      {required int connId, required String msg, dynamic hint}) async {
    cmSent.add((connId, msg));
  }
}

class _ToolbarBinding extends _ChatBinding {
  String option = '';
  int voiceCallRequests = 0;
  int lockRequests = 0;

  @override
  Future<void> sessionLockScreen(
      {required SessionID sessionId, dynamic hint}) async {
    lockRequests++;
  }

  final typed = <String>[];
  @override
  String mainGetPeerOptionSync(
          {required String id, required String key, dynamic hint}) => '';
  @override
  Future<void> sessionInputString(
      {required SessionID sessionId, required String value, dynamic hint}) async {
    typed.add(value);
  }

  @override
  Future<void> sessionRequestVoiceCall(
      {required SessionID sessionId, dynamic hint}) async {
    voiceCallRequests++;
  }

  @override
  String mainGetBuildinOption({required String key, dynamic hint}) =>
      key == option ? 'Y' : '';
  @override
  bool isDisableAccount({dynamic hint}) => false;
  @override
  int versionToNumber({required String v, dynamic hint}) =>
      v == '1.1.9' ? 0 : 1;

  final toggles = <String>[];

  @override
  Future<void> sessionToggleOption(
      {required SessionID sessionId, required String value, dynamic hint}) async {
    toggles.add(value);
  }

  @override
  Future<bool?> sessionGetToggleOption(
          {required SessionID sessionId, required String arg, dynamic hint}) async =>
      true;

  @override
  int peerGetSessionsCount(
          {required String id, required int connType, dynamic hint}) =>
      1;
  @override
  String? sessionGetCommonSync(
          {required SessionID sessionId,
          required String key,
          required String param,
          dynamic hint}) =>
      key == 'is_screenshot_supported' ? 'true' : null;
}

class _Chat extends ChatModel {
  _Chat(FFI session) : super(WeakReference(session));

  final opened = <MessageKey>[];

  @override
  void toggleChatOverlay(
      {Offset? chatInitPos, bool requestSoftKeyboard = true}) {
    opened.add(currentKey);
  }
}

class _LegacyBinding extends _ChatBinding {
  @override
  int versionToNumber({required String v, dynamic hint}) => 1;

  @override
  String mainGetBuildinOption({required String key, dynamic hint}) => '';

  final keys = <(String, bool, bool)>[];
  final hid = <(int, bool)>[];
  Completer<void>? keyDown;

  @override
  Future<void> sessionHandleFlutterKeyEvent(
      {required SessionID sessionId,
      required String character,
      required int usbHid,
      required int lockModes,
      required bool downOrUp,
      dynamic hint}) async {
    hid.add((usbHid, downOrUp));
    if (downOrUp && keyDown != null) await keyDown!.future;
  }

  @override
  bool sessionGetToggleOptionSync(
          {required SessionID sessionId, required String arg, dynamic hint}) =>
      false;

  @override
  String mainGetInputSource({dynamic hint}) => 'Input source 2';
  @override
  bool mainCurrentIsWayland({dynamic hint}) => false;
  @override
  String mainGetLocalOption({required String key, dynamic hint}) =>
      '{"enabled":true,"bindings":[{"action":"toggle_mute",'
      '"key":"s","mods":["alt"]}]}';

  @override
  Future<void> sessionInputKey(
      {required SessionID sessionId,
      required String name,
      required bool down,
      required bool press,
      required bool alt,
      required bool ctrl,
      required bool shift,
      required bool command,
      dynamic hint}) async {
    expect([press, ctrl, shift, command], [false, false, false, false]);
    keys.add((name, down, alt));
  }

  @override
  Future<void> sessionSendMouse(
      {required SessionID sessionId, required String msg, dynamic hint}) async {
    expect(jsonDecode(msg)['relative_mouse_mode'], '0');
  }
}

Future<void> _rawKey(InputModel input,
    {required int scan,
    required int key,
    bool down = true,
    bool alt = true}) async {
  final data = RawKeyEventDataLinux(
      keyHelper: GtkKeyHelper(),
      scanCode: scan,
      keyCode: key,
      unicodeScalarValues: key < 256 ? key : 0,
      modifiers: alt ? GtkKeyHelper.modifierMod1 : 0,
      isDown: down);
  final event = down ? RawKeyDownEvent(data: data) : RawKeyUpEvent(data: data);
  RawKeyboard.instance.handleRawKeyEvent(event);
  input.handleRawKeyEvent(event);
}

class _Session extends Fake implements FFI {
  @override
  bool closed = false;
  @override
  final String id = 'test-peer';
  @override
  final SessionID sessionId = const Uuid().v4obj();
  @override
  late final FfiModel ffiModel = FfiModel(WeakReference(this));
  @override
  late final _Chat chatModel = _Chat(this);
  @override
  late final ElevationModel elevationModel = ElevationModel(WeakReference(this));
  @override
  late ShortcutModel shortcutModel;
  @override
  ConnType connType = ConnType.defaultConn;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Session session;
  late ShortcutModel model;

  setUp(() {
    session = _Session();
    model = ShortcutModel(WeakReference(session));
    session.shortcutModel = model;
  });

  tearDown(() => model.clear());

  for (final cancel in ['disable', 'revoke', 'dispose']) {
    test('pending pointer lock stays off after $cancel', () async {
      platformFFI.setBindingForTesting(_LegacyBinding());
      session.ffiModel.pi.version = '1.4.6';
      const host = MethodChannel('org.rustdesk.rustdesk/host');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <String>[];
      final ready = Completer<bool>();
      messenger.setMockMethodCallHandler(host, (call) async {
        calls.add(call.method);
        if (call.method == 'enableNativeRelativeMouseMode') return ready.future;
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(host, null));
      final input = InputModel(WeakReference(session));
      addTearDown(input.disposeRelativeMouseMode);
      input.updateImageWidgetSize(const Size(800, 600));
      expect(input.setRelativeMouseMode(true), isTrue);
      switch (cancel) {
        case 'disable':
          input.setRelativeMouseMode(false);
        case 'revoke':
          session.ffiModel.permissions['keyboard'] = false;
        case 'dispose':
          input.disposeRelativeMouseMode();
      }
      ready.complete(true);
      await pumpEventQueue();
      expect(input.relativeMouseMode.value, isFalse);
      if (isMacOS) {
        expect(calls,
            ['enableNativeRelativeMouseMode', 'disableNativeRelativeMouseMode']);
      }
    }, skip: !(isMacOS || isWindows));
  }

  test('a desktop key release cannot overtake a pending press', () async {
    final binding = _LegacyBinding()..keyDown = Completer<void>();
    platformFFI.setBindingForTesting(binding);
    final input = InputModel(WeakReference(session));
    addTearDown(input.disposeRelativeMouseMode);
    input.newKeyboardMode('a', 4, true, false);
    input.newKeyboardMode('', 4, false, false);
    await pumpEventQueue();
    expect(binding.hid, [(4, true)]);
    binding.keyDown!.complete();
    await pumpEventQueue();
    expect(binding.hid, [(4, true), (4, false)]);
  }, skip: !(isMacOS || isWindows));

  test('leaving the remote canvas releases each held Option exactly once', () async {
    final binding = _LegacyBinding();
    platformFFI.setBindingForTesting(binding);
    session.ffiModel.pi.platform = kPeerPlatformMacOS;
    final input = InputModel(WeakReference(session));
    addTearDown(() {
      session.closed = true;
      input.resetModifiers();
      input.disposeRelativeMouseMode();
      session.ffiModel.dispose();
    });
    const left = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.altLeft,
        logicalKey: LogicalKeyboardKey.altLeft,
        timeStamp: Duration.zero);
    const right = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.altRight,
        logicalKey: LogicalKeyboardKey.altRight,
        timeStamp: Duration.zero);
    input.handleKeyEvent(left);
    input.handleKeyEvent(right);
    input.enterOrLeave(false);
    input.enterOrLeave(false);
    await pumpEventQueue();
    expect(
        binding.hid, [(0xe2, true), (0xe6, true), (0xe2, false), (0xe6, false)]);
  });

  for (final peer in [
    kPeerPlatformWindows,
    kPeerPlatformLinux,
    kPeerPlatformMacOS
  ]) {
    for (final alt in [(64, 0xffe9, 'VK_MENU'), (108, 0xffea, 'RAlt')]) {
      test('Legacy $peer ${alt.$3} shortcut releases modifiers before dispatch',
          () async {
        final binding = _LegacyBinding();
        platformFFI.setBindingForTesting(binding);
        session.ffiModel.pi.platform = peer;
        final input = InputModel(WeakReference(session))
          ..keyboardMode = kKeyLegacyMode;
        addTearDown(() {
          session.closed = true;
          input.resetModifiers();
          input.disposeRelativeMouseMode();
          RawKeyboard.instance.clearKeysPressed();
          LocalFlutterShortcutDispatcher.resetFiredKeys();
          session.ffiModel.dispose();
        });
        final firedAt = <int>[];
        model.register(
            kShortcutActionToggleMute, () => firedAt.add(binding.keys.length));
        await _rawKey(input, scan: alt.$1, key: alt.$2);
        await _rawKey(input, scan: 39, key: 0x73);
        await pumpEventQueue();

        expect(binding.keys, [
          (alt.$3, true, true),
          if (peer == kPeerPlatformWindows) ('VK_CONTROL', true, true),
          // GTK reports Alt without a side on the letter event.
          ('VK_MENU', false, false),
          ('RAlt', false, false),
          if (peer == kPeerPlatformWindows) ('VK_CONTROL', false, false),
        ]);
        expect(firedAt, [binding.keys.length]);
        await _rawKey(input, scan: 39, key: 0x73, down: false);
        await _rawKey(input, scan: 38, key: 0x61);
        expect(binding.keys.last, ('VK_A', true, true));
        await _rawKey(input, scan: 38, key: 0x61, down: false);
        await _rawKey(input,
            scan: alt.$1, key: alt.$2, down: false, alt: false);
        await _rawKey(input, scan: 38, key: 0x61, alt: false);
        expect(binding.keys.last, ('VK_A', true, false));
        await _rawKey(input, scan: 38, key: 0x61, down: false, alt: false);
        expect(binding.keys.where((key) => key.$1 == 'VK_S'), isEmpty);
      });
    }
  }

  for (final (option, label) in [
    (kOptionHideToolbarOsPassword, 'OS Password'),
    (kOptionHideToolbarSendClipboardKeystrokes, 'Send clipboard keystrokes'),
    (kOptionHideToolbarViewCamera, 'View camera'),
    (kOptionHideToolbarTerminal, 'Terminal (beta)'),
    (kOptionHideToolbarTcpTunneling, 'TCP tunneling'),
    (kOptionHideViewCameraMenu, 'View camera'),
    (kOptionHideTerminalMenu, 'Terminal (beta)'),
    (kOptionHideTcpTunnelingMenu, 'TCP tunneling'),
  ]) {
    testWidgets('$option hides $label', (tester) async {
      final binding = _ToolbarBinding();
      platformFFI.setBindingForTesting(binding);
      Future<void> showControls() => tester.pumpWidget(MaterialApp(
            home: Builder(builder: (context) {
              return Column(children: [
                for (final item in toolbarControls(context, session.id, session))
                  item.getChild(),
              ]);
            }),
          ));

      await showControls();
      expect(find.text(label), findsOneWidget);
      binding.option = option;
      await showControls();
      expect(find.text(label), findsNothing);
      expect(find.text('Transfer file'), findsOneWidget);
    });
  }

  for (final (option, action) in [
    (kOptionHideToolbarSwitchSides, kShortcutActionSwitchSides),
    (kOptionHideToolbarScreenshot, kShortcutActionScreenshot),
  ]) {
    testWidgets('hiding $action removes its menu entry', (tester) async {
      final binding = _ToolbarBinding();
      platformFFI.setBindingForTesting(binding);
      await tester.pumpWidget(const SizedBox());
      final context = tester.element(find.byType(SizedBox));
      bool hasEntry() => toolbarControls(context, session.id, session)
          .any((item) => item.actionId == action);

      expect(hasEntry(), isTrue);
      binding.option = option;
      expect(hasEntry(), isFalse);
      if (action == kShortcutActionScreenshot) {
        session.connType = ConnType.viewCamera;
        expect(hasEntry(), isFalse);
        binding.option = '';
        expect(hasEntry(), isTrue);
      }
    });
  }

  for (final (option, action) in [
    (kOptionHideToolbarDisplaySettings, kShortcutActionToggleMute),
    (kOptionHideToolbarKeyboardSettings, kShortcutActionKeyboardModeMap),
  ]) {
    test('$option blocks $action but allows text chat',
        () async {
      final binding = _ToolbarBinding();
      platformFFI.setBindingForTesting(binding);
      final calls = <String>[];
      model.register(action, () => calls.add(action));
      model.register(kShortcutActionToggleChat, () => calls.add('chat'));
      model.onTriggered(action);
      await pumpEventQueue();
      binding.option = option;
      model.onTriggered(action);
      model.onTriggered(kShortcutActionToggleChat);
      await pumpEventQueue();
      expect(calls, [action, 'chat']);
    });
  }

  testWidgets('Lock desktop is unavailable on Android even with a stale action',
      (tester) async {
    final binding = _ToolbarBinding();
    platformFFI.setBindingForTesting(binding);
    await tester.pumpWidget(const SizedBox());
    final context = tester.element(find.byType(SizedBox));
    VoidCallback? lock() => toolbarControls(context, session.id, session)
        .singleWhere((item) => item.actionId == kShortcutActionInsertLock)
        .onPressed;
    final pi = session.ffiModel.pi..platform = kPeerPlatformMacOS;
    final desktopLock = lock()!;
    desktopLock();
    expect(binding.lockRequests, 1);
    pi.platform = kPeerPlatformAndroid;
    expect(lock(), isNull);
    desktopLock();
    expect(binding.lockRequests, 1);
  });

  testWidgets('view-only keeps Windows controls visible and only permits unblocking',
      (tester) async {
    final binding = _ToolbarBinding();
    platformFFI.setBindingForTesting(binding);
    final previous = desktopType;
    desktopType = DesktopType.remote;
    final id = session.id;
    BlockInputState.init(id);
    addTearDown(() {
      BlockInputState.delete(id);
      desktopType = previous;
    });
    final peer = session.ffiModel;
    peer.pi
      ..platform = kPeerPlatformWindows
      ..version = '1.4.6'
      ..sasEnabled = true;
    await tester.pumpWidget(const SizedBox());
    final context = tester.element(find.byType(SizedBox));
    VoidCallback? action(String key) => toolbarControls(context, id, session)
        .singleWhere((item) => item.actionId == key)
        .onPressed;
    final block = action(kShortcutActionToggleBlockInput)!;
    peer.setViewOnly(id, true);
    block();
    expect(binding.toggles, isEmpty);
    for (final key in [
      kShortcutActionToggleBlockInput,
      kShortcutActionSendCtrlAltDel,
      kShortcutActionInsertLock,
      kShortcutActionRestartRemote,
    ]) {
      expect(action(key), isNull, reason: key);
    }
    BlockInputState.find(id).value = true;
    final unblock = action(kShortcutActionToggleBlockInput)!;
    unblock();
    unblock();
    expect(binding.toggles, ['unblock-input']);
    peer.setViewOnly(id, false);
    action(kShortcutActionToggleBlockInput)!();
    expect(binding.toggles, ['unblock-input', 'block-input']);
  }, skip: !isMacOS && !isWindows);

  testWidgets('clipboard typing stops when view-only starts during a read',
      (tester) async {
    final binding = _ToolbarBinding();
    platformFFI.setBindingForTesting(binding);
    await tester.pumpWidget(const SizedBox());
    final context = tester.element(find.byType(SizedBox));
    final peer = session.ffiModel;
    peer.pi.version = '1.4.6';
    final read = Completer<Map<String, String>>();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform,
        (call) => call.method == 'Clipboard.getData' ? read.future : null);
    addTearDown(() => messenger.setMockMethodCallHandler(
        SystemChannels.platform, null));
    TTextMenu paste() => toolbarControls(context, session.id, session)
        .singleWhere((item) => item.actionId == kShortcutActionSendClipboardKeystrokes);
    paste().onPressed!();
    await tester.pump();
    peer.setViewOnly(session.id, true);
    read.complete({'text': 'sample'});
    await tester.pump();
    expect(binding.typed, isEmpty);
    expect(paste().onPressed, isNull);
    await tester.pumpWidget(MaterialApp(
      home: ListView(children: [
        for (final entry in toolbarControls(context, session.id, session))
          MenuItemButton(onPressed: entry.onPressed, child: entry.child),
      ]),
    ));
    final password = find.widgetWithText(MenuItemButton, 'OS Password');
    expect(tester.widget<MenuItemButton>(password).onPressed, isNull);
    peer.setViewOnly(session.id, false);
    toolbarControls(tester.element(find.byType(ListView)), session.id, session)
        .singleWhere((item) => item.actionId == kShortcutActionSendClipboardKeystrokes)
        .onPressed!();
    await tester.pump();
    expect(binding.typed, ['sample']);
  });

  testWidgets('file transfer shortcut follows the remote control menu',
      (tester) async {
    platformFFI.setBindingForTesting(_ToolbarBinding());
    await tester.pumpWidget(const SizedBox());
    final context = tester.element(find.byType(SizedBox));
    Iterable<TTextMenu> entries() =>
        toolbarControls(context, session.id, session)
            .where((item) => item.actionId == kShortcutActionOpenFileTransfer);

    expect((entries().single.child as Text).data, 'Transfer file');
    expect(entries().single.onPressed, isNotNull);
    session.connType = ConnType.viewCamera;
    expect(entries(), isEmpty);
  });

  test('view only shortcut requires keyboard permission and a compatible peer',
      () async {
    final binding = _ToolbarBinding();
    platformFFI.setBindingForTesting(binding);
    registerSessionShortcutActions(session);
    final peer = session.ffiModel;
    peer.pi.version = '1.1.9';
    model.onTriggered(kShortcutActionToggleViewOnly);
    await pumpEventQueue();
    peer.pi.version = '1.2.0';
    peer.permissions['keyboard'] = false;
    model.onTriggered(kShortcutActionToggleViewOnly);
    await pumpEventQueue();
    expect(binding.toggles, isEmpty);

    peer.permissions['keyboard'] = true;
    model.onTriggered(kShortcutActionToggleViewOnly);
    await pumpEventQueue();
    expect(binding.toggles, [kOptionToggleViewOnly]);
    expect(peer.viewOnly, isTrue);
  });

  test('the voice call shortcut respects the toolbar option', () async {
    final binding = _ToolbarBinding();
    platformFFI.setBindingForTesting(binding);
    registerSessionShortcutActions(session);
    model.onTriggered(kShortcutActionToggleVoiceCall);
    await pumpEventQueue();
    expect(binding.voiceCallRequests, 1);
    binding.option = kOptionHideToolbarVoiceCall;
    model.onTriggered(kShortcutActionToggleVoiceCall);
    await pumpEventQueue();
    expect(binding.voiceCallRequests, 1);
  });

  test('fresh Chat shortcut sends through its outgoing session', () async {
    final binding = _ChatBinding();
    platformFFI.setBindingForTesting(binding);
    final chat = session.chatModel;
    addTearDown(() {
      chat.dispose();
      chat.inputNode.dispose();
      session.ffiModel.dispose();
    });
    expect(chat.currentKey.isOut, isFalse);
    expect(chat.messages, isEmpty);
    registerSessionShortcutActions(session);

    model.onTriggered(kShortcutActionToggleChat);
    await pumpEventQueue();
    chat.send(ChatMessage(
        text: 'first message', user: chat.me, createdAt: DateTime.now()));
    await pumpEventQueue();

    expect(binding.sent, [(session.sessionId, 'first message')]);
    expect(binding.cmSent, isEmpty);
    expect(chat.opened, [MessageKey(session.id, ChatModel.clientModeID)]);
    expect(
        chat.messages.keys, [MessageKey(session.id, ChatModel.clientModeID)]);
  });

  test('a removed menu action cannot run its cached callback', () async {
    var calls = 0;
    model.register('mute', () => calls++);
    model.registerRefresher(['mute'], () => model.unregister('mute'));

    model.onTriggered('mute');
    await pumpEventQueue();

    expect(calls, 0);
  });

  test('an action becomes available without reopening its menu', () async {
    var calls = 0;
    model.registerRefresher(['screenshot'], () {
      model.register('screenshot', () => calls++);
    });

    model.onTriggered('screenshot');
    await pumpEventQueue();

    expect(calls, 1);
  });

  test('refresh finishes before invoking the current callback', () async {
    final ready = Completer<void>();
    final calls = <String>[];
    model.register('cursor', () => calls.add('stale'));
    model.registerRefresher(['cursor'], () async {
      await ready.future;
      model.register('cursor', () => calls.add('current'));
    });

    model.onTriggered('cursor');
    expect(calls, isEmpty);
    ready.complete();
    await pumpEventQueue();

    expect(calls, ['current']);
  });

  test('closing during a refresh prevents late registration and dispatch',
      () async {
    final ready = Completer<void>();
    var calls = 0;
    model.registerRefresher(['mute'], () async {
      await ready.future;
      model.register('mute', () => calls++);
    });

    model.onTriggered('mute');
    session.closed = true;
    model.clear();
    ready.complete();
    await pumpEventQueue();
    model.onTriggered('mute');
    await pumpEventQueue();

    expect(calls, 0);
  });
}
