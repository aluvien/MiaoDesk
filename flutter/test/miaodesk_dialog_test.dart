import 'dart:async';
import 'dart:convert';
import 'dart:io';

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

  testWidgets('desktop update indicator checks in the background and honors opt-out',
      (tester) async {
    var enabled = false;
    var requests = 0;
    final arch = Platform.version.contains('macos_x64') ? 'x64' : 'arm64';
    final name = 'MiaoDesk-macOS-$arch.dmg';
    const tag = 'v0.0.1-build.12';
    final icon = find.byIcon(Icons.arrow_circle_up_outlined);
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(
          body: MiaoUpdateIndicator(enabled: () => enabled))));
      await tester.pumpAndSettle();
      expect(requests, 0);
      expect(icon, findsNothing);
      enabled = true;
      await tester.pump(const Duration(hours: 4));
      await tester.pumpAndSettle();
      expect(icon, findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      await tester.pump(const Duration(hours: 4));
      await tester.pumpAndSettle();
      expect(icon, findsNothing);
      expect(requests, 2);
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => MockClient((_) async => http.Response(jsonEncode({
        'draft': false, 'prerelease': false,
        'tag_name': ++requests == 1 ? tag : 'v0.0.1-build.4',
        'assets': [{'name':name, 'state':'uploaded', 'size':123,
          'browser_download_url':'https://github.com/aluvien/MiaoDesk/releases/download/$tag/$name',
          'digest':'sha256:${'a' * 64}'}],
      }), 200)));
  }, skip: !Platform.isMacOS);

  testWidgets('manual check synchronizes the Mac update indicator', (tester) async {
    final indicator = GlobalKey<MiaoUpdateIndicatorState>();
    String? menuLabel;
    var requests = 0;
    final arch = Platform.version.contains('macos_x64') ? 'x64' : 'arm64';
    final name = 'MiaoDesk-macOS-$arch.dmg';
    const tag = 'v0.0.1-build.12';
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Column(children: [
        MiaoUpdateIndicator(key: indicator, enabled: () => true, onAvailable: (label) => menuLabel = label),
        Builder(builder: (context) => TextButton(
            onPressed: () => checkMiaoDeskUpdate(context,
                onChecked: (release) => indicator.currentState?.applyCheck(release)),
            child: const Text('Check'))),
      ]))));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.arrow_circle_up_outlined), findsOneWidget);
      expect(menuLabel, isNotNull);
      await tester.tap(find.text('Check'));
      await tester.pumpAndSettle();
      expect(find.text('Up to date'), findsOneWidget);
      expect(menuLabel, isNull);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.arrow_circle_up_outlined), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => MockClient((_) async => http.Response(jsonEncode({
      'draft': false, 'prerelease': false,
      'tag_name': ++requests == 1 ? tag : 'v0.0.1-build.4',
      'assets': [{'name': name, 'state': 'uploaded', 'size': 123,
        'browser_download_url': 'https://github.com/aluvien/MiaoDesk/releases/download/$tag/$name',
        'digest': 'sha256:${'a' * 64}'}],
    }), 200)));
  }, skip: !Platform.isMacOS);

  testWidgets('failed or closed manual checks leave update state unchanged', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final context = tester.element(find.byType(Scaffold));
    var notifications = 0;
    final pending = Completer<http.Response>();
    await http.runWithClient(() async {
      final cancelled = checkMiaoDeskUpdate(context,
          onChecked: (_) => notifications++);
      await tester.pump();
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      pending.complete(http.Response(
          '{"draft":false,"prerelease":false,"tag_name":"v0.0.1-build.4"}', 200));
      await tester.pumpAndSettle();
      await cancelled;
      expect(notifications, 0);
    }, () => MockClient((_) => pending.future));
    await http.runWithClient(() async {
      final failed = checkMiaoDeskUpdate(context,
          onChecked: (_) => notifications++);
      await tester.pumpAndSettle();
      expect(find.text('Unable to check for updates'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await failed;
      expect(notifications, 0);
    }, () => MockClient((_) async => http.Response('', 503)));
  }, skip: !Platform.isMacOS);

  testWidgets('manual download opens the matching Mac installer',
      (tester) async {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    String? opened;
    messenger.setMockMethodCallHandler(channel, (call) async {
      opened = call.arguments['url'];
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final arch = Platform.version.contains('macos_x64') ? 'x64' : 'arm64';
    final name = 'MiaoDesk-macOS-$arch.dmg';
    const tag = 'v0.0.1-build.12';
    final url =
        'https://github.com/aluvien/MiaoDesk/releases/download/$tag/$name';
    final data = jsonEncode({
      'tag_name': tag,
      'draft': false,
      'prerelease': false,
      'assets': [
        {
          'name': name,
          'state': 'uploaded',
          'size': 123,
          'browser_download_url': url,
          'digest': 'sha256:${'a' * 64}'
        }
      ]
    });
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final dialog = http.runWithClient(
      () => checkMiaoDeskUpdate(tester.element(find.byType(Scaffold))),
      () => MockClient((_) async => http.Response(data, 200)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual download'));
    await tester.pumpAndSettle();
    expect(opened, url);
    await dialog;
  }, skip: !Platform.isMacOS);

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
