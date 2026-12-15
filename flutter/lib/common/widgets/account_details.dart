import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../common.dart';
import '../../desktop/widgets/miaodesk_dialog.dart';
import '../../models/miao_account.dart';
import 'account_devices.dart';
import 'login.dart';

void showAccountDetails(BuildContext context, String name,
    {bool mobile = false, VoidCallback onLogout = logOutConfirmDialog}) {
  final user = gFFI.userModel;
  final owner = user.userName.value;
  final generation = miaoAccount.generation;
  if (owner.isEmpty) return;

  Widget content(BuildContext dialog) => Obx(() {
        final currentOwner = user.userName.value;
        return ListenableBuilder(
          listenable:
              Listenable.merge([miaoAccount, gFFI.serverModel.serverId]),
          builder: (_, __) {
            if (currentOwner != owner || generation != miaoAccount.generation) {
              return Text(translate('Login'));
            }
            return _AccountDetails(
              name: name,
              owner: owner,
              logout: () {
                Navigator.pop(dialog);
                onLogout();
              },
              manage: !mobile || !miaoAccount.signedIn
                  ? null
                  : () {
                      Navigator.pop(dialog);
                      Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => const AccountDevices()));
                    },
            );
          },
        );
      });

  if (mobile) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (dialog) => SafeArea(
        child: ConstrainedBox(
          constraints:
              BoxConstraints(maxHeight: MediaQuery.sizeOf(dialog).height * .72),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(translate('My account'),
                    style: Theme.of(dialog).textTheme.titleLarge),
                const SizedBox(height: 12),
                content(dialog),
              ],
            ),
          ),
        ),
      ),
    );
  } else {
    showMiaoDesktopDialog<void>(context,
        builder: (dialog) => MiaoDesktopDialog(
              title: translate('My account'),
              content: content(dialog),
              actions: [
                MiaoDesktopDialogButton(
                    label: translate('Close'),
                    autofocus: true,
                    onPressed: () => Navigator.pop(dialog)),
              ],
            ));
  }
  if (miaoAccount.signedIn) user.refreshCurrentUser();
}

class _AccountDetails extends StatelessWidget {
  const _AccountDetails({
    required this.name,
    required this.owner,
    required this.logout,
    this.manage,
  });

  final String name;
  final String owner;
  final VoidCallback logout;
  final VoidCallback? manage;

  @override
  Widget build(BuildContext context) {
    final local = gFFI.serverModel.serverId.text;
    final directory =
        miaoAccount.failed ? null : miaoAccount.directoryFor(owner);
    final devices = directory?.knowsCurrentDevice(local) == true
        ? directory!.onlineDevices(owner, local)
        : null;
    final membership = directory?.membership ?? AccountMembership.unknown;
    final locale = Localizations.localeOf(context);
    String label(String en, String cn, String tw) => locale.languageCode != 'zh'
        ? en
        : locale.scriptCode == 'Hant' ||
                locale.countryCode == 'TW' ||
                locale.countryCode == 'HK' ||
                locale.countryCode == 'MO'
            ? tw
            : cn;

    final missing = miaoAccount.failed
        ? label('Could not load', '加载失败', '載入失敗')
        : miaoAccount.busy
            ? label('Loading…', '加载中…', '載入中…')
            : label('Unknown', '未知', '未知');
    String expiry() {
      final date = membership.expiresAt!.toLocal();
      final formats = MaterialLocalizations.of(context);
      final day = formats.formatShortDate(date);
      final time = formats.formatTimeOfDay(TimeOfDay.fromDateTime(date),
          alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context));
      return '$day · $time';
    }

    final membershipText = switch (membership.state) {
      MembershipState.permanent => label('Permanent', '永久', '永久'),
      MembershipState.active => expiry(),
      MembershipState.expired =>
        '${label('Expired', '已过期', '已過期')} · ${expiry()}',
      MembershipState.unknown =>
        directory == null ? missing : label('Unknown', '未知', '未知'),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
        const Divider(height: 22),
        Text(label('Membership expiry', '会员到期时间', '會員到期時間'),
            style: const TextStyle(fontWeight: FontWeight.w600)),
        Text(membershipText),
        const SizedBox(height: 12),
        Text(
            label('Online devices (excluding this device)', '在线设备（不含本机）',
                '線上裝置（不含本機）'),
            style: const TextStyle(fontWeight: FontWeight.w600)),
        Text(devices?.length.toString() ?? missing),
        for (final device in devices ?? const <Map<String, dynamic>>[]) ...[
          const SizedBox(height: 8),
          if (device['name'] is String && (device['name'] as String).isNotEmpty)
            Text(device['name'] as String),
          Text(
              [
                if (device['os'] is String &&
                    (device['os'] as String).isNotEmpty)
                  device['os'],
                device['id'],
              ].join(' · '),
              style: Theme.of(context).textTheme.bodySmall),
        ],
        const Divider(height: 22),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            if (miaoAccount.failed)
              TextButton(
                onPressed:
                    miaoAccount.busy ? null : gFFI.userModel.refreshCurrentUser,
                child: Text(translate('Retry')),
              ),
            if (manage != null)
              TextButton(
                  onPressed: manage, child: Text(translate('Manage devices'))),
            TextButton(onPressed: logout, child: Text(translate('Logout'))),
          ],
        ),
      ],
    );
  }
}
