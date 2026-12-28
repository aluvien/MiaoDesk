import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/login.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/widgets/desktop_account_dialog.dart';
import 'package:flutter_hbb/desktop/widgets/miaodesk_dialog.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart' hide isMacOS, isWindows;

class _Binding extends Fake implements RustdeskImpl {
  String hidePasswordLogin = '';
  String? authenticatedProvider;
  final replies = <Future<Map<String, dynamic>>>[];
  final writes = <String>[];

  @override
  String mainGetLoginDeviceInfo({dynamic hint}) => '{}';

  @override
  Future<String> mainGetMyId({dynamic hint}) async => 'local';

  @override
  Future<String> mainGetUuid({dynamic hint}) async => 'device';

  @override
  Future<void> mainSetLocalOption(
      {required String key, required String value, dynamic hint}) async {
    writes.add(key);
  }

  Future<String?>? loginOptionsResponse;

  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name.replaceAll('{', '').replaceAll('}', '');

  @override
  String mainGetBuildinOption({required String key, dynamic hint}) =>
      key == kOptionHideAccountPasswordLogin ? hidePasswordLogin : '';

  @override
  String mainGetLocalOption({required String key, dynamic hint}) =>
      key == kOptionEnableFlutterHttpOnRust ? 'Y' : '';

  @override
  String getLocalFlutterOption({required String k, dynamic hint}) => '';

  @override
  bool isDisableAb({dynamic hint}) => false;

  @override
  bool isDisableAccount({dynamic hint}) => false;

  @override
  bool isDisableGroupPanel({dynamic hint}) => false;

  @override
  Future<String> mainGetApiServer({dynamic hint}) async =>
      'https://example.com';

  @override
  Future<void> mainHttpRequest(
      {required String url,
      required String method,
      String? body,
      required String header,
      dynamic hint}) async {
    if (Uri.parse(url).path == '/api/login' && replies.isNotEmpty) return;
    expectSync(Uri.parse(url).path, '/api/login-options');
  }

  @override
  Future<String?> mainGetHttpStatus({required String url, dynamic hint}) async {
    if (Uri.parse(url).path == '/api/login') {
      return jsonEncode({
        'body': jsonEncode(await replies.removeAt(0)),
        'headers': {},
        'status_code': 200
      });
    }
    return await loginOptionsResponse ??
        jsonEncode(
            {'body': '["oidc/azure"]', 'headers': {}, 'status_code': 200});
  }

  @override
  Future<void> mainAccountAuth(
      {required String op, required bool rememberMe, dynamic hint}) async {
    authenticatedProvider = op;
  }

  @override
  Future<void> mainAccountAuthCancel({dynamic hint}) async {}

  @override
  Future<String> mainAccountAuthResult({dynamic hint}) async => '';
}

