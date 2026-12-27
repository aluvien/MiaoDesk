import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/desktop/pages/mac_device_tools.dart';

void main() {
  testWidgets('sorting saves only a changed order and cancel discards it', (tester) async {
    List<String>? result;
    const order = ['file_transfer', 'view_only', 'terminal', 'port_forward', 'restart', 'shutdown'];
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(
      onPressed: () async { result = await showMacDeviceTools(context, order: order,
          enabled: order, zh: true, label: (key) => key, onTool: (_) {}); },
      child: const Text('open'),
    ))));
    await tester.tap(find.text('open')); await tester.pumpAndSettle();
    await tester.tap(find.text('调整顺序')); await tester.pumpAndSettle();
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, '保存')).onPressed, isNull);
    await tester.drag(find.byIcon(Icons.drag_indicator).first, const Offset(0, 140));
    await tester.pumpAndSettle();
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, '保存')).onPressed, isNotNull);
    await tester.tap(find.text('取消')); await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.text('关闭'), findsOneWidget);
    expect(find.byIcon(Icons.drag_indicator), findsNothing);
    expect(tester.getTopLeft(find.text('file_transfer')).dy,
        lessThan(tester.getTopLeft(find.text('view_only')).dy));
    await tester.tap(find.text('调整顺序')); await tester.pumpAndSettle();
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, '保存')).onPressed, isNull);
    await tester.drag(find.byIcon(Icons.drag_indicator).first, const Offset(0, 140));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存')); await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result, isNot(order));
    expect(result!.toSet(), order.toSet());
  });

  testWidgets('disabled tools do not run and enabled tool runs after closing', (tester) async {
    String? selected;
    var dialogVisibleAtCallback = true;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(
      onPressed: () => showMacDeviceTools(context, order: ['file_transfer', 'terminal'],
          enabled: ['terminal'], zh: false, label: (key) => key, onTool: (key) {
            selected = key;
            dialogVisibleAtCallback = find.byType(Dialog).evaluate().isNotEmpty;
          }),
      child: const Text('open'),
    ))));
    await tester.tap(find.text('open')); await tester.pumpAndSettle();
    await tester.tap(find.text('file_transfer')); await tester.pumpAndSettle();
    expect(selected, isNull);
    await tester.tap(find.text('terminal')); await tester.pumpAndSettle();
    expect(selected, 'terminal');
    expect(dialogVisibleAtCallback, isFalse);
  });
}
