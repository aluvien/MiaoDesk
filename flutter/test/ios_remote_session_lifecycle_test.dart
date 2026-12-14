import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/shared_state.dart';
import 'package:flutter_hbb/common/widgets/dialog.dart';
import 'package:flutter_hbb/common/widgets/overlay.dart' show QualityMonitor;
import 'package:flutter_hbb/common/widgets/toolbar.dart'
    show sessionDisplayResolution, sessionHasAlternateResolution,
        clearWaylandKeyboardPromptSuppressedForConnection;
import 'package:flutter_hbb/consts.dart'
    show kOptionAllowAutoRecordOutgoing, kOptionHideRecordingButton,
        kPeerPlatformLinux, kPlatformAdditionsIsWayland;
import 'package:flutter_hbb/generated_bridge.dart' show EventToUI, RustdeskImpl;
import 'package:flutter_hbb/mobile/pages/remote_page.dart'
    show MobileViewingCanvas, mobileAdvancedMenus, mobileRecordingAction,
        requestMobileKeyboard;
import 'package:flutter_hbb/mobile/session_relay.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/utils/android_documents.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

class _SessionBinding extends Fake implements RustdeskImpl {
  final streams = <StreamController<EventToUI>>[];
  final nativeClose = Completer<void>();
  final streamCleanup = Completer<void>();
  final remember = Completer<bool?>();
  var closeCalls = 0;
  var restarts = 0;
  final reconnects = <bool>[];
  final recordings = <bool>[];
  bool clipboardDisabled = false;
  final localOptions = <String, String>{};
  String viewStyle = 'adaptive';

  @override
  Future<String?> sessionGetFlutterOption(
          {required SessionID sessionId, required String k, dynamic hint}) async =>
      '125';

  @override
  Future<String?> sessionGetViewStyle(
          {required SessionID sessionId, dynamic hint}) async =>
      viewStyle;

  @override
  Future<void> sessionSetViewStyle(
      {required SessionID sessionId, required String value, dynamic hint}) async {
    viewStyle = value;
  }

  @override
  Future<String?> sessionGetOption(
          {required SessionID sessionId, required String arg, dynamic hint}) async =>
      localOptions[arg] ?? '';

  @override
  Future<void> sessionPeerOption({required SessionID sessionId,
      required String name, required String value, dynamic hint}) async {
    localOptions[name] = value;
  }

  @override
  bool sessionGetToggleOptionSync(
          {required SessionID sessionId, required String arg, dynamic hint}) =>
      arg == 'disable-clipboard' && clipboardDisabled;

  @override
  Future<bool?> sessionGetToggleOption(
          {required SessionID sessionId,
          required String arg,
          dynamic hint}) async =>
      arg == 'show-quality-monitor';

  @override
  int versionToNumber({required String v, dynamic hint}) =>
      v.split('.').fold(0, (n, part) => n * 100 + int.parse(part));

  @override
  Future<void> sessionRecordScreen(
      {required SessionID sessionId, required bool start, dynamic hint}) async {
    recordings.add(start);
  }

  @override
  Future<void> sessionReconnect(
      {required SessionID sessionId,
      required bool forceRelay,
      dynamic hint}) async {
    reconnects.add(forceRelay);
  }

  @override
  Future<void> sessionRestartRemoteDevice(
      {required SessionID sessionId, dynamic hint}) async {
    restarts++;
  }

  @override
  Future<bool?> sessionGetRemember(
          {required SessionID sessionId, dynamic hint}) =>
      remember.future;

  @override
  String sessionAddSync({
    required SessionID sessionId,
    required String id,
    required bool isFileTransfer,
    required bool isViewCamera,
    required bool isPortForward,
    required bool isRdp,
    required bool isTerminal,
    required String switchUuid,
    required bool forceRelay,
    required String password,
    required bool isSharedPassword,
    String? connToken,
    required String loginMethod,
    dynamic hint,
  }) =>
      '';

  @override
  Stream<EventToUI> sessionStart(
      {required SessionID sessionId, required String id, dynamic hint}) {
    final controller = StreamController<EventToUI>(
        onCancel: () => streamCleanup.future);
    streams.add(controller);
    return controller.stream;
  }

