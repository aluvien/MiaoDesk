// This floating mouse widget simulates a physical mouse when connecting from mobile to desktop in touch mode.

import 'dart:async';
import 'dart:math';
import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/utils/image.dart';
import 'package:provider/provider.dart';
import 'floating_mouse_widgets.dart' show MobileMouseViewport;

const int _kDotCount = 60;
const double _kDotAngle = 2 * pi / _kDotCount;
const _mouseFill = Color(0xffdce9ff);
const _mouseLine = Color(0xff898d94);
const _mousePressed = Color(0xff85b6ff);
const double _baseMouseWidth = 112;
const double _baseMouseHeight = 90;
const double kScaleMax = 1.8;
const double kScaleMin = 0.8;

double? _tryParseCoordinateFromEvt(Map<String, dynamic>? evt, String key) {
  if (evt == null) return null;
  final coord = evt[key];
  if (coord == null) return null;
  return double.tryParse(coord);
}

class FloatingMouse extends StatefulWidget {
  final FFI ffi;
  const FloatingMouse({
    super.key,
    required this.ffi,
  });

  @override
  State<FloatingMouse> createState() => _FloatingMouseState();
}

class _CanvasScrollState {
  static const double speedPressed = 3.0;
  final InputModel inputModel;
  final CanvasModel canvasModel;
  final int _intervalMillis = 30;
  Timer? _timer;
  double _dx = 0;
  double _dy = 0;
  double _speed = 1.0;
  Rect _displayRect = Rect.zero;
  Offset _mouseGlobalPosition = Offset.zero;

  _CanvasScrollState({required this.inputModel, required this.canvasModel});

  double get step => 5.0 * canvasModel.scale;

  set scrollX(double speed) {
    _dx = step;
    setSpeed(speed);
  }

  set scrollY(double speed) {
    _dy = step;
    setSpeed(speed);
  }

  void tryCancel() {
    _dx = 0;
    _dy = 0;
    if (_timer == null) return;
    _timer?.cancel();
    _timer = null;
  }

  void setPressedSpeed() {
    setSpeed(_speed > 0
        ? _CanvasScrollState.speedPressed
        : -_CanvasScrollState.speedPressed);
  }

  void setReleasedSpeed() {
    setSpeed(_speed > 0 ? 1.0 : -1.0);
  }

  void setSpeed(double newSpeed) {
    _speed = newSpeed;
    if (_speed > 0) {
      _speed = _speed.clamp(0.1, 10.0);
    } else {
      _speed = _speed.clamp(-10.0, -0.1);
    }
    if (_dx != 0) {
      _dx = step * _speed;
    } else if (_dy != 0) {
      _dy = step * _speed;
    }
  }

  void tryStart(Rect displayRect, Offset mouseGlobalPosition) {
    _displayRect = displayRect;
    _mouseGlobalPosition = mouseGlobalPosition;
    if (_timer != null) return;
    _timer = Timer.periodic(Duration(milliseconds: _intervalMillis), (timer) {
      if (_dx == 0 && _dy == 0) {
        tryCancel();
      } else {
        if (_dx != 0) {
          canvasModel.panX(_dx);
        }
        if (_dy != 0) {
          canvasModel.panY(_dy);
        }
        final evt = inputModel.processEventToPeer(
            InputModel.getMouseEventMove(), _mouseGlobalPosition,
            moveCanvas: false);
        if (shouldCancelScrollTimer(evt)) {
          tryCancel();
        }
      }
    });
  }

