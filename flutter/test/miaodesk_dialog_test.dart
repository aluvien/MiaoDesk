import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common/miaodesk_release.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  setUp(() {
    PackageInfo.setMockInitialValues(
        appName: 'MiaoDesk',
        packageName: 'me.aluvien.miaodesk',
        version: '0.0.1',
        buildNumber: '4',
        buildSignature: '');
  });

  testWidgets('desktop update shows the current build and Enter closes it',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final context = tester.element(find.byType(Scaffold));
    final dialog = http.runWithClient(
      () => checkMiaoDeskUpdate(context),
      () => MockClient((_) async => http.Response(
          '{"draft":false,"prerelease":false,"tag_name":"v0.0.1-build.4"}',
          200)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Up to date'), findsOneWidget);
    expect(find.text('Current version 0.0.1 (4)'), findsOneWidget);
    expect(find.text('MiaoDesk is up to date.'), findsNothing);
    expect(tester.getSize(find.widgetWithText(TextButton, 'Close')).height,
        lessThanOrEqualTo(28));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Up to date'), findsNothing);
    await dialog;
  });

  testWidgets('only a manual failed update check prompts for a retry',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final context = tester.element(find.byType(Scaffold));
    Future<void> check({bool automatic = false}) => http.runWithClient(
          () => checkMiaoDeskUpdate(context, automatic: automatic),
          () => MockClient((_) async => http.Response('', 503)),
        );
    await check(automatic: true);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    final dialog = check();
    await tester.pumpAndSettle();
    expect(find.text('Unable to check for updates'), findsOneWidget);
    expect(find.text('View on GitHub').hitTestable(), findsOneWidget);
    expect(find.text('Retry').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await dialog;
  });

  testWidgets('Feedback offers the issue link when no browser is available',
      (tester) async {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => false);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final dialog = openMiaoDeskFeedback(tester.element(find.byType(Scaffold)));
    await tester.pumpAndSettle();
    expect(find.text('Unable to open link'), findsOneWidget);
    expect(tester.widget<SelectableText>(find.byType(SelectableText)).data,
        'https://github.com/aluvien/MiaoDesk/issues');
    expect(find.text('Copy link').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await dialog;
  });

  testWidgets('desktop About keeps its actions visible in a small window',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(340, 240);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final dialog = showMiaoDeskAbout(tester.element(find.byType(Scaffold)));
    await tester.pumpAndSettle();
    expect(find.text('0.0.1 (4)'), findsOneWidget);
    expect(find.text('Check for updates').hitTestable(), findsOneWidget);
    expect(find.text('Close').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('MiaoDesk'), findsNothing);
    await dialog;
  });
}
