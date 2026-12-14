import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show KeyEventResult, StringCharacters;

/// A dialog can take or return focus between the two halves of a keystroke.
class MobileSessionKeys {
  final _remoteKeys = <PhysicalKeyboardKey>{};

  void clear() => _remoteKeys.clear();

  KeyEventResult route(KeyEvent event,
      {required bool remoteFocused,
      required bool allowed,
      required void Function(KeyUpEvent) release}) {
    if (!allowed) {
      clear();
      return remoteFocused ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    final key = event.physicalKey;
    if (event is KeyDownEvent) {
      if (remoteFocused) _remoteKeys.add(key);
      return KeyEventResult.ignored;
    }
    final remote = event is KeyUpEvent
        ? _remoteKeys.remove(key)
        : _remoteKeys.contains(key);
    if (remote == remoteFocused) return KeyEventResult.ignored;
    if (remote && event is KeyUpEvent) release(event);
    return KeyEventResult.handled;
  }
}

final sessionKeyboardPadding = '1' * 1024;

// The hidden field starts with padding so backspace works even before typing.
// An IME can replace the whole buffer when pasting. Never erase remote text
// for the discarded padding.
({int backspaces, String text}) paddedSessionEdit(
    String before, String after, String padding) {
  if (after.startsWith(before)) {
    return (backspaces: 0, text: after.substring(before.length));
  }
  var padded = 0;
  while (padded < padding.length &&
      padded < before.length &&
      before.codeUnitAt(padded) == padding.codeUnitAt(padded)) {
    padded++;
  }
  if (!after.startsWith(padding.substring(0, padded))) {
    return padding.startsWith(after)
        ? (backspaces: 1, text: '')
        : (backspaces: 0, text: after);
  }
  return _sessionTextEdit(before, after);
}

({int backspaces, String text})? iosSessionEdit(
    String oldValue, String newValue,
    {int composingLength = 0}) {
  // A typed '1' can occur after the edit, so it cannot mark the end of padding.
  final edit = paddedSessionEdit(oldValue, newValue, sessionKeyboardPadding);
  // TextEditingValue composing offsets count UTF-16 code units.
  return composingLength > edit.text.length ? null : edit;
}

({int backspaces, String text}) _sessionTextEdit(String before, String after) {
  final oldChars = before.characters.iterator;
  final newChars = after.characters.iterator;
  var prefix = 0;
  while (oldChars.moveNext() &&
      newChars.moveNext() &&
      oldChars.current == newChars.current) {
    prefix += oldChars.current.length;
  }
  return (
    backspaces: before.substring(prefix).characters.length,
    text: after.substring(prefix)
  );
}

const sessionShiftSymbols = {
  '`': '~',
  '-': '_',
  '=': '+',
  '[': '{',
  ']': '}',
  r'\': '|',
  ';': ':',
  "'": '"',
  ',': '<',
  '.': '>',
  '/': '?',
  '1': '!',
  '2': '@',
  '3': '#',
  '4': r'$',
  '5': '%',
  '6': '^',
  '7': '&',
  '8': '*',
  '9': '(',
  '0': ')',
};

// macOS and Windows insert the literal Legacy character for plain text.
// A shortcut or a control key still needs the original key and Shift flag.
({String key, bool shift}) sessionKeyboardStroke(
    String key, Set<String> modifiers,
    {required bool literalText}) {
  final shift = modifiers.contains('Shift');
  if (literalText && shift && modifiers.length == 1 && key.length == 1) {
    return (key: sessionShiftSymbols[key] ?? key.toUpperCase(), shift: false);
  }
  return (key: key, shift: shift);
}