  bool shouldCancelScrollTimer(Map<String, dynamic>? evt) {
    if (evt == null) {
      return true;
    }
    double s = canvasModel.scale;
    assert(s > 0, 'canvasModel.scale should always be positive');
    if (s <= 0) {
      return true;
    }
    if (_dx != 0) {
      final x = _tryParseCoordinateFromEvt(evt, 'x');
      if (x == null) {
        return true;
      } else {
        if (_dx < 0) {
          if (isDoubleEqual(_displayRect.right - 1, x)) {
            return true;
          } else {
            final dxDisplay = _dx / s;
            if ((x - dxDisplay) > (_displayRect.right - 1)) {
              canvasModel.panX((x - _displayRect.right + 1) * s);
              return true;
            }
          }
        } else {
          if (isDoubleEqual(x, _displayRect.left)) {
            return true;
          } else {
            final dxDisplay = _dx / s;
            if ((x - dxDisplay) < _displayRect.left) {
              canvasModel.panX((x - _displayRect.left) * s);
              return true;
            }
          }
        }
      }
    }
    if (_dy != 0) {
      final y = _tryParseCoordinateFromEvt(evt, 'y');
      if (y == null) {
        return true;
      } else {
        if (_dy < 0) {
          if (isDoubleEqual(_displayRect.bottom - 1, y)) {
            return true;
          } else {
            final dyDisplay = _dy / s;
            if ((y - dyDisplay) > (_displayRect.bottom - 1)) {
              canvasModel.panY((y - _displayRect.bottom + 1) * s);
              return true;
            }
          }
        } else {
          if (isDoubleEqual(y, _displayRect.top)) {
            return true;
          } else {
            final dyDisplay = _dy / s;
            if ((y - dyDisplay) < _displayRect.top) {
              canvasModel.panY((y - _displayRect.top) * s);
              return true;
            }
          }
        }
      }
    }
    return false;
  }
}

class _FloatingMouseState extends State<FloatingMouse> {
  Rect? _lastBlockedRect;
  final GlobalKey _scrollWheelUpKey = GlobalKey();
  final GlobalKey _scrollWheelDownKey = GlobalKey();
  final GlobalKey _mouseWidgetKey = GlobalKey();

  Offset _position = Offset.zero;
  Rect? _keyboardArea;
  bool _isInitialized = false;
  double get _mouseScale {
    final scale = min(1.45 * _virtualMouseMode.virtualMouseScale,
        _canvasSize.shortestSide / _baseMouseWidth);
    final area = _keyboardArea;
    return area == null ? scale : min(scale, area.height / _baseMouseHeight);
  }

  Offset get _visiblePosition {
    final area = _keyboardArea;
    if (area == null) return _position;
    return Offset(_position.dx.clamp(0.0, max(0.0, area.width - mouseWidth)),
        _position.dy.clamp(area.top, max(area.top, area.bottom - mouseHeight)));
  }

  bool _isExpanded = true;
  final _mousePointers = <int>{};
  ({int pointer, Offset start, int direction})? _wheelPress;
  bool _isScrolling = false;
  Offset? _scrollCenter;
  double _snappedPointerAngle = 0.0;
  double? _lastSnappedAngle;
  late final _CanvasScrollState _canvasScrollState;
  Orientation? _previousOrientation;
  Timer? _collapseTimer;
  late final VirtualMouseMode _virtualMouseMode;

  void _resetCollapseTimer() {
    _collapseTimer?.cancel();
    if (_isExpanded && _mousePointers.isEmpty) {
      _collapseTimer = Timer(const Duration(seconds: 7), () {
        if (mounted && _isExpanded) {
          setState(() => _isExpanded = false);
        }
      });
    }
  }

  double get mouseWidth => _baseMouseWidth * _mouseScale;
  double get mouseHeight => _baseMouseHeight * _mouseScale;

  InputModel get _inputModel => widget.ffi.inputModel;
  CursorModel get _cursorModel => widget.ffi.cursorModel;
  CanvasModel get _canvasModel => widget.ffi.canvasModel;

  // Keep a single drag origin. Collapsing only changes the presentation.
  Offset get _handleOffset =>
      _isExpanded ? Offset.zero : Offset(mouseWidth - 25 * _mouseScale, 0);

