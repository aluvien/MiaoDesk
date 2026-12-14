import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart' show gFFI, initGlobalFFI, isTest, MyTheme;
import 'package:flutter_hbb/desktop/pages/desktop_setting_page.dart';
import 'package:flutter_hbb/desktop/widgets/custom_verification_code.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Labels extends Fake implements RustdeskImpl {
  final localPassword = Completer<String>();
  final options = <String, String>{};
  final writes = <String>[];
  bool available = true, saveOk = true;
  bool restricted = false, methodFixed = true;

  @override
  bool mainIsInstalled({dynamic hint}) => false;
  @override
  bool mainHasValid2FaSync({dynamic hint}) => false;
  @override
  bool mainHasValidBotSync({dynamic hint}) => false;
  @override
  bool mainIsShareRdp({dynamic hint}) => false;
  @override
  String mainSupportedPrivacyModeImpls({dynamic hint}) => '[]';
  @override
  Future<String> mainGetConnectStatus({dynamic hint}) async =>
      '{"video_conn_count":1}';

  @override
  String mainGetLocalOption({required String key, dynamic hint}) =>
      key == 'lang' ? options['lang'] ?? 'en' : '';
  @override
  String getLocalFlutterOption({required String k, dynamic hint}) => '';
  @override
  bool isDisableAb({dynamic hint}) => false;
  @override
  bool isDisableGroupPanel({dynamic hint}) => false;
  @override
  bool isCustomClient({dynamic hint}) => false;
  @override
  bool mainIsOptionFixed({required String key, dynamic hint}) =>
      methodFixed && key == 'verification-method';
  @override
  Future<String> mainGetOption({required String key, dynamic hint}) async =>
      options[key] ?? '';
  @override
  Future<String> mainGetTemporaryPassword({dynamic hint}) async => '';
  @override
  Future<void> mainSetOption(
      {required String key, required String value, dynamic hint}) async {
    options[key] = value;
  }

  @override
  Future<bool> mainSetPermanentPasswordWithResult(
      {required String password, dynamic hint}) async {
    writes.add(password);
    return saveOk;
  }

  @override
  bool isOutgoingOnly({dynamic hint}) => false;
  @override
  bool isIncomingOnly({dynamic hint}) => false;
  @override
  bool isDisableSettings({dynamic hint}) => false;
  @override
  bool isDisableAccount({dynamic hint}) => false;
  @override
  String mainGetBuildinOption({required String key, dynamic hint}) => '';
  @override
  String mainGetOptionSync({required String key, dynamic hint}) =>
      options[key] ?? '';
  @override
  int mainMaxEncryptLen({dynamic hint}) => 128;
  @override
  Future<String> mainGetCommon({required String key, dynamic hint}) async {
    if (key == 'is-remote-modify-enabled-by-control-permissions') {
      return (!restricted).toString();
    }
    if (key == 'local-permanent-password-set') return localPassword.future;
    return (key != 'permanent-password-set' || available).toString();
  }

  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;
}

