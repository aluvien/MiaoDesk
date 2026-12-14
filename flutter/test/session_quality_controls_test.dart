import 'dart:ui' show SemanticsFlag;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show MaterialApp, Scaffold;
import 'package:flutter_hbb/common.dart' show SessionID;
import 'package:flutter_hbb/generated_bridge.dart' show RustdeskImpl;
import 'package:flutter_hbb/mobile/pages/remote_page.dart'
    show mobileFrameRates, restoreMobileCustomFps;
import 'package:flutter_hbb/mobile/widgets/session_quality_controls.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

class _Translations extends Fake implements RustdeskImpl {
  String? savedRate;
  final rates = <int>[];

  @override
  Future<String?> sessionGetOption(
          {required SessionID sessionId,
          required String arg,
          dynamic hint}) async =>
      arg == 'custom-fps' ? savedRate : null;

  @override
  Future<void> sessionSetCustomFps(
      {required SessionID sessionId, required int fps, dynamic hint}) async {
    rates.add(fps);
  }

  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;
}

void main() {
  final quality = <int>[];
  final fps = <int>[];
  setUp(() {
    platformFFI.setBindingForTesting(_Translations());
    quality.clear();
    fps.clear();
  });

  testWidgets('restricted relay explains disabled FPS and drops a stale selection',
      (tester) async {
    Widget rates(String? reason) => MaterialApp(
          home: Scaffold(body: mobileFrameRates(90, reason, fps.add)),
        );
    await tester.pumpWidget(rates(null));
    final ninety = find.text('90 FPS');
    bool selected() =>
        tester.getSemantics(ninety).hasFlag(SemanticsFlag.isSelected);
    expect(selected(), isTrue);
    await tester.pumpWidget(rates('Relay Connection'));
    expect(selected(), isFalse);
    await tester.tap(ninety);
    await tester.pumpAndSettle();
    expect(find.text('Relay Connection · Not available'), findsOneWidget);
    expect(fps, isEmpty);
    await tester.pumpWidget(rates(null));
    await tester.tap(find.text('144 FPS'));
    await tester.pumpAndSettle();
    expect(find.text('Not available in this version'), findsOneWidget);
    expect(fps, isEmpty);
    await tester.tap(find.text('60 FPS'));
    expect(fps, [60]);
  });

  test('returning from a preset restores the saved rate on both ends',
      () async {
    final session = const Uuid().v4obj();
    final binding = _Translations();
    platformFFI.setBindingForTesting(binding);
    for (final rate in ['60', '95', '144', null]) {
      binding.savedRate = rate;
      final displayed = await restoreMobileCustomFps(session);
      expect(displayed, binding.rates.last);
    }
    expect(binding.rates, [60, 95, 30, 30]);
  });

  Widget panel(double value, {bool allowed = true}) => CupertinoApp(
        home: Center(
          child: SizedBox(
            width: 270,
            child: SessionQualityControls(
              initialQuality: value,
              initialFps: 60,
              allowMoreQuality: allowed,
              allowFps: allowed,
              onQualityChanged: quality.add,
              onFpsChanged: fps.add,
            ),
          ),
        ),
      );

  testWidgets('drag previews locally and commits once on release',
      (tester) async {
    await tester.pumpWidget(panel(50));
    final sliders = find.byType(CupertinoSlider);
    final drag = await tester.startGesture(tester.getCenter(sliders.first));
    await drag.moveBy(const Offset(30, 0));
    await drag.moveBy(const Offset(250, 0));
    await tester.pump();
    expect(find.textContaining('Image Quality'), findsOneWidget);
    expect(find.textContaining('Bitrate'), findsNothing);
    expect(find.textContaining('100%'), findsOneWidget);
    expect(quality, isEmpty);
    await drag.up();
    expect(quality, [100]);
    await tester.drag(sliders.last, const Offset(300, 0));
    expect(fps, [120]);
  });

  testWidgets('accessible adjustments announce and commit the displayed units',
      (tester) async {
    await tester.pumpWidget(panel(50));
    final sliders = find.byType(CupertinoSlider);
    expect(tester.getSemantics(sliders.first).value, '50%');
    expect(tester.getSemantics(sliders.last).value, '60');
    tester.semantics.increase(find.semantics.byLabel('Image Quality'));
    tester.semantics.decrease(find.semantics.byLabel('FPS'));
    await tester.pumpAndSettle();
    expect(quality, [55]);
    expect(fps, [55]);
    expect(tester.getSemantics(sliders.first).value, '55%');
    expect(tester.getSemantics(sliders.last).value, '55');
  });

  testWidgets('turning off More commits the reduced maximum', (tester) async {
    await tester.pumpWidget(panel(500));
    await tester.tap(find.byType(CupertinoSwitch));
    await tester.pumpAndSettle();
    expect(find.textContaining('100%'), findsOneWidget);
    expect(quality, [100]);
    await tester.pumpWidget(panel(500, allowed: false));
    expect(find.byType(CupertinoSwitch), findsNothing);
    expect(find.byType(CupertinoSlider), findsOneWidget);
    expect(find.textContaining('50%'), findsOneWidget);
    expect(quality, [100]);
  });
}
