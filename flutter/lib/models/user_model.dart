import 'dart:async';
import 'dart:convert';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/hbbs/hbbs.dart';
import 'package:flutter_hbb/models/ab_model.dart';
import 'package:get/get.dart';

import '../common.dart';
import '../utils/http_service.dart' as http;
import 'model.dart';
import 'miao_account.dart';
import 'desktop_session.dart';
import 'platform_model.dart';

bool refreshingUser = false;

class UserModel {
  final RxString userName = ''.obs;
  final RxString displayName = ''.obs;
  final RxString avatar = ''.obs;
  final RxBool isAdmin = false.obs;
  final RxString networkError = ''.obs;
  // True when networkError carries a server-reported error rather than a
  // connectivity failure; netWorkErrorWidget hides the network tip then.
  final RxBool networkErrorFromServer = false.obs;
  bool get isLogin => userName.isNotEmpty;
  String get displayNameOrUserName =>
      displayName.value.trim().isEmpty ? userName.value : displayName.value;
  String get accountLabelWithHandle {
    final username = userName.value.trim();
    if (username.isEmpty) {
      return '';
    }
    final preferred = displayName.value.trim();
    if (preferred.isEmpty || preferred == username) {
      return username;
    }
    return '$preferred (@$username)';
  }

  bool _restoreRequested = false;
  WeakReference<FFI> parent;

  UserModel(this.parent) {
    userName.listen((p0) {
      // When user name becomes empty, show login button
      // When user name becomes non-empty:
      //  For _updateLocalUserInfo, network error will be set later
      //  For login success, should clear network error
      networkError.value = '';
    });
  }

  Future<void> refreshCurrentUser() async {
    if (bind.isDisableAccount()) return;
    networkError.value = '';
    networkErrorFromServer.value = false;
    if (miaoAccount.signedIn) {
      await miaoAccount.sync(userName.value);
      return;
    }
    final currentApi = await bind.mainGetApiServer();
    if (isMiaoAccountApi(currentApi) || isUnresolvedMiaoAccountApi(currentApi)) {
      final origin = miaoAccountOrigin(currentApi);
      if (origin != null && usesDesktopSession && refreshingUser && !isLogin) {
        _restoreRequested = true;
      }
      if (origin != null && usesDesktopSession && !refreshingUser && !isLogin) {
        refreshingUser = true;
        final generation = miaoAccount.generation;
        try {
          final uuid = await bind.mainGetUuid();
          final token = await desktopSession(origin, uuid, read: true);
          if (token == null || generation != miaoAccount.generation) return;
          var id = await bind.mainGetMyId();
          // The service can report a placeholder while starting after an update.
          for (var attempt = 0; id.isEmpty || id == '0'; attempt++) {
            if (attempt == 5 || generation != miaoAccount.generation) return;
            await Future<void>.delayed(const Duration(seconds: 1));
            id = await bind.mainGetMyId();
          }
          if (generation != miaoAccount.generation || isLogin ||
              origin != miaoAccountOrigin(await bind.mainGetApiServer())) return;
          final response = await miaoRequest(
              origin,
              '/api/currentUser',
              {
                'uuid': uuid,
                'id': id,
                'deviceInfo': jsonDecode(bind.mainGetLoginDeviceInfo()),
              },
              token: token);
          if (origin != miaoAccountOrigin(await bind.mainGetApiServer()) ||
              generation != miaoAccount.generation ||
              isLogin) return;
          if (miaoSessionExpired(response)) {
            await desktopSession(origin, uuid);
          } else if (response.statusCode == 200) {
            final user = jsonDecode(utf8.decode(response.bodyBytes));
            if (user is Map &&
                user['name'] is String &&
                user['name'].isNotEmpty) {
              getLoginResponseFromAuthBody({
                'type': HttpType.kAuthResTypeToken,
                'access_token': token,
                'user': user,
                '_miao_account_origin': origin
              });
            }
          }
        } catch (e) {
          debugPrint('Could not restore the account session');
          if (generation == miaoAccount.generation) {
            networkError.value = e.toString();
          }
        } finally {
          refreshingUser = false;
          if (_restoreRequested) {
            _restoreRequested = false;
            if (!isLogin) refreshCurrentUser();
          }
        }
      }
      return;
    }
    final token = bind.mainGetLocalOption(key: 'access_token');
    if (token == '') {
      await updateOtherModels();
      return;
    }
    _updateLocalUserInfo();
    final url = currentApi;
    final body = {
      'id': await bind.mainGetMyId(),
      'uuid': await bind.mainGetUuid()
    };
    if (refreshingUser) return;
    try {
      refreshingUser = true;
      final http.Response response;
      try {
        response = await http.post(Uri.parse('$url/api/currentUser'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token'
            },
            body: json.encode(body));
      } catch (e) {
        networkError.value = e.toString();
        rethrow;
      }
      refreshingUser = false;
      final status = response.statusCode;
      if (status == 401 || status == 400) {
        reset(resetOther: status == 401);
        return;
      }
      final data = json.decode(decode_http_response(response));
      final error = data['error'];
      if (error != null) {
        // The only failure known to come from the server itself, so the
        // check-your-network tip does not apply. Flag before the message is
        // set in the catch below so rebuilds read a consistent pair.
        networkErrorFromServer.value = true;
        throw error;
      }

      final user = UserPayload.fromJson(data);
      _parseAndUpdateUser(user);
    } catch (e) {
      debugPrint('Failed to refreshCurrentUser: $e');
      // Surface failures in the address book / group tabs, which offer a
      // retry. Anything not flagged above -- transport errors, non-JSON or
      // unexpected-schema bodies (e.g. a filter's block page) -- keeps the
      // check-your-network tip.
      if (networkError.value.isEmpty) {
        networkError.value = e.toString();
      }
    } finally {
      refreshingUser = false;
      await updateOtherModels();
    }
  }

