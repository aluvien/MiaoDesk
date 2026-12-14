import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/widgets/floating_mouse.dart';
import 'package:flutter_hbb/mobile/widgets/floating_mouse_widgets.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _FfiModel extends Fake implements FfiModel {
  @override
  late VirtualMouseMode virtualMouseMode = VirtualMouseMode(this);

  @override
  bool get isPeerAndroid => false;

  @override
  Rect? displaysRect() => null;
}

class _Canvas extends Fake implements CanvasModel {
  @override
  double get scale => 1.0;

  @override
  double getAdjustY() => 0;
}

class _Input extends Fake implements InputModel {
  final mouseOffsets = <Offset>[];
  final buttons = <MouseButtons>[];
  final releases = <MouseButtons>[];
  final wheel = <int>[];

  @override
  Future<void> scroll(int y) async => wheel.add(y);

  @override
  Future<void> tapDown(MouseButtons button) async => buttons.add(button);

  @override
  Future<void> tapUp(MouseButtons button) async => releases.add(button);

  @override
  Map<String, dynamic>? handleMouse(
    Map<String, dynamic> evt,
    Offset offset, {
    bool onExit = false,
    bool moveCanvas = true,
    bool edgeScroll = false,
  }) {
    mouseOffsets.add(offset);
    return null;
  }
}

class _Cursor extends Fake implements CursorModel {
  @override
  set blockEvents(bool v) {}

  @override
  final blockedRects = <Rect>[];

  @override
  addBlockedRect(Rect rect) => blockedRects.add(rect);

  @override
  removeBlockedRect(Rect rect) => blockedRects.remove(rect);

  @override
  double get hotx => 0;

  @override
  double get hoty => 0;

  @override
  ui.Image? get image => null;
}

class _Ffi extends Fake implements FFI {
  @override
  final ffiModel = _FfiModel();

  @override
  final canvasModel = _Canvas();

  @override
  InputModel get inputModel => input;

  final input = _Input();

  @override
  final cursorModel = _Cursor();
}

