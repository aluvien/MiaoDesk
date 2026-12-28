import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' show JpegDecoder;
import 'package:package_info_plus/package_info_plus.dart';

import '../common/formatter/id_formatter.dart';
import 'platform_model.dart';
import 'ios_account_wallpapers.dart';
import 'account_session_wallpapers.dart';
import 'account_device_hardware.dart';

const _server = String.fromEnvironment('MIAODESK_SERVER');

const _accountApi = String.fromEnvironment('MIAODESK_ACCOUNT_API');

Uri miaoDeskDownloadPage() {
  final preset = _accountApi.isNotEmpty ? _accountApi : 'https://$_server';
  final origin = miaoAccountOrigin(preset);
  return origin == null
      ? Uri.https('github.com', '/aluvien/MiaoDesk/releases/latest')
      : Uri.parse(origin).replace(path: '/download/');
}

String? miaoAccountOrigin(String base) =>
    resolveMiaoAccountOrigin(base, _accountApi, _server);

String? resolveMiaoAccountOrigin(
    String base, String accountApi, String server) {
  final uri = Uri.tryParse(base);
  final configured = accountApi.isNotEmpty
      ? Uri.tryParse(accountApi)
      : server.isNotEmpty
          ? Uri.tryParse('https://$server')
          : null;
  if (uri == null ||
      configured == null ||
      configured.scheme != 'https' ||
      configured.host.isEmpty ||
      configured.userInfo.isNotEmpty ||
      configured.path.isNotEmpty ||
      configured.hasQuery ||
      configured.hasFragment) {
    return null;
  }
  // The core may derive a legacy HTTP API from the rendezvous host.
  if (uri.host == configured.host &&
      uri.userInfo.isEmpty &&
      ((uri.scheme == 'https' && uri.port == configured.port) ||
          (uri.scheme == 'http' && uri.port == 21114))) {
    return configured.origin;
  }
  return null;
}

bool isMiaoAccountApi(String base) => miaoAccountOrigin(base) != null;

bool isUnresolvedMiaoAccountApi(String base) {
  final uri = Uri.tryParse(base);
  final server = Uri.tryParse('https://$_server');
  final configured = Uri.tryParse(_accountApi);
  return uri != null &&
      uri.host.isNotEmpty &&
      ((_server.isNotEmpty && uri.host == server?.host) ||
          (_accountApi.isNotEmpty && uri.host == configured?.host)) &&
      miaoAccountOrigin(base) == null;
}

bool get _desktopAccount => !kIsWeb &&
    const {TargetPlatform.macOS, TargetPlatform.windows, TargetPlatform.linux}
        .contains(defaultTargetPlatform);

Future<Map<String, dynamic>> _desktopIdentity() async {
  final value = jsonDecode(
      await bind.mainGetOption(key: 'miaodesk-account-instance'));
  if (value is! Map ||
      value['instance_id'] is! String ||
      !RegExp(r'^[a-f0-9]{32}$').hasMatch(value['instance_id']) ||
      value['controllable'] is! bool) {
    throw const FormatException('Device identity unavailable');
  }
  return {
    'instance_id': value['instance_id'],
    'controllable': value['controllable'],
  };
}

Future<http.Response> miaoRequest(
    String origin, String path, Map<String, dynamic> data,
    {String? token}) async {
  final uri = Uri.parse(origin);
  if (uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.origin != origin ||
      !const {
        '/api/login',
        '/api/currentUser',
        '/api/logout',
        '/api/miaodesk/sync',
        '/api/miaodesk/messages'
      }.contains(path)) {
    throw const FormatException('HTTPS required');
  }
  if (_desktopAccount && (path == '/api/login' ||
      path == '/api/currentUser' || path == '/api/miaodesk/sync')) {
    data = {
      ...data,
      ...await _desktopIdentity(),
      if (data['controllable'] == false) 'controllable': false,
    };
  }
  final client = http.Client();
  try {
    final request = http.Request('POST', uri.resolve(path))
      ..followRedirects = false
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode(data);
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    final response =
        await client.send(request).timeout(const Duration(seconds: 12));
    return await http.Response.fromStream(response)
        .timeout(const Duration(seconds: 12));
  } finally {
    client.close();
  }
}

