import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/main.dart';
import 'package:flutter_hbb/common.dart';

enum SystemWindowTheme { light, dark }

/// The platform channel for RustDesk.
class RdPlatformChannel {
  RdPlatformChannel._();

  static final RdPlatformChannel _windowUtil = RdPlatformChannel._();

  static RdPlatformChannel get instance => _windowUtil;

  final MethodChannel _hostMethodChannel =
      MethodChannel("org.rustdesk.rustdesk/host");

  Future<bool?> sessionMiniWindow([int? height]) async {
    if (!(isMacOS || isWindows) ||
        kWindowId == null ||
        desktopType != DesktopType.remote ||
        (height != null && height != 0 && (height < 200 || height > 550))) {
      return null;
    }
    try {
      final value = await _hostMethodChannel.invokeMethod<Object>(
          'sessionMiniWindow', height);
      return value is bool ? value : null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<int?> sessionWindowOpacity([int? percent]) async {
    if (!(isMacOS || isWindows) ||
        kWindowId == null ||
        desktopType != DesktopType.remote ||
        (percent != null && (percent < 30 || percent > 100))) {
      return null;
    }
    try {
      final value = await _hostMethodChannel.invokeMethod<Object>(
          'sessionWindowOpacity', percent);
      return value is int && value >= 30 && value <= 100 ? value : null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Bump the position of the mouse cursor, if applicable
  Future<bool> bumpMouse({required int dx, required int dy}) async {
    // No debug output; this call is too chatty.

    bool? result = await _hostMethodChannel
      .invokeMethod("bumpMouse", {"dx": dx, "dy": dy});

    return result ?? false;
  }

  /// Change the theme of the system window
  Future<void> changeSystemWindowTheme(SystemWindowTheme theme) {
    assert(isMacOS);
    if (kDebugMode) {
      print(
          "[Window ${kWindowId ?? 'Main'}] change system window theme to ${theme.name}");
    }
    return _hostMethodChannel
        .invokeMethod("setWindowTheme", {"themeName": theme.name});
  }

  /// Terminate .app manually.
  Future<void> terminate() {
    assert(isMacOS);
    return _hostMethodChannel.invokeMethod("terminate");
  }
}
