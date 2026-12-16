import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show PointerEnterEventListener;
import 'package:flutter/widgets.dart';
import 'package:flutter_hbb/common.dart' show kMacOSPermChannel;

Future<void> showMacOSRemoteWindow(WindowController window) async {
  await window.show();
  // The first native order hides a new secondary window. Its Flutter
  // engine can still be hidden before RemotePage gets a focus callback.
  if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.hidden) {
    await kMacOSPermChannel.invokeMethod<void>('resumeVisibleSession');
  }
}

bool macOSPointerTargetsCanvas(BuildContext context, Offset position,
    PointerEnterEventListener enterCanvas) {
  final focus = FocusManager.instance.primaryFocus;
  if (focus != null && focus is! FocusScopeNode) return false;
  final hits = HitTestResult();
  WidgetsBinding.instance
      .hitTestInView(hits, position, View.of(context).viewId);
  for (final entry in hits.path) {
    final target = entry.target;
    if (target is RenderMouseRegion && target.onEnter == enterCanvas) {
      return true;
    }
  }
  return false;
}
