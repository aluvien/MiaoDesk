import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class IosWorkspaceTabBar extends StatefulWidget {
  const IosWorkspaceTabBar({
    super.key,
    required this.labels,
    required this.selected,
    required this.dark,
    required this.onSelected,
  });

  final List<String> labels;
  final int selected;
  final bool dark;
  final ValueChanged<int> onSelected;

  @override
  State<IosWorkspaceTabBar> createState() => _IosWorkspaceTabBarState();
}

class _IosWorkspaceTabBarState extends State<IosWorkspaceTabBar> {
  MethodChannel? _channel;
  PointerDownEvent? _down;

  Map<String, Object> get _configuration => {
        'labels': widget.labels,
        'selected': widget.selected,
        'dark': widget.dark,
      };

  @override
  void didUpdateWidget(IosWorkspaceTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.labels, widget.labels) ||
        oldWidget.selected != widget.selected ||
        oldWidget.dark != widget.dark) {
      _update();
    }
  }

  void _onCreated(int viewId) {
    if (!mounted) return;
    final channel = MethodChannel('rustdesk/mobile-tab-bar/$viewId');
    _channel = channel;
    channel.setMethodCallHandler((call) async {
      if (mounted && call.method == 'selected' && call.arguments is int) {
        final index = call.arguments as int;
        if (index >= 0 && index < widget.labels.length) {
          widget.onSelected(index);
        }
      }
    });
    _update();
  }

  Future<void> _update() async {
    final channel = _channel;
    if (channel == null) return;
    try {
      await channel.invokeMethod<void>('update', _configuration);
    } on PlatformException catch (error) {
      debugPrint('Failed to update iOS workspace tab bar: $error');
    } on MissingPluginException catch (error) {
      debugPrint('Failed to update iOS workspace tab bar: $error');
    }
  }

  // A quick touch can end before Flutter releases it to the native tab bar.
  Future<void> _completeTap(PointerUpEvent event) async {
    final down = _down;
    _down = null;
    if (down == null ||
        down.pointer != event.pointer ||
        event.timeStamp - down.timeStamp > kPressTimeout ||
        (event.position - down.position).distance > kTouchSlop) {
      return;
    }
    final point = event.localPosition;
    try {
      await _channel?.invokeMethod<void>('completeTap', [point.dx, point.dy]);
    } on PlatformException catch (error) {
      debugPrint('Failed to activate iOS tab: $error');
    } on MissingPluginException {
      // The keyboard can remove the platform view before the call arrives.
    }
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 64 + MediaQuery.paddingOf(context).bottom,
      width: double.infinity,
      child: Listener(
        onPointerDown: (event) => _down = event,
        onPointerCancel: (_) => _down = null,
        onPointerUp: _completeTap,
        child: UiKitView(
          viewType: 'rustdesk/mobile-tab-bar',
          creationParams: _configuration,
          creationParamsCodec: const StandardMessageCodec(),
          onPlatformViewCreated: _onCreated,
          gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
            Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
          },
        ),
      ),
    );
  }
}