void main() {
  final binding = _Binding();
  final compact = !isWeb && (isMacOS || isWindows);

  setUpAll(() async {
    isTest = true;
    platformFFI.setBindingForTesting(binding);
    await initGlobalFFI();
  });

  Future<void> openLogin(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      navigatorKey: globalKey,
      home: const Scaffold(),
    ));
    loginDialog();
    addTearDown(gFFI.dialogManager.dismissAll);
    await tester.pumpAndSettle();
  }

  for (final option in ['', 'N', 'Y']) {
    testWidgets('account password visibility with option "$option"',
        (tester) async {
      binding.hidePasswordLogin = option;
      binding.authenticatedProvider = null;
      await openLogin(tester);
      final hidden = option == 'Y';
      expect(find.byType(TextField), hidden ? findsNothing : findsNWidgets(2));
      expect(
          find.widgetWithText(
              compact ? MiaoDesktopDialogButton : ElevatedButton, 'Login'),
          hidden ? findsNothing : findsOneWidget);
      expect(find.text('or'), hidden ? findsNothing : findsOneWidget);
      expect(find.text('Continue with Microsoft'), findsOneWidget);
      final submit = compact
          ? tester
              .widget<DesktopAccountDialog>(find.byType(DesktopAccountDialog))
              .onSubmit
          : tester
              .widget<CustomAlertDialog>(find.byType(CustomAlertDialog))
              .onSubmit;
      expect(submit, hidden ? isNull : isNotNull);
      await tester.tap(find.text('Continue with Microsoft'));
      await tester.pump();
      expect(binding.authenticatedProvider, 'azure');
      gFFI.dialogManager.dismissAll();
      await tester.pumpAndSettle();
    });
  }

  testWidgets('Enter confirms composition before moving to password', (tester) async {
    binding.hidePasswordLogin = '';
    await openLogin(tester);
    final fields = find.byType(TextField);
    await tester.showKeyboard(fields.first);
    tester.testTextInput.updateEditingValue(const TextEditingValue(
        text: 'demo', selection: TextSelection.collapsed(offset: 4),
        composing: TextRange(start: 0, end: 4)));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    tester.testTextInput.updateEditingValue(const TextEditingValue(
        text: 'demo', selection: TextSelection.collapsed(offset: 4)));
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(tester.widget<TextField>(fields.first).focusNode!.hasFocus, isTrue);
    expect(find.text('Password missed'), findsNothing);
    await tester.enterText(fields.first, 'demo');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(tester.widget<TextField>(fields.last).focusNode!.hasFocus, isTrue);
    expect(find.text('Password missed'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  }, skip: !compact);

  testWidgets('remote prompt ignores the IME commit but accepts the next Enter',
      (tester) async {
    var submissions = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: CustomAlertDialog(
      content: const TextField(autofocus: true),
      onSubmit: () => submissions++,
    ))));
    await tester.pumpAndSettle();
    await tester.showKeyboard(find.byType(TextField));
    tester.testTextInput.updateEditingValue(const TextEditingValue(
        text: 'code', selection: TextSelection.collapsed(offset: 4),
        composing: TextRange(start: 0, end: 4)));
    tester.testTextInput.updateEditingValue(const TextEditingValue(
        text: 'code', selection: TextSelection.collapsed(offset: 4)));
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
    expect(submissions, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(submissions, 1);
  }, skip: !compact);

  testWidgets('Desktop login keeps keyboard validation in the compact overlay',
      (tester) async {
    binding.hidePasswordLogin = '';
    await openLogin(tester);
    await tester.tap(find.byType(TextField).first);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Username missed'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'test');
    await tester.tap(find.widgetWithText(MiaoDesktopDialogButton, 'Login'));
    await tester.pumpAndSettle();
    expect(find.text('Username missed'), findsNothing);
    expect(find.text('Password missed'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField).last).obscureText,
        isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(MiaoDesktopDialog), findsNothing);
  }, skip: !compact);

  testWidgets(
      'Desktop verification and logout can be dismissed without submitting',
      (tester) async {
    await tester.pumpWidget(
        MaterialApp(navigatorKey: globalKey, home: const Scaffold()));
    addTearDown(gFFI.dialogManager.dismissAll);
    for (final email in [false, true]) {
      final result = verificationCodeDialog(null, null, email);
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(
          field.decoration?.hintText, email ? 'Verification code' : '2FA code');
      await tester.enterText(find.byType(TextField), '123');
      await tester.pump();
      final verify = find.widgetWithText(MiaoDesktopDialogButton, 'Verify');
      expect(tester.widget<MiaoDesktopDialogButton>(verify).onPressed, isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(await result, isNull);
    }
    logOutConfirmDialog();
    await tester.pumpAndSettle();
    expect(find.text('logout_tip'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(MiaoDesktopDialog), findsNothing);
  }, skip: !compact);

  testWidgets('Escape cancels Mac logout after focus moves', (tester) async {
    await tester.pumpWidget(MaterialApp(
        navigatorKey: globalKey,
        home: const Scaffold(body: TextField(autofocus: true))));
    addTearDown(gFFI.dialogManager.dismissAll);
    await tester.pumpAndSettle();
    logOutConfirmDialog();
    await tester.pumpAndSettle();
    expect(find.text('logout_tip'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(MiaoDesktopDialog), findsNothing);
  }, skip: !isMacOS);

  for (final cancelAt in ['password', 'verification', 'none']) {
    testWidgets('Desktop two-step login, cancel at $cancelAt', (tester) async {
      binding.hidePasswordLogin = '';
      binding.writes.clear();
      final reply = Completer<Map<String, dynamic>>();
      if (cancelAt != 'password') {
        binding.replies.add(Future.value({'type': 'email_check'}));
      }
      binding.replies.add(reply.future);
      addTearDown(binding.replies.clear);
      await openLogin(tester);
      final login = loginDialog();
      await tester.enterText(find.byType(TextField).first, 'demo');
      await tester.enterText(find.byType(TextField).last, 'example');
      await tester.tap(find.widgetWithText(MiaoDesktopDialogButton, 'Login'));
      await tester.pump();
      if (cancelAt != 'password') {
        await tester.pump(const Duration(milliseconds: 250));
        await tester.enterText(find.byType(TextField).last, '123456');
        await tester.pump();
        await tester
            .tap(find.widgetWithText(MiaoDesktopDialogButton, 'Verify'));
        await tester.pump();
      }
      expect(binding.replies, isEmpty);
      if (cancelAt != 'none') {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
      reply.complete({
        'type': 'access_token',
        'access_token': 'test-only',
        if (cancelAt != 'none') 'user': {'name': 'discarded'}
      });
      await tester.pumpAndSettle();
      if (cancelAt == 'none') {
        expect(await login, isTrue);
        expect(binding.writes, contains('access_token'));
      } else {
        expect(binding.writes, isNot(contains('access_token')));
        expect(binding.writes, isNot(contains('user_info')));
        if (cancelAt == 'verification') {
          expect(find.byType(DesktopAccountDialog), findsOneWidget);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
        }
        expect(await login, isFalse);
      }
      expect(find.byType(DesktopAccountDialog), findsNothing);
    }, skip: !compact);
  }

  testWidgets('OIDC-only login shows loading before an empty provider response',
      (tester) async {
    binding.hidePasswordLogin = 'Y';
    final response = Completer<String?>();
    binding.loginOptionsResponse = response.future;
    addTearDown(() async {
      binding.loginOptionsResponse = null;
      gFFI.dialogManager.dismissAll();
      await tester.pumpAndSettle();
    });
    await tester.pumpWidget(MaterialApp(
      navigatorKey: globalKey,
      home: const Scaffold(),
    ));
    loginDialog();
    final unavailable = find.text('username-login-disabled-oidc-unavailable');

    // Render the first frame before the zero-delay fetch timer runs.
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(unavailable, findsNothing);

    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(unavailable, findsNothing);

    response.complete(
        jsonEncode({'body': '[]', 'headers': {}, 'status_code': 200}));
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(unavailable, findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });
}
