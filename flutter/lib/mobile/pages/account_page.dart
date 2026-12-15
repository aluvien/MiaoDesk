import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/miaodesk_release.dart';
import 'package:flutter_hbb/common/widgets/login.dart';
import 'package:flutter_hbb/mobile/pages/settings_page.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher_string.dart';

import '../../common.dart';
import '../../common/widgets/account_devices.dart';
import '../../models/miao_account.dart';
import '../../models/platform_model.dart';
import '../widgets/ios_workspace_style.dart';
import 'received_files_page.dart';
import 'scan_page.dart';

class MobileAccountPage extends StatelessWidget {
  const MobileAccountPage({super.key, this.onChat, this.onShareScreen});

  final VoidCallback? onChat;
  final VoidCallback? onShareScreen;

  @override
  Widget build(BuildContext context) {
    if (isMobile && !isWeb) return _buildIosPage(context);

    final canShowChat = isAndroid && !bind.isOutgoingOnly() && onChat != null;
    final canShowShare =
        isAndroid && !bind.isOutgoingOnly() && onShareScreen != null;
    final canScan = !bind.isDisableSettings();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
      children: [
        if (!bind.isDisableAccount())
          _AccountIdentityCard(canScan: canScan)
        else if (canScan)
          Align(
            alignment: Alignment.centerRight,
            child: Tooltip(
                message: translate('Scan QR code'), child: ScanButton()),
          ),
        const SizedBox(height: 20),
        Card(
          clipBehavior: Clip.antiAlias,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          elevation: 0,
          color: Theme.of(context).brightness == Brightness.dark
              ? Theme.of(context).cardColor
              : Colors.white,
          child: Column(children: [
            if (canShowChat)
              Obx(() => _AccountAction(
                    icon: Icons.chat_bubble_outline,
                    title: translate('Chat'),
                    trailing: gFFI.chatModel.mobileUnreadSum.value > 0
                        ? Row(mainAxisSize: MainAxisSize.min, children: [
                            unreadMessageCountBuilder(
                                gFFI.chatModel.mobileUnreadSum),
                            const SizedBox(width: 8),
                            const Icon(Icons.chevron_right),
                          ])
                        : const Icon(Icons.chevron_right),
                    onTap: onChat,
                  )),
            if (canShowShare)
              AnimatedBuilder(
                animation: gFFI.serverModel,
                builder: (_, __) => _AccountAction(
                  icon: Icons.mobile_screen_share_outlined,
                  title: translate('Share screen'),
                  trailing: gFFI.serverModel.isStart
                      ? Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.circle,
                              size: 10, color: Colors.green.shade600),
                          const SizedBox(width: 6),
                          Text(translate('Ready')),
                          const SizedBox(width: 8),
                          const Icon(Icons.chevron_right),
                        ])
                      : const Icon(Icons.chevron_right),
                  onTap: onShareScreen,
                ),
              ),
            _AccountAction(
              icon: Icons.settings_outlined,
              title: translate('Settings'),
              onTap: () => _openSettings(context),
            ),
            _AccountAction(
              icon: Icons.info_outline,
              title: translate('About'),
              onTap: () => showAbout(gFFI.dialogManager),
            ),
            _AccountAction(
              icon: Icons.privacy_tip_outlined,
              title: translate('Privacy Statement'),
              onTap: () => launchUrlString('https://rustdesk.com/privacy.html'),
            ),
          ]),
        ),
      ],
    );
  }

  Widget _buildIosPage(BuildContext context) {
    final canScan = !bind.isDisableSettings();
    final accountEnabled = !bind.isDisableAccount();
    // Restore when membership checkout is available.
    // final zh = Localizations.localeOf(context).languageCode == 'zh';
    // final muted = Theme.of(context).colorScheme.onSurface.withOpacity(.55);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
          IosWorkspaceStyle.gutter, 26, IosWorkspaceStyle.gutter, 32),
      children: [
        if (accountEnabled)
          _IosAccountIdentity(canScan: canScan)
        else if (canScan)
          Align(
            alignment: Alignment.centerRight,
            child: Tooltip(
              message: translate('Scan QR code'),
              child: SizedBox(
                width: 44,
                height: 52,
                child: Center(child: ScanButton()),
              ),
            ),
          ),
        SizedBox(height: accountEnabled ? 34 : 24),
        // Restore when membership checkout is available.
        // if (accountEnabled) ...[
        //   Semantics(
        //     enabled: false,
        //     container: true,
        //     button: true,
        //     child: Container(
        //       constraints: const BoxConstraints(minHeight: 76),
        //       padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        //       decoration: BoxDecoration(
        //         color: IosWorkspaceStyle.filterFill(context),
        //         borderRadius: BorderRadius.circular(IosWorkspaceStyle.radius),
        //       ),
        //       child: Row(children: [
        //         Expanded(child: Column(
        //           mainAxisSize: MainAxisSize.min,
        //           crossAxisAlignment: CrossAxisAlignment.start,
        //           children: [
        //             Text(zh ? '开通会员' : 'Membership',
        //                 style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600,
        //                     color: muted)),
        //             const SizedBox(height: 3),
        //             Text(translate('Not available in this version'),
        //                 style: TextStyle(fontSize: 13,
        //                     color: muted)),
        //           ],
        //         )),
        //         const SizedBox(width: 8),
        //         FilledButton.icon(
        //           onPressed: null,
        //           style: FilledButton.styleFrom(
        //               minimumSize: const Size(82, 32),
        //               padding: const EdgeInsets.symmetric(horizontal: 14),
        //               tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        //           icon: const Icon(Icons.diamond_outlined, size: 16),
        //           label: Text(zh ? '开通' : 'Join'),
        //         ),
        //       ]),
        //     ),
        //   ),
        //   const SizedBox(height: 12),
        // ],
        Material(
          color: IosWorkspaceStyle.surface(context),
          borderRadius: BorderRadius.circular(IosWorkspaceStyle.radius),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              _IosAccountAction(
                icon: Icons.move_to_inbox_outlined,
                title: translate('Received files'),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const ReceivedFilesPage())),
              ),
              _IosAccountDivider(),
              // Restore when purchase history has a data source.
              // _IosAccountAction(
              //   icon: Icons.receipt_long_outlined,
              //   title: translate('Purchase history'),
              //   onTap: null,
              // ),
              // _IosAccountDivider(),
              _IosAccountAction(
                icon: Icons.mail_outline,
                title: translate('Message center'),
                onTap: onChat,
                trailing: onChat == null
                    ? null
                    : Obx(() {
                        final count = gFFI.chatModel.mobileUnreadSum.value;
                        return count > 0
                            ? Badge(label: Text('$count'))
                            : const SizedBox.shrink();
                      }),
              ),
              _IosAccountDivider(),
              _IosAccountAction(
                icon: Icons.help_outline,
                title: translate('Help and feedback'),
                onTap: () => openMiaoDeskFeedback(context),
              ),
              _IosAccountDivider(),
              // Restore when online support has a destination.
              // _IosAccountAction(
              //   icon: Icons.headset_mic_outlined,
              //   title: translate('Online support'),
              //   onTap: null,
              // ),
              // _IosAccountDivider(),
              _IosAccountAction(
                icon: Icons.settings_outlined,
                title: translate('Settings'),
                onTap: () => _openSettings(context),
              ),
              if (onShareScreen != null) ...[
                _IosAccountDivider(),
                AnimatedBuilder(
                  animation: gFFI.serverModel,
                  builder: (_, __) => _IosAccountAction(
                    icon: Icons.mobile_screen_share_outlined,
                    title: translate('Share screen'),
                    trailing: gFFI.serverModel.isStart
                        ? Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(Icons.circle,
                                size: 10, color: Colors.green.shade600),
                            const SizedBox(width: 6),
                            Text(translate('Ready')),
                          ])
                        : null,
                    onTap: onShareScreen,
                  ),
                ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 18),
          child: Text(translate('Grey items are not available in this version'),
              style: TextStyle(fontSize: 12, color: IosWorkspaceStyle.secondaryText(context))),
        ),
        Material(
          color: IosWorkspaceStyle.surface(context),
          borderRadius: BorderRadius.circular(IosWorkspaceStyle.radius),
          child: Column(children: [
              _IosAccountAction(
                icon: Icons.system_update_alt_outlined,
                title: isIOS
                    ? (Localizations.localeOf(context).languageCode == 'zh'
                        ? '在 TestFlight 中更新'
                        : 'Update in TestFlight')
                    : translate('Check for updates'),
                onTap: () => checkMiaoDeskUpdate(context),
              ),
              _IosAccountDivider(),
              _IosAccountAction(
                icon: Icons.info_outline,
                title: translate('About'),
                onTap: () => showMiaoDeskAbout(context),
              ),
              _IosAccountDivider(),
              _IosAccountAction(
                icon: Icons.privacy_tip_outlined,
                title: translate('Privacy Statement'),
                onTap: () =>
                    launchUrlString('https://rustdesk.com/privacy.html'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _openSettings(BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => StatefulBuilder(builder: (context, rebuild) {
        final settings = SettingsPage(onLanguageChanged: () {
          if (context.mounted) rebuild(() {});
        });
        return Scaffold(
          appBar: AppBar(
              title: Text(settings.title), actions: settings.appBarActions),
          body: settings,
        );
      }),
    ));
  }
}

String iosAccountLabel(String value) {
  final text = value.trim();
  final phone = text.replaceAll(RegExp(r'[\s()\-]'), '');
  if (!RegExp(r'^\+?\d{7,15}$').hasMatch(phone)) return text;
  final local = phone.replaceFirst(RegExp(r'^(?:\+?86)(?=1\d{10}$)'), '');
  return '${local.substring(0, 3)}•••••${local.substring(local.length - 2)}';
}

class _IosAccountIdentity extends StatelessWidget {
  const _IosAccountIdentity({required this.canScan});

  final bool canScan;

  void _showAccount(BuildContext context, String name) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text(translate('My account')),
            subtitle: Text(name),
          ),
          const Divider(height: 1),
          ListenableBuilder(
            listenable: miaoAccount,
            builder: (_, __) => !miaoAccount.signedIn
                ? const SizedBox.shrink()
                : ListTile(
                    leading: const Icon(Icons.devices),
                    title: Text(translate('My devices')),
                    onTap: () {
                      Navigator.pop(sheet);
                      Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                              builder: (_) => const AccountDevices()));
                    }),
          ),
          ListTile(
            leading: const Icon(Icons.logout),
            title: Text(translate('Logout')),
            onTap: () {
              Navigator.pop(sheet);
              logOutConfirmDialog();
            },
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Obx(() {
      final user = gFFI.userModel;
      final signedIn = user.isLogin;
      final name = iosAccountLabel(user.displayNameOrUserName);
      final secondary = theme.brightness == Brightness.dark
          ? theme.colorScheme.onSurfaceVariant
          : const Color(0xff777e87);
      final avatar = buildAvatarWidget(
        avatar: bind.mainResolveAvatarUrl(avatar: user.avatar.value),
        size: 70,
        fallback: const DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xff3078ff), Color(0xff589aff)],
            ),
          ),
          child: ClipOval(
            child: SizedBox.square(
              dimension: 70,
              child: Stack(alignment: Alignment.topCenter, children: [
                Positioned(
                  top: 10,
                  width: 26,
                  height: 33,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.all(Radius.circular(13))),
                  ),
                ),
                Positioned(
                  top: 48,
                  width: 74,
                  height: 44,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius:
                            BorderRadius.all(Radius.elliptical(37, 22))),
                  ),
                ),
              ]),
            ),
          ),
        ),
      );
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Semantics(
            button: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: signedIn ? () => _showAccount(context, name) : loginDialog,
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (avatar != null) avatar,
                const SizedBox(width: 14),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(top: signedIn ? 6 : 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 36),
                          child: Text(signedIn ? name : translate('Login'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleLarge?.copyWith(
                                  fontSize: 24,
                                  height: 1.18,
                                  fontWeight: FontWeight.w700)),
                        ),
                        if (signedIn) ...[
                          const SizedBox(height: 6),
                          Row(children: [
                            Flexible(
                              child: Text(translate('My account'),
                                  style: TextStyle(
                                      fontSize: 13,
                                      height: 1.3,
                                      color: secondary)),
                            ),
                            Icon(Icons.chevron_right,
                                size: 16, color: secondary),
                          ]),
                        ],
                      ],
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
        if (canScan)
          Padding(
            padding: EdgeInsets.only(top: signedIn ? 0 : 13, right: 5),
            child: SizedBox.square(
              dimension: 44,
              child: IconButton(
                tooltip: translate('Scan QR code'),
                padding: EdgeInsets.only(bottom: signedIn ? 3 : 0),
                icon: Stack(alignment: Alignment.center, children: [
                  const Icon(Icons.crop_free, size: 24),
                  SizedBox(
                      width: 12,
                      child: Divider(
                          height: 1,
                          thickness: 1.5,
                          color: theme.colorScheme.onSurface)),
                ]),
                onPressed: () => Navigator.push(
                    context, MaterialPageRoute(builder: (_) => ScanPage())),
              ),
            ),
          ),
      ]);
    });
  }
}

