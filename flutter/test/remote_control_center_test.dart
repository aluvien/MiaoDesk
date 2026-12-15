import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bot_toast/bot_toast.dart';
import 'package:dash_chat_2/dash_chat_2.dart' show ChatMessage, ChatUser;
import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/shared_state.dart';
import 'package:flutter_hbb/common/widgets/dialog.dart'
    show customImageQualityDialog, showConnEndAuditDialogCloseCanceled,
        showRestartRemoteDevice, trackpadSpeedDialog;
import 'package:flutter_hbb/common/widgets/remote_input.dart'
    show RawPointerMouseRegion;
import 'package:flutter_hbb/common/widgets/session_menu_icon.dart';
import 'package:flutter_hbb/common/widgets/toolbar.dart'
    show getVirtualDisplayMenuChildren, handleOsPasswordAction, toolbarCursor,
        toolbarDisplayToggle, toolbarKeyboardToggles;
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/pages/remote_page.dart' show RemotePage;
import 'package:flutter_hbb/desktop/pages/remote_tab_page.dart';
import 'package:flutter_hbb/desktop/widgets/remote_toolbar.dart';
import 'package:flutter_hbb/desktop/widgets/session_quality_panel.dart';
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:flutter_hbb/generated_bridge.dart' show RustdeskImpl;
import 'package:flutter_hbb/main.dart' as app show kWindowId;
import 'package:flutter_hbb/models/chat_model.dart' show ChatModel, MessageKey;
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/server_model.dart' show Client;
import 'package:flutter_hbb/models/shortcut_model.dart'
    show registerSessionShortcutActions;
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_test/flutter_test.dart' hide isMacOS, isWindows;
import 'package:get/get.dart' show Get, Inst;
import 'package:provider/provider.dart';

class _Binding extends Fake implements RustdeskImpl {
  Completer<String?>? viewStyle;
  String scrollStyle = kRemoteScrollStyleAuto;
  String? scalePercent;

  @override
  Future<String?> sessionGetFlutterOption(
          {required SessionID sessionId, required String k, dynamic hint}) async =>
      k == kCustomScalePercentKey ? scalePercent : null;

  @override
  Future<void> sessionSetFlutterOption(
      {required SessionID sessionId,
      required String k,
      required String v,
      dynamic hint}) async {
    if (k == kCustomScalePercentKey) scalePercent = v;
  }

  Size? requestedSize;
  List<int>? requestedDisplays;
  final recordings = <bool>[];
  final privacyRequests = <bool>[];

  @override
  Future<void> sessionTogglePrivacyMode(
      {required SessionID sessionId,
      required String implKey,
      required bool on,
      dynamic hint}) async {
    privacyRequests.add(on);
  }

  @override
  Future<void> sessionTakeScreenshot(
      {required SessionID sessionId, required int display, dynamic hint}) async {}

  bool hideRecording = false;
  bool hideDisplay = false;
  bool hideVoice = true;
  final voiceStops = <SessionID>[];
  List<String> inputs = [];
  String? selectedInput;
  @override
  Future<void> sessionCloseVoiceCall(
      {required SessionID sessionId, dynamic hint}) async {
    voiceStops.add(sessionId);
  }

  @override
  bool mainAudioSupportLoopback({dynamic hint}) => false;
  @override
  Future<List<String>> mainGetSoundInputs({dynamic hint}) async => inputs;
  @override
  Future<void> setVoiceCallInputDevice(
      {required bool isCm, required String device, dynamic hint}) async {
    if (!isCm) selectedInput = device;
  }

  @override
  Future<String> getVoiceCallInputDevice(
          {required bool isCm, dynamic hint}) async =>
      '';

  @override
  String mainGetInputSource({dynamic hint}) => '';
  @override
  String mainSupportedInputSource({dynamic hint}) => '';
  String reverseWheel = 'N';
  @override
  String? sessionGetReverseMouseWheelSync(
          {required SessionID sessionId, dynamic hint}) =>
      reverseWheel;
  @override
  String mainGetUserDefaultOption({required String key, dynamic hint}) =>
      key == kKeyReverseMouseWheel ? 'Y' : '';
  @override
  Future<void> sessionSetReverseMouseWheel(
      {required SessionID sessionId, required String value, dynamic hint}) async {
    reverseWheel = value;
  }
  @override
  Future<String?> sessionGetKeyboardMode(
          {required SessionID sessionId, dynamic hint}) async =>
      kKeyMapMode;
  @override
  bool sessionIsKeyboardModeSupported(
          {required SessionID sessionId, required String mode, dynamic hint}) =>
      mode == kKeyMapMode;

  String shortcuts = '';

  @override
  String sessionGetDisplaysAsIndividualWindows(
          {required SessionID sessionId, dynamic hint}) =>
      'N';

  @override
  Future<String?> sessionGetOption(
          {required SessionID sessionId,
          required String arg,
          dynamic hint}) async =>
      '';

  @override
  int versionToNumber({required String v, dynamic hint}) =>
      v.split('.').fold<int>(0, (n, part) => n * 1000 + (int.tryParse(part) ?? 0));

  @override
  Future<bool> mainIsUsingPublicServer({dynamic hint}) async => false;

  @override
  Future<Int32List?> sessionGetCustomImageQuality(
          {required SessionID sessionId, dynamic hint}) async =>
      Int32List.fromList([65]);

  @override
  Future<void> sessionSetCustomImageQuality(
      {required SessionID sessionId, required int value, dynamic hint}) async {}

  int? requestedFps;
  int playbackVolume = 100;

  @override
  Future<String?> sessionGetCommon(
          {required SessionID sessionId, required String key,
          required String param, dynamic hint}) async =>
      switch (key) {
        'session-fps-limit' => (requestedFps ?? 30).toString(),
        'playback-volume' => playbackVolume.toString(),
        _ => null,
      };

  @override
  Future<void> sessionSetCommon(
      {required SessionID sessionId, required String key,
      required String value, dynamic hint}) async {
    if (key == 'playback-volume') playbackVolume = int.parse(value);
  }

  @override
  Future<String?> sessionGetImageQuality(
          {required SessionID sessionId, dynamic hint}) async =>
      kRemoteImageQualityBalanced;

  @override
  Future<String> sessionAlternativeCodecs(
          {required SessionID sessionId, dynamic hint}) async =>
      '{}';

  @override
  Future<void> sessionSetCustomFps(
      {required SessionID sessionId, required int fps, dynamic hint}) async {
    requestedFps = fps;
  }

  @override
  Future<bool?> sessionGetToggleOption(
          {required SessionID sessionId,
          required String arg,
          dynamic hint}) async =>
      arg == 'show-quality-monitor';

  final toggles = <String>{};
  final mouseMessages = <String>[];

  @override
  Future<void> sessionSendMouse(
      {required SessionID sessionId, required String msg, dynamic hint}) async {
    mouseMessages.add(msg);
  }

  @override
  Future<void> sessionSendPointer(
      {required SessionID sessionId, required String msg, dynamic hint}) async {
    mouseMessages.add(msg);
  }

  @override
  Future<void> sessionSetSize(
      {required SessionID sessionId,
      required int display,
      required int width,
      required int height,
      dynamic hint}) async {}

  @override
  bool sessionGetToggleOptionSync(
          {required SessionID sessionId, required String arg, dynamic hint}) =>
      toggles.contains(arg);

  @override
  Future<void> sessionChangePreferCodec(
      {required SessionID sessionId, dynamic hint}) async {}

  @override
  Future<void> sessionToggleOption(
      {required SessionID sessionId,
      required String value,
      dynamic hint}) async {
    if (!toggles.remove(value)) toggles.add(value);
  }

  @override
  bool sessionIsMultiUiSession({required SessionID sessionId, dynamic hint}) =>
      false;

  @override
  String? sessionGetCommonSync(
          {required SessionID sessionId,
          required String key,
          required String param,
          dynamic hint}) =>
      key == 'is_screenshot_supported' ? 'true' : null;

  @override
  Future<void> sessionRecordScreen({
    required SessionID sessionId,
    required bool start,
    dynamic hint,
  }) async {
    recordings.add(start);
  }

  @override
  Future<void> sessionSwitchDisplay({
    required bool isDesktop,
    required SessionID sessionId,
    required Int32List value,
    dynamic hint,
  }) async {
    requestedDisplays = value;
  }

  @override
  Future<void> sessionChangeResolution({
    required SessionID sessionId,
    required int display,
    required int width,
    required int height,
    dynamic hint,
  }) async {
    requestedSize = Size(width.toDouble(), height.toDouble());
  }

  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;
  bool audit = false;
  late Completer<String> auditServer;
  String? confirmClosing;
  @override
  Future<void> mainSetLocalOption(
      {required String key, required String value, dynamic hint}) async {
    if (key == kOptionEnableConfirmClosingTabs) confirmClosing = value;
  }
  @override
  Future<String> mainGetApiServer({dynamic hint}) => auditServer.future;
  int? sentTo;
  @override
  Future<void> cmSendChat(
      {required int connId, required String msg, dynamic hint}) async {
    sentTo = connId;
  }

  @override
  String mainGetLocalOption({required String key, dynamic hint}) =>
      key == kShortcutLocalConfigKey
          ? shortcuts
          : (audit && key == kOptionAllowAskForNoteAtEndOfConnection) ||
                  (hideRecording && key == kOptionHideRecordingButton)
              ? 'Y'
              : '';
  @override
  bool mainIsOptionFixed({required String key, dynamic hint}) => true;
  @override
  String sessionGetAuditServerSync(
          {required SessionID sessionId, required String typ, dynamic hint}) =>
      'test';
  @override
  String sessionGetAuditGuid({required SessionID sessionId, dynamic hint}) =>
      'test';
  @override
  String sessionGetLastAuditNote({required SessionID sessionId, dynamic hint}) =>
      '';
  @override
  bool willSessionCloseCloseSession(
          {required SessionID sessionId, dynamic hint}) =>
      true;
  @override
  String getLocalFlutterOption({required String k, dynamic hint}) => '';
  @override
  String mainGetBuildinOption({required String key, dynamic hint}) =>
      (hideVoice && key == kOptionHideToolbarVoiceCall) ||
              (hideDisplay && key == kOptionHideToolbarDisplaySettings)
          ? 'Y'
          : '';
  @override
  Future<String?> sessionGetViewStyle(
          {required SessionID sessionId, dynamic hint}) =>
      viewStyle?.future ?? Future.value(kRemoteViewStyleAdaptive);
  @override
  Future<String?> sessionGetScrollStyle(
          {required SessionID sessionId, dynamic hint}) async =>
      scrollStyle;
  @override
  Future<int?> sessionGetEdgeScrollEdgeThickness(
          {required SessionID sessionId, dynamic hint}) async =>
      30;
  int sessions = 1;
  int switches = 0;
  @override
  Future<void> sessionSwitchSides(
      {required SessionID sessionId, dynamic hint}) async {
    switches++;
  }

  @override
  int peerGetSessionsCount(
          {required String id, required int connType, dynamic hint}) =>
      sessions;
  @override
  bool mainCurrentIsWayland({dynamic hint}) => false;
  bool fileClipboard = false;
  @override
  bool mainHasFileClipboard({dynamic hint}) => fileClipboard;
  @override
  bool isDisableSettings({dynamic hint}) => false;
  @override
  bool isCustomClient({dynamic hint}) => false;
  @override
  bool isIncomingOnly({dynamic hint}) => false;
  @override
  bool isOutgoingOnly({dynamic hint}) => false;
  @override
  bool isDisableAb({dynamic hint}) => false;
  @override
  bool isDisableAccount({dynamic hint}) => false;
  @override
  bool isDisableGroupPanel({dynamic hint}) => false;
}

