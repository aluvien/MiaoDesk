import 'package:get/get.dart';

import '../common.dart';
import '../consts.dart';
import '../models/model.dart' show FFI;
import '../models/platform_model.dart';
import '../models/state_model.dart';
import 'platform_channel.dart';

// Each remote window has its own Flutter engine. Tabs share that window.
class SessionMiniWindow {
  static final _active = false.obs;
  static bool _changing = false;
  static bool get active => _active.value;
  static bool get keepNormalFrame => _changing || active;

  static bool canToggle(FFI session) =>
      stateGlobal.usesSessionHeader &&
      !stateGlobal.fullscreen.value &&
      !session.closed &&
      (active ||
          (!stateGlobal.isMaximized.value &&
              session.ffiModel.pi.isSet.value &&
              !session.ffiModel.waitForFirstImage.value &&
              bind.mainGetBuildinOption(
                      key: kOptionHideToolbarDisplaySettings) !=
                  'Y'));

  static Future<void> toggle(FFI session) async {
    if (!canToggle(session) || _changing) return;
    if (active) return restore();
    final canvas = session.canvasModel;
    final width = canvas.getDisplayWidth();
    final height = canvas.getDisplayHeight();
    final picture = width > 0 && height > 0 ? 480 * height / width : 270;
    await _apply((picture + stateGlobal.windowedTabBarHeight)
        .round()
        .clamp(200, 550)
        .toInt());
  }

  static Future<void> restore() async {
    if (active && !_changing) await _apply(0);
  }

  static Future<void> _apply(int height) async {
    _changing = true;
    try {
      final result = await RdPlatformChannel.instance.sessionMiniWindow(height);
      if (result == null) {
        showToast(translate('Not available'));
      } else {
        _active.value = result;
      }
    } finally {
      _changing = false;
    }
  }
}