bool miaoSessionExpired(http.Response response) {
  if (response.statusCode != 401) return false;
  try {
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    return body is Map && body['error'] == 'Unauthenticated';
  } on FormatException {
    return false;
  }
}

enum MembershipState { unknown, permanent, active, expired }

class AccountMembership {
  const AccountMembership._(this.state, [this.expiresAt]);

  static const unknown = AccountMembership._(MembershipState.unknown);
  final MembershipState state;
  final DateTime? expiresAt;

  factory AccountMembership.fromJson(Object? json) {
    if (json is! Map) return unknown;
    final state = json['state'];
    if (state == 'permanent' && json['expires_at'] == null) {
      return const AccountMembership._(MembershipState.permanent);
    }
    final seconds = json['expires_at'];
    if ((state != 'active' && state != 'expired') ||
        seconds is! int ||
        seconds <= 0 ||
        seconds > 8640000000000) {
      return unknown;
    }
    return AccountMembership._(
      state == 'active' ? MembershipState.active : MembershipState.expired,
      DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true),
    );
  }
}

const accountDeviceTools = [
  'file_transfer', 'view_only', 'terminal', 'port_forward', 'restart', 'shutdown'
];

class AccountDirectory {
  final String owner;
  final int revision;
  final List<Map<String, dynamic>> devices, favorites;
  final AccountMembership membership;
  final String? currentDeviceId, currentDeviceKey;
  final List<String> toolOrder;
  final Uint8List? avatar;
  final bool supportsDeviceRefresh;

