import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../../common/miaodesk_release.dart';
import '../../models/miao_account.dart';
import '../../models/platform_model.dart';

class WebsiteInbox extends ChangeNotifier {
  List<MiaoAnnouncement> rows = [];
  Set<int> read = {};
  String? _revision;
  String _scope = '';
  int generation = -1;
  bool offline = false;
  bool _busy = false;
  bool _closed = false;
  Timer? _poll;

  int get unread => rows.where((m) => !read.contains(m.id)).length;
  String get _readKey => 'miaodesk-inbox-read-$_scope';

  void start() {
    miaoAccount.addListener(_accountChanged);
    _accountChanged();
    _poll = Timer.periodic(const Duration(seconds: 30), (_) => refresh());
  }

  void _accountChanged() {
    if (generation == miaoAccount.generation) return;
    generation = miaoAccount.generation;
    rows = [];
    read = {};
    _scope = '';
    _revision = null;
    offline = false;
    _busy = false;
    notifyListeners();
    refresh();
  }

  Future<void> mark(Set<int> ids) async {
    if (_scope.isEmpty) return;
    final scope = _scope;
    final next = rows.map((e) => e.id).where(ids.contains).toSet();
    await bind.mainSetLocalOption(key: _readKey, value: next.join(','));
    if (!_closed && scope == _scope) {
      read = next;
      notifyListeners();
    }
  }

  Future<void> refresh() async {
    if (_closed || _busy) return;
    _busy = true;
    final current = generation;
    bool stale() => _closed || current != generation;
    try {
      final origin = miaoAccountOrigin(await bind.mainGetApiServer());
      if (stale()) return;
      if (origin == null) throw const FormatException();
      final owner = miaoAccount.inboxOwner;
      final scope = sha256.convert(utf8.encode('$origin/$owner')).toString();
      final cache = 'miaodesk-public-inbox-$scope';
      if (_scope != scope) {
        _scope = scope;
        _revision = null;
        rows = [];
        read = bind
            .mainGetLocalOption(key: _readKey)
            .split(',')
            .map(int.tryParse)
            .whereType<int>()
            .toSet();
        // Never put targeted message text into plaintext preferences.
        if (owner.isEmpty) {
          final raw = bind.mainGetLocalOption(key: cache);
          if (raw.isNotEmpty) {
            try {
              rows = MiaoAnnouncement.website(jsonDecode(raw) as List);
            } catch (_) {
              rows = [];
            }
          }
        }
        notifyListeners();
      }
      final data = await miaoAccount.messages(origin, _revision);
      if (stale()) return;
      if (data['messages'] is List) {
        rows = MiaoAnnouncement.website(data['messages']);
        if (owner.isEmpty) {
          await bind.mainSetLocalOption(
              key: cache, value: jsonEncode(data['messages']));
        }
      }
      if (stale()) return;
      _revision = data['revision'] as String;
      offline = false;
    } catch (_) {
      if (!stale()) offline = true;
    } finally {
      if (!stale()) {
        _busy = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _closed = true;
    _poll?.cancel();
    miaoAccount.removeListener(_accountChanged);
    super.dispose();
  }
}
