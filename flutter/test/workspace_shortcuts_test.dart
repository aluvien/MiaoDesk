import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common/widgets/keyboard_shortcuts/page_body.dart';
import 'package:flutter_hbb/desktop/widgets/miaodesk_dialog.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Binding extends Fake implements RustdeskImpl {
  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;

  String config =
      '{"enabled":true,"bindings":[{"action":"switch_display_prev","mods":["alt"],"key":"b"}]}';

  @override
  String mainGetLocalOption({required String key, dynamic hint}) => config;

  @override
  String mainGetDefaultKeyboardShortcuts({dynamic hint}) =>
      '[{"action":"switch_display_prev","mods":["alt","shift"],"key":"arrow_left"}]';

  @override
  Future<void> mainSetLocalOption(
      {required String key, required String value, dynamic hint}) async {
    config = value;
  }

  @override
  void mainReloadKeyboardShortcuts({dynamic hint}) {}

  @override
  bool mainCurrentIsWayland({dynamic hint}) => false;
}

void main() {
  testWidgets(
      'Workspace displays genuine shortcuts and separates unavailable actions',
      (tester) async {
    final binding = _Binding();
    binding.config = binding.config.replaceFirst(']}',
        ',{"action":"toggle_relative_mouse_mode","mods":["alt"],"key":"m"}]}');
    platformFFI.setBindingForTesting(binding);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(800, 540));
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: SizedBox(
                width: 640,
                child: KeyboardShortcutsPageBody(
                    workspace: true, headerBanner: SizedBox.shrink())))));
    expect(find.text('Local-only shortcuts'), findsOneWidget);
    expect(find.text('Function shortcuts'), findsOneWidget);
    expect(find.text('B'), findsOneWidget);
    Finder editFor(String label) => find.descendant(
        of: find
            .ancestor(of: find.text(label), matching: find.byType(Row))
            .first,
        matching: find.widgetWithText(TextButton, 'Edit'));
    const mouse = 'Use or release the remote mouse';
    expect(find.text('M'), findsOneWidget);
    await tester.tap(editFor(mouse));
    await tester.pumpAndSettle();
    expect(find.text('Set shortcut · $mouse'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('K'), findsOneWidget);
    expect(find.text('B'), findsOneWidget);
    expect(
        tester
            .widget<TextButton>(editFor('Show or hide the floating button'))
            .onPressed,
        isNull);
    final bound = editFor('Switch to the previous screen');
    final unbound = editFor('Switch to next screen');
    expect(tester.getRect(bound).right, tester.getRect(unbound).right);
    expect(tester.getSize(bound).height, greaterThanOrEqualTo(24));
    await tester.tap(bound);
    await tester.pumpAndSettle();
    expect(find.byType(MiaoDesktopDialog), findsOneWidget);
    expect(
        find.textContaining('Switch to the previous screen'), findsNWidgets(2));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    if (Platform.isMacOS || Platform.isWindows) {
      const toolbar = 'Show or hide the toolbar in view mode';
      expect(tester.widget<TextButton>(editFor(toolbar)).onPressed, isNull);
    }
    const transfer = 'Open file transfer';
    final editTransfer = editFor(transfer);
    await tester.ensureVisible(editTransfer);
    await tester.pumpAndSettle();
    expect(tester.widget<TextButton>(editTransfer).onPressed, isNotNull);
    await tester.tap(editTransfer);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(MiaoDesktopDialog, 'Set shortcut · $transfer'),
        findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
        find.text('Remote Windows key mapping'), 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Command (⌘) key'), findsOneWidget);
    expect(find.text('Fn + Delete key'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Advanced settings'), 240,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Advanced settings'), findsOneWidget);
    // Show all groups together so lazy rows cannot hide a duplicate.
    await tester.binding.setSurfaceSize(const Size(800, 6000));
    await tester.pumpAndSettle();
    expect(find.text(transfer), findsOneWidget);
    expect(find.text(mouse), findsOneWidget);
    expect(find.textContaining('Relative mouse mode'), findsNothing);
  });

  testWidgets('Workspace keeps subgroup names in rows, edits and conflicts',
      (tester) async {
    final binding = _Binding();
    binding.config =
        binding.config.replaceFirst('switch_display_prev', 'codec_auto');
    platformFFI.setBindingForTesting(binding);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(460, 540));
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: KeyboardShortcutsPageBody(
                workspace: true, headerBanner: SizedBox.shrink()))));
    const label = 'Privacy mode · privacy_mode_impl_mag_tip';
    await tester.scrollUntilVisible(find.text(label), 320);
    await tester.pumpAndSettle();
    final row =
        find.ancestor(of: find.text(label), matching: find.byType(Row)).first;
    await tester.tap(find.descendant(
        of: row, matching: find.widgetWithText(TextButton, 'Edit')));
    await tester.pumpAndSettle();
    expect(find.text('Set shortcut · $label'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    expect(find.textContaining('shortcut-already-bound-to "Codec · Auto"'),
        findsOneWidget);
  });

  testWidgets('Disabled shortcuts keep dimmed bindings and show an enable hint',
      (tester) async {
    final binding = _Binding();
    binding.config =
        binding.config.replaceFirst('"enabled":true', '"enabled":false');
    platformFFI.setBindingForTesting(binding);
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: KeyboardShortcutsPageBody(
                workspace: true, headerBanner: SizedBox.shrink()))));
    expect(find.text('Enable keyboard shortcuts in remote session'),
        findsOneWidget);
    expect(tester.widget<Text>(find.text('B')).style?.color, Colors.black38);
    final clear = find.widgetWithIcon(IconButton, Icons.close);
    expect(tester.widget<IconButton>(clear).onPressed, isNull);
  });

  testWidgets('Workspace restores shortcuts only after confirmation',
      (tester) async {
    final binding = _Binding();
    platformFFI.setBindingForTesting(binding);
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: KeyboardShortcutsPageBody(
                workspace: true, headerBanner: SizedBox.shrink()))));
    final reset = find.widgetWithText(TextButton, 'Restore default shortcuts');
    await tester.scrollUntilVisible(reset, 300);
    await tester.ensureVisible(reset);
    await tester.pumpAndSettle();
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(find.byType(MiaoDesktopDialog), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(binding.config, contains('"key":"b"'));
    await tester.tap(reset);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(binding.config, contains('"key":"arrow_left"'));
    expect(tester.widget<TextButton>(reset).onPressed, isNull);
  });
}
