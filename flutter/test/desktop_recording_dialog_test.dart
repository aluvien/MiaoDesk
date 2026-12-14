import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common/widgets/keyboard_shortcuts/recording_dialog.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Binding extends Fake implements RustdeskImpl {
  @override
  String translate(
          {required String name, required String locale, dynamic hint}) =>
      name;
}

void main() {
  setUp(() => platformFFI.setBindingForTesting(_Binding()));

  for (final conflict in [false, true]) {
    testWidgets(
        'Desktop shortcut rejects a bare key then ${conflict ? "replaces" : "saves"} a combination',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      final result = showRecordingDialog(
        context: tester.element(find.byType(Scaffold)),
        workspace: true,
        actionId: 'mute',
        actionLabel: 'Mute',
        existingBindings: [
          if (conflict)
            {
              'action': 'toolbar',
              'mods': ['primary'],
              'key': 'k'
            },
        ],
        actionLabelLookup: (_) => 'Toolbar',
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.pump();
      expect(find.text('shortcut-must-include-modifiers'), findsOneWidget);
      expect(
          tester
              .widget<TextButton>(find.widgetWithText(TextButton, 'Save'))
              .enabled,
          isFalse);

      final mac = defaultTargetPlatform == TargetPlatform.macOS;
      final modifier =
          mac ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();
      expect(find.text(mac ? '⌘' : 'Ctrl'), findsOneWidget);
      expect(find.text('K'), findsOneWidget);
      expect(
          find.textContaining(conflict ? 'Toolbar' : 'Valid'), findsOneWidget);
      await tester.tap(find.text(conflict ? 'Replace' : 'Save'));
      await tester.pumpAndSettle();
      final saved = await result;
      expect(saved?.binding, {
        'action': 'mute',
        'mods': ['primary'],
        'key': 'k'
      });
      expect(saved?.clearActionId, conflict ? 'toolbar' : null);
    },
        variant: const TargetPlatformVariant(
            {TargetPlatform.macOS, TargetPlatform.windows}));
  }

  testWidgets('Mac keeps Command when it arrives only on the K event',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final result = showRecordingDialog(
      context: tester.element(find.byType(Scaffold)),
      workspace: true,
      actionId: 'mute',
      actionLabel: 'Mute',
      existingBindings: const [],
      actionLabelLookup: (action) => action,
    );
    await tester.pumpAndSettle();
    final manager = tester.binding.keyEventManager;
    const key = LogicalKeyboardKey.keyK;
    for (final down in [true, false]) {
      manager.handleKeyData(ui.KeyData(
        type: down ? ui.KeyEventType.down : ui.KeyEventType.up,
        physical: PhysicalKeyboardKey.keyK.usbHidUsage,
        logical: key.keyId,
        character: down ? 'k' : null,
        timeStamp: Duration.zero,
        synthesized: false,
      ));
      await manager.handleRawKeyMessage(
          KeyEventSimulator.getKeyData(key, platform: 'macos', isDown: down)
            ..['modifiers'] = down ? 0x100000 : 0);
    }
    await tester.pumpAndSettle();
    expect(find.text('⌘'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect((await result)?.binding['mods'], ['primary']);
  }, variant: const TargetPlatformVariant({TargetPlatform.macOS}));

  testWidgets('Unsupported numpad plus shows a warning and Cancel discards it',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final result = showRecordingDialog(
      context: tester.element(find.byType(Scaffold)),
      workspace: true,
      actionId: 'mute',
      actionLabel: 'Mute',
      existingBindings: const [],
      actionLabelLookup: (action) => action,
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadAdd);
    await tester.pump();
    expect(find.text('shortcut-key-not-supported'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await result, isNull);
  });
}
