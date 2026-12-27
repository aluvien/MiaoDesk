import 'package:flutter/material.dart';

import '../../common.dart';
import '../../desktop/pages/desktop_home_page.dart'
    show canUseWorkspaceSensitiveAction, workspaceSensitiveAction;
import '../../models/miao_account.dart';
import '../../models/platform_model.dart' show bind;
import 'login.dart';

Map<String, dynamic>? savedDevice(String id, {String? deviceKey}) {
  if (miaoAccount.failed) return null;
  final owner = gFFI.userModel.userName.value;
  final directory = miaoAccount.directoryFor(owner);
  if (directory == null || (deviceKey == null && directory.routeConflict(id))) {
    return null;
  }
  return directory
      .savedDevices(owner, gFFI.serverModel.serverId.text)
      .where((row) => row['id'] == id &&
          (deviceKey == null || row['device_key'] == deviceKey))
      .singleOrNull;
}

String _deviceSuffix(String key) =>
    key.length > 6 ? '…${key.substring(key.length - 6)}' : key;

String devicePresence(BuildContext context, String id, bool online,
    {String? deviceKey}) {
  final row = savedDevice(id, deviceKey: deviceKey);
  if (row?['route_conflict'] == true) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final label = zh ? '设备 ID 冲突' : 'Device ID conflict';
    return deviceKey == null ? label : '$label · ${_deviceSuffix(deviceKey)}';
  }
  if (online) return translate('Online');
  final seen = row?['seen'];
  final offline = translate('Offline');
  if (seen is! int || seen <= 0 || seen > 8640000000000) return offline;
  final date = DateTime.fromMillisecondsSinceEpoch(seen * 1000);
  final strings = MaterialLocalizations.of(context);
  final label = Localizations.localeOf(context).languageCode == 'zh'
      ? '最近在线'
      : 'Last online';
  return '$offline · $label ${strings.formatShortDate(date)} ${strings.formatTimeOfDay(TimeOfDay.fromDateTime(date))}';
}

class SavedDevicesPlaceholder extends StatelessWidget {
  const SavedDevicesPlaceholder({super.key});
  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final signed = miaoAccount.signedIn;
    final loading = signed && miaoAccount.busy;
    final failed = signed &&
        !loading &&
        (miaoAccount.failed ||
            miaoAccount
                    .directoryFor(gFFI.userModel.userName.value)
                    ?.knowsCurrentDevice(gFFI.serverModel.serverId.text) !=
                true);
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (loading)
            const SizedBox.square(
                dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
          else
            const Icon(Icons.devices_outlined, size: 32, color: Colors.grey),
          const SizedBox(height: 10),
          Text(
              !signed
                  ? (zh ? '登录后查看其他设备' : 'Sign in to see your other devices')
                  : loading
                      ? (zh ? '正在加载设备…' : 'Loading devices…')
                      : failed
                          ? (zh ? '设备加载失败' : 'Could not load devices')
                          : (zh
                              ? '暂无其他设备\n在另一台设备上登录同一账号后，它会显示在这里。'
                              : 'No other devices yet\nSign in with this account on another device to see it here.'),
              textAlign: TextAlign.center),
          if (!loading && (signed || !bind.isDisableAccount()))
            TextButton.icon(
                icon: Icon(signed ? Icons.refresh : Icons.login, size: 16),
                onPressed: signed
                    ? gFFI.userModel.refreshCurrentUser
                    : () => workspaceSensitiveAction(loginDialog),
                label: Text(translate(!signed
                    ? 'Login'
                    : failed
                        ? 'Retry'
                        : 'Refresh'))),
        ]));
  }
}

class RemoveSavedDevice extends StatelessWidget {
  const RemoveSavedDevice(this.id,
      {super.key, this.deviceKey, this.closeDetails = true, this.menu});
  final Widget Function(String label, VoidCallback? confirm)? menu;
  final String id;
  final String? deviceKey;
  final bool closeDetails;

  @override
  Widget build(BuildContext context) {
    final row = savedDevice(id, deviceKey: deviceKey);
    final key = row?['device_key'];
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final label = zh ? '移除设备' : 'Remove device';
    if (key is! String || key.isEmpty) {
      return menu?.call(label, null) ?? const SizedBox.shrink();
    }
    final target = row?['route_conflict'] == true
        ? '${AccountDirectory.deviceName(row!)} ($id · ${_deviceSuffix(key)})'
        : id;
    final generation = miaoAccount.generation;
    final VoidCallback? confirm = miaoAccount.busy
            ? null
            : () async {
                if (generation != miaoAccount.generation ||
                    savedDevice(id, deviceKey: key) == null) return;
                final nav = Navigator.of(context);
                final route = ModalRoute.of(context);
                final yes = await showAdaptiveDialog<bool>(
                    context: context,
                    builder: (dialog) => ListenableBuilder(
                        listenable: miaoAccount,
                        builder: (_, __) => generation != miaoAccount.generation
                            ? AlertDialog.adaptive(
                                title: Text(translate('Device not found')),
                                actions: [
                                    TextButton(
                                        onPressed: () => Navigator.pop(dialog),
                                        child: Text(translate('Close')))
                                  ])
                            : AlertDialog.adaptive(
                                title: Text(label),
                                content: Text(zh
                                    ? '将退出设备 $target 上的当前账号。重新登录后可再次加入，收藏不会删除。'
                                    : 'Sign this account out on $target? Signing in again adds it back. Favorites are kept.'),
                                actions: [
                                    TextButton(
                                        onPressed: () => Navigator.pop(dialog),
                                        child: Text(translate('Cancel'))),
                                    TextButton(
                                        onPressed: () =>
                                            Navigator.pop(dialog, true),
                                        child: Text(label)),
                                  ])));
                if (yes != true) return;
                if (!await canUseWorkspaceSensitiveAction()) {
                  showToast(translate('Operation failed'));
                  return;
                }
                if (!context.mounted ||
                    generation != miaoAccount.generation ||
                    savedDevice(id, deviceKey: key) == null) return;
                final ok = await miaoAccount.removeDevice(key);
                if (generation != miaoAccount.generation ||
                    !nav.mounted ||
                    route?.isCurrent != true) return;
                if (ok) {
                  if (closeDetails) nav.pop();
                } else if (context.mounted) {
                  await showAdaptiveDialog<void>(
                      context: context,
                      builder: (d) => AlertDialog.adaptive(
                              title: Text(zh
                                  ? '移除失败，请重试'
                                  : 'Removal failed. Please retry.'),
                              actions: [
                                TextButton(
                                    onPressed: () => Navigator.pop(d),
                                    child: Text(translate('Close')))
                              ]));
                }
              };
    if (menu != null) return menu!(label, confirm);
    return TextButton(
        style: TextButton.styleFrom(
            foregroundColor: Colors.red,
            textStyle: const TextStyle(fontSize: 13)),
        onPressed: confirm,
        child: Text(label));
  }
}