void main() {
  // The cursor model is a ChangeNotifier in production, but a fake here, so the
  // provider check that asks for ChangeNotifierProvider would reject it.
  Provider.debugCheckInvalidValueType = null;

  testWidgets('wheel arrows scroll once, while cancelling or dragging never taps',
      (tester) async {
    final ffi = _Ffi();
    ffi.ffiModel.virtualMouseMode.setShowVirtualMouse(true);
    await tester.pumpWidget(MaterialApp(
      home: Provider<CursorModel>.value(
        value: ffi.cursorModel,
        child: Stack(children: [FloatingMouse(ffi: ffi)]),
      ),
    ));
    await tester.pump();
    final up = find.byIcon(Icons.arrow_drop_up_rounded);
    final down = find.byIcon(Icons.arrow_drop_down_rounded);
    await tester.tap(up);
    await tester.pump();
    await tester.tap(down);
    await tester.pump();
    expect(ffi.input.wheel, [1, -1]);

    final cancelled = await tester.startGesture(tester.getCenter(up));
    await cancelled.cancel();
    await tester.pump();
    expect(ffi.input.wheel, [1, -1]);
    final turn = await tester.startGesture(tester.getCenter(up));
    await turn.moveBy(const Offset(30, 0));
    await tester.pump();
    expect(ffi.input.wheel.last, -1);
    expect(ffi.input.wheel, hasLength(3));
    await turn.up();
    await tester.pump();
    expect(ffi.input.wheel, [1, -1, -1]);
    expect(ffi.input.buttons, isEmpty);

    final wheel = await tester.startGesture(tester.getCenter(up));
    final left = await tester.startGesture(
        tester.getTopLeft(find.byType(MouseBody)) + const Offset(20, 30));
    await wheel.moveBy(const Offset(30, 0));
    await tester.pump();
    await left.up();
    await wheel.up();
    expect(ffi.input.releases, [MouseButtons.left]);
    expect(ffi.input.wheel, [1, -1, -1]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('only the original touch or hiding releases a virtual button',
      (tester) async {
    for (final button in [MouseButtons.left, MouseButtons.wheel]) {
      final ffi = _Ffi();
      final mode = ffi.ffiModel.virtualMouseMode;
      mode.setShowVirtualMouse(true);
      final touch = button == MouseButtons.left;
      await tester.pumpWidget(MaterialApp(
        home: Provider<CursorModel>.value(
          value: ffi.cursorModel,
          child: Stack(children: [
            if (touch)
              FloatingMouse(ffi: ffi)
            else
              FloatingWheel(
                  inputModel: ffi.input, cursorModel: ffi.cursorModel),
          ]),
        ),
      ));
      await tester.pump();
      final point = touch
          ? tester.getTopLeft(find.byType(MouseBody)) + const Offset(20, 30)
          : tester.getCenter(find.byType(FloatingWheel));
      final first = await tester.startGesture(point);
      final replay = await tester.startGesture(point);
      await replay.cancel();
      expect(ffi.input.buttons, [button]);
      expect(ffi.input.releases, isEmpty);
      await tester.pumpWidget(const SizedBox());
      expect(ffi.input.releases, [button]);
      await first.moveBy(const Offset(5, 0));
      await first.up();
      expect(ffi.input.releases, [button]);
    }
  });

  testWidgets('keyboard lift keeps the touch mouse and its click together',
      (tester) async {
    final ffi = _Ffi();
    ffi.ffiModel.virtualMouseMode.setShowVirtualMouse(true);
    const area = Rect.fromLTWH(0, 120, 800, 118);
    await tester.pumpWidget(MaterialApp(
        home: Provider<CursorModel>.value(
            value: ffi.cursorModel,
            child: Transform.translate(
                offset: Offset(0, -area.top),
                child: MobileMouseViewport(
                    bounds: area,
                    child: Stack(children: [FloatingMouse(ffi: ffi)]))))));
    await tester.pump();
    await tester.pump();
    final body = tester.getRect(find.byType(MouseBody));
    expect(body.top, greaterThanOrEqualTo(0));
    expect(body.bottom, lessThanOrEqualTo(area.height));
    final cursor = tester.getTopLeft(find.byType(CursorPaint));
    await tester.tapAt(body.topLeft + const Offset(20, 30));
    expect(ffi.input.mouseOffsets.last, cursor + area.topLeft);
    expect(ffi.input.buttons, [MouseButtons.left]);
    expect(ffi.input.releases, [MouseButtons.left]);
    await tester.pumpWidget(const SizedBox());
  });

  // The handle draws its own arrow, and the canvas draws the peer cursor from
  // the offsets this widget reports. The two only line up while the reported
  // point is the handle position inside the canvas instead of the window.
  testWidgets('virtual mouse reports the handle in canvas coordinates',
      (tester) async {
    const safeArea = Offset(20, 40);
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(left: 20, top: 40);
    addTearDown(tester.view.reset);

    final ffi = _Ffi();
    ffi.ffiModel.virtualMouseMode.setShowVirtualMouse(true);
    await tester.pumpWidget(MaterialApp(
      home: Provider<CursorModel>.value(
        value: ffi.cursorModel,
        child: Padding(
          padding: EdgeInsets.only(left: safeArea.dx, top: safeArea.dy),
          child: Stack(children: [FloatingMouse(ffi: ffi)]),
        ),
      ),
    ));
    await tester.pump();

    final handle = find.byType(CursorPaint);
    expect(handle, findsOneWidget);
    final handleTopLeft = tester.getTopLeft(handle);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();
    expect(handle, findsNothing);
    final blocked = ffi.cursorModel.blockedRects;
    expect(blocked.single.contains(tester.getCenter(find.byIcon(Icons.mouse))),
        isTrue);
    expect(blocked.single.contains(handleTopLeft + const Offset(40, 60)),
        isFalse);
    await tester.tap(find.byIcon(Icons.mouse));
    await tester.pump();
    expect(tester.getTopLeft(handle), handleTopLeft);

    final body = tester.getRect(find.byType(MouseBody));
    final point = body.topLeft + const Offset(28, 35);
    final first = await tester.startGesture(point, pointer: 11);
    final replay = await tester.startGesture(point, pointer: 111);
    await replay.moveBy(const Offset(0, -18));
    await tester.pump();
    expect(tester.getTopLeft(handle), handleTopLeft);
    expect(ffi.input.mouseOffsets.single, handleTopLeft - safeArea);
    await first.moveBy(const Offset(0, -12));
    await tester.pump();
    expect(tester.getTopLeft(handle), handleTopLeft - const Offset(0, 12));
    await tester.pump(const Duration(seconds: 8));
    expect(handle, findsOneWidget);
    await first.up();
    await replay.up();
    await tester.pump();
    expect(ffi.input.buttons, [MouseButtons.left]);
    expect(ffi.input.releases, [MouseButtons.left]);
    expect(ffi.input.mouseOffsets.last,
        handleTopLeft - safeArea - const Offset(0, 12));

    final pad = body.bottomCenter - Offset(0, body.height / 6);
    final gesture = await tester.startGesture(pad);
    final extra = await tester.startGesture(pad + const Offset(15, 0));
    await extra.moveBy(const Offset(0, -18));
    await tester.pump();
    expect(tester.getTopLeft(handle), handleTopLeft - const Offset(0, 12));
    await extra.cancel();
    await tester.pump();
    await gesture.moveBy(const Offset(0, -20));
    await tester.pump();

    final moved = tester.getTopLeft(handle);
    expect(moved, handleTopLeft - const Offset(0, 32));
    final reported = ffi.input.mouseOffsets.last;
    expect(reported.dx, moreOrLessEquals(moved.dx - safeArea.dx));
    expect(reported.dy, moreOrLessEquals(moved.dy - safeArea.dy));

    await gesture.up();
    await tester.pump(const Duration(seconds: 8));
    final icon = find.byIcon(Icons.mouse);
    final oldCenter = tester.getCenter(icon);
    await tester.drag(icon, const Offset(-100, 0));
    await tester.pump();
    expect(blocked.single.contains(oldCenter), isFalse);
    expect(blocked.single.contains(tester.getCenter(icon)), isTrue);
    ffi.ffiModel.virtualMouseMode.setShowVirtualMouse(false);
    await tester.pump();
    expect(blocked, isEmpty);
    ffi.ffiModel.virtualMouseMode.setShowVirtualMouse(true);
    await tester.pump();
    expect(blocked.single, tester.getRect(find.byType(MouseBody)));
    await tester.pumpWidget(const SizedBox());
    expect(blocked, isEmpty);
    await tester.pump();
  });
}