  @override
  Future<void> sessionClose({required SessionID sessionId, dynamic hint}) {
    closeCalls++;
    return nativeClose.future;
  }

  final pointerMessages = <String>[];

  @override
  Future<void> sessionSendMouse(
      {required SessionID sessionId, required String msg, dynamic hint}) async {
    pointerMessages.add(msg);
  }

  @override
  Future<void> sessionSendPointer(
      {required SessionID sessionId, required String msg, dynamic hint}) async {
    pointerMessages.add(msg);
  }

  @override
  bool mainGetUseTextureRender({dynamic hint}) => false;

  @override
  bool mainHasGpuTextureRender({dynamic hint}) => false;

  @override
  int getNextTextureKey({dynamic hint}) => 1;

  @override
  Future<int?> sessionGetTrackpadSpeed(
          {required SessionID sessionId, dynamic hint}) async =>
      null;

  @override
  String mainGetPeerOptionSync(
          {required String id, required String key, dynamic hint}) => '';

  @override
  String mainGetLocalOption({required String key, dynamic hint}) =>
      localOptions[key] ?? '';

  @override
  String getLocalFlutterOption({required String k, dynamic hint}) => '';

  @override
  String mainGetBuildinOption({required String key, dynamic hint}) => '';

  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;

  @override
  bool isDisableAb({dynamic hint}) => false;

  @override
  bool isDisableAccount({dynamic hint}) => false;

  @override
  bool isDisableGroupPanel({dynamic hint}) => false;
}