  @override
  void initState() {
    super.initState();
    _virtualMouseMode = widget.ffi.ffiModel.virtualMouseMode;
    _virtualMouseMode.addListener(_onVirtualMouseModeChanged);
    _canvasScrollState =
        _CanvasScrollState(inputModel: _inputModel, canvasModel: _canvasModel);
    _cursorModel.blockEvents = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _resetPosition();
      _resetCollapseTimer();
    });
  }

  void _onVirtualMouseModeChanged() {
    if (mounted) {
      if (!_virtualMouseMode.showVirtualMouse) {
        _mousePointers.clear();
        _tryCancelScrolling();
      }
      setState(() {
        if (_virtualMouseMode.showVirtualMouse) {
          _isExpanded = true;
          _resetCollapseTimer();
        } else {
          _clearBlockedRect();
          _collapseTimer?.cancel();
        }
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _keyboardArea = MobileMouseViewport.of(context);
    final currentOrientation = MediaQuery.of(context).orientation;
    if (_previousOrientation != null &&
        _previousOrientation != currentOrientation) {
      _resetPosition();
    }
    _previousOrientation = currentOrientation;
  }

  Size get _canvasSize {
    final media = MediaQuery.of(context);
    return Size(
        media.size.width - media.padding.horizontal,
        media.size.height -
            (media.orientation == Orientation.portrait
                ? media.padding.top / 2
                : 0));
  }

  void _resetPosition() {
    setState(() {
      final media = MediaQuery.of(context);
      final top =
          media.orientation == Orientation.portrait ? media.padding.top : 0;
      _position = Offset(
        (_canvasSize.width - mouseWidth) * .86,
        (media.size.height - top - mouseHeight) / 2,
      );
      _isInitialized = true;
    });
  }

  void _clearBlockedRect() {
    if (_lastBlockedRect != null) {
      _cursorModel.removeBlockedRect(_lastBlockedRect!);
      _lastBlockedRect = null;
    }
  }

  @override
  void dispose() {
    _clearBlockedRect();
    _virtualMouseMode.removeListener(_onVirtualMouseModeChanged);
    _canvasScrollState.tryCancel();
    _cursorModel.blockEvents = false;
    _collapseTimer?.cancel();
    super.dispose();
  }

  void _updateBlockedRect() {
    final context = _mouseWidgetKey.currentContext;
    if (context == null) return;
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.attached) return;

    final canvas = _keyboardArea == null ? null : this.context.findRenderObject();
    final newRect = renderBox.localToGlobal(Offset.zero, ancestor: canvas) &
        renderBox.size;

    if (newRect == _lastBlockedRect) return;
    _clearBlockedRect();
    _cursorModel.addBlockedRect(newRect);
    _lastBlockedRect = newRect;
  }

  // The handle and the image share a canvas. Reading the global render box
  // here would use the previous frame and include the session's top inset.
  Offset get _canvasPosition =>
      _visiblePosition - Offset(0, _canvasModel.getAdjustY());

  void _moveToCursor() {
    _inputModel.handleMouse(InputModel.getMouseEventMove(), _canvasPosition,
        moveCanvas: false);
  }

  static Offset? _getPositionFromMouseRetEvt(Map<String, dynamic>? evt) {
    final x = _tryParseCoordinateFromEvt(evt, 'x');
    final y = _tryParseCoordinateFromEvt(evt, 'y');
    if (x == null || y == null) {
      return null;
    }
    return Offset(x, y);
  }

  // Returns true if [value] is within 2.01 pixels of [edge].
  // We need this near check because it can make the auto scroll easier to trigger and control.
  bool _isValueNearEdge(double edge, double value) {
    return (value - edge).abs() < 2.01;
  }

  bool _isValueAtEdge(double edge, double value) {
    return (value - edge).abs() < 0.01;
  }

  bool _isValueAtOrOutsideEdge(double edge, double? value) {
    // If value is null, then consider it outside the edge.
    return value == null || isDoubleEqual(value, edge);
  }

  // If the mouse is very close to the edge of the display,
  // we can only start auto scroll when the mouse is at the edge of the screen.
  bool _shouldAutoScrollIfCursorNearRemoteEdge(double remoteEdge,
      double remoteValue, double localEdge, double localValue) {
    if ((remoteEdge - remoteValue).abs() < 100.0) {
      if (!_isValueAtEdge(localEdge, localValue)) {
        return false;
      }
    }
    return true;
  }

  void _onMoveUpdateDelta(Offset delta) {
    _resetCollapseTimer();
    final size = _canvasSize;
    Offset newPosition = _visiblePosition + delta;
    double minX = 0;
    final minY = _keyboardArea?.top ?? 0.0;
    double maxX = size.width - mouseWidth;
    final maxY = max(minY, (_keyboardArea?.bottom ?? size.height) - mouseHeight);
    newPosition = Offset(
      newPosition.dx.clamp(minX, maxX),
      newPosition.dy.clamp(minY, maxY),
    );
    setState(() {
      final isPositionChanged = !(isDoubleEqual(newPosition.dx, _position.dx) &&
          isDoubleEqual(newPosition.dy, _position.dy));
      _position = newPosition;
      if (!_isExpanded) {
        return;
      }

      Offset? positionInRemoteDisplay;
      if (isPositionChanged) {
        final evt = _inputModel.handleMouse(
            InputModel.getMouseEventMove(), _canvasPosition,
            moveCanvas: false);
        positionInRemoteDisplay = _getPositionFromMouseRetEvt(evt);
      }

      // Get the display rect
      final displayRect = widget.ffi.ffiModel.displaysRect();
      if (displayRect == null) {
        _canvasScrollState.tryCancel();
        return;
      }

      // Get the mouse global position and position in remote display
      if (positionInRemoteDisplay == null) {
        final evt = _inputModel.processEventToPeer(
            InputModel.getMouseEventMove(), _canvasPosition,
            moveCanvas: false);
        positionInRemoteDisplay = _getPositionFromMouseRetEvt(evt);
      }

      // Check if need to start auto canvas scroll
      // If:
      // 1. The mouse is near the edge of the screen.
      // 2. The position in remote display is in the rect of the display.
      // 3. If the remote cursor is near the edge of the remote display,
      //    then the local mouse must be at the edge of the screen.
      // Then start auto canvas scroll.
      if (_isValueNearEdge(minX, _position.dx)) {
        bool shouldStartScroll = true;
        if (_isValueAtOrOutsideEdge(
            displayRect.left, positionInRemoteDisplay?.dx)) {
          shouldStartScroll = false;
        }
        if (positionInRemoteDisplay != null) {
          if (!_shouldAutoScrollIfCursorNearRemoteEdge(displayRect.left,
              positionInRemoteDisplay.dx, minX, _position.dx)) {
            shouldStartScroll = false;
          }
        }
        if (!shouldStartScroll) {
          _canvasScrollState.tryCancel();
          return;
        }
        _canvasScrollState.scrollX = 1.0 * _CanvasScrollState.speedPressed;
      } else if (_isValueNearEdge(minY, _position.dy)) {
        bool shouldStartScroll = true;
        if (_isValueAtOrOutsideEdge(
            displayRect.top, positionInRemoteDisplay?.dy)) {
          shouldStartScroll = false;
        }
        if (positionInRemoteDisplay != null) {
          if (!_shouldAutoScrollIfCursorNearRemoteEdge(displayRect.top,
              positionInRemoteDisplay.dy, minY, _position.dy)) {
            shouldStartScroll = false;
          }
        }
        if (!shouldStartScroll) {
          _canvasScrollState.tryCancel();
          return;
        }
        _canvasScrollState.scrollY = 1.0 * _CanvasScrollState.speedPressed;
      } else if (_isValueNearEdge(maxX, _position.dx)) {
        bool shouldStartScroll = true;
        if (_isValueAtOrOutsideEdge(
            displayRect.right - 1, positionInRemoteDisplay?.dx)) {
          shouldStartScroll = false;
        }
        if (positionInRemoteDisplay != null) {
          if (!_shouldAutoScrollIfCursorNearRemoteEdge(displayRect.right - 1,
              positionInRemoteDisplay.dx, maxX, _position.dx)) {
            shouldStartScroll = false;
          }
        }
        if (!shouldStartScroll) {
          _canvasScrollState.tryCancel();
          return;
        }
        _canvasScrollState.scrollX = -1.0 * _CanvasScrollState.speedPressed;
      } else if (_isValueNearEdge(maxY, _position.dy)) {
        bool shouldStartScroll = true;
        if (_isValueAtOrOutsideEdge(
            displayRect.bottom - 1, positionInRemoteDisplay?.dy)) {
          shouldStartScroll = false;
        }
        if (positionInRemoteDisplay != null) {
          if (!_shouldAutoScrollIfCursorNearRemoteEdge(displayRect.bottom - 1,
              positionInRemoteDisplay.dy, maxY, _position.dy)) {
            shouldStartScroll = false;
          }
        }
        if (!shouldStartScroll) {
          _canvasScrollState.tryCancel();
          return;
        }
        _canvasScrollState.scrollY = -1.0 * _CanvasScrollState.speedPressed;
      } else {
        _canvasScrollState.tryCancel();
        return;
      }
      _canvasScrollState.tryStart(displayRect, _canvasPosition);
    });
  }

  void _onDragHandleUpdate(DragUpdateDetails details) =>
      _onMoveUpdateDelta(details.delta);

  void _onBodyPointerMoveUpdate(PointerMoveEvent event) {
    if (!mounted) return;
    // Android's AccessibilityListener replays size-1 touches at size 0.1.
    // Let only the replay move the handle, including on devices where the
    // original stream also delivers moves.
    if (isAndroid && event.size == 1) return;
    _onMoveUpdateDelta(event.delta);
  }

  bool _containsPosition(GlobalKey key, Offset pos) {
    final contextScroll = key.currentContext;
    if (contextScroll == null) return false;
    final RenderBox? scrollWheelBox =
        contextScroll.findRenderObject() as RenderBox?;
    if (scrollWheelBox == null || !scrollWheelBox.attached) return false;
    Rect rect = scrollWheelBox.localToGlobal(Offset.zero) & scrollWheelBox.size;
    return rect.contains(pos);
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (!_containsPosition(_mouseWidgetKey, event.position)) return;
    _mousePointers.add(event.pointer);
    _collapseTimer?.cancel();
    final up = _containsPosition(_scrollWheelUpKey, event.position);
    final onWheel = up || _containsPosition(_scrollWheelDownKey, event.position);
    if (_mousePointers.length > 1) {
      // Keep the button listener mounted until it can send its release.
      if (!onWheel) _tryCancelScrolling();
      return;
    }
    if (onWheel) {
      final contextMouse = _mouseWidgetKey.currentContext;
      if (contextMouse == null) return;
      final RenderBox? mouseBox = contextMouse.findRenderObject() as RenderBox?;
      if (mouseBox == null || !mouseBox.attached) return;

      // Only enter scroll mode when all RenderObjects are available.
      final Offset mouseTopLeft = mouseBox.localToGlobal(Offset.zero);
      final Size mouseSize = mouseBox.size;
      final Offset center =
          mouseTopLeft + Offset(mouseSize.width / 2, mouseSize.height / 2);

      final vector = event.position - center;
      final rawAngle = atan2(vector.dy, vector.dx);

      final closestDotIndex = (rawAngle / _kDotAngle).round();
      _lastSnappedAngle = closestDotIndex * _kDotAngle;

      _wheelPress =
          (pointer: event.pointer, start: event.position, direction: up ? 1 : -1);
      _cursorModel.blockEvents = true;
      _scrollCenter = center;
      _snappedPointerAngle = _lastSnappedAngle!;
    }
  }

  void _handlePointerMove(PointerMoveEvent event) {
    final press = _wheelPress;
    if (press == null || press.pointer != event.pointer) return;
    if (!_isScrolling) {
      if ((event.position - press.start).distance < kTouchSlop) return;
      setState(() => _isScrolling = true);
    }
    if (_scrollCenter == null || _lastSnappedAngle == null) {
      return;
    }

    final touchPosition = event.position;
    final vector = touchPosition - _scrollCenter!;
    final rawCurrentAngle = atan2(vector.dy, vector.dx);

    final closestDotIndex = (rawCurrentAngle / _kDotAngle).round();
    final snappedCurrentAngle = closestDotIndex * _kDotAngle;

    if (snappedCurrentAngle == _lastSnappedAngle) return;

    double deltaAngle = snappedCurrentAngle - _lastSnappedAngle!;

    if (deltaAngle.abs() > pi) {
      deltaAngle = (deltaAngle > 0) ? deltaAngle - 2 * pi : deltaAngle + 2 * pi;
    }

    _lastSnappedAngle = snappedCurrentAngle;

    setState(() {
      _snappedPointerAngle = snappedCurrentAngle;
      _inputModel.scroll(deltaAngle > 0 ? -1 : 1);
    });
  }

  void _tryCancelScrolling() {
    if (_wheelPress == null) return;
    setState(() {
      _wheelPress = null;
      _isScrolling = false;
      _cursorModel.blockEvents = false;
      _lastSnappedAngle = null;
      _scrollCenter = null;
    });
  }

  void _finishPointer(PointerEvent event) {
    if (!mounted || !_mousePointers.remove(event.pointer)) return;
    final press = _wheelPress;
    if (press != null && press.pointer == event.pointer) {
      if (event is PointerUpEvent && !_isScrolling) {
        _moveToCursor();
        _inputModel.scroll(press.direction);
      }
      _tryCancelScrolling();
    }
    _resetCollapseTimer();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isInitialized) {
      return const Offstage();
    }
    final virtualMouseMode = _virtualMouseMode;
    if (!virtualMouseMode.showVirtualMouse) {
      return const Offstage();
    }
    if (!_isScrolling) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && virtualMouseMode.showVirtualMouse) _updateBlockedRect();
      });
    }
    return Listener(
      onPointerDown: _isExpanded ? _handlePointerDown : null,
      onPointerMove: _handlePointerMove,
      onPointerUp: _finishPointer,
      onPointerCancel: _finishPointer,
      behavior: HitTestBehavior.translucent,
      child: Stack(
        children: [
          if (!_isScrolling)
            Positioned(
              left: _visiblePosition.dx + _handleOffset.dx,
              top: _visiblePosition.dy,
              child: _buildMouseWithHide(),
            ),
          if (_isScrolling && _scrollCenter != null)
            Positioned.fill(
              child: Builder(
                builder: (context) {
                  final RenderBox? customPaintBox =
                      context.findRenderObject() as RenderBox?;
                  if (customPaintBox == null || !customPaintBox.attached) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted && _isScrolling) setState(() {});
                    });
                    return const SizedBox.expand();
                  }
                  final Offset customPaintTopLeft =
                      customPaintBox.localToGlobal(Offset.zero);
                  final Offset localCenter =
                      _scrollCenter! - customPaintTopLeft;
                  return CustomPaint(
                    painter: DottedCirclePainter(
                      center: localCenter,
                      pointerAngle: _snappedPointerAngle,
                      scale: _mouseScale,
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMouseWithHide() {
    final s = _mouseScale;
    final chinese = Localizations.localeOf(context).languageCode == 'zh';
    if (!_isExpanded) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: _onDragHandleUpdate,
        onTap: () {
          setState(() => _isExpanded = true);
          _resetCollapseTimer();
        },
        child: Semantics(
          button: true,
          label: chinese ? '展开虚拟鼠标' : 'Expand virtual mouse',
          child: Container(
            key: _mouseWidgetKey,
            width: 25 * s,
            height: 25 * s,
            decoration: const BoxDecoration(
                color: Colors.black87, shape: BoxShape.circle),
            child: Icon(Icons.mouse, color: Colors.white, size: 17 * s),
          ),
        ),
      );
    }
    return SizedBox(
      width: mouseWidth,
      height: mouseHeight,
      child: Stack(children: [
        CursorPaint(scale: s),
        Positioned.fill(
            left: 10 * s,
            right: 22 * s,
            child: MouseBody(
              scrollWheelUpKey: _scrollWheelUpKey,
              scrollWheelDownKey: _scrollWheelDownKey,
              mouseWidgetKey: _mouseWidgetKey,
              moveToCursor: _moveToCursor,
              onPointerMoveUpdate: _onBodyPointerMoveUpdate,
              cancelCanvasScroll: _canvasScrollState.tryCancel,
              setCanvasScrollPressed: _canvasScrollState.setPressedSpeed,
              setCanvasScrollReleased: _canvasScrollState.setReleasedSpeed,
              inputModel: _inputModel,
              scale: s,
              resetCollapseTimer: _resetCollapseTimer,
            )),
        Positioned(
          right: 0,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (_mousePointers.isNotEmpty) return;
              _collapseTimer?.cancel();
              setState(() => _isExpanded = false);
            },
            child: Semantics(
              button: true,
              label: chinese ? '收起虚拟鼠标' : 'Collapse virtual mouse',
              child: Container(
                width: 20 * s,
                height: 20 * s,
                decoration: const BoxDecoration(
                    color: Colors.black87, shape: BoxShape.circle),
                child: Icon(Icons.close, color: Colors.white, size: 12 * s),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class MouseBody extends StatefulWidget {
  final GlobalKey scrollWheelUpKey;
  final GlobalKey scrollWheelDownKey;
  final GlobalKey mouseWidgetKey;
  final VoidCallback moveToCursor;
  final Function(PointerMoveEvent)? onPointerMoveUpdate;
  final Function()? cancelCanvasScroll;
  final Function()? setCanvasScrollPressed;
  final Function()? setCanvasScrollReleased;
  final InputModel? inputModel;
  final double scale;
  final Function()? resetCollapseTimer;
  const MouseBody({
    super.key,
    required this.scrollWheelUpKey,
    required this.scrollWheelDownKey,
    required this.mouseWidgetKey,
    required this.moveToCursor,
    required this.scale,
    this.inputModel,
    this.onPointerMoveUpdate,
    this.cancelCanvasScroll,
    this.setCanvasScrollPressed,
    this.setCanvasScrollReleased,
    this.resetCollapseTimer,
  });

  @override
  State<MouseBody> createState() => _MouseBodyState();
}

class _MouseBodyState extends State<MouseBody> {
  final _pressed = <MouseButtons, int>{};
  int? _dragPointer;

  void _move(int? owner, PointerMoveEvent event) {
    if (owner == null) return;
    // AccessibilityListener replays Android size-1 moves with a new ID.
    final replay = isAndroid && event.size == 0.1 &&
        event.pointer == owner + AccessibilityListener.offset;
    if (event.pointer == owner || replay) {
      widget.onPointerMoveUpdate?.call(event);
    }
  }

  void _endDrag(PointerEvent event) {
    if (_dragPointer != event.pointer) return;
    setState(() => _dragPointer = null);
    widget.setCanvasScrollReleased?.call();
  }

  @override
  void dispose() {
    for (final button in _pressed.keys) {
      widget.inputModel?.tapUp(button).catchError((Object error) {
        debugPrint('Failed to release virtual mouse button: $error');
      });
    }
    _pressed.clear();
    super.dispose();
  }

  Widget _button(MouseButtons button, {Widget? child}) {
    final model = widget.inputModel;
    void release(PointerEvent event) {
      if (_pressed[button] != event.pointer) return;
      setState(() => _pressed.remove(button));
      model?.tapUp(button);
      widget.cancelCanvasScroll?.call();
    }

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerMove: (event) => _move(_pressed[button], event),
      onPointerDown: model == null
          ? null
          : (event) {
              if (_pressed.containsKey(button)) return;
              widget.resetCollapseTimer?.call();
              setState(() => _pressed[button] = event.pointer);
              widget.moveToCursor();
              model.tapDown(button);
            },
      onPointerUp: model == null ? null : release,
      onPointerCancel: model == null ? null : release,
      child: ColoredBox(
        color: _pressed.containsKey(button) ? _mousePressed : _mouseFill,
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.scale;
    final stroke = Border.all(color: _mouseLine, width: 1.6 * s);
    final radius = BorderRadius.circular(23 * s);
    Widget wheelPart(GlobalKey key, IconData icon) => Expanded(
        child: SizedBox.expand(
            key: key, child: Icon(icon, size: 13 * s, color: _mouseLine)));

    Widget centerControl(double top, double height, Widget child) => Positioned(
        top: top * s,
        left: 30 * s,
        width: 20 * s,
        height: height * s,
        child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
                color: _mouseFill,
                border: stroke,
                borderRadius: BorderRadius.circular(6 * s)),
            child: child));

    return DecoratedBox(
      key: widget.mouseWidgetKey,
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(border: stroke, borderRadius: radius),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(fit: StackFit.expand, children: [
          ColoredBox(
            color: _mouseLine,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                      height: 51 * s,
                      child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: _button(MouseButtons.left)),
                            SizedBox(width: 1.5 * s),
                            Expanded(child: _button(MouseButtons.right)),
                          ])),
                  SizedBox(height: 1.5 * s),
                  Expanded(
                      child: Listener(
                    onPointerMove: (event) => _move(_dragPointer, event),
                    onPointerDown: widget.inputModel != null
                        ? (event) {
                            if (_dragPointer != null) return;
                            widget.resetCollapseTimer?.call();
                            setState(() => _dragPointer = event.pointer);
                            widget.setCanvasScrollPressed?.call();
                          }
                        : null,
                    onPointerUp: _endDrag,
                    onPointerCancel: _endDrag,
                    behavior: HitTestBehavior.opaque,
                    child: ColoredBox(
                        color: _dragPointer != null ? _mousePressed : _mouseFill),
                  )),
                ]),
          ),
          centerControl(
              8,
              27,
              Column(children: [
                wheelPart(widget.scrollWheelUpKey, Icons.arrow_drop_up_rounded),
                wheelPart(
                    widget.scrollWheelDownKey, Icons.arrow_drop_down_rounded),
              ])),
          centerControl(
              41,
              21,
              _button(MouseButtons.wheel,
                  child: Icon(Icons.drag_handle_rounded,
                      color: _mouseLine, size: 14 * s))),
        ]),
      ),
    );
  }
}

