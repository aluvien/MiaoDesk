import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/desktop/widgets/favorite_device_dialog.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/mobile/widgets/device_information.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Labels extends Fake implements RustdeskImpl {
  @override
  String translate({required String name, required String locale, dynamic hint}) => name;
}

void main() {
  setUp(() => platformFFI.setBindingForTesting(_Labels()));

  testWidgets('Rename limits input and supports clearing', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(
      body: MacDeviceRenameDialog(initialName: 'Desk'))));
    expect(find.text('4/40'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear'));
    await tester.pump();
    expect(find.text('0/40'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'a' * 40);
    await tester.pump();
    expect(find.text('40/40'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'a' * 41);
    await tester.pump();
    expect(find.text('40/40'), findsOneWidget);
  });

  testWidgets('Saving the unchanged system name cannot create a manual override',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(
        body: MacDeviceRenameDialog(initialName: 'Desk'))));
    final save = find.widgetWithText(TextButton, 'Save changes');
    expect(tester.widget<TextButton>(save).onPressed, isNull);
    await tester.enterText(find.byType(TextField), ' Desk ');
    await tester.pump();
    expect(tester.widget<TextButton>(save).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'Office');
    await tester.pump();
    expect(tester.widget<TextButton>(save).onPressed, isNotNull);
  });

  testWidgets('Reset explicitly removes only the custom name', (tester) async {
    String? result;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(
        onPressed: () async {
          result = await showDialog<String>(context: context, builder: (_) =>
              const MacDeviceRenameDialog(initialName: 'Office', canReset: true));
        }, child: const Text('Open'))))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use system name'));
    await tester.pumpAndSettle();
    expect(result, '');
  });

  testWidgets('Existing long names remain intact until shortened', (tester) async {
    final name = 'a' * 45;
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: MacDeviceRenameDialog(initialName: name))));
    expect(find.text(name), findsOneWidget);
    expect(find.text('45/40'), findsOneWidget);
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Save changes')).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'a' * 40);
    await tester.pump();
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Save changes')).onPressed, isNotNull);
  });

  testWidgets('Favorite starts on ID and keeps verification disabled', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: FavoriteDeviceDialog(
      localId: '1', favorites: const [], save: (_, __) async => null))));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    expect(tester.widget<EditableText>(find.byType(EditableText).first).focusNode.hasFocus, isTrue);
    expect(tester.widget<TextField>(fields.at(1)).enabled, isFalse);
    expect(find.text('Verification code is not saved'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(tester.widget<EditableText>(find.byType(EditableText).last).focusNode.hasFocus, isTrue);
  });
  testWidgets('Cancel returns focus to the opening control', (tester) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      TextButton(focusNode: focus, autofocus: true, onPressed: () => showDialog<void>(
        context: context, builder: (_) => FavoriteDeviceDialog(
          localId: '1', favorites: const [], save: (_, __) async => null)),
        child: const Text('Open'))))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isTrue);
  });

}
