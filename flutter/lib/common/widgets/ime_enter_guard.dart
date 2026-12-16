import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Flutter may deliver the IME commit, hardware Return and performAction in
/// different orders. Only suppress the confirmation, never the next press.
class ImeEnterGuard extends StatefulWidget {
  const ImeEnterGuard({super.key, required this.child});
  final Widget child;

  static bool get blocksAction {
    final context = FocusManager.instance.primaryFocus?.context;
    return context?.findAncestorStateOfType<_ImeEnterGuardState>()?._blocked ??
        false;
  }

  @override
  State<ImeEnterGuard> createState() => _ImeEnterGuardState();
}

class _ImeEnterGuardState extends State<ImeEnterGuard> {
  TextEditingController? _field;
  bool _composing = false;
  bool _committed = false;
  bool _confirming = false;
  bool get _blocked => _composing || _committed || _confirming;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_focus);
    FocusManager.instance.addEarlyKeyEventHandler(_key);
  }

  void _focus() {
    final context = FocusManager.instance.primaryFocus?.context;
    final field =
        context?.findAncestorStateOfType<_ImeEnterGuardState>() == this
            ? context?.findAncestorWidgetOfExactType<EditableText>()?.controller
            : null;
    if (_field == field) return;
    _field?.removeListener(_editing);
    _field = field;
    _composing = _committed = _confirming = false;
    field?.addListener(_editing);
    _editing();
  }

  void _editing() {
    final range = _field?.value.composing ?? TextRange.empty;
    final composing = range.isValid && !range.isCollapsed;
    if (_composing && !composing && !_confirming) {
      _committed = true;
      WidgetsBinding.instance.endOfFrame.then((_) => _committed = false);
    }
    _composing = composing;
  }

  KeyEventResult _key(KeyEvent event) {
    if (_field == null) return KeyEventResult.ignored;
    if (event.logicalKey != LogicalKeyboardKey.enter &&
        event.logicalKey != LogicalKeyboardKey.numpadEnter) {
      if (event is KeyDownEvent) _confirming = _committed = false;
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) {
      _confirming = _composing || _committed;
      _committed = false;
    }
    return _confirming
        ? KeyEventResult.skipRemainingHandlers
        : KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _field?.removeListener(_editing);
    FocusManager.instance.removeListener(_focus);
    FocusManager.instance.removeEarlyKeyEventHandler(_key);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
