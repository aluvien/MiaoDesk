import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/remote_input.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Model extends Fake implements FfiModel {
  @override
  bool get touchMode => true;
  @override
  bool get isPeerMobile => false;
  @override
  bool get isPeerAndroid => false;
}

class _Canvas extends Fake implements CanvasModel {
  final offsets = <Offset>[];
  @override
  bool get locked => false;
  @override
  dynamic panX(double dx) => offsets.add(Offset(dx, 0));
  @override
  dynamic panY(double dy) => offsets.add(Offset(0, dy));
}

class _Cursor extends Fake implements CursorModel {
  final moves = <Offset>[];
  Completer<bool>? pending;
  @override
  bool isInRemoteRect(Offset offset) => true;
  @override
  bool shouldBlock(double x, double y) => false;
  @override
  Future<bool> move(double x, double y) {
    moves.add(Offset(x, y));
    return pending?.future ?? Future.value(true);
  }
}

class _Input extends Fake implements InputModel {
  final events = <String>[];
  @override
  bool shouldIgnoreTouchTap(Offset pos) => false;
  @override
  Future<void> tapDown(MouseButtons button) async => events.add('down');
  @override
  Future<void> tapUp(MouseButtons button) async => events.add('up');
}

class _Session extends Fake implements FFI {
  @override
  final _Model ffiModel = _Model();
  @override
  final _Canvas canvasModel = _Canvas();
  @override
  final _Cursor cursorModel = _Cursor();
  @override
  final _Input inputModel = _Input();
}

void main() {
  testWidgets('single touch still clicks once', (tester) async {
    final mobile = isMobile;
    isMobile = true;
    addTearDown(() => isMobile = mobile);
    final session = _Session();
    await tester.pumpWidget(MaterialApp(home: RawTouchGestureDetectorRegion(
      ffi: session, child: const ColoredBox(color: Colors.black))));
    await tester.tapAt(const Offset(110, 120));
    await tester.pump(const Duration(milliseconds: 600));
    expect(session.cursorModel.moves, [const Offset(110, 120)]);
    expect(session.inputModel.events, ['down', 'up']);
  });

  testWidgets('quick swipe pans locally without remote input', (tester) async {
    final mobile = isMobile;
    isMobile = true;
    addTearDown(() => isMobile = mobile);
    final session = _Session();
    await tester.pumpWidget(MaterialApp(home: RawTouchGestureDetectorRegion(
      ffi: session, child: const ColoredBox(color: Colors.black))));
    final finger = await tester.startGesture(const Offset(100, 100));
    await finger.moveBy(const Offset(40, 0));
    await finger.moveBy(const Offset(30, 10));
    await finger.up();
    await tester.pump(const Duration(milliseconds: 600));
    expect(session.canvasModel.offsets, isNotEmpty);
    expect(session.cursorModel.moves, isEmpty);
    expect(session.inputModel.events, isEmpty);
  });

  for (final cancel in [false, true]) {
    testWidgets('long press drag releases on ${cancel ? 'cancel' : 'up'}', (tester) async {
      final mobile = isMobile;
      isMobile = true;
      addTearDown(() => isMobile = mobile);
      final session = _Session();
      await tester.pumpWidget(MaterialApp(home: RawTouchGestureDetectorRegion(
        ffi: session, child: const ColoredBox(color: Colors.black))));
      final finger = await tester.startGesture(const Offset(100, 100));
      await tester.pump(const Duration(milliseconds: 600));
      await finger.moveBy(const Offset(30, 10));
      await tester.pump();
      if (cancel) { await finger.cancel(); } else { await finger.up(); }
      await tester.pump();
      expect(session.inputModel.events, ['down', 'up']);
      expect(session.cursorModel.moves, contains(const Offset(130, 110)));
    });
  }
  testWidgets('cancel while drag press is pending releases without a late move', (tester) async {
    final mobile = isMobile;
    isMobile = true;
    addTearDown(() => isMobile = mobile);
    final session = _Session();
    final pending = Completer<bool>();
    session.cursorModel.pending = pending;
    await tester.pumpWidget(MaterialApp(home: RawTouchGestureDetectorRegion(
      ffi: session, child: const ColoredBox(color: Colors.black))));
    final finger = await tester.startGesture(const Offset(100, 100));
    await tester.pump(const Duration(milliseconds: 600));
    await finger.moveBy(const Offset(30, 10));
    await finger.cancel();
    pending.complete(true);
    await tester.pump();
    expect(session.inputModel.events, ['down', 'up']);
    expect(session.cursorModel.moves, [const Offset(100, 100)]);
  });

}