class _IosAccountAction extends StatelessWidget {
  const _IosAccountAction({
    required this.icon,
    required this.title,
    required this.onTap,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final disabledColor = onTap == null ? Theme.of(context).disabledColor : null;
    return Semantics(
      container: true,
      enabled: onTap != null,
      button: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 61),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              children: [
                Icon(icon, size: 21, color: disabledColor),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(title,
                      style: TextStyle(fontSize: 16, color: disabledColor)),
                ),
                if (trailing != null) ...[
                  trailing!,
                  const SizedBox(width: 8),
                ],
                if (onTap != null)
                  Icon(Icons.chevron_right,
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _IosAccountDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 53),
        child: Divider(
          height: 1,
          thickness: 0.5,
          color: IosWorkspaceStyle.divider(context),
        ),
      );
}

class _AccountIdentityCard extends StatelessWidget {
  const _AccountIdentityCard({required this.canScan});

  final bool canScan;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Obx(() {
      final user = gFFI.userModel;
      final signedIn = user.isLogin;
      final avatar = buildAvatarWidget(
          avatar: bind.mainResolveAvatarUrl(avatar: user.avatar.value),
          size: 64,
          fallback: CircleAvatar(
            radius: 32,
            backgroundColor: colorScheme.primary,
            foregroundColor: colorScheme.onPrimary,
            child: const Icon(Icons.person_outline, size: 32),
          ));

      return Card(
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        elevation: 0,
        child: Container(
          decoration: BoxDecoration(
            color: Theme.of(context).brightness == Brightness.dark
                ? Theme.of(context).cardColor
                : Colors.white,
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              avatar ?? const SizedBox.shrink(),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (signedIn)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user.displayNameOrUserName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          if (user.displayName.value.trim().isNotEmpty &&
                              user.displayName.value.trim() !=
                                  user.userName.value.trim())
                            Text(
                              '@${user.userName.value}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                        ],
                      ),
                    TextButton(
                      style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(48, 40),
                          alignment: Alignment.centerLeft),
                      onPressed: signedIn ? logOutConfirmDialog : loginDialog,
                      child: Text(translate(signedIn ? 'Logout' : 'Login')),
                    ),
                  ],
                ),
              ),
              if (canScan)
                Tooltip(
                    message: translate('Scan QR code'), child: ScanButton()),
            ],
          ),
        ),
      );
    });
  }
}

class _AccountAction extends StatelessWidget {
  const _AccountAction({
    required this.icon,
    required this.title,
    required this.onTap,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      trailing: trailing ?? const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}
