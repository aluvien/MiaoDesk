import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/widgets/favorite_device_dialog.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Labels extends Fake implements RustdeskImpl {
  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;
}

void main() {
  Future<void> open(
      WidgetTester tester, Future<String?> Function(String, String) save,
      {String? id, String alias = '', bool account = false}) async {
    platformFFI.setBindingForTesting(_Labels());
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    showDialog<void>(
        context: tester.element(find.byType(Scaffold)),
        builder: (_) => FavoriteDeviceDialog(
              localId: '111 222 333',
              favorites: const ['222333444'],
              account: account,
              deviceId: id,
              alias: alias,
              save: save,
            ));
    await tester.pumpAndSettle();
  }

  testWidgets('Add rejects self and duplicates, keeps ten digits and the note',
      (tester) async {
    final saved = <String>[];
    await open(tester, (id, alias) async {
      saved.addAll([id, alias]);
      return null;
    });
    final fields = find.byType(TextField);
    final add = find.widgetWithText(TextButton, 'Add');
    expect(tester.widget<TextField>(fields.at(1)).enabled, isFalse);
    expect(tester.widget<TextButton>(add).onPressed, isNull);
    for (final value in ['111222333', '222 333 444', 'bad/id']) {
      await tester.enterText(fields.first, value);
      await tester.pump();
      expect(tester.widget<TextButton>(add).onPressed, isNull);
    }
    await tester.tap(find.byTooltip('Clear'));
    await tester.pump();
    expect(find.text('bad/id'), findsNothing);
    await tester.enterText(fields.first, '1 234 567 890');
    await tester.enterText(fields.last, '  Home  ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(saved, ['1234567890', 'Home']);
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets(
      'Editing an existing endpoint can clear its alias without rewriting the ID',
      (tester) async {
    final saved = <String>[];
    await open(tester, (id, alias) async {
      saved.addAll([id, alias]);
      return null;
    }, id: '127.0.0.1:21118', alias: 'Lab');
    expect(tester.widget<TextField>(find.byType(TextField).first).enabled,
        isFalse);
    await tester.tap(find.byTooltip('Clear'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(saved, ['127.0.0.1:21118', '']);
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('only account favorites reject dotted and overlong IDs before save',
      (tester) async {
    for (final account in [true, false]) {
      await open(tester, (_, __) async => null, account: account);
      for (final value in ['office.pc', 'a' * 33, 'b' * 32]) {
        await tester.enterText(find.byType(TextField).first, value);
        await tester.pump();
        final add = tester.widget<TextButton>(find.widgetWithText(TextButton, 'Add'));
        final invalid = account && value != 'b' * 32;
        expect(add.onPressed == null, invalid);
        expect(find.text('Invalid ID'), invalid ? findsOneWidget : findsNothing);
      }
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('A late duplicate keeps the draft until the user cancels',
      (tester) async {
    await open(tester, (_, __) async => 'Already exists');
    final fields = find.byType(TextField);
    await tester.enterText(fields.first, 'office-mini');
    await tester.enterText(fields.last, 'Desk');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('Already exists'), findsOneWidget);
    expect(find.text('Desk'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
  });
}