class DottedCirclePainter extends CustomPainter {
  final Offset center;
  final double pointerAngle;
  final double scale;
  final Offset? scrollWheelCenter;

  DottedCirclePainter(
      {required this.center,
      required this.pointerAngle,
      required this.scale,
      this.scrollWheelCenter});

  @override
  void paint(Canvas canvas, Size size) {
    final radius = 48.0 * scale;
    final circlePaint = Paint()
      ..color = Colors.grey.shade400
      ..style = PaintingStyle.fill;
    final pointerPaint = Paint()
      ..color = Colors.blue
      ..style = PaintingStyle.fill;

    const dotRadius = 2.5;
    for (int i = 0; i < _kDotCount; i += 3) {
      final angle = i * _kDotAngle;
      final dotX = center.dx + radius * cos(angle);
      final dotY = center.dy + radius * sin(angle);
      canvas.drawCircle(Offset(dotX, dotY), dotRadius, circlePaint);
    }

    final pointerX = center.dx + radius * cos(pointerAngle);
    final pointerY = center.dy + radius * sin(pointerAngle);
    final pointerPosition = Offset(pointerX, pointerY);
    canvas.drawCircle(pointerPosition, 8.0, pointerPaint);
  }

  @override
  bool shouldRepaint(covariant DottedCirclePainter oldDelegate) {
    return oldDelegate.pointerAngle != pointerAngle ||
        oldDelegate.center != center ||
        oldDelegate.scrollWheelCenter != scrollWheelCenter;
  }
}

