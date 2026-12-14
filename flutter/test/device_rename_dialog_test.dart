import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show MaterialApp, Scaffold;
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/mobile/widgets/device_rename_dialog.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Labels extends Fake implements RustdeskImpl {
  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;
}

void main() {
  testWidgets('Rename distinguishes cancel, clearing a note and keyboard save',
      (tester) async {
    platformFFI.setBindingForTesting(_Labels());
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    Future<String?> open() => showCupertinoDialog<String>(
        context: tester.element(find.byType(Scaffold)),
        builder: (_) =>
            const DeviceRenameDialog(id: '123456789', alias: 'Office'));
    final save = find.widgetWithText(CupertinoDialogAction, 'Save');
    final cancelled = open();
    await tester.pumpAndSettle();
    expect(find.text('123 456 789'), findsOneWidget);
    expect(tester.widget<CupertinoDialogAction>(save).onPressed, isNull);
    await tester.tap(find.bySemanticsLabel('Clear'));
    await tester.pumpAndSettle();
    expect(tester.widget<CupertinoDialogAction>(save).onPressed, isNotNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await cancelled, isNull);

    final cleared = open();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(CupertinoTextField), '   ');
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(await cleared, '');

    final renamed = open();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(CupertinoTextField), ' Nova ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(await renamed, 'Nova');
  });
}
