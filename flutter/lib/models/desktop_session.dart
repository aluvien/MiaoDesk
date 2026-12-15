import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../common.dart'
    show desktopType, DesktopType, isMacOS, isWindows, isAndroid, isIOS;

const _channel = MethodChannel('org.rustdesk.rustdesk/host');
const _mobileChannel = MethodChannel('me.aluvien.miaodesk/account-session');
Future<void> _pending = Future.value();
bool get usesDesktopSession =>
    (desktopType == DesktopType.main && (isMacOS || isWindows)) ||
    isAndroid ||
    isIOS;

Future<String?> desktopSession(String origin, String uuid,
    {String? token, bool read = false}) async {
  if (!usesDesktopSession) return null;
  final channel = isAndroid || isIOS ? _mobileChannel : _channel;
  if (!read) {
    final previous = _pending;
    final done = Completer<void>();
    _pending = done.future;
    await previous;
    try {
      await channel.invokeMethod<void>(
          'saveAccountSession',
          token == null
              ? null
              : jsonEncode({'origin': origin, 'uuid': uuid, 'token': token}));
    } on PlatformException {
      debugPrint('System credential storage unavailable');
    } on MissingPluginException {
      debugPrint('System credential storage unsupported');
    } finally {
      done.complete();
    }
    return null;
  }
  await _pending;
  try {
    final raw = await channel.invokeMethod<String>('readAccountSession');
    if (raw == null) return null;
    final saved = jsonDecode(raw);
    if (saved is Map &&
        saved['origin'] == origin &&
        saved['uuid'] == uuid &&
        saved['token'] is String) return saved['token'];
  } on PlatformException {
    debugPrint('System credential storage unavailable');
  } on MissingPluginException {
    debugPrint('System credential storage unsupported');
  } on FormatException {
    debugPrint('Invalid account session');
  }
  return null;
}
