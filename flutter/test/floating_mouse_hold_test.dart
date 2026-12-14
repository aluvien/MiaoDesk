@TestOn('browser')

import 'dart:async';
import 'dart:js' as js;

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/widgets/remote_input.dart';
import 'package:flutter_hbb/mobile/widgets/floating_mouse_widgets.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Input extends Fake implements InputModel {
  final events = <(String, MouseButtons)>[];

  @override
  Future<void> tapDown(MouseButtons button) async =>
      events.add(('down', button));

  @override
  Future<void> tapUp(MouseButtons button) async => events.add(('up', button));
}

class _FFI extends Fake implements FFI {}

class _Cursor extends CursorModel {
  _Cursor(FFI ffi) : super(WeakReference(ffi));
  final syncs = <Completer<void>>[];

  @override
  Future<void> syncCursorPosition() {
    final sync = Completer<void>();
    syncs.add(sync);
    return sync.future;
  }
}

void main() {
  setUp(() {
    isSpecialHoldDragActive = false;
    js.context['isMobile'] = js.allowInterop(() => true);
    js.context['getByName'] =
        js.allowInterop((String name, [String? key]) => '');
    js.context['setByName'] = js.allowInterop((String name, dynamic value) {});
  });
  tearDown(() {
    isSpecialHoldDragActive = false;
    for (final name in ['isMobile', 'getByName', 'setByName']) {
      js.context.deleteProperty(name);
    }
  });

  testWidgets('each mouse button keeps its first finger until release',
      (tester) async {
    final ffi = _FFI();
    final input = _Input();
    final cursor = _Cursor(ffi);
    await tester.pumpWidget(MaterialApp(
      home: Stack(children: [
        for (final left in [true, false])
          FloatingLeftRightButton(
              isLeft: left, inputModel: input, cursorModel: cursor),
      ]),
    ));
    await tester.pump();
    final buttons = find.byType(FloatingLeftRightButton);
    final left = tester.getCenter(buttons.first);
    final right = tester.getCenter(buttons.last);
    final primary = await tester.startGesture(left);
    final secondary = await tester.startGesture(right);
    await primary.moveBy(Offset.zero);
    await secondary.moveBy(const Offset(1, 1));
    await tester.pump(const Duration(milliseconds: 201));
    for (final sync in cursor.syncs) {
      sync.complete();
    }
    await tester.pump();
    final stray = await tester.startGesture(left);
    await stray.moveBy(const Offset(30, 0));
    await stray.cancel();
    await (await tester.startGesture(right)).up();
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.getCenter(buttons.first), left);
    expect(tester.getCenter(buttons.last), right);
    expect(input.events,
        [('down', MouseButtons.left), ('down', MouseButtons.right)]);
    await secondary.up();
    await primary.up();
    final drag = await tester.startGesture(left);
    await drag.moveBy(const Offset(-2, 0));
    await drag.moveBy(const Offset(-28, 0));
    await drag.up();
    await tester.pump();
    expect(tester.getCenter(buttons.first), left - const Offset(30, 0));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
    expect(input.events.skip(2),
        [('up', MouseButtons.right), ('up', MouseButtons.left)]);
  });

  for (final end in ['release', 'cancel', 'dispose']) {
    testWidgets('pending hold cannot press after $end', (tester) async {
      final cancel = end == 'cancel';
      final ffi = _FFI();
      final input = _Input();
      final cursor = _Cursor(ffi);
      final button = cancel ? MouseButtons.right : MouseButtons.left;
      await tester.pumpWidget(MaterialApp(
        home: Stack(children: [
          FloatingLeftRightButton(
              isLeft: !cancel, inputModel: input, cursorModel: cursor),
        ]),
      ));
      await tester.pump();
      final target = find.byType(FloatingLeftRightButton);
      final first = await tester.startGesture(tester.getCenter(target));
      await tester.pump(const Duration(milliseconds: 201));
      expect(cursor.syncs, hasLength(1));
      if (end == 'dispose') {
        await tester.pumpWidget(const SizedBox());
        cursor.syncs.single.complete();
        await tester.pump(const Duration(milliseconds: 1));
        expect(input.events, isEmpty);
        return;
      }
      if (cancel) {
        await first.cancel();
      } else {
        await first.up();
      }
      // A new press must not make the old synchronization valid again.
      final second = await tester.startGesture(tester.getCenter(target));
      await tester.pump(const Duration(milliseconds: 201));
      cursor.syncs.first.complete();
      await tester.pump();
      expect(input.events, isEmpty);
      cursor.syncs.last.complete();
      await tester.pump();
      expect(input.events, [('down', button)]);
      await second.up();
      expect(input.events, [('down', button), ('up', button)]);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 1));
      expect(input.events, [('down', button), ('up', button)]);
    });
  }
}