void main() {
  Future<void> open(WidgetTester tester, Future<bool> Function(String) save,
      {bool local = false, ThemeData? theme, String language = 'en'}) async {
    platformFFI.setBindingForTesting(_Labels()..options['lang'] = language);
    await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => showDialog<bool>(
                        context: context,
                        builder: (_) => CustomVerificationCodeDialog(
                            maxLength: 128,
                            localPasswordSet: local,
                            presetPassword: false,
                            save: save)),
                    child: const Text('Edit'))))));
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
  }

  test('Assistance summary distinguishes manual approval for each code type', () {
    for (final (method, codeOnly, either) in [
      ('use-temporary-password', 'Use a temporary code only', 'Temporary code or approval'),
      ('use-permanent-password', 'Use a custom code only', 'Custom code or approval'),
      ('', 'Temporary or custom code', 'Either code or approval'),
    ]) {
      expect(desktopVerificationLabel('click', method), 'Accept via click');
      expect(desktopVerificationLabel('password', method), codeOnly);
      expect(desktopVerificationLabel('', method), either);
      expect(desktopVerificationLabel('password-click', method), either);
    }
  });

  testWidgets('Disabled verification methods explain manual approval or policy',
      (tester) async {
    final binding = _Labels();
    platformFFI.setBindingForTesting(binding);
    for (final fixed in [false, true]) {
      binding.methodFixed = fixed;
      binding.options['approve-mode'] = fixed ? 'password' : 'click';
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: DesktopVerificationMenu(
                  key: ValueKey(fixed), child: const Text('Menu')))));
      await tester.tap(find.text('Menu'));
      await tester.pumpAndSettle();
      expect(find.byTooltip(fixed ? 'Settings · Read-only' : 'Accept via click · Read-only'),
          findsNWidgets(3));
      await tester.tapAt(const Offset(790, 590));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Password-only approval requires a usable custom code',
      (tester) async {
    final binding = _Labels()..available = false;
    binding.localPassword.complete('false');
    binding.options['approve-mode'] = 'click';
    binding.options['verification-method'] = 'use-permanent-password';
    platformFFI.setBindingForTesting(binding);
    isTest = true;
    addTearDown(() => isTest = false);
    await initGlobalFFI();
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: DesktopVerificationMenu(
                unlocked: true, child: Text('Menu')))));
    Future<void> selectPassword() async {
      await tester.tap(find.text('Menu'));
      await tester.pumpAndSettle();
      if (isMacOS || isWindows) {
        expect(find.text('Accept via click'), findsOneWidget);
      }
      await tester.tap(find.text('Accept sessions via password'));
      await tester.pumpAndSettle();
    }

    await selectPassword();
    expect(binding.options['approve-mode'], 'click');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(binding.options['approve-mode'], 'click');
    await selectPassword();
    await tester.enterText(find.byType(TextField).first, 'Password1');
    await tester.pump();
    await tester.enterText(find.byType(TextField).last, 'Password1');
    binding.saveOk = false;
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(binding.options['approve-mode'], 'click');
    binding.saveOk = true;
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(binding.options['approve-mode'], 'password');

    binding.options['approve-mode'] = 'click';
    binding.available = true;
    await selectPassword();
    expect(find.byType(CustomVerificationCodeDialog), findsNothing);
    expect(binding.options['approve-mode'], 'password');
  });

  testWidgets('Advanced approval checks access when selecting an open menu',
      (tester) async {
    final binding = _Labels()..options['approve-mode'] = 'password';
    platformFFI.setBindingForTesting(binding);
    isTest = true;
    addTearDown(() => isTest = false);
    await initGlobalFFI();
    await gFFI.serverModel.updatePasswordModel();
    await tester.pumpWidget(MaterialApp(
        theme: MyTheme.lightTheme,
        // Ahem gives the English labels a full em per letter.
        home: MediaQuery.withClampedTextScaling(
            maxScaleFactor: .55,
            child: DesktopSettingPage(initialTabkey: SettingsTabKey.safety))));
    await tester.pumpAndSettle();
    final mode = find.text('Accept sessions via password');
    await tester.ensureVisible(mode);
    await tester.pumpAndSettle();
    for (final restricted in [true, false]) {
      await tester.tap(mode);
      await tester.pumpAndSettle();
      binding.restricted = restricted;
      final click = find.text('Accept via click');
      await tester.tap(click.last);
      await tester.pumpAndSettle();
      expect(binding.options['approve-mode'], restricted ? 'password' : 'click');
      expect(restricted ? mode : click, findsOneWidget);
    }
  }, skip: !isMacOS && !isWindows);

  testWidgets('Presetting an inactive code keeps the current approval method',
      (tester) async {
    final binding = _Labels()..localPassword.complete('false');
    platformFFI.setBindingForTesting(binding);
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    for (final click in [false, true]) {
      final original = {
        'approve-mode': click ? 'click' : 'password',
        'verification-method':
            click ? 'use-permanent-password' : 'use-temporary-password',
      };
      binding.options.addAll(original);
      editDesktopVerificationCode(tester.element(find.byType(Scaffold)),
          unlocked: true);
      await tester.pumpAndSettle();
      final method = click ? 'Accept via click' : 'Use a temporary code only';
      expect(find.text('Verification method · $method'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Password1');
      await tester.pump();
      await tester.enterText(find.byType(TextField).last, 'Password1');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.byType(CustomVerificationCodeDialog), findsNothing);
      expect(binding.options, original);
    }
    expect(binding.writes, ['Password1', 'Password1']);
  });

  testWidgets('Repeated edits open one dialog and cancellation allows retry',
      (tester) async {
    final binding = _Labels();
    platformFFI.setBindingForTesting(binding);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () =>
                        editDesktopVerificationCode(context, unlocked: true),
                    child: const Text('Edit'))))));
    await tester.tap(find.text('Edit'));
    await tester.tap(find.text('Edit'));
    binding.localPassword.complete('true');
    await tester.pumpAndSettle();
    expect(find.byType(CustomVerificationCodeDialog), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(CustomVerificationCodeDialog), findsNothing);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.byType(CustomVerificationCodeDialog), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets(
      'Compact code editor checks strength, confirmation and service result',
      (tester) async {
    final writes = <String>[];
    await open(tester, (value) async {
      writes.add(value);
      return writes.length == 2;
    });
    final fields = find.byType(TextField);
    expect(find.text('Set custom verification code'), findsOneWidget);
    final inputs = find.byType(EditableText);
    expect(tester.getSemantics(inputs.first).label, 'Verification code');
    final panel = find
        .descendant(of: find.byType(Dialog), matching: find.byType(Material))
        .first;
    expect(tester.getSize(panel).width, 392);
    expect(tester.getCenter(panel), tester.getCenter(find.byType(Scaffold)));
    expect(fields, findsOneWidget);
    expect(find.text('Remove'), findsNothing);
    for (final invalid in ['A1bcdef', 'abcdefg1', 'ABCDEFG1', 'Abcdefgh']) {
      await tester.enterText(fields.first, invalid);
      await tester.pump();
      expect(fields, findsOneWidget);
      await tester.tap(find.text('Save'));
      expect(writes, isEmpty);
    }
    const code = 'LongPasswordExample4';
    await tester.enterText(fields.first, code);
    await tester.pump();
    expect(fields, findsNWidgets(2));
    expect(tester.getSemantics(inputs.last).label, 'Confirmation');
    await tester.enterText(fields.last, 'Long');
    await tester.pumpAndSettle();
    expect(tester.getSemantics(inputs.last).label, 'Confirmation');
    expect(find.text('The confirmation is not identical.'), findsNothing);
    await tester.tap(find.text('Save'));
    expect(writes, isEmpty);
    await tester.enterText(fields.last, 'different');
    await tester.pump();
    await tester.tap(find.text('Save'));
    expect(writes, isEmpty);
    expect(find.text('The confirmation is not identical.'), findsOneWidget);
    await tester.enterText(fields.last, code);
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Operation failed'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(writes, [code, code]);
    expect(fields, findsNothing);
  });

  testWidgets('Verification rules stay legible before and after matching',
      (tester) async {
    await open(tester, (_) async => true);
    for (final value in ['', 'Valid123']) {
      await tester.enterText(find.byType(TextField).first, value);
      await tester.pump();
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    }
  });

  testWidgets('Compact password borders keep their height while typing',
      (tester) async {
    await open(tester, (_) async => true,
        local: true, theme: ThemeData(visualDensity: VisualDensity.compact));
    final fields = find.byType(EditableText);
    double borderHeight(Finder field) =>
        InputDecorator.containerOf(tester.element(field))!.size.height;
    final initial = borderHeight(fields.first);
    expect(initial, 22);
    await tester.enterText(fields.first, 'Valid123');
    await tester.pumpAndSettle();
    expect(borderHeight(fields.first), initial);
    expect(borderHeight(fields.last), initial);
  });

  for (final approval in ['password', '']) {
    testWidgets('Warn when removing the only code (approval: $approval)',
        (tester) async {
      final binding = _Labels();
      binding.localPassword.complete('true');
      binding.options['approve-mode'] = approval;
      binding.options['verification-method'] = 'use-permanent-password';
      platformFFI.setBindingForTesting(binding);
      await tester.pumpWidget(MaterialApp(
          home: Builder(
              builder: (context) => TextButton(
                  onPressed: () =>
                      editDesktopVerificationCode(context, unlocked: true),
                  child: const Text('Edit')))));
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(find.text('Delete the custom verification code?'), findsOneWidget);
      expect(find.textContaining('preset password'), findsOneWidget);
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      expect(binding.writes, isEmpty);
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm Delete'));
      await tester.pumpAndSettle();
      expect(binding.writes, ['']);
      expect(find.byType(CustomVerificationCodeDialog), findsNothing);
    });
  }

  testWidgets('Chinese edit and removal prompts name the custom code',
      (tester) async {
    await open(tester, (_) async => false, local: true, language: 'zh-cn');
    expect(find.text('已设置自定义验证码（已隐藏）'), findsOneWidget);
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('确定要删除自定义验证码吗？'), findsOneWidget);
  });

  testWidgets('Only confirming removal clears a hidden local password',
      (tester) async {
    final writes = <String>[];
    await open(tester, (value) async {
      writes.add(value);
      return true;
    }, local: true);
    expect(find.text('Custom verification code is set (hidden).'),
        findsOneWidget);
    expect(tester.getSemantics(find.byType(EditableText)).label,
        contains('Verification code'));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Delete the custom verification code?'), findsOneWidget);
    expect(writes, isEmpty);
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm Delete'));
    await tester.pumpAndSettle();
    expect(writes, ['']);
    expect(find.byType(CustomVerificationCodeDialog), findsNothing);
  });

  testWidgets('Next stays in the first field until the code is valid',
      (tester) async {
    final writes = <String>[];
    await open(tester, (value) async {
      writes.add(value);
      return true;
    }, local: true);
    final fields = find.byType(EditableText);
    await tester.enterText(fields.first, 'short');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();
    expect(
        tester.widget<EditableText>(fields.first).focusNode.hasFocus, isTrue);
    expect(writes, isEmpty);
    const code = 'Valid123';
    await tester.enterText(fields.first, code);
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();
    expect(tester.widget<EditableText>(fields.last).focusNode.hasFocus, isTrue);
  });

  testWidgets('Done checks the current confirmation even before the next frame',
      (tester) async {
    final writes = <String>[];
    await open(tester, (value) async {
      writes.add(value);
      return true;
    });
    const code = 'Valid123';
    final fields = find.byType(TextField);
    await tester.enterText(fields.first, code);
    await tester.pump();
    await tester.enterText(fields.last, code);
    await tester.pump();
    tester.testTextInput.enterText('different');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    expect(find.text('The confirmation is not identical.'), findsOneWidget);
    await tester.showKeyboard(fields.last);
    tester.testTextInput.enterText(code);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(writes, [code]);
    expect(find.byType(CustomVerificationCodeDialog), findsNothing);
  });
}