// Painter for the bottom center indentation of the drag area
class BottomIndentPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.grey.withOpacity(0.7)
      ..style = PaintingStyle.fill;
    // Draw bottom semicircle
    final center = Offset(size.width / 2, size.height);
    canvas.drawArc(
      Rect.fromCenter(center: center, width: size.width, height: size.height),
      pi,
      pi,
      false,
      paint,
    );
    // Use background color to carve a circular notch in the middle
    final clearPaint = Paint()..blendMode = BlendMode.clear;
    canvas.drawCircle(Offset(size.width / 2, size.height - 10), 10, clearPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class CursorPaint extends StatelessWidget {
  final double scale;
  CursorPaint({super.key, required this.scale});

  @override
  Widget build(BuildContext context) {
    final cursorModel = Provider.of<CursorModel>(context);
    final image = cursorModel.image;
    if (image == null) {
      return IgnorePointer(
        child: Transform.translate(
          offset: Offset(-3 * scale, -3 * scale),
          child: Transform.rotate(
            angle: -pi / 6,
            child: Icon(Icons.navigation,
                color: Colors.white,
                size: 14 * scale,
                shadows: const [Shadow(color: Colors.black87, blurRadius: 2)]),
          ),
        ),
      );
    }
    assert(scale > 0, 'scale should always be positive');
    if (scale <= 0) {
      return const Offstage();
    }
    return CustomPaint(
      painter: ImagePainter(
          image: image,
          x: -cursorModel.hotx,
          y: -cursorModel.hoty,
          scale: scale),
    );
  }
}