  static Map<String, dynamic>? getLocalUserInfo() {
    final userInfo = bind.mainGetLocalOption(key: 'user_info');
    if (userInfo == '') {
      return null;
    }
    try {
      return json.decode(userInfo);
    } catch (e) {
      debugPrint('Failed to get local user info "$userInfo": $e');
    }
    return null;
  }

  _updateLocalUserInfo() {
    final userInfo = getLocalUserInfo();
    if (userInfo != null) {
      userName.value = (userInfo['name'] ?? '').toString();
      displayName.value = (userInfo['display_name'] ?? '').toString();
      avatar.value = (userInfo['avatar'] ?? '').toString();
    }
  }

  Future<void> reset({bool resetOther = false}) async {
    miaoAccount.clear();
    userName.value = '';
    displayName.value = '';
    avatar.value = '';
    isAdmin.value = false;
    if (usesDesktopSession) await desktopSession('', '');
    await bind.mainSetLocalOption(key: 'access_token', value: '');
    await bind.mainSetLocalOption(key: 'user_info', value: '');
    if (resetOther) {
      await gFFI.abModel.reset();
      await gFFI.groupModel.reset();
    }
  }

  _parseAndUpdateUser(UserPayload user) {
    userName.value = user.name;
    displayName.value = user.displayName;
    avatar.value = user.avatar;
    isAdmin.value = user.isAdmin;
    bind.mainSetLocalOption(key: 'user_info', value: jsonEncode(user));
    if (isWeb) {
      // ugly here, tmp solution
      bind.mainSetLocalOption(key: 'verifier', value: user.verifier ?? '');
    }
  }

  // update ab and group status
  static Future<void> updateOtherModels() async {
    if (miaoAccount.signedIn ||
        isMiaoAccountApi(await bind.mainGetApiServer())) {
      await miaoAccount.sync(gFFI.userModel.userName.value);
      return;
    }
    await Future.wait([
      gFFI.abModel.pullAb(force: ForcePullAb.listAndCurrent, quiet: false),
      gFFI.groupModel.pull()
    ]);
  }

  Future<void> logOut({String? apiServer}) async {
    final tag = gFFI.dialogManager.showLoading(translate('Waiting'));
    final miao = miaoAccount.signedIn;
    try {
      if (miao) {
        final pending = miaoAccount.signOut();
        await Future.wait([reset(resetOther: true), pending]);
        return;
      }
      final url = apiServer ?? await bind.mainGetApiServer();
      if (isMiaoAccountApi(url) || isUnresolvedMiaoAccountApi(url)) return;
      final authHeaders = getHttpHeaders();
      authHeaders['Content-Type'] = "application/json";
      await http
          .post(Uri.parse('$url/api/logout'),
              body: jsonEncode({
                'id': await bind.mainGetMyId(),
                'uuid': await bind.mainGetUuid(),
              }),
              headers: authHeaders)
          .timeout(Duration(seconds: 2));
    } catch (e) {
      debugPrint("request /api/logout failed: err=$e");
    } finally {
      if (!miao) await reset(resetOther: true);
      gFFI.dialogManager.dismissByTag(tag);
    }
  }

