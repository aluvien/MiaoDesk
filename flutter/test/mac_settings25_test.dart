import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common/widgets/keyboard_shortcuts/page_body.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/shortcut_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _SettingsBinding extends Fake implements RustdeskImpl {
  String config = '{"enabled":true,"pass_through":false,"bindings":'
      '[{"action":"switch_display_prev","mods":["alt"],"key":"b"}]}';

  @override
  String translate({required String name, required String locale, dynamic hint}) => name;

  @override
  String mainGetLocalOption({required String key, dynamic hint}) => config;

  @override
  Future<void> mainSetLocalOption({
    required String key, required String value, dynamic hint,
  }) async {
    config = value;
  }

  @override
  void mainReloadKeyboardShortcuts({dynamic hint}) {}

  @override
  bool mainCurrentIsWayland({dynamic hint}) => false;
}

void main() {
  testWidgets('Mac shortcuts retain prior bindings on cancel and clear only in the editor',
      (tester) async {
    final binding = _SettingsBinding();
    platformFFI.setBindingForTesting(binding);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(640, 628));
    await tester.pumpWidget(const MaterialApp(home: Scaffold(
      body: KeyboardShortcutsPageBody(
        workspace: true,
        macSettings: true,
        headerBanner: SizedBox(width: double.infinity, height: 40),
      ),
    )));
    expect(tester.takeException(), isNull);
    expect(find.text('Local-only shortcuts'), findsOneWidget);
    expect(find.text('No shortcuts configured'), findsOneWidget);
    expect(find.text('B'), findsOneWidget);
    expect(find.widgetWithIcon(IconButton, Icons.close), findsNothing);
    final label = find.text('Switch to the previous screen');
    final edit = find.descendant(
        of: find.ancestor(of: label, matching: find.byType(Row)).first,
        matching: find.text('Edit'));
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(find.text('Clear'), findsOneWidget);
    expect(find.text('B'), findsNWidgets(2));
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Save')).onPressed, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pumpAndSettle();
    expect(find.text('Set a shortcut'), findsOneWidget);
    expect(find.text('B'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('B'), findsOneWidget);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('B'), findsOneWidget);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('B'), findsNothing);
    expect(jsonDecode(binding.config)['bindings'], isEmpty);
  });

  testWidgets('Editing a local chord frees its original keys for another shortcut',
      (tester) async {
    final binding = _SettingsBinding();
    platformFFI.setBindingForTesting(binding);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(
      body: KeyboardShortcutsPageBody(
        workspace: true, macSettings: true, headerBanner: SizedBox.shrink(),
      ),
    )));

    final add = find.text('Add local shortcut');
    Future<void> record(Finder button, LogicalKeyboardKey key) async {
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();
      await tester.tap(find.text(button == add ? 'Create' : 'Save'));
      await tester.pumpAndSettle();
    }

    Finder editFor(String key) => find.descendant(
        of: find.ancestor(
            of: find.text(key),
            matching: find.byWidgetPredicate((widget) =>
                widget is Row && widget.children.lastOrNull is TextButton)),
        matching: find.text('Edit'));

    await record(add, LogicalKeyboardKey.keyM);
    expect(find.text('No shortcuts configured'), findsNothing);
    expect(find.text('M'), findsOneWidget);
    await record(editFor('M'), LogicalKeyboardKey.keyK);
    await record(add, LogicalKeyboardKey.keyM);
    expect(find.text('K'), findsOneWidget);
    expect(find.text('M'), findsOneWidget);
    final saved = ShortcutConfig.parse(binding.config);
    expect(saved.bindings, hasLength(3));
    expect(saved.bindings.first['action'], kShortcutActionSwitchDisplayPrev);
    expect(saved.bindings.skip(1).map((item) => item['action']).toSet(), hasLength(2));
    expect(saved.bindings.skip(1).map((item) => item['key']), ['k', 'm']);

    await tester.tap(editFor('K'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('K'), findsNothing);
    expect(find.text('M'), findsOneWidget);
    expect(ShortcutConfig.parse(binding.config).bindings, hasLength(2));
  });

  test('New Mac bindings use the screen and mini-window chords without changing stored choices', () {
    final defaults = macSessionDefaults();
    final actions = {for (final binding in defaults) binding['action']: binding['key']};
    expect(actions[kShortcutActionSwitchDisplayPrev], 'b');
    expect(actions[kShortcutActionSwitchDisplayNext], 'n');
    expect(actions[kShortcutActionToggleMiniWindow], 'u');
    expect(actions[kShortcutActionToggleViewOnly], 'v');
    expect(actions[kShortcutActionToggleMute], isNull);
    final saved = ShortcutConfig.parse(
        '{"enabled":true,"pass_through":true,"bindings":'
        '[{"action":"switch_display_prev","mods":["alt"],"key":"arrow_left"}]}');
    expect(saved.bindings.single['key'], 'arrow_left');
    expect(saved.passThrough, isTrue);
  });
}
