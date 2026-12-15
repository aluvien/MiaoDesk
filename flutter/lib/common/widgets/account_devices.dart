import 'dart:convert';

import 'package:flutter/material.dart';

import '../../common.dart';
import '../formatter/id_formatter.dart';
import '../../models/miao_account.dart';
import '../../models/platform_model.dart';
import '../../mobile/favorite_devices.dart';

class AccountDevices extends StatefulWidget {
  const AccountDevices({super.key});

  @override
  State<AccountDevices> createState() => _AccountDevicesState();
}

class _AccountDevicesState extends State<AccountDevices>
    with WidgetsBindingObserver {
  String get owner => gFFI.userModel.userName.value;
  String get local => trimID(gFFI.serverModel.serverId.text);
  final int _generation = miaoAccount.generation;
  bool get zh => Localizations.localeOf(context).languageCode == 'zh';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) miaoAccount.sync(owner);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) miaoAccount.sync(owner);
  }

  Future<void> edit([Map<String, dynamic>? item, String? localId]) async {
    final original = owner;
    final generation = miaoAccount.generation;
    final id = TextEditingController(text: item?['id'] ?? localId);
    String? localAlias;
    if (localId != null) {
      final profile = bind.mainGetPeerSync(id: localId);
      if (profile.isNotEmpty) {
        try {
          localAlias =
              (jsonDecode(profile) as Map<String, dynamic>)['alias'] as String?;
        } on FormatException {
          localAlias = null;
        }
      }
      if (isMobile && (localAlias == null || localAlias.isEmpty)) {
        localAlias = mobileFavoriteAlias(localId);
      }
    }
    final alias = TextEditingController(
        text: item?['alias'] ?? item?['name'] ?? localAlias);
    final saved = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
              title: Text(translate('Favorite devices')),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                    controller: id,
                    enabled: item == null,
                    maxLength: 32,
                    decoration: const InputDecoration(labelText: 'ID')),
                TextField(
                    controller: alias,
                    maxLength: 128,
                    decoration: InputDecoration(labelText: translate('Alias'))),
              ]),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialog),
                    child: Text(translate('Cancel'))),
                TextButton(
                    onPressed: () => Navigator.pop(dialog, true),
                    child: Text(translate('Save'))),
              ],
            ));
    final target = id.text.replaceAll(' ', '');
    final name = alias.text.trim();
    id.dispose();
    alias.dispose();
    if (mounted &&
        saved == true &&
        original == owner &&
        generation == miaoAccount.generation) {
      final here = target == local ||
          target == miaoAccount.directoryFor(original)?.currentDeviceId;
      if (here || !RegExp(r'^[a-zA-Z0-9_-]{1,32}$').hasMatch(target)) {
        showToast(translate(here ? 'Local device ID' : 'Invalid ID'));
      } else {
        await miaoAccount.sync(original, id: target, alias: name);
      }
    }
  }

  Future<void> importFavorite() async {
    final generation = miaoAccount.generation;
    final ids = await bind.mainGetFav();
    if (!mounted || generation != miaoAccount.generation) return;
    final id = await showDialog<String>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: Text(zh ? '选择本机收藏' : 'Select a local favorite'),
        children: [
          if (ids.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(zh ? '暂无本机收藏' : 'No local favorites'),
            ),
          for (final id in ids)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog, id),
              child: Text(id),
            ),
        ],
      ),
    );
    if (mounted && id != null && generation == miaoAccount.generation) {
      await edit(null, id);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: Listenable.merge([miaoAccount, gFFI.serverModel.serverId]),
        builder: (context, _) {
          final data = miaoAccount.directoryFor(owner);
          if (!miaoAccount.signedIn || _generation != miaoAccount.generation) {
            return Scaffold(
              appBar: AppBar(title: Text(translate('Manage devices'))),
              body: Center(child: Text(zh ? '请重新登录' : 'Please sign in again')),
            );
          }
          Widget row(Map<String, dynamic> item, bool favorite) {
            final id = item['id'] as String;
            final name = item[favorite ? 'alias' : 'name'] as String;
            final here = id == local || id == data?.currentDeviceId;
            final starred = data!.favorites.any((e) => e['id'] == id);
            return ListTile(
              leading: Icon(favorite ? Icons.star : Icons.devices),
              title: Text(name.isEmpty ? id : name),
              subtitle: Text([
                if (!favorite) item['os'],
                id,
                if (here) translate('Local device ID')
              ].join(' · ')),
              onTap: here || !data.knowsCurrentDevice(local)
                  ? null
                  : () => connect(context, id),
              trailing: miaoAccount.busy || (here && !favorite)
                  ? null
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                      if (favorite || !starred)
                        IconButton(
                            icon: Icon(favorite
                                ? Icons.edit_outlined
                                : Icons.star_border),
                            tooltip: translate(
                                favorite ? 'Alias' : 'Add to Favorites'),
                            onPressed: () => edit(item)),
                      if (favorite)
                        IconButton(
                            icon: const Icon(Icons.star_outline),
                            tooltip: translate('Remove from Favorites'),
                            onPressed: () => miaoAccount.sync(owner, id: id)),
                    ]),
            );
          }

          final online = miaoAccount.failed
              ? const <Map<String, dynamic>>[]
              : data?.onlineDevices(owner, local) ?? const [];
          return Scaffold(
            appBar: AppBar(title: Text(translate('Manage devices')), actions: [
              IconButton(
                  icon: const Icon(Icons.refresh),
                  onPressed:
                      miaoAccount.busy ? null : () => miaoAccount.sync(owner))
            ]),
            body: ListView(children: [
              if (miaoAccount.busy) const LinearProgressIndicator(),
              if (miaoAccount.conflict &&
                  !miaoAccount.failed &&
                  !miaoAccount.busy)
                ListTile(
                    title: Text(zh
                        ? '其他设备已修改收藏，请核对后重试。'
                        : 'Favorites changed on another device. Review and retry.')),
              if (miaoAccount.failed)
                ListTile(
                    title: Text(zh
                        ? '同步失败，请重试或重新登录'
                        : 'Sync failed. Retry or sign in again.')),
              if (data != null) ...[
                if (online.isNotEmpty) ...[
                  ListTile(
                      title: Text(
                          '${translate('Online devices')} (${online.length})')),
                  for (final entry in online) row(entry, false),
                  const Divider(),
                ],
                ListTile(
                    title: Text(zh ? '账号收藏' : 'Account favorites'),
                    trailing: IconButton(
                        icon: const Icon(Icons.add),
                        onPressed: miaoAccount.busy ? null : () => edit())),
                ListTile(
                  leading: const Icon(Icons.download_outlined),
                  title: Text(zh ? '加入本机收藏' : 'Import local favorite'),
                  onTap: miaoAccount.busy ? null : importFavorite,
                ),
                for (final entry in data.favorites) row(entry, true),
              ]
            ]),
          );
        },
      );
}
