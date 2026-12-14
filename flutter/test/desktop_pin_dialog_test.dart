import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/dialog.dart';
import 'package:flutter_hbb/desktop/pages/desktop_setting_page.dart';
import 'package:flutter_hbb/desktop/widgets/miaodesk_dialog.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart' hide isMacOS, isWindows;
import 'package:get/get.dart';

class _Binding extends Fake implements RustdeskImpl {
  final writes = <String>[];
  int sessions = 0;
  bool stopped = false;
  @override
  String mainGetOptionSync({required String key, dynamic hint}) =>
      key == 'stop-service' && stopped ? 'Y' : '';
  bool allowRemoteChanges = false;
  @override
  Future<String> mainGetCommon({required String key, dynamic hint}) async =>
      allowRemoteChanges.toString();
  @override
  Future<String> mainGetConnectStatus({dynamic hint}) async =>
      '{"video_conn_count":$sessions}';
  @override
  Future<void> mainCheckMouseTime({dynamic hint}) async {}
  @override
  Future<double> mainGetMouseTime({dynamic hint}) async => 0;
  @override
  Future<List<String>> mainGetSocks({dynamic hint}) async => [];
  @override
  bool mainIsOptionFixed({required String key, dynamic hint}) => false;
  @override
  Future<String> mainTestIfValidServer(
          {required String server,
          required bool testWithProxy,
          dynamic hint}) async =>
      server == 'bad-address' ? 'Invalid address' : '';
  @override
  Future<void> mainSetSocks(
      {required String proxy,
      required String username,
      required String password,
      dynamic hint}) async {
    writes.add(proxy);
  }

  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;
  @override
  String mainGetLocalOption({required String key, dynamic hint}) => '';
  @override
  String getLocalFlutterOption({required String k, dynamic hint}) => '';
  @override
  String mainGetBuildinOption({required String key, dynamic hint}) => '';
  @override
  bool isDisableAb({dynamic hint}) => false;
  @override
  bool isDisableAccount({dynamic hint}) => false;
  @override
  bool isDisableGroupPanel({dynamic hint}) => false;
  @override
  int mainMaxEncryptLen({dynamic hint}) => 128;
  @override
  String mainSetUnlockPin({required String pin, dynamic hint}) {
    if (pin.isNotEmpty && pin.length < 4) return 'Too short';
    writes.add(pin);
    return '';
  }
}

void main() {
  if (!isMacOS && !isWindows) return;
  test('Network only reports no proxy after a successful status check', () {
    String label(AsyncSnapshot<bool> state) => desktopProxyStatusLabel(state);
    expect(label(const AsyncSnapshot<bool>.waiting()), 'Waiting');
    expect(
        label(const AsyncSnapshot<bool>.withError(ConnectionState.done, 'error')),
        'Operation failed');
    expect(label(const AsyncSnapshot.withData(ConnectionState.done, false)),
        'No proxy');
    expect(label(const AsyncSnapshot.withData(ConnectionState.done, true)),
        'Socks5/Http(s) Proxy');
  });

  final binding = _Binding();
  setUpAll(() async {
    isTest = true;
    platformFFI.setBindingForTesting(binding);
    await initGlobalFFI();
  });

  Future<void> open(WidgetTester tester) async {
    binding.writes.clear();
    await tester.pumpWidget(
        MaterialApp(navigatorKey: globalKey, home: const Scaffold()));
    addTearDown(gFFI.dialogManager.dismissAll);
  }

  testWidgets('Settings reflects service changes even when locked', (tester) async {
    final stopped = Get.put(RxBool(false), tag: 'stop-service');
    addTearDown(() {
      binding.stopped = false;
      Get.delete<RxBool>(tag: 'stop-service');
    });
    await tester.pumpWidget(MaterialApp(
        home: DesktopSettingsGuard(
            onClose: () {},
            child: Obx(() => desktopAssistanceSwitch(
                !stopped.value, (_) {}, locked: true)))));
    for (final value in [true, false]) {
      binding.stopped = value;
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      final toggle = tester.widget<CupertinoSwitch>(find.byType(CupertinoSwitch));
      expect(toggle.value, !value);
      expect(toggle.onChanged, isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Settings protects open editors and unlocks after disconnect',
      (tester) async {
    binding.writes.clear();
    var closes = 0;
    await tester.pumpWidget(MaterialApp(
      navigatorKey: globalKey,
      builder: (_, child) =>
          DesktopSettingsGuard(child: child!, onClose: () => closes++),
      home: const Scaffold(),
    ));
    addTearDown(gFFI.dialogManager.dismissAll);
    final dialog = changeSocks5Proxy();
    await tester.pumpAndSettle();
    expect(find.byType(MiaoDesktopDialog), findsOneWidget);
    final server = find.byType(TextField).first;
    await tester.enterText(server, 'bad-address');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Invalid address'), findsOneWidget);
    await tester.enterText(server, 'localhost:1080');
    binding.sessions = 1;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Security lock'), findsOneWidget);
    if (isWindows) {
      await tester.tap(find.byIcon(Icons.close));
      expect(closes, 1);
    }
    await tester.tap(find.text('Save'), warnIfMissed: false);
    await tester.pump();
    expect(binding.writes, isEmpty);
    binding.allowRemoteChanges = true;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Security lock'), findsNothing);
    binding.allowRemoteChanges = false;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Security lock'), findsOneWidget);
    binding.sessions = 0;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('Security lock'), findsNothing);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await dialog;
    expect(binding.writes, ['localhost:1080']);
    expect(find.byType(MiaoDesktopDialog), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Settings unlock rejects a wrong PIN and respects Escape',
      (tester) async {
    await open(tester);
    var unlocked = 0;
    void show() => checkUnlockPinDialog('4567', () => unlocked++);
    show();
    await tester.pumpAndSettle();
    expect(find.byType(MiaoDesktopDialog), findsOneWidget);
    await tester.enterText(find.byType(TextField), '1234');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Wrong PIN'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(MiaoDesktopDialog), findsNothing);
    expect(unlocked, 0);
    show();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '4567');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(unlocked, 1);
    expect(find.byType(MiaoDesktopDialog), findsNothing);
  });

  testWidgets(
      'PIN editor keeps the current PIN hidden and honors service errors',
      (tester) async {
    await open(tester);
    var saved = 0;
    changeUnlockPinDialog('4567', () => saved++);
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(2));
    for (final field in tester.widgetList<TextField>(fields)) {
      expect(field.obscureText, isTrue);
      expect(field.controller!.text, isEmpty);
    }
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(binding.writes, isEmpty);
    await tester.enterText(fields.first, '9517');
    await tester.enterText(fields.last, '9157');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('The confirmation is not identical.'), findsOneWidget);
    expect(binding.writes, isEmpty);
    for (final value in ['12', '9517']) {
      await tester.enterText(fields.first, value);
      await tester.enterText(fields.last, value);
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      if (value == '12') expect(find.text('Too short'), findsOneWidget);
    }
    expect(binding.writes, ['9517']);
    expect(saved, 1);
    expect(fields, findsNothing);
  });

  testWidgets('Removing the PIN requires a separate confirmation',
      (tester) async {
    await open(tester);
    var saved = 0;
    changeUnlockPinDialog('4567', () => saved++);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(saved, 0);
    expect(binding.writes, isEmpty);
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm Delete'));
    await tester.pumpAndSettle();
    expect(saved, 1);
    expect(binding.writes, ['']);
  });
}
