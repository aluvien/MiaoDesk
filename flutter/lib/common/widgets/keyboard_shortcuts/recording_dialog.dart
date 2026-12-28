// flutter/lib/common/widgets/keyboard_shortcuts/recording_dialog.dart
//
// Modal dialog used by the Keyboard Shortcuts settings page to capture a new
// key combination for a given action. The dialog listens for KeyDown events,
// extracts the modifier set + non-modifier key, validates that at least one
// modifier is present, and reports any conflict with another already-bound
// action.
//
// On Save, returns the new binding map ({action, mods, key}) plus the
// optional id of the action whose binding should be cleared (the conflict
// "Replace" path). On Cancel, returns null.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../common.dart' hide Dialog;
import '../../../desktop/widgets/miaodesk_dialog.dart';
import '../../../models/shortcut_model.dart' show macLocalShortcutPrefix;
import 'display.dart';
import 'shortcut_utils.dart';

/// Result of the recording dialog.
class RecordingResult {
  /// The new binding map to write: {action, mods, key}.
  final Map<String, dynamic> binding;

  /// If the chosen combo conflicted with another action, the user chose
  /// "Replace" — the caller must clear this action's binding before writing
  /// the new one.
  final String? clearActionId;

  final bool clear;
  RecordingResult(this.binding, this.clearActionId, {this.clear = false});
}

/// Show the recording dialog.
///
/// [actionId] is the action being edited (used for the title and to detect
/// "binding to itself" — that's not a conflict).
/// [actionLabel] is the translated, user-facing action name.
/// [existingBindings] is the current bindings list (used for conflict detection).
/// [actionLabelLookup] resolves an actionId to its translated label, used in
/// the conflict warning.
Future<RecordingResult?> showRecordingDialog({
  required BuildContext context,
  bool workspace = false,
  bool macSettings = false,
  bool allowClear = false,
  required String actionId,
  required String actionLabel,
  required List<Map<String, dynamic>> existingBindings,
  required String Function(String) actionLabelLookup,
}) {
  return showDialog<RecordingResult>(
    context: context,
    barrierDismissible: false,
    barrierColor: workspace ? const Color(0x33000000) : null,
    builder: (ctx) => _RecordingDialog(
      workspace: workspace,
      macSettings: macSettings,
      allowClear: allowClear,
      actionId: actionId,
      actionLabel: actionLabel,
      existingBindings: existingBindings,
      actionLabelLookup: actionLabelLookup,
    ),
  );
}

class _RecordingDialog extends StatefulWidget {
  final bool workspace;
  final bool macSettings;
  final bool allowClear;
  final String actionId;
  final String actionLabel;
  final List<Map<String, dynamic>> existingBindings;
  final String Function(String) actionLabelLookup;

  const _RecordingDialog({
    required this.workspace,
    required this.macSettings,
    required this.allowClear,
    required this.actionId,
    required this.actionLabel,
    required this.existingBindings,
    required this.actionLabelLookup,
  });

  @override
  State<_RecordingDialog> createState() => _RecordingDialogState();
}

class _RecordingDialogState extends State<_RecordingDialog> {
  final FocusNode _focusNode = FocusNode();

  // Captured combo. null until the user presses something with a non-modifier.
  Set<String> _mods = {};
  String? _key;

  // Human-readable label for the most recent press that we couldn't bind to
  // (e.g. F13, media keys). null when the last press was either supported or
  // a modifier-only press. Cleared whenever a supported key arrives, so a
  // user who hits an unsupported key after a valid capture sees the warning
  // until they press something else. Distinct from `_key == null` so the
  // status line can tell the user *why* their press was ignored instead of
  // silently doing nothing.
  String? _unsupportedKey;