  static Uint8List? _avatar(Object? value) {
    if (value is! String || value.isEmpty || value.length > 43692) return null;
    try {
      final bytes = base64Decode(value);
      if (bytes.length > 32768) return null;
      final decoder = JpegDecoder();
      final info = decoder.startDecode(bytes);
      if (info == null || info.width > 512 || info.height > 512) return null;
      return decoder.decodeFrame(0) == null ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  AccountDirectory.fromJson(Map<String, dynamic> json)
      : owner = json['owner'] as String,
        revision = json['revision'] as int,
        devices = List<Map<String, dynamic>>.from(json['devices']),
        favorites = List<Map<String, dynamic>>.from(json['favorites']),
        membership = AccountMembership.fromJson(json['membership']),
        avatar = _avatar(json['avatar_jpeg']),
        supportsDeviceRefresh = json['capabilities'] is List &&
            (json['capabilities'] as List).contains('get_device_v1'),
        currentDeviceId = _deviceId(json['current_device_id']),
        currentDeviceKey = json['current_device_key'] is String
            ? json['current_device_key'] as String
            : null,
        toolOrder = _readToolOrder(json['tool_order']) {
    final routes = <String, String>{};
    for (final device in devices) {
      final id = _deviceId(device['id']);
      final key = device['device_key'];
      if (id == null) continue;
      if (device['route_conflict'] == true ||
          (key is String && key.isNotEmpty &&
              routes.putIfAbsent(id, () => key) != key)) {
        _conflicts.add(id);
      }
    }
    // A legacy snapshot can contain an unkeyed copy of a registered row.
    devices.removeWhere((row) => routes.containsKey(_deviceId(row['id'])) &&
        (row['device_key'] is! String || row['device_key'] == ''));
    for (var i = 0; i < devices.length; i++) {
      final row = devices[i];
      if (_conflicts.contains(_deviceId(row['id']))) {
        devices[i] = {...row, 'online': false, 'route_conflict': true}
          ..remove('wallpaper')
          ..remove('offline_wallpaper');
      }
    }
  }

  final _conflicts = <String>{};
  bool routeConflict(String id) => _conflicts.contains(trimID(id));

  static List<String> _readToolOrder(Object? value) =>
      value is List && value.length == accountDeviceTools.length &&
              value.toSet().containsAll(accountDeviceTools)
          ? List<String>.unmodifiable(value)
          : accountDeviceTools;

  bool isCurrentDevice(Map<String, dynamic> row, [String local = '']) =>
      currentDeviceKey != null && row['device_key'] is String
          ? row['device_key'] == currentDeviceKey
          : row['id'] == currentDeviceId || row['id'] == _deviceId(local);

  Map<String, dynamic>? deviceFor(String id) => routeConflict(id)
      ? null
      : devices.where((d) => _deviceId(d['id']) == trimID(id)).firstOrNull;

  static String deviceName(Map<String, dynamic> row) {
    final custom = row['custom_name'];
    if (custom is String && custom.trim().isNotEmpty) return custom;
    for (final value in [row['system_name'], row['name']]) {
      if (value is! String) continue;
      final name = value.trim();
      if (name.isEmpty || name.toLowerCase() == 'localhost' ||
          RegExp(r'^(?:\[[^\]]+\]|[^:]+):[0-9]+$').hasMatch(name) ||
          RegExp(r'^\[?[0-9a-fA-F:]*:[0-9a-fA-F:]+(?:%[\w.-]+)?\]?$').hasMatch(name) ||
          RegExp(r'^(?:[0-9]{1,3}\.){3}[0-9]{1,3}$').hasMatch(name)) continue;
      return name;
    }
    return (row['id'] ?? '').toString();
  }

  static final _validDeviceId = RegExp(r'^[a-zA-Z0-9_-]{1,32}$');

  static String? _deviceId(Object? value) {
    if (value is! String) return null;
    final id = trimID(value);
    return _validDeviceId.hasMatch(id) ? id : null;
  }

  bool knowsCurrentDevice(String local) =>
      currentDeviceId != null || _deviceId(local) != null;

  List<Map<String, dynamic>> onlineDevices(String account, String local) =>
      savedDevices(account, local).where((row) => row['online'] == true).toList();

  List<Map<String, dynamic>> savedDevices(String account, String local) {
    if (account.isEmpty || account != owner || !knowsCurrentDevice(local)) {
      return [];
    }
    final saved = <String, Map<String, dynamic>>{};
    for (final row in devices) {
      final id = _deviceId(row['id']);
      if (id == null || isCurrentDevice(row, local)) continue;
      final key = row['device_key'];
      final slot = key is String && key.isNotEmpty ? 'key:$key' : 'id:$id';
      final old = saved[slot];
      if (old == null || (old['online'] != true && row['online'] == true)) {
        saved[slot] = {...row, 'id': id};
      }
    }
    return [
      ...saved.values.where((row) => row['online'] == true),
      ...saved.values.where((row) => row['online'] != true),
    ];
  }
}

enum DeviceRefreshResult { device, full, missing, failed }

class MiaoAccount extends ChangeNotifier {
  AccountDirectory? directory;
  final _wallpapers = <String, Uint8List>{};

  IosAccountWallpapers? _previewCache;
  AccountSessionWallpapers? _sessionWallpapers;

  String? wallpaperDeviceKey(String id) {
    final key = directory?.deviceFor(id)?['device_key'];
    return key is String ? key : null;
  }

  File? sessionWallpaperFor(String id) {
    final key = wallpaperDeviceKey(id);
    return key == null ? null : _sessionWallpapers?[key];
  }

  Map<String, dynamic>? sessionWallpaperScope(String id) {
    final key = wallpaperDeviceKey(id);
    return key == null || !signedIn ? null : {'key': key, 'generation': _generation};
  }

  Future<Map<String, dynamic>?> verifiedSessionWallpaperScope(String id) async {
    if (!signedIn || failed) return null;
    final generation = _generation;
    if (directory == null && busy) {
      // The remote window asks once, before the first sync publishes its directory.
      final ready = Completer<void>();
      void onChange() {
        if (!ready.isCompleted &&
            (generation != _generation || !busy || failed || directory != null)) {
          ready.complete();
        }
      }

      addListener(onChange);
      try {
        await ready.future.timeout(const Duration(seconds: 5));
      } on TimeoutException {
        return null;
      } finally {
        removeListener(onChange);
      }
    }
    if (generation != _generation || failed) return null;
    final snapshot = directoryFor(inboxOwner);
    final device = snapshot?.deviceFor(id);
    if (snapshot == null || !snapshot.knowsCurrentDevice('') ||
        device == null || snapshot.isCurrentDevice(device)) return null;
    return sessionWallpaperScope(id);
  }

  Future<void> cacheSessionWallpaper(String id, String key, int generation,
      String encoded) async {
    final cache = _sessionWallpapers;
    if (cache == null || generation != _generation ||
        wallpaperDeviceKey(id) != key) return;
    await cache.store(key, encoded);
    if (generation == _generation && wallpaperDeviceKey(id) == key) {
      notifyListeners();
    }
  }

  Uint8List? wallpaperFor(String id) =>
      directory?.routeConflict(id) == true ? null :
          _previewCache?.wallpaperFor(trimID(id), wallpaperDeviceKey(id)) ?? _wallpapers[id];

  Future<Map<String, String?>> wallpaperUpdate() async {
    final generation = _generation;
    String? image;
    try {
      final bytes = await const MethodChannel('org.rustdesk.rustdesk/host')
          .invokeMethod<Uint8List>('readWallpaperThumbnail')
          .timeout(const Duration(seconds: 3));
      if (bytes != null && bytes.isNotEmpty && bytes.length <= 32768) {
        image = base64Encode(bytes);
      }
    } catch (_) {
      debugPrint('Desktop wallpaper unavailable');
    }
    // A failed desktop read is not a request to delete the last valid preview.
    if (generation != _generation || image == null) return {};
    return {'wallpaper': image};
  }

  static const _console = MethodChannel('me.aluvien.miaodesk/console-session');
  bool _consoleInactive = false;
  bool _refreshConsole = false;

  bool conflict = false;
  bool failed = false;
  bool busy = false;
  int _generation = 0;
  String? _token;
  String? _origin;
  String? _owner;
  Timer? _heartbeat;
  VoidCallback? _onExpired;
  bool get signedIn => _token != null;
  int get generation => _generation;
  bool ownsToken(String? token) => token != null && token == _token;

  AccountDirectory? directoryFor(String owner) =>
      signedIn && owner == _owner && directory?.owner == owner
          ? directory
          : null;

  void signIn(
      String origin, String token, String owner, VoidCallback onExpired) {
    clear();
    if (!kIsWeb && const {
      TargetPlatform.macOS, TargetPlatform.windows,
      TargetPlatform.android, TargetPlatform.iOS,
    }.contains(defaultTargetPlatform)) {
      _previewCache = IosAccountWallpapers(origin, owner, token);
    }
    if (!kIsWeb) _sessionWallpapers = AccountSessionWallpapers(origin, owner, token);
    _origin = origin;
    _token = token;
    _owner = owner;
    _onExpired = onExpired;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.macOS) {
      _console.setMethodCallHandler((call) async {
        if (call.method != 'consoleActive' || call.arguments is! bool) return;
        _consoleInactive = call.arguments == false;
        if (busy) {
          _refreshConsole = true;
        } else {
          await sync(owner);
        }
      });
    }
    _heartbeat = Timer.periodic(const Duration(minutes: 1), (_) => sync(owner));
    notifyListeners();
  }

  String get inboxOwner => _owner ?? '';

  Future<Map<String, dynamic>> messages(String origin, String? revision) async {
    if (_origin != null && origin != _origin) throw const FormatException();
    final generation = _generation;
    final response = await miaoRequest(origin, '/api/miaodesk/messages',
        {if (revision != null) 'revision': revision},
        token: _token);
    if (generation != _generation) throw const FormatException();
    if (miaoSessionExpired(response) && signedIn) {
      final expired = _onExpired;
      clear();
      expired?.call();
    }
    if (response.statusCode != 200) throw const FormatException();
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  Future<void> signOut() async {
    final token = _token;
    final origin = _origin;
    clear();
    if (token != null && origin != null) {
      await miaoRequest(origin, '/api/logout', {}, token: token);
    }
  }

  void clear() {
    ++_generation;
    if (_token != null && !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS) {
      _console.setMethodCallHandler(null);
    }
    _consoleInactive = _refreshConsole = false;
    _heartbeat?.cancel();
    _heartbeat = null;
    _onExpired = null;
    _token = null;
    _origin = null;
    _owner = null;
    unawaited(_previewCache?.clear());
    _previewCache = null;
    unawaited(_sessionWallpapers?.clear());
    _sessionWallpapers = null;
    _wallpapers.clear();
    directory = null;
    conflict = false;
    failed = false;
    busy = false;
    notifyListeners();
  }

  Future<void> sync(String owner, {String? id, String? alias}) async {
    await _sync(owner, id: id, alias: alias);
  }

  Future<bool> refreshDevices(String owner) => _sync(owner);

  Future<DeviceRefreshResult> refreshDevice(String owner, String key) async {
    final snapshot = directoryFor(owner);
    if (snapshot == null || busy || !RegExp(r'^[a-f0-9]{32}$').hasMatch(key) ||
        !snapshot.devices.any((row) => row['device_key'] == key)) {
      return DeviceRefreshResult.failed;
    }
    if (failed || !snapshot.supportsDeviceRefresh) {
      if (!await _sync(owner)) return DeviceRefreshResult.failed;
      return directory?.devices.any((row) => row['device_key'] == key) == true
          ? DeviceRefreshResult.full : DeviceRefreshResult.missing;
    }
    final generation = _generation;
    final token = _token;
    final origin = _origin;
    if (token == null || origin == null) return DeviceRefreshResult.failed;
    var fallback = false;
    busy = true;
    notifyListeners();
    try {
      final base = await bind.mainGetApiServer();
      if (generation != _generation) return DeviceRefreshResult.failed;
      if (miaoAccountOrigin(base) != origin) {
        final onExpired = _onExpired;
        clear();
        onExpired?.call();
        return DeviceRefreshResult.failed;
      }
      final response = await miaoRequest(origin, '/api/miaodesk/sync', {
        'op': 'get_device', 'device_key': key, 'previews': true,
        if (_consoleInactive) 'controllable': false,
        if (_previewCache != null) 'offline_previews': true,
      }, token: token);
      if (generation != _generation) return DeviceRefreshResult.failed;
      if (miaoSessionExpired(response)) {
        final onExpired = _onExpired;
        clear();
        onExpired?.call();
        return DeviceRefreshResult.failed;
      }
      // An older server rejects the operation with 400 after a rollback.
      Object? raw;
      if (response.statusCode != 400) {
        if (response.statusCode != 200) return DeviceRefreshResult.failed;
        final body = jsonDecode(utf8.decode(response.bodyBytes));
        if (body is! Map || body['owner'] != owner || body['device_key'] != key ||
            !body.containsKey('device') || (body['device'] != null && body['device'] is! Map)) {
          return DeviceRefreshResult.failed;
        }
        raw = body['device'];
      }
      final old = snapshot.devices.firstWhere((row) => row['device_key'] == key);
      if (raw == null) {
        fallback = true;
      } else {
        final row = Map<String, dynamic>.from(raw as Map);
        if (row['device_key'] != key || row['id'] is! String ||
            row['online'] is! bool || row['route_conflict'] is! bool) {
          return DeviceRefreshResult.failed;
        }
        // Route changes and conflicts can affect other devices' authorization.
        if (row['id'] != old['id'] || row['route_conflict'] == true ||
            old['route_conflict'] == true) {
          fallback = true;
        } else {
          final rows = snapshot.devices.map((device) =>
              device['device_key'] == key ? row : Map<String, dynamic>.of(device)).toList();
          final next = AccountDirectory.fromJson({
            'owner': snapshot.owner, 'revision': snapshot.revision,
            'devices': rows, 'favorites': snapshot.favorites,
            'current_device_id': snapshot.currentDeviceId,
            'current_device_key': snapshot.currentDeviceKey,
            'tool_order': snapshot.toolOrder,
            'avatar_jpeg': snapshot.avatar == null ? null : base64Encode(snapshot.avatar!),
            'membership': {
              'state': snapshot.membership.state.name,
              'expires_at': snapshot.membership.expiresAt?.millisecondsSinceEpoch == null
                  ? null : snapshot.membership.expiresAt!.millisecondsSinceEpoch ~/ 1000,
            },
            'capabilities': ['get_device_v1'],
          });
          if (next.routeConflict(row['id'] as String)) {
            fallback = true;
          } else {
            final cache = _previewCache;
            if (cache != null) {
              await cache.sync([row], offlinePreviews: true, targetOnly: true,
                  beforeSave: (invalidated, revoked) async {
                if (generation != _generation) return;
                await _sessionWallpapers?.retain(
                    next.savedDevices(owner, '').where((d) => d['route_conflict'] != true)
                        .map((d) => d['device_key']).whereType<String>()
                        .where((k) => !revoked.contains(k)),
                    invalidated: invalidated);
              });
            } else {
              final image = row['wallpaper'];
              if (image == null && row.containsKey('wallpaper')) {
                _wallpapers.remove(row['id']);
              } else if (row['online'] == true && image is String && image.length <= 43692) {
                _wallpapers[row['id'] as String] = base64Decode(image);
              }
            }
            if (generation != _generation || !identical(directory, snapshot)) {
              return DeviceRefreshResult.failed;
            }
            row.remove('wallpaper');
            row.remove('offline_wallpaper');
            directory = next;
            return DeviceRefreshResult.device;
          }
        }
      }
    } catch (_) {
      return DeviceRefreshResult.failed;
    } finally {
      if (generation == _generation) {
        busy = false;
        notifyListeners();
        if (_refreshConsole && !fallback) {
          _refreshConsole = false;
          unawaited(sync(owner));
        }
      }
    }
    if (!fallback || generation != _generation) return DeviceRefreshResult.failed;
    if (!await _sync(owner)) return DeviceRefreshResult.failed;
    return directory?.devices.any((row) => row['device_key'] == key) == true
        ? DeviceRefreshResult.full : DeviceRefreshResult.missing;
  }

  Future<bool> removeDevice(String key) async {
    if (key.isEmpty || directory?.devices.any((d) =>
        d['device_key'] == key && directory?.isCurrentDevice(d) == false) != true) return false;
    return _sync(inboxOwner, change: {'op': 'remove_device', 'device_key': key});
  }

  Future<bool> renameDevice(String key, String name) =>
      _sync(inboxOwner, change: {'op': 'rename_device', 'device_key': key,
        'custom_name': name.trim()});

  Future<bool> setToolOrder(List<String> order) =>
      _sync(inboxOwner, change: {'op': 'set_tool_order', 'tool_order': order});

  Future<bool> setAvatar(Uint8List? jpeg) async {
    if (jpeg != null && (jpeg.isEmpty || jpeg.length > 32768)) return false;
    return _sync(inboxOwner, change: {'op': 'set_avatar',
      'avatar_jpeg': jpeg == null ? null : base64Encode(jpeg)});
  }

  Future<bool> _sync(String owner, {String? id, String? alias,
      Map<String, dynamic>? change}) async {
    if (owner.isEmpty || busy) return false;
    final snapshot = directory;
    if (id != null && (snapshot == null || snapshot.owner != owner)) return false;
    final generation = _generation;
    final token = _token;
    final origin = _origin;
    if (token == null || origin == null || owner != _owner) return false;
    busy = true;
    conflict = false;
    notifyListeners();
    try {
      final base = await bind.mainGetApiServer();
      if (generation != _generation) return false;
      if (base.isEmpty) throw const FormatException();
      if (miaoAccountOrigin(base) != origin) {
        final onExpired = _onExpired;
        clear();
        onExpired?.call();
        return false;
      }
      String? version;
      try {
        final package = await PackageInfo.fromPlatform();
        version = '${package.version} (${package.buildNumber})';
      } catch (_) {
        debugPrint('Client version unavailable');
      }
      final hardware = change == null ? await accountDeviceHardware() : const <String, dynamic>{};
      final deviceId = _desktopAccount ? trimID(await bind.mainGetMyId()) : null;
      if (_desktopAccount && (deviceId == null || deviceId.isEmpty || deviceId == '0')) {
        throw const FormatException('Device route unavailable');
      }
      final offlinePreviews = _previewCache != null;
      final identity = {
        if (deviceId != null) 'device_id': deviceId,
        if (_consoleInactive) 'controllable': false,
        'previews': true,
        'include_saved': true,
        if (offlinePreviews) 'offline_previews': true,
        if (change != null) ...change,
        if (change == null && !_consoleInactive && !kIsWeb &&
            (defaultTargetPlatform == TargetPlatform.macOS ||
                defaultTargetPlatform == TargetPlatform.windows))
          ...await wallpaperUpdate(),
        'uuid': await bind.mainGetUuid(),
        'deviceInfo': {
          ...hardware,
          ...jsonDecode(bind.mainGetLoginDeviceInfo()) as Map<String, dynamic>,
          if (version != null) 'version': version,
        },
      };
      if (generation != _generation) return false;
      Future<http.Response> send(bool write) => miaoRequest(
          origin,
          '/api/miaodesk/sync',
          {
            ...identity,
            if (write) ...{
              'revision': snapshot!.revision,
              'op': alias == null ? 'delete' : 'put',
              'id': id,
              if (alias != null) 'alias': alias,
            }
          },
          token: token);
      var response = await send(id != null);
      if (response.statusCode == 409 &&
          id != null &&
          generation == _generation) {
        conflict = true;
        response = await send(false);
      }
      if (generation != _generation) return false;
      if (miaoSessionExpired(response)) {
        final onExpired = _onExpired;
        clear();
        onExpired?.call();
        return false;
      }
      if (response.statusCode != 200) throw const FormatException();
      final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final next = AccountDirectory.fromJson(body);
      if (next.owner != owner) throw const FormatException();
      if (change?['op'] == 'set_avatar' &&
          (body['avatar_updated'] != true || !body.containsKey('avatar_jpeg') ||
           (change!['avatar_jpeg'] == null ? body['avatar_jpeg'] != null : next.avatar == null))) return false;
      if (change?['op'] == 'remove_device' &&
          next.devices.any((d) => d['device_key'] == change!['device_key'])) return false;
      if (defaultTargetPlatform == TargetPlatform.macOS && deviceId != null &&
          next.currentDeviceId == deviceId && next.currentDeviceKey != null) {
        final here = next.devices.where(next.isCurrentDevice).firstOrNull;
        if (here != null && here['route_conflict'] is bool) {
          final action = next.routeConflict(deviceId) ? 'blocked' : 'clear';
          await bind.mainSetLocalOption(key: 'miaodesk-route-conflict',
              value: '$action:$deviceId');
          if (generation != _generation) return false;
        }
      }
      final cache = _previewCache;
      final saved = next.savedDevices(owner, '');
      Future<void> retainSessionWallpapers(Set<String> invalidated, Set<String> revoked) async {
        if (generation != _generation) return;
        await _sessionWallpapers?.retain(
            saved.where((row) => row['route_conflict'] != true)
                .map((row) => row['device_key']).whereType<String>()
                .where((key) => !revoked.contains(key)),
            invalidated: invalidated);
      }
      if (cache != null) {
        await cache.sync(saved, offlinePreviews: offlinePreviews,
            beforeSave: retainSessionWallpapers);
        if (generation != _generation) return false;
      }
      _wallpapers.clear();
      for (final device in next.devices) {
        device.remove('offline_wallpaper');
        final image = device.remove('wallpaper');
        if (cache == null && image is String &&
            image.length <= 43692 &&
            device['online'] == true) {
          try {
            _wallpapers[device['id'] as String] = base64Decode(image);
          } on FormatException {
            debugPrint('Invalid wallpaper thumbnail');
          }
        }
      }
      if (cache == null) await retainSessionWallpapers(const {}, const {});
      if (generation != _generation) return false;
      directory = next;
      failed = false;
      return true;
    } catch (_) {
      if (generation == _generation && change == null) failed = true;
      return false;
    } finally {
      if (generation == _generation) {
        busy = false;
        notifyListeners();
        if (_refreshConsole) {
          _refreshConsole = false;
          unawaited(sync(owner));
        }
      }
    }
  }
}

final miaoAccount = MiaoAccount();
