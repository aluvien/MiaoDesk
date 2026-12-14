import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/mobile/session_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a held arrow returns to its original session across a dialog',
      (tester) async {
    final keys = MobileSessionKeys();
    final remote = FocusNode();
    final dialog = FocusNode();
    final sent = <KeyEvent>[];
    var allowed = true;
    KeyEventResult route(KeyEvent event) => keys.route(event,
        remoteFocused: remote.hasPrimaryFocus,
        allowed: allowed,
        release: sent.add);
    FocusManager.instance.addEarlyKeyEventHandler(route);
    addTearDown(() {
      FocusManager.instance.removeEarlyKeyEventHandler(route);
      remote.dispose();
      dialog.dispose();
    });
    await tester.pumpWidget(Column(children: [
      Focus(
          focusNode: remote,
          autofocus: true,
          onKeyEvent: (_, e) {
            sent.add(e);
            return KeyEventResult.handled;
          },
          child: const SizedBox()),
      Focus(focusNode: dialog, child: const SizedBox()),
    ]));
    await tester.pump();
    const arrow = LogicalKeyboardKey.arrowRight;
    await tester.sendKeyDownEvent(arrow);
    dialog.requestFocus();
    await tester.pump();
    await tester.sendKeyUpEvent(arrow);
    expect(sent, [isA<KeyDownEvent>(), isA<KeyUpEvent>()]);
    sent.clear();

    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyDownEvent(arrow);
    remote.requestFocus();
    await tester.pump();
    await tester.sendKeyRepeatEvent(arrow);
    await tester.sendKeyUpEvent(arrow);
    expect(sent, isEmpty);
    await tester.sendKeyDownEvent(arrow);
    dialog.requestFocus();
    await tester.pump();
    allowed = false;
    await tester.sendKeyUpEvent(arrow);
    expect(sent, [isA<KeyDownEvent>()]);
  });

  test('iOS never turns discarded input padding into remote deletions', () {
    final padding = '1' * 1024;
    expect(iosSessionEdit(padding, '你好'), (backspaces: 0, text: '你好'));
    expect(iosSessionEdit('${padding}old', '1 paste'),
        (backspaces: 0, text: '1 paste'));
    expect(iosSessionEdit(padding, padding.substring(1)),
        (backspaces: 1, text: ''));
  });

  test('iOS backspaces once per complete emoji', () {
    expect(iosSessionEdit('A😀', 'A'), (backspaces: 1, text: ''));
    expect(iosSessionEdit('111👍🏽', '111'), (backspaces: 1, text: ''));
  });

  test('iOS replaces the whole emoji even with a shared surrogate', () {
    expect(iosSessionEdit('A😀', 'A😁'), (backspaces: 1, text: '😁'));
    expect(iosSessionEdit('111A😀1', '111A😁1'), (backspaces: 2, text: '😁1'));
    expect(iosSessionEdit('👍🏽', '👍🏻'), (backspaces: 1, text: '👍🏻'));
  });

  test('iOS keeps padding and measures composing ranges in UTF-16', () {
    expect(iosSessionEdit('111', '11'), (backspaces: 1, text: ''));
    expect(iosSessionEdit('111你1', '111你12'), (backspaces: 0, text: '2'));
    expect(iosSessionEdit('111ni', '111你'), (backspaces: 2, text: '你'));
    expect(iosSessionEdit('111ni', '111你', composingLength: 2), isNull);
    expect(iosSessionEdit('111', '111😀', composingLength: 2),
        (backspaces: 0, text: '😀'));
  });

  test('Android input sends corrections and completed compositions', () {
    const pad = '1111';
    expect(paddedSessionEdit('${pad}teh', '${pad}the', pad),
        (backspaces: 2, text: 'he'));
    expect(paddedSessionEdit('${pad}ni', '$pad你', pad),
        (backspaces: 2, text: '你'));
    expect(paddedSessionEdit('$pad👋🏻', '$pad👋🏽', pad),
        (backspaces: 1, text: '👋🏽'));
  });

  test('Android backspace and paste do not replay the input buffer', () {
    final pad = '1' * 1024;
    expect(paddedSessionEdit(pad, pad.substring(1), pad),
        (backspaces: 1, text: ''));
    expect(paddedSessionEdit('${pad}old', '1 paste', pad),
        (backspaces: 0, text: '1 paste'));
    expect(paddedSessionEdit(pad.substring(1), '1 paste', pad),
        (backspaces: 0, text: '1 paste'));
    expect(paddedSessionEdit(pad, '${pad}abc', pad),
        (backspaces: 0, text: 'abc'));
  });

  test('Shift types the character printed on the computer keyboard', () {
    const keys = "az`1234567890-=[]\\;',./";
    final strokes = keys
        .split('')
        .map((key) => sessionKeyboardStroke(key, {'Shift'}, literalText: true));
    expect(strokes.map((s) => s.key).join(), r'AZ~!@#$%^&*()_+{}|:"<>?');
    expect(strokes.any((s) => s.shift), isFalse);
    expect(sessionKeyboardStroke('a', {}, literalText: true),
        (key: 'a', shift: false));
  });

  test('shortcuts, navigation and non-literal hosts keep Shift', () {
    for (final modifier in ['Control', '⌘', 'Option']) {
      expect(sessionKeyboardStroke('z', {modifier, 'Shift'}, literalText: true),
          (key: 'z', shift: true));
    }
    expect(sessionKeyboardStroke('`', {'⌘'}, literalText: true),
        (key: '`', shift: false));
    expect(sessionKeyboardStroke('`', {'Control', 'Shift'}, literalText: true),
        (key: '`', shift: true));
    expect(sessionKeyboardStroke('VK_LEFT', {'Shift'}, literalText: true),
        (key: 'VK_LEFT', shift: true));
    expect(sessionKeyboardStroke('1', {'Shift'}, literalText: false),
        (key: '1', shift: true));
  });
}
