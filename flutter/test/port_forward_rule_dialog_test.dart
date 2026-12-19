import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart' show isTest;
import 'package:flutter_hbb/desktop/pages/port_forward_page.dart';
import 'package:flutter_hbb/desktop/widgets/miaodesk_dialog.dart';
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

class _Labels extends Fake implements RustdeskImpl {
  final events = StreamController<EventToUI>();

  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;

  @override
  String mainGetPeerSync({required String id, dynamic hint}) =>
      '{"port_forwards":[[8001,"localhost",443]],"info":{"hostname":"QA host"}}';

  @override
  bool mainGetUseTextureRender({dynamic hint}) => false;

  @override
  bool mainHasGpuTextureRender({dynamic hint}) => false;

  @override
  String mainGetLocalOption({required String key, dynamic hint}) => '';

  @override
  String getLocalFlutterOption({required String k, dynamic hint}) => '';

  @override
  bool isDisableAb({dynamic hint}) => true;

  @override
  bool isDisableGroupPanel({dynamic hint}) => true;

  @override
  Future<int?> sessionGetTrackpadSpeed(
      {required UuidValue sessionId, dynamic hint}) async => null;

  @override
  Future<String?> sessionGetFlutterOption(
          {required UuidValue sessionId,
          required String k,
          dynamic hint}) async =>
      k == 'miaodesk-port-forward-name-8001' ? 'Web console' : null;

  @override
  String sessionAddSync({
    required UuidValue sessionId,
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
          {required UuidValue sessionId, required String id, dynamic hint}) =>
      events.stream;

  @override
  Future<void> sessionClose(
      {required UuidValue sessionId, dynamic hint}) async {}

  @override
  Future<void> sessionSendMouse(
      {required UuidValue sessionId, required String msg, dynamic hint}) async {}

  void emit(String status) {
    events.add(EventToUI.event(jsonEncode({
      'name': 'port_forward_status',
      'port': '8001',
      'status': status,
      'error': '',
    })));
  }
}

void main() {
  testWidgets('Local listener and authorized remote sessions stay separate',
      (tester) async {
    final wasTest = isTest;
    isTest = true;
    addTearDown(() => isTest = wasTest);
    final binding = _Labels();
    platformFFI.setBindingForTesting(binding);
    await tester.pumpWidget(MaterialApp(
      home: PortForwardPage(
        id: '700001',
        password: null,
        tabController:
            DesktopTabController(tabType: DesktopTabType.portForward),
        isRDP: false,
        isSharedPassword: false,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Web console'), findsOneWidget);
    expect(find.text('8001'), findsOneWidget);
    expect(find.text('443'), findsOneWidget);
    expect(find.textContaining('QA host · 700001'), findsOneWidget);
    binding.emit('listening');
    await tester.pumpAndSettle();
    expect(find.text('Listening locally'), findsOneWidget);
    expect(find.textContaining('Connects on demand'), findsOneWidget);
    binding.emit('remote_authorized');
    binding.emit('remote_authorized');
    await tester.pumpAndSettle();
    expect(find.textContaining('Remote session authorized'), findsOneWidget);
    binding.emit('stopped');
    binding.emit('remote_closed');
    await tester.pumpAndSettle();
    expect(find.text('Stopped'), findsOneWidget);
    expect(find.textContaining('Remote session authorized'), findsOneWidget);
    binding.emit('remote_closed');
    await tester.pumpAndSettle();
    expect(find.textContaining('Connects on demand'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await binding.events.close();
  });

  testWidgets('Rules require a name, unique local port and valid destination',
      (tester) async {
    platformFFI.setBindingForTesting(_Labels());
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PortForwardRuleDialog(
          portInUse: (port) => port == 8000,
          save: (_, __, ___, ____, _____) async {},
        ),
      ),
    ));
    final save = find.widgetWithText(MiaoDesktopDialogButton, 'Save');
    bool enabled() =>
        tester.widget<MiaoDesktopDialogButton>(save).onPressed != null;
    Future<void> enter(int index, String value) async {
      await tester.enterText(find.byType(TextFormField).at(index), value);
      await tester.pump();
    }

    expect(enabled(), isFalse);
    await enter(0, '    ');
    expect(find.text('Enter a rule name'), findsOneWidget);
    await enter(0, 'Test rule');
    await enter(1, '8000');
    expect(find.text('Local port already exists'), findsOneWidget);
    await enter(1, '8001');
    await enter(2, 'https://localhost:80');
    expect(find.text('Enter a hostname or IP address'), findsOneWidget);
    await enter(2, 'localhost');
    await enter(3, '65536');
    expect(find.text('Enter a port from 1 to 65535'), findsOneWidget);
    expect(enabled(), isFalse);
    await enter(3, '443');
    expect(enabled(), isTrue);
  });

  testWidgets('Saving uses a normalized IPv6 host and submits once',
      (tester) async {
    platformFFI.setBindingForTesting(_Labels());
    final saveCompletion = Completer<void>();
    var attempts = 0;
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final result = showMiaoDesktopDialog<void>(
      tester.element(find.byType(Scaffold)),
      builder: (_) => PortForwardRuleDialog(
        portInUse: (_) => false,
        save: (name, localPort, host, remotePort, enable) {
          attempts++;
          expect((name, localPort, host, remotePort, enable),
              ('QA rule', 8001, '[::1]', 443, true));
          return saveCompletion.future;
        },
      ),
    );
    await tester.pumpAndSettle();
    for (final (index, value) in [' QA rule ', '8001', '::1', '443'].indexed) {
      await tester.enterText(find.byType(TextFormField).at(index), value);
      await tester.pump();
    }
    await tester.tap(find.text('Save'));
    await tester.pump();
    final saving = find.widgetWithText(MiaoDesktopDialogButton, 'Saving…');
    expect(tester.widget<MiaoDesktopDialogButton>(saving).onPressed, isNull);
    await tester.tap(saving);
    expect(attempts, 1);
    saveCompletion.complete();
    await tester.pumpAndSettle();
    await result;
    expect(find.byType(PortForwardRuleDialog), findsNothing);
  });
}