  // Modifier LogicalKeyboardKeys we should *not* treat as "unsupported" when
  // they fail to map to a key name. A modifier-only press is normal during
  // combo capture (the user is building up their combo) — only non-modifier
  // unmapped keys deserve the warning.
  static final _modifierKeys = <LogicalKeyboardKey>{
    LogicalKeyboardKey.shift,
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
    LogicalKeyboardKey.control,
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
    LogicalKeyboardKey.alt,
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altRight,
    LogicalKeyboardKey.meta,
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.metaRight,
    LogicalKeyboardKey.capsLock,
    LogicalKeyboardKey.numLock,
    LogicalKeyboardKey.scrollLock,
    LogicalKeyboardKey.fn,
    LogicalKeyboardKey.fnLock,
  };

  @override
  void initState() {
    super.initState();
    if (widget.macSettings) {
      for (final binding in widget.existingBindings) {
        if (binding['action'] == widget.actionId) {
          _key = binding['key'] as String?;
          _mods = shortcutModSetFrom(binding['mods']);
          break;
        }
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  bool get _isMac =>
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.iOS;

  /// True when the captured combo includes at least one modifier. Lower bound
  /// for any sensible binding — pure single-key bindings would swallow normal
  /// typing the moment shortcuts are enabled. Beyond one mod the user is on
  /// their own; the in-session pass-through toggle is the escape hatch when
  /// a chosen combo collides with something needed on the remote.
  bool get _hasRequiredPrefix => _mods.isNotEmpty;

  /// Return the actionId that this combo currently conflicts with, or null.
  /// The action being edited is not a conflict with itself.
  String? get _conflictActionId {
    if (_key == null || !_hasRequiredPrefix) return null;
    for (final b in widget.existingBindings) {
      final otherAction = b['action'] as String?;
      if (otherAction == null || otherAction == widget.actionId) continue;
      final otherKey = b['key'] as String?;
      final otherMods = shortcutModSetFrom(b['mods']);
      if (otherKey == _key &&
          otherMods.length == _mods.length &&
          otherMods.containsAll(_mods)) {
        return otherAction;
      }
    }
    return null;
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent) return KeyEventResult.handled;

    final logical = event.logicalKey;
    final keyName = shortcutKeyNameForEvent(event);

    // Mirror of `normalize_modifiers` in src/keyboard/shortcuts.rs:
    //   * macOS: Cmd → primary, Ctrl → ctrl (distinct).
    //   * Win/Linux: Ctrl → primary, no separate Ctrl modifier.
    // The two halves must agree on labels, otherwise saved bindings will not
    // match the events the matcher sees at runtime.
    final mods = <String>{};
    if (HardwareKeyboard.instance.isAltPressed) mods.add('alt');
    if (HardwareKeyboard.instance.isShiftPressed) mods.add('shift');
    if (_isMac) {
      if (HardwareKeyboard.instance.isMetaPressed) mods.add('primary');
      if (HardwareKeyboard.instance.isControlPressed) mods.add('ctrl');
    } else {
      if (HardwareKeyboard.instance.isControlPressed) mods.add('primary');
    }

    if (widget.macSettings && logical == LogicalKeyboardKey.backspace && mods.isEmpty) {
      setState(() {
        _key = null;
        _mods = {};
        _unsupportedKey = null;
      });
      return KeyEventResult.handled;
    }

    // Let plain Tab move focus to the dialog buttons.
    if (logical == LogicalKeyboardKey.tab &&
        mods.isEmpty &&
        !HardwareKeyboard.instance.isMetaPressed &&
        !HardwareKeyboard.instance.logicalKeysPressed
            .contains(LogicalKeyboardKey.altGraph)) {
      return KeyEventResult.ignored;
    }

    setState(() {
      _mods = mods;
      if (!_isMac &&
          HardwareKeyboard.instance.logicalKeysPressed
              .contains(LogicalKeyboardKey.altGraph)) {
        _key = null;
        _unsupportedKey = LogicalKeyboardKey.altGraph.keyLabel;
        return;
      }
      // Match runtime dispatch: modifiers added after a held letter do not
      // produce a new shortcut key-down event.
      _key = keyName;
      _unsupportedKey = null;
      if (keyName == null && !_modifierKeys.contains(logical)) {
        // Non-modifier key we don't recognize (e.g. F13, media keys, IME
        // compose keys). Surface a warning instead of silently dropping the
        // press — the dialog otherwise looks unresponsive.
        final label = logical.keyLabel.isNotEmpty
            ? logical.keyLabel
            : (logical.debugName ?? 'this key');
        _unsupportedKey = label;
      }
    });
    return KeyEventResult.handled;
  }

  KeyEventResult _onRawKeyEvent(FocusNode node, RawKeyEvent event) {
    final data = event.data;
    // macOS can report modifiers on the key itself without a flagsChanged event.
    if (widget.workspace &&
        event is RawKeyDownEvent &&
        data is RawKeyEventDataMacOs &&
        _mods.isEmpty &&
        _key != null &&
        physicalKeyName(event.physicalKey) == _key) {
      final flags = <String>{
        if (event.isMetaPressed) 'primary',
        if (event.isControlPressed) 'ctrl',
        if (event.isAltPressed) 'alt',
        if (event.isShiftPressed) 'shift',
      };
      if (flags.isNotEmpty) {
        setState(() => _mods = flags);
        return KeyEventResult.handled;
      }
    }
    const gtkMod5Mask = 1 << 7;
    // GTK can expose AltGr only through Mod5, without a logical AltGraph key.
    if (event is RawKeyDownEvent &&
        data is RawKeyEventDataLinux &&
        data.keyHelper is GtkKeyHelper &&
        (data.modifiers & gtkMod5Mask) != 0) {
      setState(() {
        _key = null;
        _unsupportedKey = LogicalKeyboardKey.altGraph.keyLabel;
      });
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  bool get _hasChanged {
    for (final binding in widget.existingBindings) {
      if (binding['action'] == widget.actionId) {
        return binding['key'] != _key ||
            !setEquals(shortcutModSetFrom(binding['mods']), _mods);
      }
    }
    return _key != null;
  }

  void _onSave() {
    if (_key == null || !_hasRequiredPrefix ||
        (widget.macSettings && !_hasChanged)) return;
    final ordered = canonicalShortcutModsForSave(_mods);
    final binding = <String, dynamic>{
      'action': widget.actionId,
      'mods': ordered,
      'key': _key!,
    };
    Navigator.of(context).pop(RecordingResult(binding, _conflictActionId));
  }

  String _formatPrefix() {
    // Used in the "must include..." validation row; lists the modifier set
    // a binding can pick from. Localised modifier glyphs aren't used here so
    // the names stay greppable for users searching for "Option" / "Cmd".
    if (_isMac) return 'Cmd / Control / Option / Shift';
    return 'Ctrl / Alt / Shift';
  }

  String _formatCombo() {
    // Plain-text labels (see same rationale in display.dart::_keyDisplay).
    final parts = <String>[];
    for (final m in ['primary', 'ctrl', 'alt', 'shift']) {
      if (!_mods.contains(m)) continue;
      switch (m) {
        case 'primary':
          parts.add(_isMac ? 'Cmd' : 'Ctrl');
          break;
        case 'ctrl':
          parts.add(_isMac ? 'Control' : 'Ctrl');
          break;
        case 'alt':
          parts.add(_isMac ? 'Option' : 'Alt');
          break;
        case 'shift':
          parts.add('Shift');
          break;
      }
    }
    if (_key != null) {
      parts.add(_keyDisplay(_key!));
    }
    if (parts.isEmpty) return translate('shortcut-recording-press-keys-tip');
    return parts.join('+');
  }

  String _keyDisplay(String key) {
    switch (key) {
      case 'delete':     return 'Del';
      case 'backspace':  return 'Backspace';
      case 'enter':      return 'Enter';
      case 'tab':        return 'Tab';
      case 'space':      return 'Space';
      case 'arrow_left': return 'Left';
      case 'arrow_right':return 'Right';
      case 'arrow_up':   return 'Up';
      case 'arrow_down': return 'Down';
      case 'home':       return 'Home';
      case 'end':        return 'End';
      case 'page_up':    return 'PgUp';
      case 'page_down':  return 'PgDn';
      case 'insert':     return 'Ins';
    }
    if (key.startsWith('digit')) return key.substring(5);
    return key.toUpperCase();
  }

  Widget _workspaceCombo({bool macSettings = false}) {
    const symbols = {
      'Cmd': '⌘',
      'Option': '⌥',
      'Shift': '⇧',
      'Control': '⌃',
      'Right': '→',
      'Left': '←',
      'Enter': '↩',
    };
    final empty = _mods.isEmpty && _key == null;
    final keys = empty ? <String>[] : _formatCombo().split('+');
    if (macSettings && keys.length == 3 && keys[0] == 'Cmd' && keys[1] == 'Option') {
      keys.setAll(0, ['Option', 'Cmd']);
    }
    return Container(
      constraints: BoxConstraints(minHeight: macSettings ? 94 : 54),
      padding: const EdgeInsets.all(10),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xfffafafa),
        border: Border.all(color: const Color(0xffe9e9e9)),
        borderRadius: BorderRadius.circular(6),
      ),
      child: empty
          ? macSettings
              ? Text(Localizations.localeOf(context).languageCode == 'zh'
                      ? '请设置快捷键' : 'Set a shortcut',
                  style: const TextStyle(fontSize: 12, color: Colors.black38))
              : const Icon(Icons.keyboard_outlined, size: 22, color: Colors.black45)
          : Wrap(
              spacing: macSettings ? 20 : 6,
              runSpacing: 6,
              alignment: WrapAlignment.center,
              children: [
                for (final key in keys)
                  Container(
                    constraints: BoxConstraints(minWidth: macSettings ? 50 : 27, minHeight: macSettings ? 44 : 20),
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: macSettings ? 10 : 2),
                    decoration: BoxDecoration(
                      color: const Color(0xffe1f0ff),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      macSettings ? ShortcutDisplay.nativeKeyLabel(key) : _isMac ? symbols[key] ?? key : key,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: macSettings ? 18 : 12, color: const Color(0xff0065df)),
                    ),
                  ),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasKey = _key != null;
    final conflictId = _conflictActionId;
    final hasConflict = conflictId != null;
    final canSave = hasKey && _hasRequiredPrefix &&
        (!widget.macSettings || _hasChanged);

    Widget statusLine;
    if (_unsupportedKey != null) {
      // Most recent press was unsupported. Take precedence over the
      // captured-combo states so the user gets explicit feedback that their
      // last keystroke was ignored, regardless of whether a previous combo
      // is still captured.
      statusLine = Row(
        children: [
          const Icon(Icons.close, size: 16, color: Colors.red),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              translate('shortcut-key-not-supported')
                  .replaceAll('{}', _unsupportedKey!),
              style: const TextStyle(color: Colors.red),
            ),
          ),
        ],
      );
    } else if (!hasKey) {
      statusLine = Text(
        translate('shortcut-recording-press-keys-tip'),
        style: TextStyle(color: Theme.of(context).hintColor),
      );
    } else if (!_hasRequiredPrefix) {
      statusLine = Row(
        children: [
          Icon(Icons.close, size: 16, color: Colors.red),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              translate('shortcut-must-include-modifiers')
                  .replaceAll('{}', _formatPrefix()),
              style: const TextStyle(color: Colors.red),
            ),
          ),
        ],
      );
    } else if (hasConflict) {
      final otherLabel = widget.actionLabelLookup(conflictId);
      statusLine = Row(
        children: [
          Icon(Icons.warning_amber_outlined,
              size: 16, color: Colors.orange.shade700),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '${translate('shortcut-already-bound-to')} "$otherLabel"',
              style: TextStyle(color: Colors.orange.shade700),
            ),
          ),
        ],
      );
    } else {
      statusLine = Row(
        children: [
          const Icon(Icons.check, size: 16, color: Colors.green),
          const SizedBox(width: 6),
          Text(translate('Valid'), style: const TextStyle(color: Colors.green)),
        ],
      );
    }

    final saveLabel = hasConflict ? 'Replace' : 'Save';

    if (widget.macSettings) {
      final zh = Localizations.localeOf(context).languageCode == 'zh';
      final create = !hasConflict && widget.actionId == macLocalShortcutPrefix;
      return Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.black54,
        elevation: 20,
        insetPadding: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: SizedBox(
          width: 496,
          child: Focus(
            focusNode: _focusNode,
            autofocus: true,
            onKeyEvent: _onKeyEvent,
            onKey: _onRawKeyEvent,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 25),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.actionLabel, style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 26),
                      Text(zh ? '按下组合键进行录入，按 ⌫ 清除本次输入。'
                              : 'Press a shortcut to record it. Press ⌫ to clear the entry.',
                          style: const TextStyle(fontSize: 12, color: Color(0xff48484a))),
                      const SizedBox(height: 12),
                      _workspaceCombo(macSettings: true),
                      if (_unsupportedKey != null || (hasKey && !_hasRequiredPrefix) || hasConflict) ...[
                        const SizedBox(height: 8),
                        statusLine,
                      ],
                    ],
                  ),
                ),
                const Divider(height: 1, thickness: .5, color: Color(0xffe9e9e9)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 17, 20, 18),
                  child: Row(children: [
                    if (widget.allowClear)
                      MiaoDesktopDialogButton(
                        label: translate('Clear'),
                        onPressed: () => Navigator.of(context).pop(
                            RecordingResult({}, null, clear: true)),
                      ),
                    const Spacer(),
                    MiaoDesktopDialogButton(
                      label: translate('Cancel'),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(width: 8),
                    MiaoDesktopDialogButton(
                      label: create ? (zh ? '创建' : 'Create') : translate(saveLabel),
                      primary: true,
                      onPressed: canSave ? _onSave : null,
                    ),
                  ]),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (widget.workspace) {
      return MiaoDesktopDialog(
        title: '${translate('Set shortcut')} · ${widget.actionLabel}',
        content: Focus(
          focusNode: _focusNode,
          autofocus: true,
          onKeyEvent: _onKeyEvent,
          onKey: _onRawKeyEvent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _workspaceCombo(),
              const SizedBox(height: 8),
              statusLine,
            ],
          ),
        ),
        actions: [
          if (widget.allowClear)
            MiaoDesktopDialogButton(
              label: translate('Clear'),
              onPressed: () => Navigator.of(context).pop(
                  RecordingResult({}, null, clear: true)),
            ),
          MiaoDesktopDialogButton(
            label: translate('Cancel'),
            onPressed: () => Navigator.of(context).pop(),
          ),
          MiaoDesktopDialogButton(
            label: translate(saveLabel),
            primary: true,
            onPressed: canSave ? _onSave : null,
          ),
        ],
      );
    }

    return AlertDialog(
      title: Text(
        '${translate('Set shortcut')}: ${widget.actionLabel}',
      ),
      content: Focus(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: _onKeyEvent,
        onKey: _onRawKeyEvent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(translate('shortcut-recording-instruction')),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(vertical: 18, horizontal: 12),
                decoration: BoxDecoration(
                  border: Border.all(color: Theme.of(context).dividerColor),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  _formatCombo(),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: hasKey
                        ? Theme.of(context).textTheme.titleLarge?.color
                        : Theme.of(context).hintColor,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              statusLine,
            ],
          ),
        ),
      ),
      actions: [
        dialogButton('Cancel',
            onPressed: () => Navigator.of(context).pop(), isOutline: true),
        dialogButton(saveLabel, onPressed: canSave ? _onSave : null),
      ],
    );
  }
}
