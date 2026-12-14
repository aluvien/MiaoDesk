import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/widgets/session_segments.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'Remote quality options show unavailable rates without sending them',
      (tester) async {
    final selected = <int>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: SizedBox(
            width: 284,
            child: SessionSegments(
              labels: const ['自动', '高清', '超清', '原画'],
              captions: const ['', '8M', '14M', '30M'],
              selected: 0,
              disabled: const {1, 2, 3},
              unavailable: '当前版本暂不支持',
              onSelected: selected.add,
            ),
          ),
        ),
      ),
    ));

    for (final label in ['8M', '14M', '30M']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.text('当前版本暂不支持'), findsOneWidget);
    }
    expect(selected, isEmpty);
    await tester.longPress(find.text('超清'));
    await tester.pumpAndSettle();
    expect(find.text('当前版本暂不支持'), findsOneWidget);
    await tester.tap(find.text('自动'));
    await tester.pumpAndSettle();
    expect(selected, [0]);
    expect(tester.takeException(), isNull);
  });
}