void main() {
  final flutterBinding = TestWidgetsFlutterBinding.ensureInitialized();
  flutterBinding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('texture_rgba_renderer'), (_) async => -1);
  isTest = true;

  Future<_SessionBinding> mobileHost(WidgetTester tester) async {
    final wasMobile = isMobile;
    isMobile = true;
    addTearDown(() => isMobile = wasMobile);
    final binding = _SessionBinding();
    platformFFI.setBindingForTesting(binding);
    await tester.pumpWidget(
        MaterialApp(navigatorKey: globalKey, home: const Scaffold()));
    return binding;
  }

  testWidgets('Wayland computer keyboard waits for consent and rechecks access',
      (tester) async {
    await mobileHost(tester);
    final session = FFI(null)..id = 'wayland';
    session.ffiModel.pi.platform = kPeerPlatformLinux;
    session.ffiModel.pi.platformAdditions[kPlatformAdditionsIsWayland] = true;
    session.inputModel.keyboardInputAllowed = false;
    addTearDown(() => clearWaylandKeyboardPromptSuppressedForConnection(
        session.sessionId.toString()));
    var opened = 0;
    void request() => requestMobileKeyboard(session,
        canOpen: () => true, onOpen: () => opened++);

    request();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(opened, 0);
    expect(session.inputModel.keyboardInputAllowed, isFalse);
    request();
    await tester.pumpAndSettle();
    session.ffiModel.permissions['keyboard'] = false;
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(opened, 0);
    expect(session.inputModel.keyboardInputAllowed, isFalse);
    expect(find.text('OK'), findsNothing);
    session.ffiModel.permissions['keyboard'] = true;
    request();
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(session.inputModel.keyboardInputAllowed, isTrue);
    request();
    expect(opened, 2);
  });

  testWidgets('Requesting automatic unlock only saves after confirmation',
      (tester) async {
    final binding = await mobileHost(tester);
    final session = FFI(null);
    Future<void> request() async {
      showSetOSPassword(session.sessionId, false, session.dialogManager, null,
          null, initialAutoLogin: true);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
          isTrue);
      await tester.enterText(find.byType(TextField), 'example');
    }

    await request();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(binding.localOptions, isEmpty);
    await request();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(binding.localOptions, {'auto-login': 'Y', 'os-password': 'example'});
  });

  testWidgets('Viewing login offers only local zoom and quality monitoring',
      (tester) async {
    final binding = await mobileHost(tester);
    final session = FFI(null)..id = 'watch-peer';
    final (views, codecs, cursors, display) = await mobileAdvancedMenus(
        tester.element(find.byType(Scaffold)), session.id, session,
        viewing: true);
    expect(views.map((item) => item.value), ['original', 'adaptive', 'custom']);
    expect(views.first.groupValue, 'adaptive');
    for (final item in views) {
      item.onChanged!(item.value);
      await tester.pump();
      expect(binding.viewStyle, item.value);
      expect(session.canvasModel.viewStyle.style, item.value);
    }
    expect([...codecs, ...cursors], isEmpty);
    final toggle = display.single;
    final monitor = session.qualityMonitorModel;
    monitor.updateQualityStatus({'delay': '42'});
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Column(children: [
      toggle.child,
      QualityMonitor(monitor),
    ]))));
    expect(find.text('Show quality monitor'), findsOneWidget);
    expect(find.text('42 ms'), findsNothing);
    toggle.onChanged!(true);
    await tester.pump();
    expect(find.text('42 ms'), findsOneWidget);
    toggle.onChanged!(false);
    await tester.pump();
    expect(find.text('42 ms'), findsNothing);
    expect(binding.localOptions, isEmpty);
    expect(binding.pointerMessages, isEmpty);
  });

  testWidgets('Restoring view only does not move the cursor on the first frame',
      (tester) async {
    final binding = await mobileHost(tester);
    final session = FFI(null)..id = 'saved-viewer';
    session.ffiModel.pi.version = '1.4.0';
    session.ffiModel.setViewOnly(session.id, true);
    await initializeCursorAndCanvas(session);
    expect(binding.pointerMessages, isEmpty);
    session.ffiModel.setViewOnly(session.id, false);
    await initializeCursorAndCanvas(session);
    expect(binding.pointerMessages, hasLength(1));
  });

  testWidgets('Revoking mobile input stops wheel, trackpad and pending inertia',
      (tester) async {
    final binding = await mobileHost(tester);
    final session = FFI(null);
    final input = session.inputModel;
    const wheel = PointerScrollEvent(scrollDelta: Offset(0, 10));
    const drag = PointerPanZoomUpdateEvent(panDelta: Offset(0, 20));
    input.onPointerPanZoomStart(const PointerPanZoomStartEvent());
    input.onPointerPanZoomUpdate(drag);
    input.onPointerPanZoomEnd(const PointerPanZoomEndEvent());
    expect(binding.pointerMessages, isNotEmpty);
    binding.pointerMessages.clear();
    session.ffiModel.permissions['keyboard'] = false;
    await tester.pump(const Duration(milliseconds: 100));
    input.onPointerSignalImage(wheel);
    input.onPointerPanZoomStart(const PointerPanZoomStartEvent());
    input.onPointerPanZoomUpdate(drag);
    input.onPointerPanZoomEnd(const PointerPanZoomEndEvent());
    expect(binding.pointerMessages, isEmpty);
    session.ffiModel.permissions['keyboard'] = true;
    input.onPointerSignalImage(wheel);
    await tester.pump(const Duration(milliseconds: 100));
    expect(binding.pointerMessages, hasLength(1));
  });

  testWidgets('View only pans with two fingers unless the canvas is locked',
      (tester) async {
    await mobileHost(tester);
    final session = FFI(null);
    final canvas = session.canvasModel;
    await tester.pumpWidget(MaterialApp(
      home: MobileViewingCanvas(canvas: canvas, child: const SizedBox.expand()),
    ));

    Future<void> pan() async {
      final left = await tester.startGesture(const Offset(200, 260), pointer: 1);
      final right = await tester.startGesture(const Offset(400, 260), pointer: 2);
      for (final pointer in [left, right, left, right]) {
        await pointer.moveBy(const Offset(42, 24));
      }
      await left.up();
      await right.up();
      await tester.pump();
    }

    final start = Offset(canvas.x, canvas.y);
    await tester.drag(find.byType(MobileViewingCanvas), const Offset(80, 40));
    expect(Offset(canvas.x, canvas.y), start);
    await pan();
    final moved = Offset(canvas.x, canvas.y);
    expect(moved.dx, greaterThan(start.dx));
    expect(moved.dy, greaterThan(start.dy));
    canvas.setLocked(true);
    await pan();
    expect(Offset(canvas.x, canvas.y), moved);
  });

  testWidgets('View only can stop a hidden auto-recording without restarting it',
      (tester) async {
    final binding = await mobileHost(tester);
    binding.localOptions.addAll({
      kOptionAllowAutoRecordOutgoing: 'Y',
      kOptionHideRecordingButton: 'Y',
    });
    final session = FFI(null)..id = 'recording-peer';
    final model = session.ffiModel;
    final event = model.startEventListener(session.sessionId, session.id);
    model.pi.version = '1.4.0';
    model.setViewOnly(session.id, true);
    expect(model.viewOnly, isTrue);
    await tester.pumpWidget(MaterialApp(home: mobileRecordingAction(
        session, (stop) => stop == null
            ? const SizedBox.shrink()
            : TextButton(onPressed: stop, child: const Text('Stop')))));
    expect(find.text('Stop'), findsNothing);
    await event({'name': 'record_status', 'start': 'true'});
    await tester.pump();
    expect(find.text('Stop'), findsOneWidget);
    final stop = tester.widget<TextButton>(find.byType(TextButton)).onPressed!;
    await tester.tap(find.text('Stop'));
    await event({'name': 'record_status', 'start': 'false'});
    await tester.pump();
    expect(find.text('Stop'), findsNothing);
    stop();
    expect(binding.recordings, [false]);
  });

  testWidgets('Android retries a background interruption once on resume',
      (tester) async {
    final binding = await mobileHost(tester);
    final session = FFI(null)..id = 'android-background';
    final model = session.ffiModel;
    model.setAndroidRemotePaused(true);
    model.handleMsgBox({
      'type': 'error',
      'title': 'Connection Error',
      'text': 'Reset by the peer',
      'link': '',
      'hasRetry': 'true',
    }, session.sessionId, session.id);
    await tester.pump(const Duration(seconds: 47));
    expect(binding.reconnects, isEmpty);
    model.setAndroidRemotePaused(false);
    model.setAndroidRemotePaused(false);
    expect(binding.reconnects, [false]);
    session.dialogManager.dismissAll();
    await tester.pumpAndSettle();
  });

  testWidgets('Android pauses an already scheduled automatic retry',
      (tester) async {
    final binding = await mobileHost(tester);
    final session = FFI(null)..id = 'android-retry-countdown';
    final model = session.ffiModel;
    model.handleMsgBox({
      'type': 'error',
      'title': 'Connection Error',
      'text': 'Reset by the peer',
      'link': '',
      'hasRetry': 'true',
    }, session.sessionId, session.id);
    await tester.pump(const Duration(milliseconds: 250));
    model.setAndroidRemotePaused(true);
    await tester.pump(const Duration(seconds: 8));
    expect(binding.reconnects, isEmpty);
    model.setAndroidRemotePaused(false);
    await tester.pump(const Duration(seconds: 2));
    expect(binding.reconnects, [false]);
    session.dialogManager.dismissAll();
    await tester.pumpAndSettle();
  });

  testWidgets('Manual peer close cancels a pending Android retry on resume',
      (tester) async {
    final binding = await mobileHost(tester);
    final session = FFI(null)..id = 'android-peer-close';
    final model = session.ffiModel;
    model.setAndroidRemotePaused(true);
    for (final retry in [true, false]) {
      model.handleMsgBox({
        'type': 'error',
        'title': 'Connection Error',
        'text': retry ? 'Reset by the peer' : 'Closed manually by the peer',
        'link': '',
        'hasRetry': retry ? 'true' : '',
      }, session.sessionId, session.id);
    }
    model.setAndroidRemotePaused(false);
    await tester.pump(const Duration(seconds: 10));
    expect(binding.reconnects, isEmpty);
    session.dialogManager.dismissAll();
    await tester.pumpAndSettle();
  });

  testWidgets('Android picker waits for resume and respects manual close',
      (tester) async {
    final binding = await mobileHost(tester);
    final session = FFI(const Uuid().v4obj())
      ..id = 'android-picker'
      ..connType = ConnType.fileTransfer;
    final model = session.ffiModel;
    final lifecycle = AndroidDocuments.watchTransfer(model);
    addTearDown(lifecycle.dispose);
    void pause() {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    }
    void resume() {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    void interrupt(bool retry) => model.handleMsgBox({
          'type': 'error',
          'title': 'Connection Error',
          'text': retry ? 'Reset by the peer' : 'Closed manually by the peer',
          'link': '',
          'hasRetry': retry ? 'true' : '',
        }, session.sessionId, session.id);

    model.beginAndroidDocumentPicker();
    pause();
    interrupt(true);
    resume();
    expect(binding.reconnects, isEmpty);
    interrupt(false);
    model.endAndroidDocumentPicker();
    expect(binding.reconnects, isEmpty);

    model.beginAndroidDocumentPicker();
    pause();
    interrupt(true);
    model.endAndroidDocumentPicker();
    expect(binding.reconnects, isEmpty);
    resume();
    expect(binding.reconnects, [false]);
    session.dialogManager.dismissAll();
    await tester.pumpAndSettle();
  });

  testWidgets('Returning to Android never restarts a recovered or closed session',
      (tester) async {
    final binding = await mobileHost(tester);
    final session = FFI(null)..id = 'android-recovered';
    final model = session.ffiModel;
    final event = model.startEventListener(session.sessionId, session.id);
    for (final closed in [false, true]) {
      model.setAndroidRemotePaused(true);
      model.handleMsgBox({
        'type': 'restarting-show',
        'title': 'Connecting...',
        'text': 'Connection in progress. Please wait.',
        'link': '',
      }, session.sessionId, session.id);
      if (closed) {
        session.closed = true;
      } else {
        await event({'name': 'connection_ready', 'direct': 'true', 'secure': 'true'});
      }
      model.setAndroidRemotePaused(false);
      expect(binding.reconnects, isEmpty);
    }
  });

  testWidgets('Mobile reconnect drops a key up from the previous connection',
      (tester) async {
    await mobileHost(tester);
    final session = FFI(null)..id = 'key-peer';
    final event = session.ffiModel.startEventListener(session.sessionId, session.id);
    final keys = session.ffiModel.mobileSessionKeys;
    KeyEventResult route(KeyEvent key) => keys.route(key,
        remoteFocused: true, allowed: true, release: (_) => fail('stale key'));
    const down = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.arrowRight,
        logicalKey: LogicalKeyboardKey.arrowRight,
        timeStamp: Duration.zero);
    const up = KeyUpEvent(
        physicalKey: PhysicalKeyboardKey.arrowRight,
        logicalKey: LogicalKeyboardKey.arrowRight,
        timeStamp: Duration(milliseconds: 200));
    expect(route(down), KeyEventResult.ignored);
    await event({'name': 'connection_ready', 'direct': 'true', 'secure': 'true'});
    expect(route(up), KeyEventResult.handled);
    expect(route(down), KeyEventResult.ignored);
    expect(route(up), KeyEventResult.ignored);
  });

  testWidgets('Mobile network readings belong to the current connection',
      (tester) async {
    await mobileHost(tester);
    const id = 'quality-peer';
    final session = FFI(null)..id = id;
    final event = session.ffiModel.startEventListener(session.sessionId, id);
    final monitor = session.qualityMonitorModel;
    await event({
      'name': 'update_quality_status',
      'speed': '50kB/s',
      'delay': '37',
      'fps': '{"0":30}',
      'target_bitrate': '3456',
      'codec_format': 'VP9',
      'chroma': '4:2:0',
    });
    await event({'name': 'update_quality_status', 'speed': '61kB/s'});
    expect(monitor.data.delay, '37');
    expect(monitor.data.fps, '30');
    await event({'name': 'connection_ready', 'direct': 'true', 'secure': 'true'});
    expect(monitor.data.speed, isNull);
    await event({'name': 'update_quality_status', 'speed': '10kB/s'});
    final data = monitor.data;
    expect(data.speed, '10kB/s');
    expect([data.delay, data.fps, data.targetBitrate, data.codecFormat, data.chroma],
        everyElement(isNull));
    await event({'name': 'update_quality_status', 'delay': '0'});
    expect(monitor.data.delay, '0');
  });

  testWidgets('Mobile FPS waits for a reading from the selected screen',
      (tester) async {
    await mobileHost(tester);
    final session = FFI(null)..id = 'display-fps-peer';
    final monitor = session.qualityMonitorModel;
    void select(int display) => session.ffiModel
        .switchToNewDisplay(display, session.sessionId, session.id);
    monitor.updateQualityStatus({'fps': '{"0":60}', 'delay': '37'});
    expect(monitor.data.fps, '60');
    await monitor.checkShowQualityMonitor(session.sessionId);
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: QualityMonitor(monitor))));
    select(1);
    await tester.pump();
    expect(find.text('37 ms'), findsOneWidget);
    expect(monitor.data.fps, isNull);
    monitor.updateQualityStatus({'fps': '{"0":59}'});
    expect(monitor.data.fps, isNull);
    expect(monitor.data.delay, '37');
    monitor.updateQualityStatus({'fps': '{"1":0}'});
    monitor.updateQualityStatus({'speed': '50kB/s'});
    expect(monitor.data.fps, '0');
    await tester.pump();
    expect(find.text('37 ms'), findsOneWidget);
    select(0);
    expect(monitor.data.fps, isNull);
    monitor.updateQualityStatus({'fps': '{"0":30}'});
    expect(monitor.data.fps, '30');
    monitor.updateQualityStatus({'speed': '', 'fps': '{}', 'delay': '8'});
    expect(monitor.data.delay, '8');
    expect(monitor.data.fps, '30');
    monitor.updateQualityStatus({'fps': '{"1":25}'});
    expect(monitor.data.fps, isNull);
  });

  testWidgets('only explicit disconnect closes a mobile session',
      (tester) async {
    await mobileHost(tester);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 480);
    addTearDown(tester.view.reset);
    final session = FFI(null)..id = 'test-peer';
    session.ffiModel.pi.hostname = 'Work computer ' * 40;
    final calls = <String>[];
    session.dialogManager.closeSession = () => calls.add('closed');
    void ask() => clientClose(session.sessionId, session,
        onConfirmed: () => calls.add('confirmed'));
    ask();
    await tester.pumpAndSettle();
    final cancel = find.text('Cancel');
    final end = find.text('Disconnect');
    expect(cancel.hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(end, findsNothing);
    expect(calls, isEmpty);
    ask();
    await tester.pumpAndSettle();
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    ask();
    await tester.pumpAndSettle();
    await tester.ensureVisible(end);
    await tester.pumpAndSettle();
    await tester.tap(end);
    await tester.pumpAndSettle();
    expect(calls, ['confirmed', 'closed']);
  });

  testWidgets('Relay requires an active ID connection and explicit confirmation',
      (tester) async {
    final binding = await mobileHost(tester);
    final session = FFI(null)..id = '123456789@desk.example?key=test';
    final model = session.ffiModel;
    model.waitForFirstImage.value = false;
    model.setConnectionType(session.id, true, true, 'TCP');
    requestMobileRelay(session);
    await tester.pumpAndSettle();
    expect(find.text('Requires reconnection'), findsOneWidget);
    expect(find.text('123456789@desk.example'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(binding.reconnects, isEmpty);

    requestMobileRelay(session);
    await tester.pumpAndSettle();
    model.setConnectionType(session.id, true, false, 'Relay');
    await tester.tap(find.text('Reconnect'));
    await tester.pumpAndSettle();
    expect(binding.reconnects, isEmpty);
    expect(mobileRelayState(session), MobileRelayState.encryptedRelay);

    model.setConnectionType(session.id, true, true, 'TCP');
    requestMobileRelay(session);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reconnect'));
    await tester.pump();
    expect(binding.reconnects, [true]);
    session.dialogManager.dismissAll();
    await tester.pumpAndSettle();
  });

  testWidgets('Relay never reconnects direct addresses or claims encryption early',
      (tester) async {
    final binding = await mobileHost(tester);
    final session = FFI(null);
    final model = session.ffiModel;
    for (final address in ['127.0.0.1', '[::1]:21118', 'office.example:21118']) {
      session.id = address;
      model.setConnectionType(address, false, true, 'TCP');
      model.waitForFirstImage.value = false;
      expect(mobileRelayState(session), MobileRelayState.address);
      await requestMobileRelay(session);
    }
    session.id = '123456789';
    model.setConnectionType(session.id, false, false, 'Relay');
    expect(mobileRelayState(session), MobileRelayState.unencryptedRelay);
    model.waitForFirstImage.value = true;
    expect(mobileRelayState(session), MobileRelayState.unavailable);
    expect(binding.reconnects, isEmpty);
  });

  testWidgets('clipboard writes respect revocation and the local sync switch',
      (tester) async {
    final binding = await mobileHost(tester);
    final clipboard = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard.add(call.arguments['text'] as String);
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    const id = 'clipboard-peer';
    KeyboardEnabledState.init(id);
    addTearDown(() => KeyboardEnabledState.delete(id));
    final session = FFI(null)..id = id;
    final event = session.ffiModel.startEventListener(session.sessionId, id);
    for (final key in ['clipboard', 'keyboard']) {
      event({'name': 'permission', key: 'false'});
      event({'name': 'clipboard', 'content': 'late'});
      event({'name': 'permission', key: 'true'});
      event({'name': 'clipboard', 'content': key});
      await tester.pump();
    }
    binding.clipboardDisabled = true;
    await event({'name': 'clipboard', 'content': 'queued before disabling'});
    binding.clipboardDisabled = false;
    await event({'name': 'clipboard', 'content': 'resumed'});
    expect(clipboard, ['clipboard', 'keyboard', 'resumed']);
  });

  testWidgets('revoking restart while the mobile prompt is open prevents it',
      (tester) async {
    final binding = await mobileHost(tester);
    await initGlobalFFI();
    gFFI.id = 'test-peer';
    for (final revoke in [true, false]) {
      gFFI.ffiModel.permissions['restart'] = true;
      showRestartRemoteDevice(
          gFFI.ffiModel.pi, gFFI.id, gFFI, gFFI.dialogManager);
      await tester.pumpAndSettle();
      if (revoke) gFFI.ffiModel.permissions['restart'] = false;
      await tester.tap(find.text('Restart computer'));
      await tester.pumpAndSettle();
      expect(binding.restarts, revoke ? 0 : 1);
    }
  });

  test('a mobile transfer cannot replace the desktop status or close its route',
      () async {
    const id = '123456';
    final wasMobile = isMobile;
    isMobile = true;
    ConnectionTypeState.init(id);
    FingerprintState.init(id);
    addTearDown(() {
      isMobile = wasMobile;
      ConnectionTypeState.delete(id);
      FingerprintState.delete(id);
    });
    final binding = _SessionBinding();
    platformFFI.setBindingForTesting(binding);
    final desktop = FFI(null)..start(id, iosRemoteSession: true);
    desktop.ffiModel.setConnectionType(id, true, true, 'TCP');
    FingerprintState.find(id).value = 'desktop';
    var returned = 0;
    final files = FFI(const Uuid().v4obj());
    files.dialogManager.closeSession = () => returned++;
    files.start(id, isFileTransfer: true);
    final events = binding.streams.last;
    events.add(const EventToUI.event(
        '{"name":"connection_ready","secure":"false","direct":"false"}'));
    events.add(
        const EventToUI.event('{"name":"fingerprint","fingerprint":"file"}'));
    events.add(const EventToUI.event('{"name":"close_connection"}'));
    await Future<void>.delayed(Duration.zero);

    expect(returned, 1);
    expect(desktop.closed, isFalse);
    expect(ConnectionTypeState.find(id).secure.value, ConnectionType.strSecure);
    expect(FingerprintState.find(id).value, 'desktop');
    binding.nativeClose.complete();
    binding.streamCleanup.complete();
    await files.close();
    await desktop.closeIosRemoteSession();
    for (final stream in binding.streams) {
      await stream.close();
    }
  });

  testWidgets('approval during password lookup does not reopen a prompt',
      (tester) async {
    await tester
        .pumpWidget(MaterialApp(navigatorKey: globalKey, home: Scaffold()));
    final wasMobile = isMobile;
    isMobile = true;
    addTearDown(() => isMobile = wasMobile);
    final binding = _SessionBinding();
    platformFFI.setBindingForTesting(binding);
    final files = FFI(const Uuid().v4obj())
      ..start('123456', isFileTransfer: true);
    files.ffiModel
        .handleMsgBox({'type': 'input-password'}, files.sessionId, files.id);
    files.ffiModel.pi.isSet.value = true;
    binding.remember.complete(false);
    await tester.pump();
    await tester.pump();
    expect(find.text('Password Required'), findsNothing);
    binding.nativeClose.complete();
    binding.streamCleanup.complete();
    await files.close();
    await binding.streams.single.close();
  });

  test('the mobile resolution picker only offers sizes for the active screen', () {
    platformFFI.setBindingForTesting(_SessionBinding());
    final model = FFI(null).ffiModel;
    final pi = model.pi;
    pi.displays.addAll([
      model.evtToDisplay({'width': 3840, 'height': 2160, 'scaled_width': 1920}),
      Display()
        ..width = 1366
        ..height = 768,
    ]);
    expect(sessionDisplayResolution(pi.displays.first), (1920, 1080));
    model.handleResolutions(0, '[{"width":5120,"height":2880}]');
    expect(sessionHasAlternateResolution(pi), isTrue);
    expect(pi.currentResolutions?.single.width, 5120);
    pi.currentDisplay = 1;
    expect(pi.currentResolutions, isNull);
    expect(sessionHasAlternateResolution(pi), isFalse);
    model.handleResolutions(1, '[{"width":1366,"height":768}]');
    expect(pi.currentResolutions?.single.width, 1366);
    expect(sessionHasAlternateResolution(pi), isFalse);
    model.handleResolutions(1,
        '[{"width":1366,"height":768},{"width":1366,"height":768}]');
    expect(sessionHasAlternateResolution(pi), isFalse);
  });

  test('an old close event cannot close a reopened iOS session', () async {
    final binding = _SessionBinding();
    platformFFI.setBindingForTesting(binding);
    final ffi = FFI(null);
    ffi.start('123456', iosRemoteSession: true);

    final closing = ffi.closeIosRemoteSession();
    expect(ffi.iosRemoteSessionClosing, same(closing));
    expect(ffi.closeIosRemoteSession(), same(closing));
    expect(binding.closeCalls, 1);
    await Future<void>.delayed(Duration.zero);
    expect(ffi.iosRemoteSessionClosing, same(closing));
    binding.nativeClose.complete();
    await closing.timeout(const Duration(seconds: 2));

    ffi.start('123456', iosRemoteSession: true);
    binding.streamCleanup.complete();
    final oldStream = binding.streams.first;
    oldStream.add(const EventToUI.event('close'));
    await Future<void>.delayed(Duration.zero);
    expect(ffi.closed, isFalse);
    expect(ffi.id, '123456');

    await ffi.closeIosRemoteSession();
    for (final stream in binding.streams) {
      await stream.close();
    }
  });

  test('an iOS frame without metadata or from an old session is rejected',
      () async {
    platformFFI.setBindingForTesting(_SessionBinding());
    final ffi = FFI(null);
    final pixels = Uint8List.fromList([0, 0, 0, 255]);

    expect(
      await ffi.imageModel
          .decodeAndUpdate(0, pixels, isCurrentSession: () => true),
      isFalse,
    );
    ffi.ffiModel.pi.displays.add(Display()
      ..width = 1
      ..height = 1);

    expect(
      await ffi.imageModel
          .decodeAndUpdate(0, pixels, isCurrentSession: () => false),
      isFalse,
    );
    expect(ffi.imageModel.image, isNull);
  });
}
