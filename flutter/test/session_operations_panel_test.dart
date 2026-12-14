import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/widgets/session_operations_panel.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'Operations leaves half the landscape screen visible and uses '
      'the full portrait width', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const sheet = Key('sheet');
    tester.view.physicalSize = const Size(900, 400);
    await tester.pumpWidget(MaterialApp(
        home: SessionOperationsPanel(
      sheet: const ColoredBox(key: sheet, color: Colors.grey),
      toolbar: const SizedBox(height: 52, width: double.infinity),
      onDismiss: () {},
    )));
    final wide = tester.getRect(find.byKey(sheet));
    expect(wide.left, greaterThanOrEqualTo(450));
    expect(wide.right, 900);
    expect(wide.bottom, 348);
    tester.view.physicalSize = const Size(640, 360);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(sheet)).left, 320);
    tester.view.physicalSize = const Size(400, 900);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(sheet)), const Size(400, 332));
  });

  testWidgets('Dismissing Operations never clicks the remote desktop',
      (tester) async {
    var remoteTaps = 0;
    var open = true;
    await tester.pumpWidget(MaterialApp(
        home: StatefulBuilder(
            builder: (context, update) =>
                Stack(fit: StackFit.expand, children: [
                  Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (_) => remoteTaps++),
                  if (open)
                    SessionOperationsPanel(
                      sheet: const ColoredBox(color: Colors.grey),
                      toolbar: const SizedBox(height: 52),
                      onDismiss: () => update(() => open = false),
                    ),
                ]))));
    const point = Offset(80, 100);
    await tester.tapAt(point);
    await tester.pumpAndSettle();
    expect(find.byType(SessionOperationsPanel), findsNothing);
    expect(remoteTaps, 0);
    await tester.tapAt(point);
    expect(remoteTaps, 1);
  });
}
