import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

import '../common/formatter/id_formatter.dart';
import 'platform_model.dart';

const _server = String.fromEnvironment('MIAODESK_SERVER');

const _accountApi = String.fromEnvironment('MIAODESK_ACCOUNT_API');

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

class AccountDirectory {
  final String owner;
  final int revision;
  final List<Map<String, dynamic>> devices, favorites;
  final AccountMembership membership;
  final String? currentDeviceId;

  AccountDirectory.fromJson(Map<String, dynamic> json)
      : owner = json['owner'] as String,
        revision = json['revision'] as int,
        devices = List<Map<String, dynamic>>.from(json['devices']),
        favorites = List<Map<String, dynamic>>.from(json['favorites']),
        membership = AccountMembership.fromJson(json['membership']),
        currentDeviceId = _deviceId(json['current_device_id']);

  static final _validDeviceId = RegExp(r'^[a-zA-Z0-9_-]{1,32}$');

  static String? _deviceId(Object? value) {
    if (value is! String) return null;
    final id = trimID(value);
    return _validDeviceId.hasMatch(id) ? id : null;
  }

  bool knowsCurrentDevice(String local) =>
      currentDeviceId != null || _deviceId(local) != null;

  List<Map<String, dynamic>> onlineDevices(String account, String local) {
    if (account.isEmpty || account != owner || !knowsCurrentDevice(local)) {
      return [];
    }
    final self = _deviceId(local);
    final online = <String, Map<String, dynamic>>{};
    for (final row in devices) {
      final id = _deviceId(row['id']);
      if (id == null ||
          id == self ||
          id == currentDeviceId ||
          row['online'] != true) {
        continue;
      }
      online.putIfAbsent(id, () => {...row, 'id': id});
    }
    return online.values.toList();
  }
}

class MiaoAccount extends ChangeNotifier {
  AccountDirectory? directory;
  final _wallpapers = <String, Uint8List>{};

  Uint8List? wallpaperFor(String id) => _wallpapers[id];

  Future<String?> _wallpaper() async {
    try {
      final bytes = await const MethodChannel('org.rustdesk.rustdesk/host')
          .invokeMethod<Uint8List>('readWallpaperThumbnail')
          .timeout(const Duration(seconds: 3));
      if (bytes != null && bytes.length <= 32768) return base64Encode(bytes);
    } catch (_) {
      debugPrint('Desktop wallpaper unavailable');
    }
    return null;
  }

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
    _origin = origin;
    _token = token;
    _owner = owner;
    _onExpired = onExpired;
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
    if (response.statusCode == 401 && signedIn) {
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
    _heartbeat?.cancel();
    _heartbeat = null;
    _onExpired = null;
    _token = null;
    _origin = null;
    _owner = null;
    _wallpapers.clear();
    directory = null;
    conflict = false;
    failed = false;
    busy = false;
    notifyListeners();
  }

  Future<void> sync(String owner, {String? id, String? alias}) async {
    if (owner.isEmpty || busy) return;
    final snapshot = directory;
    if (id != null && (snapshot == null || snapshot.owner != owner)) return;
    final generation = _generation;
    final token = _token;
    final origin = _origin;
    if (token == null || origin == null || owner != _owner) return;
    busy = true;
    conflict = false;
    notifyListeners();
    try {
      final base = await bind.mainGetApiServer();
      if (generation != _generation) return;
      if (base.isEmpty) throw const FormatException();
      if (miaoAccountOrigin(base) != origin) {
        final onExpired = _onExpired;
        clear();
        onExpired?.call();
        return;
      }
      String? version;
      try {
        final package = await PackageInfo.fromPlatform();
        version = '${package.version} (${package.buildNumber})';
      } catch (_) {
        debugPrint('Client version unavailable');
      }
      final identity = {
        'previews': true,
        if (!kIsWeb &&
            (defaultTargetPlatform == TargetPlatform.macOS ||
                defaultTargetPlatform == TargetPlatform.windows))
          'wallpaper': await _wallpaper(),
        'uuid': await bind.mainGetUuid(),
        'deviceInfo': {
          ...jsonDecode(bind.mainGetLoginDeviceInfo()) as Map<String, dynamic>,
          if (version != null) 'version': version,
        },
      };
      if (generation != _generation) return;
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
      if (generation != _generation) return;
      if (response.statusCode == 401) {
        final onExpired = _onExpired;
        clear();
        onExpired?.call();
        return;
      }
      if (response.statusCode != 200) throw const FormatException();
      final next = AccountDirectory.fromJson(
          jsonDecode(utf8.decode(response.bodyBytes)));
      if (next.owner != owner) throw const FormatException();
      _wallpapers.clear();
      for (final device in next.devices) {
        final image = device.remove('wallpaper');
        if (image is String &&
            image.length <= 43692 &&
            device['online'] == true) {
          try {
            _wallpapers[device['id'] as String] = base64Decode(image);
          } on FormatException {
            debugPrint('Invalid wallpaper thumbnail');
          }
        }
      }
      directory = next;
      failed = false;
    } catch (_) {
      if (generation == _generation) failed = true;
    } finally {
      if (generation == _generation) {
        busy = false;
        notifyListeners();
      }
    }
  }
}

final miaoAccount = MiaoAccount();