void main() {
  const id = 'test-peer';
  final binding = _Binding();
  setUpAll(() async {
    isTest = true;
    platformFFI.setBindingForTesting(binding);
    await initGlobalFFI();
    CurrentDisplayState.init(id);
    PrivacyModeState.init(id);
    gFFI.ffiModel.permissions['audio'] = false;
  });

  Widget toolbar(List<bool> events,
          {ValueChanged<bool>? onMenu, FFI? session}) => MaterialApp(
      home: Scaffold(
          body: ChangeNotifierProvider<FfiModel>.value(
              value: (session ?? gFFI).ffiModel,
              child: Align(
                  alignment: Alignment.topRight,
                  child: RemoteToolbar(
                      id: id,
                      ffi: session ?? gFFI,
                      state: ToolbarState(),
                      controlCenter: true,
                      onControlCenterOpenChanged: onMenu ?? events.add,
                      onEnterOrLeaveImageSetter: (_, __) {},
                      onEnterOrLeaveImageCleaner: (_) {},
                      setRemoteState: (_) {})))));

  test('title bar distinguishes missing latency from fast and slow links', () {
    expect(remoteSignalIcon(null), Icons.signal_cellular_null_rounded);
    expect(remoteSignalIcon(-1), Icons.signal_cellular_null_rounded);
    expect(remoteSignalIcon(0), Icons.signal_cellular_alt_rounded);
    expect(remoteSignalIcon(150), Icons.signal_cellular_alt_2_bar_rounded);
    expect(remoteSignalIcon(350), Icons.signal_cellular_alt_1_bar_rounded);
  });

  testWidgets('Quality panel adds units only to reported session metrics',
      (tester) async {
    final monitor = QualityMonitorModel(WeakReference(gFFI));
    await tester.pumpWidget(MaterialApp(
        home: Align(
            alignment: Alignment.topRight,
            child: SessionQualityPanel(monitor))));
    expect(find.text('Delay'), findsNothing);
    await monitor.checkShowQualityMonitor(gFFI.sessionId);
    await tester.pump();
    expect(find.text('—'), findsNWidgets(5));
    monitor.updateQualityStatus({
      'delay': '0',
      'target_bitrate': '8000',
      'codec_format': 'VP9',
      'chroma': '4:2:0',
    });
    await tester.pump();
    expect(find.text('0 ms'), findsOneWidget);
    expect(find.text('8000 kbps'), findsOneWidget);
    expect(find.text('VP9 · 4:2:0'), findsOneWidget);
  });

  testWidgets('Android peripherals follow keyboard permission changes',
      (tester) async {
    final previous = desktopType;
    desktopType = DesktopType.remote;
    addTearDown(() => desktopType = previous);
    final session = FFI(null);
    final model = session.ffiModel;
    model.pi.platform = kPeerPlatformAndroid;
    KeyboardEnabledState.init(id);
    model.updatePermission({'keyboard': 'false'}, id);
    await tester.pumpWidget(toolbar([], session: session));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final item = find.widgetWithText(SubmenuButton, 'Peripherals');
    final hint = find.byTooltip('Enable keyboard/mouse · Off');
    expect(tester.widget<SubmenuButton>(item).menuChildren, isEmpty);
    expect(hint, findsOneWidget);

    model.updatePermission({'keyboard': 'true'}, id);
    await tester.pumpAndSettle();
    expect(tester.widget<SubmenuButton>(item).menuChildren, isNotEmpty);
    expect(hint, findsNothing);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('Tools')));
    await tester.pumpAndSettle();
    for (final label in ['View camera', 'Terminal (beta)']) {
      final entry = find.widgetWithText(MenuItemButton, label);
      expect(tester.widget<MenuItemButton>(entry).onPressed, isNull);
      expect(find.descendant(of: entry,
          matching: find.byTooltip('Unsupported on this device')), findsOneWidget);
    }
    expect(tester.widget<MenuItemButton>(
        find.widgetWithText(MenuItemButton, 'Transfer file')).onPressed, isNotNull);
    await mouse.moveTo(tester.getCenter(find.text('More')));
    await tester.pumpAndSettle();
    final actions = find.widgetWithText(MenuItemButton, 'Mobile Actions');
    expect(tester.widget<MenuItemButton>(actions).onPressed, isNotNull);
    model.pi.version = '1.4.6';
    model.setViewOnly(id, true);
    await tester.pumpAndSettle();
    expect(tester.widget<MenuItemButton>(actions).onPressed, isNull);
    expect(find.ancestor(of: actions,
        matching: find.byTooltip('Session is view only')), findsOneWidget);
    model.setViewOnly(id, false);
    await tester.pumpAndSettle();
    expect(tester.widget<MenuItemButton>(actions).onPressed, isNotNull);
    model.updatePermission({'keyboard': 'false'}, id);
    await tester.pumpAndSettle();
    expect(tester.widget<MenuItemButton>(actions).onPressed, isNull);
    expect(find.byTooltip('Mobile Actions · Not available'), findsOneWidget);
    await mouse.removePointer();
  }, skip: !isMacOS && !isWindows);

  testWidgets('Sound explains missing inputs and keeps the call stoppable',
      (tester) async {
    final session = FFI(null);
    final previous = desktopType;
    desktopType = DesktopType.remote;
    addTearDown(() => desktopType = previous);
    KeyboardEnabledState.init(id);
    session.chatModel.onVoiceCallWaiting();
    addTearDown(() {
      binding.inputs = [];
      binding.selectedInput = null;
      binding.voiceStops.clear();
    });
    await tester.pumpWidget(toolbar([], session: session));
    await tester.tap(find.byTooltip('Waiting · Stop voice call'));
    await tester.pumpAndSettle();
    expect(binding.voiceStops, [session.sessionId]);
    session.chatModel.onVoiceCallStarted();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('Sound')));
    await tester.pumpAndSettle();
    final missing =
        find.widgetWithText(MenuItemButton, 'no_audio_input_device_tip');
    expect(tester.widget<MenuItemButton>(missing).onPressed, isNull);
    await tester.tap(find.text('Stop voice call'));
    await tester.pumpAndSettle();
    expect(binding.voiceStops, [session.sessionId, session.sessionId]);
    session.chatModel.onVoiceCallClosed('');
    await tester.pumpAndSettle();
    binding.inputs = ['Test microphone'];
    session.chatModel.onVoiceCallStarted();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    await mouse.moveTo(tester.getCenter(find.text('Sound')));
    await tester.pumpAndSettle();
    expect(missing, findsNothing);
    await tester.tap(find.text('Test microphone'));
    await tester.pumpAndSettle();
    expect(binding.selectedInput, 'Test microphone');
    await mouse.removePointer();
  }, variant: TargetPlatformVariant.only(
      isMacOS ? TargetPlatform.macOS : TargetPlatform.windows));

  testWidgets('Quality exposes supported frame limits and hides unsupported rates',
      (tester) async {
    final session = FFI(null)..id = id;
    session.ffiModel.pi
      ..version = '1.4.6'
      ..isSet.value = true;
    session.ffiModel.waitForFirstImage.value = false;
    ConnectionTypeState.init(id);
    addTearDown(() => ConnectionTypeState.delete(id));
    binding.requestedFps = null;
    await tester.pumpWidget(toolbar([], session: session));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('Picture quality')));
    await tester.pumpAndSettle();
    for (final text in ['144 FPS', 'Original quality 30M', 'Ultra HD 14M', 'High definition 8M']) {
      expect(find.text(text), findsNothing);
    }
    final relay = find.widgetWithText(MenuItemButton, 'Use a secure relay');
    expect(tester.widget<MenuItemButton>(relay).onPressed, isNull);
    await tester.tap(find.text('90 FPS'));
    await tester.pumpAndSettle();
    expect(binding.requestedFps, 90);
    expect(find.text('Exit remote control'), findsNothing);
    await mouse.moveTo(const Offset(10, 10));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    await mouse.moveTo(tester.getCenter(find.text('Picture quality')));
    await tester.pumpAndSettle();
    final fps = tester.widget<RdoMenuButton<int>>(
        find.widgetWithText(RdoMenuButton<int>, '90 FPS'));
    expect(fps.groupValue, fps.value);
    await mouse.removePointer();
  });

  testWidgets('Sound changes playback volume separately from mute and stops on revocation',
      (tester) async {
    final session = FFI(null)..id = id;
    final previous = desktopType;
    desktopType = DesktopType.remote;
    KeyboardEnabledState.init(id);
    binding.playbackVolume = 100;
    binding.hideVoice = false;
    addTearDown(() {
      desktopType = previous;
      binding.playbackVolume = 100;
      binding.hideVoice = true;
    });
    await tester.pumpWidget(toolbar([], session: session));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('Sound')));
    await tester.pumpAndSettle();
    final slider = find.byType(Slider);
    final knob = tester.getTopRight(slider) + const Offset(-15, 13);
    await tester.dragFrom(knob, const Offset(-80, 0));
    await tester.pumpAndSettle();
    final selected = binding.playbackVolume;
    expect(selected, inInclusiveRange(1, 99));
    expect(find.text('$selected%'), findsOneWidget);
    expect(binding.toggles.contains('disable-audio'), isFalse);
    session.ffiModel.updatePermission({'audio': 'false'}, id);
    await tester.pumpAndSettle();
    expect(slider, findsNothing);
    session.ffiModel.updatePermission({'audio': 'true'}, id);
    await tester.pumpAndSettle();
    await tester.tap(find.text('$selected%'));
    await tester.pumpAndSettle();
    expect(binding.playbackVolume, 100);
    await mouse.removePointer();
  }, variant: TargetPlatformVariant.only(
      isMacOS ? TargetPlatform.macOS : TargetPlatform.windows));

  testWidgets('Sound keeps mute checked when audio permission changes',
      (tester) async {
    final session = FFI(null);
    final previous = desktopType;
    desktopType = DesktopType.remote;
    addTearDown(() => desktopType = previous);
    KeyboardEnabledState.init(id);
    binding.hideVoice = false;
    addTearDown(() => binding.hideVoice = true);
    binding.toggles.add('disable-audio');
    addTearDown(() => binding.toggles.remove('disable-audio'));
    await tester.pumpWidget(toolbar([], session: session));
    await tester.tap(find.text('Control center'));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await mouse.addPointer(location: tester.getCenter(find.text('Sound')));
    await tester.pumpAndSettle();
    IconData soundIcon() => tester.widget<SessionMenuIcon>(find.descendant(
        of: find.widgetWithText(SubmenuButton, 'Sound'),
        matching: find.byType(SessionMenuIcon))).icon;
    expect(soundIcon(), Icons.volume_off_outlined);
    final mute = find.widgetWithText(MenuItemButton, 'Mute');
    final check =
        find.descendant(of: mute, matching: find.byIcon(Icons.check_rounded));
    expect(tester.widget<MenuItemButton>(mute).onPressed, isNotNull);
    expect(check, findsOneWidget);
    session.ffiModel.updatePermission({'audio': 'false'}, id);
    await tester.pumpAndSettle();
    expect(tester.widget<MenuItemButton>(mute).onPressed, isNull);
    expect(check, findsOneWidget);
    expect(find.byTooltip('Enable audio · Off'), findsOneWidget);
    expect(find.text('Voice call'), findsOneWidget);
    await tester.tap(mute);
    await tester.pumpAndSettle();
    expect(binding.toggles, contains('disable-audio'));
    session.ffiModel.updatePermission({'audio': 'true'}, id);
    await tester.pumpAndSettle();
    expect(tester.widget<MenuItemButton>(mute).onPressed, isNotNull);
    expect(check, findsOneWidget);
    await tester.tap(mute);
    await tester.pumpAndSettle();
    expect(binding.toggles, isNot(contains('disable-audio')));
    await mouse.removePointer();
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    expect(soundIcon(), Icons.volume_up_outlined);
    session.ffiModel.updatePermission({'audio': 'false'}, id);
    await tester.pumpAndSettle();
    expect(soundIcon(), Icons.volume_off_outlined);
    session.ffiModel.updatePermission({'audio': 'true'}, id);
    await tester.pumpAndSettle();
    expect(soundIcon(), Icons.volume_up_outlined);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    session.shortcutModel.onTriggered(kShortcutActionToggleMute);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    expect(soundIcon(), Icons.volume_off_outlined);
    await mouse.addPointer(location: tester.getCenter(find.text('Sound')));
    await tester.pumpAndSettle();
    expect(check, findsOneWidget);
    await mouse.removePointer();
  }, variant: TargetPlatformVariant.only(
      isMacOS ? TargetPlatform.macOS : TargetPlatform.windows));

  testWidgets('mobile wheel follows the session after the default changes',
      (tester) async {
    final previous = isMobile;
    isMobile = true;
    binding.reverseWheel = '';
    addTearDown(() {
      isMobile = previous;
      binding.reverseWheel = 'N';
    });
    final session = FFI(null);
    registerSessionShortcutActions(session);
    bool checked() => toolbarKeyboardToggles(session)
        .singleWhere((item) => (item.child as Text).data == 'Reverse mouse wheel')
        .value;
    expect(checked(), isFalse);
    session.shortcutModel.onTriggered(kShortcutActionToggleReverseMouseWheel);
    await tester.pump();
    expect(checked(), isTrue);
    expect(binding.reverseWheel, 'Y');
  });

  testWidgets('old desktop peers cannot enter view mode through Show my cursor',
      (tester) async {
    final previous = desktopType;
    desktopType = DesktopType.remote;
    addTearDown(() => desktopType = previous);
    final session = FFI(null);
    session.ffiModel.pi
      ..platform = kPeerPlatformWindows
      ..version = '1.1.9';
    binding.hideDisplay = true;
    addTearDown(() => binding.hideDisplay = false);
    await tester.pumpWidget(toolbar([], session: session));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('Peripherals')));
    await tester.pumpAndSettle();
    for (final label in ['Show my cursor', 'View Mode']) {
      final item = find.widgetWithText(MenuItemButton, label);
      expect(tester.widget<MenuItemButton>(item).onPressed, isNull);
      expect(find.ancestor(of: item,
          matching: find.byTooltip('Unsupported on this device')), findsOneWidget);
    }
    await mouse.removePointer();
    registerSessionShortcutActions(session);
    addTearDown(() => binding.toggles.remove(kOptionToggleShowMyCursor));
    session.shortcutModel.onTriggered(kShortcutActionToggleShowMyCursor);
    await tester.pump();
    expect(binding.toggles, isNot(contains(kOptionToggleShowMyCursor)));
  }, skip: !isMacOS && !isWindows);

  testWidgets('a display can be reactivated before its first frame',
      (tester) async {
    const peer = 'new-display';
    final controller = DesktopTabController(tabType: DesktopTabType.remoteScreen);
    final page = RemotePage(id: peer, display: 1, toolbarState: ToolbarState());
    addTearDown(() => removeSharedStates(peer));
    controller.state.value.tabs.add(TabInfo(key: peer, label: peer, page: page));
    expect(controller.jumpToByKeyAndDisplay(peer, 0), isFalse);
    expect(controller.jumpToByKeyAndDisplay(peer, 1), isTrue);
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('Peripherals shows active bindings and explains view-only rows',
      (tester) async {
    final previous = desktopType;
    desktopType = DesktopType.remote;
    addTearDown(() {
      desktopType = previous;
      binding.shortcuts = '';
      binding.reverseWheel = 'N';
    });
    ShowRemoteCursorState.init(id);
    ShowRemoteCursorLockState.init(id);
    PeerBoolOption.init(id, 'zoom-cursor', () => false);
    final session = FFI(null);
    session.ffiModel.pi.version = '1.4.6';
    session.ffiModel.pi.platform = kPeerPlatformWindows;
    binding.reverseWheel = '';
    registerSessionShortcutActions(session);
    binding.shortcuts = jsonEncode({
      'enabled': true,
      'bindings': [
        for (final item in {
          kShortcutActionToggleViewOnly: 'v',
          kShortcutActionKeyboardModeMap: 'k',
          kShortcutActionToggleShowMyCursor: 'c',
          kShortcutActionToggleReverseMouseWheel: 'r',
          kShortcutActionToggleRelativeMouseMode: 'm',
          kShortcutActionToggleSwapLeftRightMouse: 'u'
        }.entries)
          {'action': item.key, 'mods': ['primary', 'alt'], 'key': item.value},
      ]
    });
    await tester.pumpWidget(toolbar([], session: session));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('Peripherals')));
    await tester.pumpAndSettle();
    expect(find.text(isMacOS ? '⌘⌥V' : 'Ctrl+Alt+V'), findsOneWidget);
    final mapHint = find.text(isMacOS ? '⌘⌥K' : 'Ctrl+Alt+K');
    final cursorHint = find.text(isMacOS ? '⌘⌥C' : 'Ctrl+Alt+C');
    expect(mapHint, findsOneWidget);
    expect(cursorHint, findsOneWidget);
    expect(find.text(isMacOS ? '⌘⌥U' : 'Ctrl+Alt+U'), findsOneWidget);
    final wheel = find.widgetWithText(MenuItemButton, 'Reverse mouse wheel');
    expect(find.descendant(of: wheel, matching: find.byIcon(Icons.check_rounded)),
        findsNothing);
    expect(find.text(isMacOS ? '⌘⌥R' : 'Ctrl+Alt+R'), findsOneWidget);
    expect(find.text(isMacOS ? '⌘⌥M' : 'Ctrl+Alt+M'), findsOneWidget);
    for (final value in ['Y', 'N']) {
      session.shortcutModel.onTriggered(kShortcutActionToggleReverseMouseWheel);
      await tester.pumpAndSettle();
      expect(binding.reverseWheel, value);
    }
    session.ffiModel.setViewOnly(id, true);
    await tester.pumpAndSettle();
    expect(mapHint, findsNothing);
    expect(cursorHint, findsOneWidget);
    for (final label in ['Trackpad speed', 'swap-left-right-mouse']) {
      expect(find.ancestor(of: find.text(label),
          matching: find.byTooltip('Session is view only')), findsOneWidget);
    }
    for (final label in ['View Mode', 'Show my cursor']) {
      expect(tester.widget<MenuItemButton>(
          find.widgetWithText(MenuItemButton, label)).onPressed, isNotNull);
    }
    session.ffiModel.setViewOnly(id, false);
    KeyboardEnabledState.init(id);
    session.ffiModel.updatePermission({'keyboard': 'false'}, id);
    await tester.pumpAndSettle();
    final disabled = find.widgetWithText(MenuItemButton, 'Keyboard Settings');
    expect(tester.widget<MenuItemButton>(disabled).onPressed, isNull);
    expect(find.ancestor(of: disabled,
        matching: find.byTooltip('Enable keyboard/mouse · Off')), findsOneWidget);
    session.ffiModel.updatePermission({'keyboard': 'true'}, id);
    await tester.pumpAndSettle();
    expect(disabled, findsNothing);
    expect(find.text('View Mode'), findsOneWidget);
    await mouse.removePointer();
  }, variant: TargetPlatformVariant.only(
      isMacOS ? TargetPlatform.macOS : TargetPlatform.windows));

  testWidgets('A true-color action cannot outlive the active video codec',
      (tester) async {
    final ffi = FFI(null)..id = id;
    ffi.ffiModel.pi.version = '1.4.6';
    addTearDown(() => binding.toggles.remove('i444'));
    await tester.pumpWidget(const SizedBox());
    final context = tester.element(find.byType(SizedBox));
    void report(String codec) =>
        ffi.qualityMonitorModel.updateQualityStatus({'codec_format': codec});
    report('VP9');
    final menu = await toolbarDisplayToggle(context, id, ffi);
    final color = menu.singleWhere(
        (item) => item.actionId == kShortcutActionToggleTrueColor);
    report('VP8');
    color.onChanged!(true);
    await tester.pump();
    expect(binding.toggles, isNot(contains('i444')));
    report('AV1');
    color.onChanged!(true);
    await tester.pump();
    expect(binding.toggles, contains('i444'));
  });

  testWidgets('following restores the latest cursor choice in the same menu',
      (tester) async {
    const id = 'cursor-peer';
    ShowRemoteCursorState.init(id);
    ShowRemoteCursorLockState.init(id);
    PeerBoolOption.init(id, 'zoom-cursor', () => false);
    addTearDown(() {
      binding.toggles.clear();
      ShowRemoteCursorState.delete(id);
      ShowRemoteCursorLockState.delete(id);
      PeerBoolOption.delete(id, 'zoom-cursor');
    });
    final ffi = FFI(null)..id = id;
    ffi.ffiModel.pi
      ..version = '1.2.4'
      ..platform = kPeerPlatformWindows
      ..displays.addAll([Display(), Display()]);
    await tester.pumpWidget(const SizedBox());
    final menu =
        await toolbarCursor(tester.element(find.byType(SizedBox)), id, ffi);
    final show = menu.singleWhere(
        (m) => m.actionId == kShortcutActionToggleShowRemoteCursor);
    final follow = menu.singleWhere(
        (m) => m.actionId == kShortcutActionToggleFollowRemoteCursor);
    for (final visible in [true, false]) {
      show.onChanged!(visible);
      await tester.pump();
      follow.onChanged!(true);
      await tester.pump();
      expect(ShowRemoteCursorState.find(id).value, isTrue);
      expect(ShowRemoteCursorLockState.find(id).value, isTrue);
      follow.onChanged!(false);
      await tester.pump();
      expect(ShowRemoteCursorState.find(id).value, visible);
      expect(ShowRemoteCursorLockState.find(id).value, isFalse);
    }

    follow.onChanged!(true);
    await tester.pump();
    final pi = ffi.ffiModel.pi;
    final context = tester.element(find.byType(SizedBox));
    final previousMobile = isMobile;
    addTearDown(() => isMobile = previousMobile);
    for (final mobile in [false, true]) {
      isMobile = mobile;
      for (final (count, version) in [(1, '1.2.4'), (2, '1.2.3')]) {
        if (count == 1) pi.displays.removeLast();
        pi.version = version;
        final limited = await toolbarCursor(context, id, ffi);
        expect(limited.singleWhere((m) =>
            m.actionId == kShortcutActionToggleShowRemoteCursor).onChanged, isNotNull);
        expect(limited.any((m) =>
            m.actionId == kShortcutActionToggleFollowRemoteCursor), isFalse);
        if (count == 1) pi.displays.add(Display());
        pi.version = '1.2.4';
        final restored = await toolbarCursor(context, id, ffi);
        expect(restored.singleWhere((m) =>
            m.actionId == kShortcutActionToggleShowRemoteCursor).onChanged, isNull);
        expect(restored.singleWhere((m) =>
            m.actionId == kShortcutActionToggleFollowRemoteCursor).value, isTrue);
      }
    }
  });

  testWidgets(
      'Control center shows complete active bindings and hides pass-through keys',
      (tester) async {
    final previous = desktopType;
    desktopType = DesktopType.remote;
    addTearDown(() {
      desktopType = previous;
      binding.shortcuts = '';
    });
    final session = FFI(null);
    final config = {
      'enabled': true,
      'bindings': [
        ...kDefaultShortcutBindings,
        {'action': kShortcutActionSwitchDisplayAll, 'mods': ['alt'], 'key': 'a'},
      ],
    };
    binding.shortcuts = jsonEncode(config);
    await tester.pumpWidget(toolbar([], session: session));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final next = find.text(isMacOS ? '⌘⌥⇧→' : 'Ctrl+Alt+Shift+Right');
    final pi = session.ffiModel.pi;
    expect(next, findsNothing);
    pi.displays.add(Display());
    pi.displaysCount.value = 1;
    await tester.pumpAndSettle();
    expect(find.byTooltip('Display screen × 1 · Not available'), findsOneWidget);
    expect(next, findsNothing);
    pi.displays.add(Display());
    pi.isSupportMultiUiSession = true;
    pi.displaysCount.value = 2;
    await tester.pumpAndSettle();
    expect(next, findsOneWidget);
    final text = find.descendant(of: next, matching: find.byType(RichText));
    expect(
        tester.renderObject<RenderParagraph>(text).didExceedMaxLines, isFalse);
    expect(find.text(isMacOS ? '⌘⌥⇧⏎' : 'Ctrl+Alt+Shift+Enter'),
        findsOneWidget);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('Sound')));
    await tester.pumpAndSettle();
    expect(find.text(isMacOS ? '⌘⌥⇧S' : 'Ctrl+Alt+Shift+S'), findsOneWidget);
    await mouse.moveTo(tester.getCenter(find.text(remoteDisplayLabel(pi, 0))));
    await tester.pumpAndSettle();
    final all = find.widgetWithText(MenuItemButton, 'All monitors');
    final hint = find.text(isMacOS ? '⌥A' : 'Alt+A');
    expect(find.descendant(of: all, matching: hint), findsOneWidget);
    expect(hint, findsOneWidget);
    await mouse.removePointer();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    binding.shortcuts = jsonEncode({...config, 'pass_through': true});
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    expect(find.text('Switch to next screen'), findsOneWidget);
    expect(next, findsNothing);
    await mouse.addPointer(location: tester.getCenter(find.text(remoteDisplayLabel(pi, 0))));
    await tester.pumpAndSettle();
    expect(all, findsOneWidget);
    expect(hint, findsNothing);
    await mouse.removePointer();
  },
      variant: TargetPlatformVariant.only(
          isMacOS ? TargetPlatform.macOS : TargetPlatform.windows),
      skip: !isMacOS && !isWindows);

  testWidgets('Editing the OS password dismisses Tools before opening the form',
      (tester) async {
    final previous = desktopType;
    desktopType = DesktopType.remote;
    addTearDown(() => desktopType = previous);
    final events = <bool>[];
    final session = FFI(null);
    await tester.pumpWidget(MaterialApp(
        navigatorKey: globalKey, home: toolbar(events, session: session)));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('Tools')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit));
    await tester.pumpAndSettle();
    expect(events, [true, false]);
    expect(find.text('Tools'), findsNothing);
    expect(find.text('Save'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).obscureText, isTrue);

    // Another session can open its sign-in form while the first is editing.
    final other = FFI(null);
    await handleOsPasswordAction(other.sessionId, other.dialogManager, () => true);
    await tester.pumpAndSettle();
    expect(find.text('OK'), findsOneWidget);
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(find.text('Save'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    await mouse.removePointer();
  }, skip: !isMacOS && !isWindows);

  testWidgets('Switch Sides rechecks permissions before sharing the desktop',
      (tester) async {
    final previous = desktopType;
    desktopType = DesktopType.remote;
    final closed = <String>[];
    final controller = Get.put(DesktopTabController(
        tabType: DesktopTabType.remoteScreen,
        onRemoved: (_, key) => closed.add(key)));
    addTearDown(() {
      desktopType = previous;
      binding.sessions = 1;
      binding.switches = 0;
      Get.delete<DesktopTabController>();
    });
    for (final key in [id, 'other']) {
      controller.state.value.tabs.add(TabInfo(
          key: key, label: key, page: const SizedBox.shrink()));
    }
    final session = FFI(null);
    final model = session.ffiModel;
    model.pi.version = '1.4.6';
    model.setViewOnly(id, true);
    await tester.pumpWidget(MaterialApp(
        navigatorKey: globalKey, home: toolbar([], session: session)));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('Tools')));
    await tester.pumpAndSettle();
    final item = find.widgetWithText(MenuItemButton, 'Switch Sides');
    expect(tester.widget<MenuItemButton>(item).onPressed, isNull);
    expect(find.ancestor(of: item,
        matching: find.byTooltip('Session is view only')), findsOneWidget);
    model.setViewOnly(id, false);
    await tester.pumpAndSettle();
    await tester.tap(item);
    await mouse.removePointer();
    await tester.pumpAndSettle();
    final warning =
        find.text('Please confirm if you want to share your desktop?');
    expect(warning, findsOneWidget);
    KeyboardEnabledState.init(id);
    model.updatePermission({'keyboard': 'false'}, id);
    await tester.pumpAndSettle();
    expect(find.text('Enable keyboard/mouse · Off'), findsOneWidget);
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'OK'))
        .onPressed, isNull);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(warning, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(warning, findsNothing);
    expect(binding.switches, 0);
    expect(closed, isEmpty);
    model.updatePermission({'keyboard': 'true'}, id);
    Future<void> confirmShortcut(
        {VoidCallback? beforeEnter, bool cancel = false}) async {
      session.shortcutModel.onTriggered(kShortcutActionSwitchSides);
      await tester.pumpAndSettle();
      expect(warning, findsOneWidget);
      beforeEnter?.call();
      await tester.sendKeyEvent(
          cancel ? LogicalKeyboardKey.escape : LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(warning, findsNothing);
    }

    await confirmShortcut(beforeEnter: () => binding.sessions = 2);
    binding.sessions = 1;
    await confirmShortcut(beforeEnter: () => session.closed = true);
    session.closed = false;
    await confirmShortcut(cancel: true);
    expect(binding.switches, 0);
    expect(closed, isEmpty);
    await confirmShortcut();
    expect(binding.switches, 1);
    expect(closed, [id]);
  }, skip: !isMacOS && !isWindows);

  testWidgets('Tools restores screenshots after timeout or session reset',
      (tester) async {
    final previous = desktopType;
    desktopType = DesktopType.remote;
    addTearDown(() => desktopType = previous);
    final session = FFI(null)..id = id;
    session.ffiModel.pi.currentDisplay = 0;
    await tester.pumpWidget(toolbar([], session: session));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    Future<void> openTools() async {
      await mouse.moveTo(Offset.zero);
      await tester.tap(find.text('Control center'));
      await tester.pumpAndSettle();
      await mouse.moveTo(tester.getCenter(find.text('Tools')));
      await tester.pumpAndSettle();
    }

    final take = find.widgetWithText(MenuItemButton, 'Take screenshot');
    final busy = find.widgetWithText(MenuItemButton, 'Taking screenshot ...');
    await openTools();
    for (final reset in [false, true]) {
      await tester.tap(take);
      await tester.pumpAndSettle();
      await openTools();
      expect(tester.widget<MenuItemButton>(busy).onPressed, isNull);
      if (reset) {
        session.ffiModel.clear();
      } else {
        await tester.pump(const Duration(seconds: 30));
      }
      await tester.pumpAndSettle();
      expect(tester.widget<MenuItemButton>(take).onPressed, isNotNull);
    }
    await mouse.removePointer();
  }, skip: !isMacOS && !isWindows);

  testWidgets('A merged view can return to one screen and take screenshots',
      (tester) async {
    final previous = desktopType;
    desktopType = DesktopType.remote;
    final session = FFI(null)..id = id;
    session.ffiModel.permissions['keyboard'] = false;
    final pi = session.ffiModel.pi;
    pi.displays.addAll([Display()..name = 'Studio', Display()]);
    pi.displaysCount.value = 2;
    pi.currentDisplay = kAllDisplayValue;
    CurrentDisplayState.find(id).value = kAllDisplayValue;
    addTearDown(() {
      PrivacyModeState.find(id).value = '';
      CurrentDisplayState.find(id).value = 0;
      binding.requestedDisplays = null;
      desktopType = previous;
    });
    await tester.pumpWidget(toolbar([], session: session));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('Tools')));
    await tester.pumpAndSettle();
    final item = find.widgetWithText(MenuItemButton, 'Take screenshot');
    expect(tester.widget<MenuItemButton>(item).onPressed, isNull);
    expect(find.byTooltip('screenshot-merged-screen-not-supported-tip'),
        findsOneWidget);
    pi.displays.removeLast();
    pi.displaysCount.value = 1;
    await tester.pumpAndSettle();
    final next = find.widgetWithText(MenuItemButton, 'Switch to next screen');
    expect(tester.widget<MenuItemButton>(next).onPressed, isNull);
    await mouse.moveTo(tester.getCenter(find.text('All monitors')));
    await tester.pumpAndSettle();
    final screen = find.text('Display screen 1 (Studio)');
    expect(screen, findsOneWidget);
    PrivacyModeState.find(id).value = 'privacy_mode_impl_mag';
    await tester.pumpAndSettle();
    expect(screen, findsNothing);
    PrivacyModeState.find(id).value = '';
    await tester.pumpAndSettle();
    await tester.tap(screen);
    await tester.pumpAndSettle();
    expect(binding.requestedDisplays, [0]);
    expect(pi.currentDisplay, 0);
    await mouse.moveTo(Offset.zero);
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    await mouse.moveTo(tester.getCenter(find.text('Tools')));
    await tester.pumpAndSettle();
    expect(tester.widget<MenuItemButton>(item).onPressed, isNotNull);
    await mouse.removePointer();
  }, skip: !isMacOS && !isWindows);

  testWidgets('More shows effective clipboard and lock state in view only',
      (tester) async {
    final previous = desktopType;
    desktopType = DesktopType.remote;
    const options = {kOptionEnableFileCopyPaste, 'lock-after-session-end'};
    binding.fileClipboard = true;
    binding.toggles.addAll(options);
    binding.shortcuts = jsonEncode({
      'enabled': true,
      'bindings': [
        {
          'action': kShortcutActionToggleDisableClipboard,
          'mods': ['primary', 'alt'],
          'key': 'u'
        }
      ]
    });
    addTearDown(() {
      binding.fileClipboard = false;
      binding.shortcuts = '';
      binding.toggles.removeAll({...options, 'disable-clipboard'});
      desktopType = previous;
    });
    final session = FFI(null);
    session.ffiModel.pi.version = '1.4.6';
    session.ffiModel.pi.platformAdditions[kPlatformAdditionsHasFileClipboard] =
        true;
    await tester.pumpWidget(toolbar([], session: session));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('More')));
    await tester.pumpAndSettle();
    const labels = [
      'Enable file copy and paste',
      'Disable clipboard',
      'Lock after session end',
    ];
    MenuItemButton button(String label) =>
        tester.widget(find.widgetWithText(MenuItemButton, label));
    final callbacks = labels.map((label) => button(label).onPressed!).toList();
    for (final viewOnly in [false, true, false]) {
      session.ffiModel.setViewOnly(id, viewOnly);
      await tester.pumpAndSettle();
      for (final label in labels) {
        final item = find.widgetWithText(MenuItemButton, label);
        expect(button(label).onPressed, viewOnly ? isNull : isNotNull);
        final checked = label == 'Disable clipboard' ? viewOnly : !viewOnly;
        expect(find.descendant(
            of: item, matching: find.byIcon(Icons.check_rounded)),
            checked ? findsOneWidget : findsNothing);
        expect(find.ancestor(
            of: item, matching: find.byTooltip('Session is view only')),
            viewOnly ? findsOneWidget : findsNothing);
      }
      expect(find.text(isMacOS ? '⌘⌥U' : 'Ctrl+Alt+U'),
          viewOnly ? findsNothing : findsOneWidget);
      if (viewOnly) {
        for (final callback in callbacks) {
          callback();
        }
      }
      expect(binding.toggles, containsAll(options));
      expect(binding.toggles, isNot(contains('disable-clipboard')));
    }
    await mouse.removePointer();
  }, variant: TargetPlatformVariant.only(
      isMacOS ? TargetPlatform.macOS : TargetPlatform.windows));

  testWidgets('single-display privacy changes are visible while More stays open',
      (tester) async {
    KeyboardEnabledState.init(id);
    final previous = desktopType;
    desktopType = DesktopType.remote;
    final session = FFI(null);
    final pi = session.ffiModel.pi;
    pi.displays.add(Display());
    pi.displaysCount.value = 1;
    pi.features.privacyMode = true;
    pi.platformAdditions[kPlatformAdditionsSupportedPrivacyModeImpl] = [
      [kPrivacyModeImplMag, 'Privacy mode']
    ];
    final privacy = PrivacyModeState.find(id);
    addTearDown(() {
      binding.privacyRequests.clear();
      privacy.value = '';
      desktopType = previous;
    });
    await tester.pumpWidget(toolbar([], session: session));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('More')));
    await tester.pumpAndSettle();
    final item = find.widgetWithText(MenuItemButton, 'Privacy mode');
    VoidCallback? action() => tester.widget<MenuItemButton>(item).onPressed;
    final check = find.descendant(
        of: item, matching: find.byIcon(Icons.check_rounded));
    expect(item, findsOneWidget);
    expect(check, findsNothing);
    action()!();
    expect(binding.privacyRequests, [true]);
    binding.privacyRequests.clear();
    privacy.value = kPrivacyModeImplMag;
    await tester.pumpAndSettle();
    expect(check, findsOneWidget);
    final stop = action()!;
    privacy.value = '';
    stop();
    expect(binding.privacyRequests, isEmpty);
    await tester.pumpAndSettle();
    expect(check, findsNothing);
    final start = action()!;
    session.ffiModel.updatePermission({'privacy_mode': 'false'}, id);
    start();
    await tester.pumpAndSettle();
    expect(binding.privacyRequests, isEmpty);
    expect(action(), isNull);
    expect(find.byTooltip('Enable privacy mode · Off'), findsOneWidget);
    privacy.value = kPrivacyModeImplMag;
    await tester.pumpAndSettle();
    action()!();
    expect(binding.privacyRequests, [false]);
    pi.version = '1.4.6';
    session.ffiModel.setViewOnly(id, true);
    await tester.pumpAndSettle();
    expect(action(), isNull);
    expect(find.ancestor(of: item,
        matching: find.byTooltip('Session is view only')), findsOneWidget);
    privacy.value = '';
    pi.features.privacyMode = false;
    session.ffiModel.setViewOnly(id, false);
    await tester.pumpAndSettle();
    expect(action(), isNull);
    expect(find.ancestor(of: item,
        matching: find.byTooltip('Unsupported on this device')), findsOneWidget);
    await mouse.removePointer();
  }, skip: !isMacOS && !isWindows);

  testWidgets('hiding the start button keeps both recording stop controls',
      (tester) async {
    final session = FFI(null);
    binding.hideRecording = true;
    addTearDown(() {
      binding.hideRecording = false;
      binding.recordings.clear();
    });
    await tester.pumpWidget(toolbar([], session: session));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('More')));
    await tester.pumpAndSettle();
    expect(find.text('Text chat'), findsOneWidget);
    expect(find.text('Start session recording'), findsNothing);
    session.recordingModel.updateStatus(true);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Stop session recording'), findsOneWidget);
    await tester.tap(find.text('Stop session recording'));
    await tester.pumpAndSettle();
    expect(binding.recordings, [false]);
    session.recordingModel.updateStatus(false);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Stop session recording'), findsNothing);
    await mouse.removePointer();
  });

  testWidgets('recording follows the live session while More stays open',
      (tester) async {
    final recording = gFFI.recordingModel;
    final model = gFFI.ffiModel;
    KeyboardEnabledState.init(id);
    Widget? shortcut(String label) => tester
        .widget<MenuItemButton>(find.widgetWithText(MenuItemButton, label))
        .trailingIcon;
    binding.shortcuts = jsonEncode({
      'enabled': true,
      'bindings': [
        {
          'action': kShortcutActionToggleRecording,
          'mods': ['primary', 'alt'],
          'key': 'r'
        }
      ]
    });
    binding.hideDisplay = true;
    addTearDown(() {
      binding.shortcuts = '';
      model.permissions.remove('recording');
      recording.updateStatus(false);
      binding.recordings.clear();
      binding.hideDisplay = false;
    });
    await tester.pumpWidget(toolbar([]));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('More')));
    await tester.pumpAndSettle();
    expect(find.text('Start session recording'), findsOneWidget);
    expect(shortcut('Start session recording'), isNotNull);
    model.updatePermission({'recording': 'false'}, id);
    await tester.pumpAndSettle();
    expect(shortcut('Start session recording'), isNull);
    final hint = find.byTooltip('Enable recording session · Off');
    expect(hint, findsOneWidget);
    model.updatePermission({'recording': 'true'}, id);
    await tester.pumpAndSettle();
    expect(shortcut('Start session recording'), isNotNull);
    expect(hint, findsNothing);
    recording.updateStatus(true);
    await tester.pumpAndSettle();
    expect(find.text('Stop session recording'), findsOneWidget);
    expect(find.byTooltip('Stop session recording'), findsOneWidget);
    model.updatePermission({'recording': 'false'}, id);
    await tester.pumpAndSettle();
    expect(shortcut('Stop session recording'), isNotNull);
    await tester.tap(find.text('Stop session recording'));
    await tester.pumpAndSettle();
    expect(binding.recordings, [false]);
    recording.updateStatus(false);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Stop session recording'), findsNothing);
    recording.updateStatus(true);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Stop session recording'));
    await tester.pumpAndSettle();
    expect(binding.recordings, [false, false]);
    await mouse.removePointer();
  });

  testWidgets(
      'control center dismisses repeatedly without opening unavailable settings',
      (tester) async {
    final events = <bool>[];
    await tester.pumpWidget(toolbar(events));
    final button = find.text('Control center');
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Exit remote control'), findsOneWidget);
    final sound = find.widgetWithText(SubmenuButton, 'Sound');
    expect(tester.widget<SubmenuButton>(sound).menuChildren, isEmpty);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(sound));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Enable audio · Off'), findsOneWidget);
    await mouse.moveTo(tester.getCenter(find.text('Switch to next screen')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('No displays'), findsOneWidget);
    await mouse.moveTo(tester.getCenter(find.text('Window')));
    await tester.pumpAndSettle();
    expect(find.text('Fit to window'), findsOneWidget);
    await mouse.down(tester.getCenter(find.text('Window')));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(find.text('Fit to window'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Fit to window')).dx,
        greaterThanOrEqualTo(0));
    await mouse.moveTo(tester.getCenter(sound));
    await tester.pumpAndSettle();
    expect(find.text('Fit to window'), findsNothing);
    await mouse.moveTo(tester.getCenter(find.text('Window')));
    await tester.pumpAndSettle();
    expect(find.text('Fit to window'), findsOneWidget);
    await mouse.moveTo(tester.getCenter(find.text('Switch to next screen')));
    await tester.pumpAndSettle();
    expect(find.text('Fit to window'), findsNothing);
    expect(find.text('Exit remote control'), findsOneWidget);
    await mouse.moveTo(tester.getCenter(find.text('Window')));
    await tester.pumpAndSettle();
    expect(find.text('Fit to window'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Exit remote control'), findsNothing);
    await mouse.moveTo(const Offset(50, 250));
    await tester.tap(button);
    await tester.pumpAndSettle();
    binding.viewStyle = Completer<String?>();
    addTearDown(() => binding.viewStyle = null);
    await mouse.moveTo(tester.getCenter(find.text('Window')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(50, 250));
    await tester.pumpAndSettle();
    binding.viewStyle!.complete(kRemoteViewStyleAdaptive);
    await mouse.removePointer();
    await tester.pumpAndSettle();
    expect(find.text('Exit remote control'), findsNothing);
    expect(events, [true, false, true, false]);
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    expect(events, [true, false, true, false, true, false]);
  });

  Future<void> selectInFullscreen(WidgetTester tester, String action,
      {FFI? session}) async {
    stateGlobal.setFullscreen(true, procWnd: false);
    addTearDown(() => stateGlobal.setFullscreen(false, procWnd: false));
    final visible = ValueNotifier(true);
    await tester.pumpWidget(ValueListenableBuilder<bool>(
        valueListenable: visible,
        builder: (_, show, __) => show
            ? toolbar([],
                session: session, onMenu: (open) => visible.value = open)
            : const SizedBox.shrink()));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    final point = tester.getCenter(find.text(action));
    await mouse.addPointer(location: point);
    await mouse.down(point);
    await mouse.up();
    await mouse.removePointer();
    await tester.pumpAndSettle();
    expect(find.text('Control center'), findsNothing);
  }

  testWidgets('exit fullscreen still restores the window after the header hides',
      (tester) async {
    bool? fullscreen;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('mixin.one/flutter_multi_window'), (call) async {
      if (call.method == 'setFullscreen') {
        fullscreen = call.arguments['fullscreen'];
      }
      return null;
    });
    await selectInFullscreen(tester, 'Exit Fullscreen');
    expect(fullscreen, isFalse);
  });

  testWidgets('next screen still switches after the fullscreen header hides',
      (tester) async {
    final session = FFI(null);
    final pi = session.ffiModel.pi;
    pi.displays.addAll([Display(), Display()]);
    pi.displaysCount.value = 2;
    addTearDown(() {
      CurrentDisplayState.find(id).value = 0;
      binding.requestedDisplays = null;
    });
    await selectInFullscreen(tester, 'Switch to next screen', session: session);
    expect(binding.requestedDisplays, [1]);
  });

  testWidgets('exit still disconnects when fullscreen hides the toolbar',
      (tester) async {
    final closed = <String>[];
    final controller = Get.put(DesktopTabController(
        tabType: DesktopTabType.remoteScreen,
        onRemoved: (_, key) => closed.add(key)));
    addTearDown(() => Get.delete<DesktopTabController>());
    for (final key in [id, 'other']) {
      controller.state.value.tabs.add(TabInfo(
          key: key, label: key, page: const SizedBox.shrink()));
    }
    final visible = ValueNotifier(true);
    await tester.pumpWidget(ValueListenableBuilder<bool>(
        valueListenable: visible,
        builder: (_, show, __) => show
            ? toolbar([], onMenu: (open) => visible.value = open)
            : const SizedBox.shrink()));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Exit remote control'));
    await tester.pumpAndSettle();
    expect(find.text('Control center'), findsNothing);
    expect(closed, [id]);
    expect(controller.state.value.selectedTabInfo.key, 'other');
  });

  testWidgets('slow movements regain control after the peer stops moving',
      (tester) async {
    final previous = desktopType;
    desktopType = DesktopType.remote;
    addTearDown(() {
      desktopType = previous;
      binding.mouseMessages.clear();
    });
    final session = FFI(null);
    session.ffiModel.pi.displays.add(Display()
      ..width = 800
      ..height = 600);
    await session.ffiModel.updateCurDisplay(session.sessionId);
    session.canvasModel.update(0, 0, 1);
    await tester.pumpWidget(RawPointerMouseRegion(
        inputModel: session.inputModel, child: const SizedBox.expand()));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(400, 300));
    session.inputModel.lastMousePos = const Offset(400, 300);
    session.cursorModel.gotMouseControl = false;
    binding.mouseMessages.clear();
    for (final x in [404.0, 408.0, 412.0]) {
      await mouse.moveTo(Offset(x, 300));
    }
    expect(binding.mouseMessages, isEmpty);
    await mouse.moveTo(const Offset(416, 300));
    await mouse.down(const Offset(416, 300));
    await mouse.up();
    expect(binding.mouseMessages.map((v) => jsonDecode(v)['type']),
        containsAllInOrder(['down', 'up']));
    await mouse.removePointer();
  }, skip: !isMacOS && !isWindows);

  testWidgets('desktop drag releases on cancellation and outside the canvas',
      (tester) async {
    final previous = desktopType;
    desktopType = DesktopType.remote;
    addTearDown(() {
      desktopType = previous;
      binding.mouseMessages.clear();
    });
    final session = FFI(null);
    session.ffiModel.pi.displays.add(Display()
      ..width = 800
      ..height = 600);
    await session.ffiModel.updateCurDisplay(session.sessionId);
    session.canvasModel.update(0, 0, 1);
    await tester.pumpWidget(RawPointerMouseRegion(
        inputModel: session.inputModel, child: const SizedBox.expand()));
    for (final button in [kSecondaryMouseButton, kMiddleMouseButton, kPrimaryMouseButton]) {
      final mouse = TestPointer(button, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(
          mouse.down(const Offset(400, 300), buttons: button));
      await tester.sendEventToBinding(button == kPrimaryMouseButton
          ? mouse.cancel()
          : mouse.up().copyWith(position: const Offset(1200, 900)));
    }
    final events = binding.mouseMessages.map(jsonDecode)
        .where((e) => e['type'] == 'down' || e['type'] == 'up')
        .map((e) => "${e['buttons']} ${e['type']}");
    expect(events, ['right down', 'right up', 'wheel down', 'wheel up', 'left down', 'left up']);
  });

  testWidgets('desktop revocation releases a drag but blocks new clicks',
      (tester) async {
    final previous = desktopType;
    desktopType = DesktopType.remote;
    addTearDown(() {
      desktopType = previous;
      binding.mouseMessages.clear();
    });
    final session = FFI(null);
    final model = session.ffiModel;
    model.pi.version = '1.4.0';
    model.pi.displays.add(Display()
      ..width = 800
      ..height = 600);
    await model.updateCurDisplay(session.sessionId);
    session.canvasModel.update(0, 0, 1);
    await tester.pumpWidget(RawPointerMouseRegion(
        inputModel: session.inputModel, child: const SizedBox.expand()));
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    const center = Offset(400, 300);
    await tester.sendEventToBinding(mouse.down(center));
    model.permissions['keyboard'] = false;
    await tester.sendEventToBinding(mouse.up());
    expect(binding.mouseMessages.map((m) => jsonDecode(m)['type']),
        containsAllInOrder(['down', 'up']));
    binding.mouseMessages.clear();
    await tester.sendEventToBinding(mouse.down(center));
    await tester.sendEventToBinding(mouse.up());
    expect(binding.mouseMessages, isEmpty);

    model.permissions['keyboard'] = true;
    await tester.sendEventToBinding(mouse.down(center));
    model.setViewOnly(session.id, true);
    await tester.sendEventToBinding(mouse.up());
    expect(binding.mouseMessages.map((m) => jsonDecode(m)['type']),
        containsAllInOrder(['down', 'up']));
    binding.mouseMessages.clear();
    model.setShowMyCursor(true);
    await tester.sendEventToBinding(mouse.hover(const Offset(410, 300)));
    await tester.sendEventToBinding(mouse.down(center));
    await tester.sendEventToBinding(mouse.up());
    expect(binding.mouseMessages.map((m) => jsonDecode(m)['type']), ['']);
    model.setViewOnly(session.id, false);
    await tester.sendEventToBinding(mouse.down(center));
    await tester.sendEventToBinding(mouse.up());
    expect(binding.mouseMessages.map((m) => jsonDecode(m)['type']),
        containsAllInOrder(['down', 'up']));
  }, skip: !isMacOS && !isWindows);

  testWidgets('desktop revocation stops wheel, trackpad and pending inertia',
      (tester) async {
    addTearDown(binding.mouseMessages.clear);
    final session = FFI(null);
    final input = session.inputModel;
    void fling() {
      input.onPointerPanZoomStart(const PointerPanZoomStartEvent());
      input.onPointerPanZoomUpdate(
          const PointerPanZoomUpdateEvent(panDelta: Offset(0, 20)));
      input.onPointerPanZoomEnd(const PointerPanZoomEndEvent());
    }

    const wheel = PointerScrollEvent(scrollDelta: Offset(0, 10));
    fling();
    binding.mouseMessages.clear();
    await tester.pump(const Duration(milliseconds: 35));
    expect(jsonDecode(binding.mouseMessages.single)['type'], 'trackpad');
    binding.mouseMessages.clear();
    session.ffiModel.permissions['keyboard'] = false;
    await tester.pump(const Duration(milliseconds: 100));
    input.onPointerSignalImage(wheel);
    await input.scroll(1);
    fling();
    expect(binding.mouseMessages, isEmpty);
    session.ffiModel.permissions['keyboard'] = true;
    input.onPointerSignalImage(wheel);
    await tester.pump(const Duration(milliseconds: 100));
    expect(binding.mouseMessages, hasLength(1));
  }, skip: !isMacOS && !isWindows);

  testWidgets('muting from the control center does not move the remote mouse',
      (tester) async {
    final previous = desktopType;
    desktopType = DesktopType.remote;
    addTearDown(() {
      desktopType = previous;
      binding.toggles.remove('disable-audio');
      binding.mouseMessages.clear();
    });
    final session = FFI(null);
    session.ffiModel.pi.displays.add(Display()
      ..width = 1024
      ..height = 768);
    await session.ffiModel.updateCurDisplay(session.sessionId);
    session.canvasModel.update(0, 0, 1);
    await tester.pumpWidget(toolbar([], session: session));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('Sound')));
    await tester.pumpAndSettle();
    await mouse.moveTo(tester.getCenter(find.text('Mute')));
    await mouse.down(tester.getCenter(find.text('Mute')));
    await mouse.up();
    await tester.pumpAndSettle();
    await mouse.removePointer();
    expect(binding.toggles, contains('disable-audio'));
    expect(binding.mouseMessages, isEmpty);
  }, skip: !isMacOS && !isWindows);

  testWidgets('Mini window can be restored without leaving view-only mode',
      (tester) async {
    const host = MethodChannel('org.rustdesk.rustdesk/host');
    final messenger = tester.binding.defaultBinaryMessenger;
    final previous = desktopType;
    final window = app.kWindowId;
    desktopType = DesktopType.remote;
    app.kWindowId = 8;
    bool mini = false;
    messenger.setMockMethodCallHandler(host, (call) async {
      if (call.method != 'sessionMiniWindow') return null;
      if (call.arguments != null) mini = (call.arguments as int) > 0;
      return mini;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(host, null);
      desktopType = previous;
      app.kWindowId = window;
    });
    final session = FFI(null)..id = id;
    session.ffiModel.pi
      ..version = '1.4.6'
      ..isSet.value = true;
    session.ffiModel.waitForFirstImage.value = false;
    session.ffiModel.setViewOnly(id, true);
    expect(session.ffiModel.viewOnly, isTrue);
    registerSessionShortcutActions(session);
    await tester.pumpWidget(toolbar([], session: session));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('Window')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mini window'));
    await tester.pumpAndSettle();
    expect(mini, isTrue);
    session.shortcutModel.onTriggered(kShortcutActionToggleMiniWindow);
    await tester.pumpAndSettle();
    expect(mini, isFalse);
    expect(session.ffiModel.viewOnly, isTrue);
    await mouse.removePointer();
  }, skip: !isMacOS && !isWindows);

  testWidgets('Window explains disabled scrolling until the image overflows',
      (tester) async {
    binding.viewStyle = Completer<String?>()..complete(kRemoteViewStyleOriginal);
    binding.scrollStyle = kRemoteScrollStyleEdge;
    final previous = desktopType;
    desktopType = DesktopType.remote;
    addTearDown(() {
      desktopType = previous;
      binding.viewStyle = null;
      binding.scrollStyle = kRemoteScrollStyleAuto;
    });
    final session = FFI(null);
    await tester.pumpWidget(toolbar([], session: session));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('Window')));
    await tester.pumpAndSettle();
    final slider = find.byType(Slider);
    expect(tester.widget<Slider>(slider).onChanged, isNull);
    const reason =
        'The image fits in the window. Zoom in or resize the window to scroll.';
    await mouse.moveTo(tester.getCenter(find.text('ScrollEdge')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text(reason), findsOneWidget);
    session.canvasModel.imageOverflow.value = true;
    await tester.pumpAndSettle();
    expect(find.text(reason), findsNothing);
    expect(tester.widget<Slider>(slider).onChanged, isNotNull);
    await mouse.removePointer();
  }, skip: !isMacOS && !isWindows);

  testWidgets('custom zoom saves 100% and the last drag before dismissing',
      (tester) async {
    binding.viewStyle = Completer<String?>()..complete(kRemoteViewStyleCustom);
    binding.scalePercent = '99';
    addTearDown(() {
      binding.viewStyle = null;
      binding.scalePercent = null;
    });
    final session = FFI(null);
    await tester.pumpWidget(toolbar([], session: session));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('Window')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.add));
    await tester.pump(kDebounceCustomScaleDuration);
    expect(binding.scalePercent, '100');
    final slider = find.byType(Slider);
    expect(tester.getSemantics(slider).value, '100%');
    await tester.tapAt(tester.getCenter(slider));
    await tester.tapAt(const Offset(30, 300));
    await tester.pumpAndSettle();
    expect(find.text('Scale custom'), findsNothing);
    expect(int.parse(binding.scalePercent!), greaterThan(100));
    await mouse.removePointer();
  });

  testWidgets('adjust window survives fullscreen hiding the toolbar',
      (tester) async {
    RemoteCountState.init();
    addTearDown(RemoteCountState.delete);
    binding.viewStyle = Completer<String?>()..complete(kRemoteViewStyleOriginal);
    addTearDown(() => binding.viewStyle = null);
    final messenger = tester.binding.defaultBinaryMessenger;
    const frame = [0.0, 0.0, 2000.0, 1400.0];
    const screen = {'frame': frame, 'visibleFrame': frame, 'scaleFactor': 1.0};
    messenger.setMockMethodCallHandler(const MethodChannel('flutter/windowsize'),
        (_) async => {...screen, 'screen': screen});
    var adjusted = false;
    messenger.setMockMethodCallHandler(
        const MethodChannel('mixin.one/flutter_multi_window'), (call) async {
      if (call.method == 'isMaximized') return false;
      if (call.method == 'setFrame') adjusted = true;
      return {'x': 0.0, 'y': 0.0, 'width': 800.0, 'height': 600.0};
    });
    final visible = ValueNotifier(true);
    await tester.pumpWidget(ValueListenableBuilder<bool>(
        valueListenable: visible,
        builder: (_, show, __) => show
            ? toolbar([], onMenu: (open) => visible.value = open)
            : const SizedBox.shrink()));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('Window')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Adjust Window'));
    await tester.pumpAndSettle();
    expect(find.text('Control center'), findsNothing);
    expect(adjusted, isTrue);
    await mouse.removePointer();
  });

  testWidgets('closing the session context menu consumes only the dismissal',
      (tester) async {
    final events = <bool>[];
    var clicks = 0;
    await tester.pumpWidget(MaterialApp(
      builder: BotToastInit(),
      navigatorObservers: [BotToastNavigatorObserver()],
      home: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) => clicks++,
        child: const SizedBox.expand(),
      ),
    ));
    void open() => showRightMenu((_) => const Text('Session actions'),
        target: const Offset(30, 10), onMenuChanged: events.add);
    open();
    await tester.pumpAndSettle();
    expect(find.text('Session actions'), findsOneWidget);
    const canvas = Offset(400, 350);
    await tester.tapAt(canvas);
    await tester.pumpAndSettle();
    expect(find.text('Session actions'), findsNothing);
    expect(clicks, 0);
    await tester.tapAt(canvas);
    expect(clicks, 1);
    open();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Session actions'), findsNothing);
    expect(events, [true, false, true, false]);
  });

  testWidgets('window changes and session dialogs dismiss both title bar menus',
      (tester) async {
    final menu = <bool>[];
    var clicks = 0;
    final overlay = OverlayKeyState();
    final dialogs = OverlayDialogManager()..setOverlayState(overlay);
    final controller = DesktopTabController(tabType: DesktopTabType.remoteScreen);
    for (final name in ['Studio', 'Office']) {
      UnreadChatCountState.init(name);
      addTearDown(() => UnreadChatCountState.delete(name));
      controller.state.value.tabs
          .add(TabInfo(key: name, label: name, page: const SizedBox()));
    }
    await tester.pumpWidget(MaterialApp(
      builder: BotToastInit(),
      navigatorObservers: [BotToastNavigatorObserver()],
      home: Scaffold(
          body: Stack(children: [
        Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (_) => clicks++,
            child: const SizedBox.expand()),
        RemoteSessionSwitcher(
            controller: controller,
            name: 'Studio',
            sessionDialogs: dialogs,
            onMenuChanged: menu.add),
        Overlay(key: overlay.key),
      ])),
    ));
    for (final reason in [
      'resize', 'enterFullscreen', 'leaveFullscreen', 'blur', 'minimize', 'dialog'
    ]) {
      for (final chooser in [true, false]) {
        if (chooser) {
          await tester.tap(find.byIcon(Icons.expand_more));
        } else {
          showRightMenu((_) => const Text('Session actions'),
              sessionDialogs: dialogs,
              target: const Offset(30, 10), onMenuChanged: menu.add);
        }
        await tester.pumpAndSettle();
        final item = find.text(chooser ? 'Office' : 'Session actions');
        expect(item, findsOneWidget);
        if (reason == 'dialog') {
          dialogs.show<bool>((_, close, __) => Center(
              child: TextButton(
                  onPressed: () => close(true), child: const Text('Reconnect'))));
        } else {
          for (final listener in DesktopMultiWindow.listeners) {
            final notify = switch (reason) {
              'resize' => listener.onWindowResize,
              'enterFullscreen' => listener.onWindowEnterFullScreen,
              'leaveFullscreen' => listener.onWindowLeaveFullScreen,
              'minimize' => listener.onWindowMinimize,
              _ => listener.onWindowBlur,
            };
            notify();
            if (reason == 'resize') notify();
          }
        }
        await tester.pumpAndSettle();
        expect(item, findsNothing);
        expect(menu, [true, false]);
        if (reason == 'dialog') {
          await tester.tap(find.text('Reconnect'));
          await tester.pumpAndSettle();
          expect(find.text('Reconnect'), findsNothing);
        }
        final before = clicks;
        await tester.tapAt(const Offset(400, 350));
        expect(clicks, before + 1);
        menu.clear();
      }
    }
  });

  void initSessionCounts() {
    for (final name in ['Studio', 'Office', 'Home']) {
      UnreadChatCountState.init(name);
      addTearDown(() => UnreadChatCountState.delete(name));
    }
  }

  testWidgets(
      'session chooser tracks unread messages across background devices',
      (tester) async {
    initSessionCounts();
    final controller = DesktopTabController(
        tabType: DesktopTabType.remoteScreen,
        onSelected: (key) => UnreadChatCountState.find(key).value = 0);
    for (final name in ['Studio', 'Office', 'Home']) {
      controller.state.value.tabs
          .add(TabInfo(key: name, label: name, page: const SizedBox()));
    }
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 60,
                child: RemoteSessionSwitcher(
                    controller: controller,
                    name: 'Studio',
                    onMenuChanged: (_) {})))));
    UnreadChatCountState.find('Office').value = 2;
    UnreadChatCountState.find('Home').value = 1;
    await tester.pumpAndSettle();
    expect(find.text('3'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.expand_more));
    await tester.pumpAndSettle();
    final office = find.widgetWithText(PopupMenuItem<String>, 'Office');
    expect(
        find.descendant(of: office, matching: find.text('2')), findsOneWidget);
    UnreadChatCountState.find('Office').value++;
    await tester.pumpAndSettle();
    expect(
        find.descendant(of: office, matching: find.text('3')), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    await tester.tap(find.text('Office'));
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.expand_more));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.byType(Badge), findsNothing);
  });

  testWidgets(
      'session chooser selects by device and disconnects only the chosen session',
      (tester) async {
    initSessionCounts();
    final selected = <String>[];
    final closed = <String>[];
    final menu = <bool>[];
    final controller = DesktopTabController(
        tabType: DesktopTabType.remoteScreen, onSelected: selected.add);
    TabInfo device(String name) => TabInfo(
        key: name,
        label: name,
        page: const SizedBox(),
        onTabCloseButton: () => closed.add(name));
    controller.state.value.tabs.add(device('Studio'));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: SizedBox(
              width: 90,
              child: RemoteSessionSwitcher(
                  controller: controller,
                  name: 'Studio',
                  onMenuChanged: menu.add))),
    ));
    expect(find.byIcon(Icons.expand_more), findsNothing);
    controller.state.update((s) => s!.tabs.add(device('Office')));
    await tester.pumpAndSettle();
    final arrow = find.byIcon(Icons.expand_more);
    await tester.tap(arrow);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(selected, isEmpty);
    await tester.tap(arrow);
    await tester.pumpAndSettle();
    controller.jumpToByKey('Office');
    await tester.pumpAndSettle();
    final office = find.widgetWithText(PopupMenuItem<String>, 'Office');
    expect(find.descendant(of: office, matching: find.byIcon(Icons.check_rounded)),
        findsOneWidget);
    await tester.tap(find.widgetWithText(PopupMenuItem<String>, 'Studio'));
    await tester.pumpAndSettle();
    expect(selected, ['Office', 'Studio']);
    await tester.tap(arrow);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Office'));
    await tester.pumpAndSettle();
    expect(selected, ['Office', 'Studio', 'Office']);
    await tester.tap(arrow);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Disconnect').first);
    await tester.pumpAndSettle();
    expect(closed, ['Studio']);
    expect(selected, ['Office', 'Studio', 'Office']);
    expect(menu, [true, false, true, false, true, false, true, false]);
    expect(find.byIcon(Icons.check_rounded), findsNothing);

    await tester.tap(arrow);
    await tester.pumpAndSettle();
    controller.state.update((state) => state!.tabs.clear());
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_rounded), findsNothing);
    await tester.tap(office);
    await tester.pumpAndSettle();
    expect(selected, ['Office', 'Studio', 'Office']);
    expect(menu.last, isFalse);
  });

  testWidgets(
      'disconnecting a background device keeps the current remote session',
      (tester) async {
    initSessionCounts();
    final controller = DesktopTabController(
        tabType: DesktopTabType.remoteScreen, onRemoved: (_, __) {});
    for (final name in ['Studio', 'Office', 'Home']) {
      controller.state.value.tabs.add(TabInfo(
          key: name,
          label: name,
          page: const SizedBox(),
          onTabCloseButton: () => controller.closeBy(name)));
    }
    controller.jumpToByKey('Office');
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: RemoteSessionSwitcher(
                controller: controller,
                name: 'Office',
                onMenuChanged: (_) {}))));
    for (final device in ['Home', 'Studio']) {
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pumpAndSettle();
      final row = find.widgetWithText(PopupMenuItem<String>, device);
      await tester.tap(find.descendant(
          of: row, matching: find.byTooltip('Disconnect')));
      await tester.pumpAndSettle();
      expect(controller.state.value.selectedTabInfo.key, 'Office');
    }
    expect(find.byIcon(Icons.expand_more), findsNothing);
  });

  testWidgets('incoming chats for the same device stay with their connection',
      (tester) async {
    final chat = ChatModel(WeakReference(gFFI))..isConnManager = true;
    final clients = gFFI.serverModel.clients;
    Client connection(int n) =>
        Client(n, true, false, false, 'Device $n', id, true, true, true);
    final a = connection(41), b = connection(42);
    clients.addAll([a, b]);
    addTearDown(() {
      clients.removeWhere((c) => c.peerId == id);
      chat.dispose();
    });
    final first = MessageKey(id, a.id), second = MessageKey(id, b.id);
    chat.changeCurrentKey(first);
    ChatMessage message(String text) => ChatMessage(
        text: text, user: ChatUser(id: id), createdAt: DateTime.now());
    chat.onClientAdded(second);
    chat.insertMessage(second, message('private'));
    chat.send(message('reply'));
    expect(binding.sentTo, a.id);
    expect(chat.messages[first]!.chatMessages.single.text, 'reply');
    expect(chat.messages[second]!.chatMessages.single.text, 'private');
    chat.textController.text = 'only for the first connection';
    chat.changeCurrentKey(first);
    expect(chat.textController.text, 'only for the first connection');
    chat.changeCurrentKey(second);
    expect(chat.textController.text, isEmpty);
    expect(chat.currentUser!.firstName, 'Device 42');
    clients.remove(a);
    b.disconnected = true;
    clients.add(connection(43));
    final reconnected = MessageKey(id, 43);
    chat.onClientAdded(reconnected);
    expect(chat.currentKey.connId, 43);
    expect(chat.messages[reconnected]!.chatMessages.single.text, 'private');
  }, skip: !isMacOS && !isWindows);

  testWidgets('disconnect all applies only to the displayed sessions',
      (tester) async {
    final previous = desktopType;
    desktopType = DesktopType.remote;
    addTearDown(() => desktopType = previous);
    await tester.pumpWidget(
        MaterialApp(navigatorKey: globalKey, home: const Scaffold()));
    final controller = DesktopTabController(tabType: DesktopTabType.remoteScreen);
    TabInfo device(String name) =>
        TabInfo(key: name, label: name, page: const SizedBox());
    final tabs = controller.state.value.tabs;
    tabs.addAll([device('Office'), device('Studio')]);
    final pending = confirmRemoteWindowClose(controller);
    await tester.pumpAndSettle();
    expect(find.text('Office'), findsOneWidget);
    expect(find.text('Studio'), findsOneWidget);
    expect(await confirmRemoteWindowClose(controller), isFalse);
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    tabs[0] = device('Office');
    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
    expect(await pending, isFalse);
    expect(binding.confirmClosing, isNull);
    final canceled = confirmRemoteWindowClose(controller);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(await canceled, isFalse);
    final accepted = confirmRemoteWindowClose(controller);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
    expect(await accepted, isTrue);
    expect(binding.confirmClosing, 'N');
  }, skip: !isMacOS && !isWindows);

  testWidgets('closing a background session requires explicit confirmation',
      (tester) async {
    final previous = desktopType;
    final oldId = gFFI.id;
    desktopType = DesktopType.remote;
    gFFI.id = id;
    binding.audit = true;
    binding.auditServer = Completer<String>();
    addTearDown(() {
      desktopType = previous;
      binding.audit = false;
      gFFI.id = oldId;
    });
    final overlay = OverlayKeyState();
    gFFI.dialogManager.setOverlayState(overlay);
    await tester.pumpWidget(MaterialApp(
        navigatorKey: globalKey,
        home: Offstage(child: Overlay(key: overlay.key))));
    Future<bool> cancelClose() =>
        showConnEndAuditDialogCloseCanceled(ffi: gFFI);
    final first = cancelClose();
    await tester.pumpAndSettle();
    expect(find.textContaining(id), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'in progress');
    expect(await cancelClose(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('in progress'), findsOneWidget);
    await tester.tap(find.text('Disconnect'));
    await tester.pump();
    gFFI.dialogManager.dismissAll();
    await tester.pumpAndSettle();
    expect(await first, isTrue);
    final reopened = cancelClose();
    await tester.pumpAndSettle();
    binding.auditServer.complete('');
    await tester.pumpAndSettle();
    expect(find.text('Disconnect'), findsOneWidget);
    gFFI.dialogManager.dismissAll();
    await tester.pumpAndSettle();
    expect(find.text('Disconnect'), findsNothing);
    expect(await reopened, isTrue);
    final canceled = cancelClose();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.textContaining(id), findsNothing);
    expect(await canceled, isTrue);
    final confirmed = cancelClose();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
    expect(await confirmed, isFalse);
    binding.audit = false;
    expect(await cancelClose(), isFalse);
  }, skip: !isMacOS && !isWindows);

  testWidgets('reopening trackpad speed preserves one draft and cancels once',
      (tester) async {
    final previous = desktopType;
    desktopType = DesktopType.remote;
    addTearDown(() => desktopType = previous);
    final overlay = OverlayKeyState();
    gFFI.dialogManager.setOverlayState(overlay);
    await tester.pumpWidget(MaterialApp(home: Overlay(key: overlay.key)));
    trackpadSpeedDialog(gFFI.sessionId, gFFI);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '135');
    trackpadSpeedDialog(gFFI.sessionId, gFFI);
    await tester.pumpAndSettle();
    expect(find.text('Trackpad speed'), findsOneWidget);
    expect(find.text('135'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    trackpadSpeedDialog(gFFI.sessionId, gFFI);
    await tester.pumpAndSettle();
    expect(find.text('100'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
  }, skip: !isMacOS && !isWindows);

  testWidgets('custom quality closes only its own editor', (tester) async {
    final previous = desktopType;
    desktopType = DesktopType.remote;
    addTearDown(() => desktopType = previous);
    final overlay = OverlayKeyState();
    gFFI.dialogManager.setOverlayState(overlay);
    await tester.pumpWidget(MaterialApp(home: Overlay(key: overlay.key)));
    trackpadSpeedDialog(gFFI.sessionId, gFFI);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '130');
    for (var i = 0; i < 2; i++) {
      customImageQualityDialog(gFFI.sessionId, id, gFFI);
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('65%'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.textContaining('65%'), findsNothing);
    expect(find.text('130'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  }, skip: !isMacOS && !isWindows);

  testWidgets(
      'restart identifies the remote device and cancels with Escape or a click',
      (tester) async {
    final previous = desktopType;
    desktopType = DesktopType.remote;
    addTearDown(() => desktopType = previous);
    final overlay = OverlayKeyState();
    final dialogs = OverlayDialogManager()..setOverlayState(overlay);
    final peer = PeerInfo()
      ..username = 'Demo'
      ..hostname = 'Office PC';
    await tester.pumpWidget(MaterialApp(home: Overlay(key: overlay.key)));
    for (final escape in [true, false]) {
      showRestartRemoteDevice(peer, 'office', gFFI, dialogs);
      await tester.pumpAndSettle();
      expect(find.textContaining('Demo@Office PC (office)'), findsOneWidget);
      expect(find.text('Restart computer'), findsOneWidget);
      if (escape) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      } else {
        await tester.tap(find.text('Cancel'));
      }
      await tester.pumpAndSettle();
      expect(find.text('Restart computer'), findsNothing);
    }
  }, skip: !isMacOS && !isWindows);

  testWidgets(
      'a single alternative is available in the first display submenu',
      (tester) async {
    const size = Size(1920, 1080);
    tester.view.display.size = size;
    addTearDown(tester.view.display.resetSize);
    final pi = gFFI.ffiModel.pi;
    pi.displays.add(Display()..name = 'Studio');
    gFFI.ffiModel.handleResolutions(0,
        '[{"width":1920,"height":1080}]');
    addTearDown(() {
      pi.displays.clear();
      pi.resolutions.clear();
    });
    final events = <bool>[];
    await tester.pumpWidget(toolbar(events));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(
        location: tester.getCenter(find.text('Display screen 1 (Studio)')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Display screen × 1 · Not available'),
        findsNWidgets(2));
    await tester.tap(find.text('resolution_fit_local_tip 1920x1080'));
    await tester.pumpAndSettle();
    expect(binding.requestedSize, size);
    expect(events, [true, false]);
    await mouse.removePointer();
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('resolution choices leave the root menu clear on a wide desktop',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1320, 760);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final pi = gFFI.ffiModel.pi;
    pi.displays.add(Display()..name = 'Studio');
    gFFI.ffiModel.handleResolutions(0, '[{"width":3840,"height":2160},'
        '{"width":3008,"height":1692},{"width":2560,"height":1440},'
        '{"width":2304,"height":1296},{"width":2048,"height":1152},'
        '{"width":1920,"height":1080}]');
    addTearDown(() {
      pi.displays.clear();
      pi.resolutions.clear();
    });
    await tester.pumpWidget(toolbar([]));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(
        location: tester.getCenter(find.text('Display screen 1 (Studio)')));
    await tester.pumpAndSettle();
    expect(find.text('3840x2160'), findsOneWidget);
    expect(find.text('1920x1080'), findsNothing);
    final resolution = find.text('Other resolutions');
    await mouse.moveTo(tester.getCenter(resolution));
    await tester.pumpAndSettle();
    expect(tester.getTopRight(find.text('1920x1080')).dx,
        lessThan(tester.getTopLeft(resolution).dx));
    await mouse.removePointer();
  });

  testWidgets('revoking keyboard access disables virtual display commands',
      (tester) async {
    final model = gFFI.ffiModel;
    final pi = model.pi;
    final platform = pi.platform;
    pi.platform = kPeerPlatformWindows;
    pi.platformAdditions[kPlatformAdditionsIsInstalled] = true;
    pi.platformAdditions[kPlatformAdditionsIddImpl] = 'rustdesk_idd';
    pi.displays.add(Display()..name = 'Studio');
    KeyboardEnabledState.init(id);
    addTearDown(() {
      pi.platform = platform;
      pi.platformAdditions.clear();
      pi.displays.clear();
      model.updatePermission({'keyboard': 'true'}, id);
    });
    await tester.pumpWidget(toolbar([]));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(
        location: tester.getCenter(find.text('Display screen 1 (Studio)')));
    await tester.pumpAndSettle();
    await mouse.moveTo(tester.getCenter(find.text('Virtual display')));
    await tester.pumpAndSettle();
    expect(find.text('Plug out all'), findsOneWidget);
    model.updatePermission({'keyboard': 'false'}, id);
    await tester.pumpAndSettle();
    expect(find.text('Plug out all'), findsNothing);
    expect(find.byTooltip('Virtual display · Not available'), findsOneWidget);
    await mouse.removePointer();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    // The standalone display dialog must not open with an empty body.
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Column(
                children: getVirtualDisplayMenuChildren(gFFI, id, null)))));
    final unplug = find.widgetWithText(MenuItemButton, 'Plug out all');
    expect(tester.widget<MenuItemButton>(unplug).onPressed, isNull);
  });

  testWidgets('a resolution selected before a screen switch stays on its target',
      (tester) async {
    final pi = gFFI.ffiModel.pi;
    pi.displays.addAll([Display()..name = 'Studio', Display()..name = 'Desk']);
    const sizes = '[{"width":1280,"height":720},{"width":1920,"height":1080}]';
    gFFI.ffiModel.handleResolutions(0, sizes);
    binding.requestedSize = null;
    addTearDown(() {
      pi.currentDisplay = CurrentDisplayState.find(id).value = 0;
      pi.displays.clear();
      pi.resolutions.clear();
    });
    await tester.pumpWidget(toolbar([]));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(
        location: tester.getCenter(find.text('Display screen 1 (Studio)')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1920x1080'));
    pi.currentDisplay = CurrentDisplayState.find(id).value = 1;
    gFFI.ffiModel.handleResolutions(1, sizes);
    await tester.pumpAndSettle();
    await mouse.removePointer();
    await tester.pump(const Duration(seconds: 3));
    expect(binding.requestedSize, isNull);
  });

  testWidgets('the second display does not offer the first display sizes',
      (tester) async {
    final pi = gFFI.ffiModel.pi;
    pi.displays.addAll([Display()..name = 'Studio', Display()..name = 'Desk']);
    gFFI.ffiModel.handleResolutions(0,
        '[{"width":1280,"height":720},{"width":1920,"height":1080}]');
    pi.currentDisplay = CurrentDisplayState.find(id).value = 1;
    addTearDown(() {
      pi.currentDisplay = CurrentDisplayState.find(id).value = 0;
      pi.displays.clear();
      pi.resolutions.clear();
    });
    await tester.pumpWidget(toolbar([]));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(
        location: tester.getCenter(find.text('Display screen 2 (Desk)')));
    await tester.pumpAndSettle();
    await mouse.moveTo(tester.getCenter(find.text('Resolution')));
    await tester.pumpAndSettle();
    expect(find.text('1280x720'), findsNothing);
    expect(find.text('1920x1080'), findsNothing);
    await mouse.removePointer();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  });

  testWidgets('a connection dialog replaces the open control center',
      (tester) async {
    final events = <bool>[];
    final overlay = OverlayKeyState();
    gFFI.dialogManager.setOverlayState(overlay);
    await tester.pumpWidget(MaterialApp(
        home: Stack(children: [toolbar(events), Overlay(key: overlay.key)])));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    expect(find.text('More'), findsOneWidget);

    final result = gFFI.dialogManager.show<bool>((_, close, __) => Center(
        child: TextButton(
            onPressed: () => close(true), child: const Text('Reconnect'))));
    await tester.pumpAndSettle();
    expect(find.text('More'), findsNothing);
    expect(events, [true, false]);
    await tester.tap(find.text('Reconnect'));
    await tester.pumpAndSettle();
    expect(find.text('Reconnect'), findsNothing);
    expect(await result, isTrue);
  });

  testWidgets('control center dismisses on window blur and minimize',
      (tester) async {
    final events = <bool>[];
    await tester.pumpWidget(toolbar(events));
    for (final minimize in [false, true]) {
      await tester.tap(find.text('Control center'));
      await tester.pumpAndSettle();
      expect(find.text('More'), findsOneWidget);
      for (final listener in DesktopMultiWindow.listeners) {
        if (minimize) {
          listener.onWindowMinimize();
        } else {
          listener.onWindowBlur();
        }
      }
      await tester.pumpAndSettle();
      expect(find.text('More'), findsNothing);
      expect(events, [true, false]);
      events.clear();
    }
  });

  testWidgets('resizing with Control center open releases the remote canvas',
      (tester) async {
    final blocked = ValueNotifier(false);
    addTearDown(blocked.dispose);
    addTearDown(tester.view.resetPhysicalSize);
    var clicks = 0;
    await tester.pumpWidget(Stack(textDirection: TextDirection.ltr, children: [
      toolbar([], onMenu: (open) => blocked.value = open),
      ValueListenableBuilder<bool>(
          valueListenable: blocked,
          builder: (_, open, child) =>
              AbsorbPointer(absorbing: open, child: child),
          child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => clicks++,
              child: const SizedBox.square(dimension: 50))),
    ]));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    expect(find.text('More'), findsOneWidget);
    tester.view.physicalSize = const Size(1440, 1120);
    await tester.pumpAndSettle();
    expect(find.text('More'), findsNothing);
    await tester.tapAt(const Offset(20, 20));
    expect(clicks, 1);
  });

  testWidgets('arrow keys open display choices without a mouse hover',
      (tester) async {
    final pi = gFFI.ffiModel.pi;
    pi.displays.add(Display()..name = 'Studio');
    addTearDown(pi.displays.clear);
    final canvas = FocusNode();
    addTearDown(canvas.dispose);
    await tester.pumpWidget(Stack(textDirection: TextDirection.ltr, children: [
      FocusScope(
          child: Focus(
              focusNode: canvas,
              autofocus: true,
              child: const SizedBox.expand())),
      toolbar([], onMenu: (open) {
        if (open) canvas.unfocus();
      }),
    ]));
    canvas.requestFocus();
    await tester.pumpAndSettle();
    expect(canvas.hasPrimaryFocus, isTrue);
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('Display screen 1 (Studio)'), findsNWidgets(2));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Display screen 1 (Studio)'), findsNothing);
  }, skip: !isMacOS && !isWindows);

  testWidgets('hover reveals a clipped screen name without hiding the choices',
      (tester) async {
    final session = FFI(null);
    final pi = session.ffiModel.pi;
    pi.displays.addAll([
      Display()..name = 'Conference room north wall',
      Display()..name = 'B',
    ]);
    pi.displaysCount.value = 2;
    final label = remoteDisplayLabel(pi, 0);
    await tester.pumpWidget(toolbar([], session: session));
    await tester.tap(find.text('Control center'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text(label)));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text(label, findRichText: true), findsNWidgets(3));
    final desk = find.text(remoteDisplayLabel(pi, 1));
    expect(desk.hitTestable(), findsOneWidget);
    await mouse.moveTo(tester.getCenter(desk));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text(remoteDisplayLabel(pi, 1), findRichText: true),
        findsOneWidget);
    await mouse.removePointer();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  });

  test('screen labels keep monitor names but hide platform device handles', () {
    final pi = PeerInfo();
    final screen = Display()
      ..width = 1280
      ..height = 720;
    pi.displays.add(screen);
    for (final (platform, name) in [
      (kPeerPlatformMacOS, '69733382'),
      (kPeerPlatformWindows, r'\\.\DISPLAY1'),
    ]) {
      pi.platform = platform;
      screen.name = name;
      expect(remoteDisplayLabel(pi, 0), 'Display screen 1 (1280×720)');
      expect(screen.name, name);
      screen.name = 'T2755U';
      expect(remoteDisplayLabel(pi, 0), 'Display screen 1 (T2755U)');
    }
  });

  test('a screen geometry update retains the monitor name in the menu', () {
    final pi = gFFI.ffiModel.pi;
    pi.isSupportMultiUiSession = true;
    pi.displays.addAll([Display()..name = 'Studio', Display()..name = 'Desk']);
    addTearDown(() {
      pi.displays.clear();
      pi.isSupportMultiUiSession = false;
    });
    gFFI.ffiModel.handleSwitchDisplay({
      'display': '1',
      'x': '1280',
      'y': '0',
      'width': '1920',
      'height': '1080',
      'cursor_embedded': '0',
    }, gFFI.sessionId, id);
    expect(remoteDisplayLabel(pi, 1), 'Display screen 2 (Desk)');
  });
}