  /// throw [RequestException]
  Future<Map<String, dynamic>> requestLogin(LoginRequest loginRequest) async {
    final url = await bind.mainGetApiServer();
    final origin = miaoAccountOrigin(url);
    if (isUnresolvedMiaoAccountApi(url)) {
      throw RequestException(400, 'HTTPS required');
    }
    final resp = origin != null
        ? await miaoRequest(origin, '/api/login', loginRequest.toJson())
        : await http.post(Uri.parse('$url/api/login'),
            body: jsonEncode(loginRequest.toJson()));

    final Map<String, dynamic> body;
    try {
      body = jsonDecode(decode_http_response(resp));
    } catch (e) {
      debugPrint("login: jsonDecode resp body failed: ${e.toString()}");
      if (resp.statusCode != 200) {
        BotToast.showText(
            contentColor: Colors.red, text: 'HTTP ${resp.statusCode}');
      }
      rethrow;
    }
    if (resp.statusCode != 200) {
      throw RequestException(resp.statusCode, body['error'] ?? '');
    }
    if (body['error'] != null) {
      throw RequestException(0, body['error']);
    }

    body.remove('_miao_account_origin');
    if (origin != null) {
      final user = body['user'];
      final token = body['access_token'];
      if (body['type'] != HttpType.kAuthResTypeToken ||
          user is! Map || user['name'] is! String ||
          (user['name'] as String).isEmpty || token is! String || token.isEmpty) {
        throw RequestException(502, 'Invalid account response');
      }
      body['_miao_account_origin'] = origin;
    }
    return body;
  }

  LoginResponse getLoginResponseFromAuthBody(Map<String, dynamic> body) {
    final LoginResponse loginResponse;
    try {
      loginResponse = LoginResponse.fromJson(body);
    } catch (e) {
      debugPrint("login: jsonDecode LoginResponse failed: ${e.toString()}");
      rethrow;
    }

    final isLogInDone = loginResponse.type == HttpType.kAuthResTypeToken &&
        loginResponse.access_token != null;
    if (isLogInDone && loginResponse.user != null) {
      miaoAccount.clear();
      final origin = body['_miao_account_origin'] as String?;
      if (origin == null) {
        _parseAndUpdateUser(loginResponse.user!);
      } else {
        final user = loginResponse.user!;
        userName.value = user.name;
        displayName.value = user.displayName;
        avatar.value = user.avatar;
        isAdmin.value = false;
        bind.mainSetLocalOption(key: 'access_token', value: '');
        bind.mainSetLocalOption(key: 'user_info', value: '');
        miaoAccount.signIn(origin, loginResponse.access_token!, user.name, () {
          reset();
        });
        if (usesDesktopSession) {
          final generation = miaoAccount.generation;
          bind.mainGetUuid().then((uuid) async {
            if (generation == miaoAccount.generation) {
              await desktopSession(origin, uuid,
                  token: loginResponse.access_token);
            }
          });
        }
        miaoAccount.sync(user.name);
      }
    }

    return loginResponse;
  }

  /// Throws on network failures, non-success responses, and invalid response
  /// data. Returns an empty list when no API server is configured or a
  /// successful response contains no third-party login options.
  static Future<List<dynamic>> queryOidcLoginOptions() async {
    final url = await bind.mainGetApiServer();
    if (url.trim().isEmpty || isMiaoAccountApi(url)) return [];
    final resp = await http.get(Uri.parse('$url/api/login-options'));
    const successStatusCodeStart = 200;
    const successStatusCodeEnd = 300;
    if (resp.statusCode < successStatusCodeStart ||
        resp.statusCode >= successStatusCodeEnd) {
      throw RequestException(
          resp.statusCode, resp.reasonPhrase ?? 'Request failed');
    }
    final List<String> ops = [];
    for (final item in jsonDecode(resp.body)) {
      ops.add(item as String);
    }
    for (final item in ops) {
      if (item.startsWith('common-oidc/')) {
        return jsonDecode(item.substring('common-oidc/'.length));
      }
    }
    return ops
        .where((item) => item.startsWith('oidc/'))
        .map((item) => {'name': item.substring('oidc/'.length)})
        .toList();
  }
}
