import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../common.dart';
import '../../common/widgets/login.dart' show logOutConfirmDialog;
import '../../common/widgets/member_avatar.dart';
import '../../models/miao_account.dart';
import '../../models/platform_model.dart' show bind;
import '../pages/desktop_home_page.dart' show canUseWorkspaceSensitiveAction;

const _profileChannel = MethodChannel('miao/profile_popover');
bool _nativeProfileOpen = false;

void closeMiaoProfileMenu() {
  if (_nativeProfileOpen) unawaited(_sendProfile('close'));
}

Future<void> _sendProfile(String method, [Map<String, Object?>? data]) async {
  try {
    await _profileChannel.invokeMethod<void>(method, data);
  } on MissingPluginException {
    return;
  } on PlatformException {
    return;
  }
}

String _profileName(String name) =>
    RegExp(r'^[+0-9 ()-]+$').hasMatch(name) ? '' : name.trim();

String _unavailableText(BuildContext context) {
  final zh = Localizations.localeOf(context).languageCode == 'zh';
  if (miaoAccount.failed) return zh ? '加载失败' : 'Could not load';
  if (miaoAccount.busy) return zh ? '加载中…' : 'Loading…';
  return zh ? '未知' : 'Unknown';
}

({String name, String membership, String status, String online,
  String logout, String edit, bool vip}) _profileText(
    BuildContext context, String name, AccountMembership membership,
    int? onlineCount, String unavailableText) {
  final locale = Localizations.localeOf(context);
  final zh = locale.languageCode == 'zh';
  final traditional = locale.scriptCode == 'Hant' ||
      ['TW', 'HK', 'MO'].contains(locale.countryCode);
  String label(String en, String cn, String tw) => !zh
      ? en
      : traditional
          ? tw
          : cn;
  final date = membership.expiresAt?.toLocal();
  final dateText = date == null
      ? unavailableText
      : '${MaterialLocalizations.of(context).formatShortDate(date)}  '
          '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(date), alwaysUse24HourFormat: true)}';
  final status = switch (membership.state) {
    MembershipState.permanent => label('Permanent', '永久', '永久'),
    MembershipState.active => dateText,
    MembershipState.expired =>
      '${label('Expired', '已过期', '已過期')} · $dateText',
    MembershipState.unknown => unavailableText,
  };
  return (
    name: name.isEmpty ? label('Member', '会员', '會員') : name,
    membership: label('Membership', '会员有效期', '會員有效期'),
    status: status,
    online: '${label('Online devices (excluding this device)', '在线设备（不含本机）', '線上裝置（不含本機）')}  ${onlineCount ?? unavailableText}',
    logout: label('Log out', '退出登录', '退出登入'),
    edit: label('Edit photo', '编辑头像', '編輯頭像'),
    vip: membership.state == MembershipState.active ||
        membership.state == MembershipState.permanent,
  );
}

/// Opens the account menu anchored to the toolbar avatar.
Future<void> showMiaoProfileMenu(BuildContext anchor,
    {VoidCallback? onLogout}) async {
  if (!anchor.mounted || (isMacOS && bind.isDisableAccount())) return;
  final user = gFFI.userModel;
  final owner = user.userName.value;
  if (owner.isEmpty) return;
  final generation = miaoAccount.generation;
  final box = anchor.findRenderObject() as RenderBox?;
  if (box == null || !box.attached) return;
  if (isMacOS && miaoAccount.signedIn) {
    if (_nativeProfileOpen || owner != miaoAccount.inboxOwner) return;
    bool current() => anchor.mounted && user.userName.value == owner &&
        miaoAccount.generation == generation && !bind.isDisableAccount();
    if (!current()) return;
    final serverId = gFFI.serverModel.serverId;
    Map<String, Object?> data() {
      final directory = miaoAccount.directoryFor(owner);
      final available = miaoAccount.failed ? null : directory;
      final local = serverId.text;
      final count = available?.knowsCurrentDevice(local) == true
          ? available!.onlineDevices(owner, local).length
          : null;
      final text = _profileText(anchor, _profileName(user.displayNameOrUserName),
          available?.membership ?? AccountMembership.unknown, count,
          _unavailableText(anchor));
      return {
        'name': text.name,
        'membership': text.membership,
        'status': text.status,
        'online': text.online,
        'vip': text.vip,
        'logout': text.logout,
        'edit': text.edit,
        'avatar': directory?.avatar,
      };
    }

    void update() {
      if (current()) {
        unawaited(_sendProfile('update', data()));
      } else {
        closeMiaoProfileMenu();
      }
    }

    final point = box.localToGlobal(Offset(box.size.width / 2, box.size.height));
    final changes = everAll([user.userName, user.displayName], (_) => update());
    miaoAccount.addListener(update);
    serverId.addListener(update);
    _nativeProfileOpen = true;
    String? action;
    try {
      final result = _profileChannel.invokeMethod<String>('show', {
        ...data(),
        'x': point.dx,
        'y': point.dy + 4,
      });
      unawaited(user.refreshCurrentUser());
      action = await result;
    } on MissingPluginException {
      action = 'unavailable';
    } on PlatformException {
      action = 'unavailable';
    } finally {
      _nativeProfileOpen = false;
      changes.dispose();
      miaoAccount.removeListener(update);
      serverId.removeListener(update);
    }
    if (!current()) return;
    if (action != 'unavailable') {
      if (action != 'edit' && action != 'logout') return;
      final allowed = await canUseWorkspaceSensitiveAction();
      if (!current()) return;
      if (!allowed) {
        showToast(translate('Operation failed'));
        return;
      }
      if (action == 'edit') {
        editMemberAvatar(anchor, generation: generation,
            original: miaoAccount.directoryFor(owner)?.avatar);
      } else {
        (onLogout ?? logOutConfirmDialog)();
      }
      return;
    }
  }
  if (!box.attached) return;
  final overlay = Overlay.of(anchor).context.findRenderObject() as RenderBox;
  final point = box.localToGlobal(Offset(box.size.width / 2, box.size.height),
      ancestor: overlay);
  showDialog<void>(
    context: anchor,
    barrierColor: Colors.transparent,
    builder: (dialog) => LayoutBuilder(builder: (context, constraints) {
      final width = isMacOS ? 240.0 : 288.0;
      final left = (point.dx - (isMacOS ? 192 : 220)).clamp(
          8.0, (constraints.maxWidth - width - 8).clamp(8.0, double.infinity));
      final top = (point.dy + 4)
          .clamp(0.0, (constraints.maxHeight - 80).clamp(0.0, double.infinity));
      return Stack(children: [
        Positioned(
            left: left,
            top: top,
            child: Material(
              color: Colors.transparent,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    maxHeight: constraints.maxHeight - top,
                    maxWidth: (constraints.maxWidth - left)
                        .clamp(0.0, double.infinity)),
                child: SingleChildScrollView(
                    child: ListenableBuilder(
                  listenable: Listenable.merge(
                      [miaoAccount, gFFI.serverModel.serverId]),
                  builder: (_, __) => Obx(() {
                    if (user.userName.value != owner ||
                        generation != miaoAccount.generation) {
                      final route = ModalRoute.of(dialog);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (route?.isCurrent == true && dialog.mounted) {
                          Navigator.of(dialog).pop();
                        }
                      });
                      return const SizedBox.shrink();
                    }
                    final directory = miaoAccount.failed
                        ? null
                        : miaoAccount.directoryFor(owner);
                    final local = gFFI.serverModel.serverId.text;
                    final devices = directory?.knowsCurrentDevice(local) == true
                        ? directory!.onlineDevices(owner, local)
                        : null;
                    return MiaoProfileMenu(
                      arrowX: point.dx - left,
                      name: _profileName(user.displayNameOrUserName),
                      avatar:
                          bind.mainResolveAvatarUrl(avatar: user.avatar.value),
                      membership:
                          directory?.membership ?? AccountMembership.unknown,
                      onlineCount: devices?.length,
                      unavailableText: _unavailableText(context),
                      onLogout: () {
                        Navigator.of(dialog).pop();
                        (onLogout ?? logOutConfirmDialog)();
                      },
                    );
                  }),
                )),
              ),
            )),
      ]);
    }),
  );
  if (miaoAccount.signedIn && !isMacOS) user.refreshCurrentUser();
}

/// Contents of the account popover. The host positions it below the avatar.
class MiaoProfileMenu extends StatelessWidget {
  const MiaoProfileMenu({
    super.key,
    this.arrowX = 220,
    required this.name,
    required this.avatar,
    required this.membership,
    required this.onlineCount,
    required this.unavailableText,
    required this.onLogout,
  });

  final double arrowX;
  final String name;
  final String avatar;
  final AccountMembership membership;
  final int? onlineCount;
  final String unavailableText;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    final trimmedName = name.trim();
    final text = _profileText(context, trimmedName, membership, onlineCount,
        unavailableText);
    final fallback = CircleAvatar(
      radius: 31,
      backgroundColor: const Color(0xffd0e7ff),
      child: trimmedName.isEmpty
          ? const Icon(Icons.person_rounded, color: Color(0xff2864b8), size: 34)
          : Text(trimmedName.characters.first,
              style: const TextStyle(
                  color: Color(0xff2864b8),
                  fontSize: 24,
                  fontWeight: FontWeight.w600)),
    );
    return SizedBox(
      width: isMacOS ? 240 : 288,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Align(
          alignment: Alignment(
              ((arrowX - (isMacOS ? 120 : 144)) / (isMacOS ? 110 : 134))
                  .clamp(-1.0, 1.0),
              0),
          child:
              CustomPaint(size: const Size(20, 10), painter: _ArrowPainter()),
        ),
        Container(
          padding: isMacOS
              ? const EdgeInsets.fromLTRB(12, 8, 12, 12)
              : const EdgeInsets.fromLTRB(16, 14, 16, 16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(isMacOS ? 14 : 20),
            border: Border.all(color: const Color(0xffdfe3e8)),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x24000000),
                  blurRadius: 22,
                  offset: Offset(0, 8))
            ],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                width: 32,
                height: 28,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  tooltip: text.logout,
                  onPressed: onLogout,
                  icon: const Icon(Icons.logout_rounded,
                      size: 18, color: Color(0xff667085)),
                ),
              ),
            ),
            MemberAvatar(
                size: 62,
                editable: true,
                fallback: buildAvatarWidget(
                        avatar: avatar, size: 62, fallback: fallback) ??
                    fallback),
            const SizedBox(height: 10),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Flexible(
                  child: Text(text.name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w600))),
              if (text.vip) ...[
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                      color: const Color(0xfffff2d5),
                      borderRadius: BorderRadius.circular(6)),
                  child: const Text('VIP',
                      style: TextStyle(
                          color: Color(0xff946200),
                          fontSize: 12,
                          fontWeight: FontWeight.w600)),
                ),
              ],
            ]),
            SizedBox(height: isMacOS ? 10 : 16),
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(isMacOS ? 10 : 14),
              decoration: BoxDecoration(
                  color: const Color(0xfffff7e6),
                  border: Border.all(color: const Color(0xfff1d7a1)),
                  borderRadius: BorderRadius.circular(12)),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(text.membership,
                        style: const TextStyle(
                            color: Color(0xff71572c),
                            fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text(text.status,
                        style: const TextStyle(
                            color: Color(0xff71572c), fontSize: 13)),
                  ]),
            ),
            SizedBox(height: isMacOS ? 10 : 14),
            Text(text.online,
                style: const TextStyle(color: Color(0xff667085), fontSize: 12)),
          ]),
        ),
      ]),
    );
  }
}

class _ArrowPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height)
      ..lineTo(size.width / 2, 0)
      ..lineTo(size.width, size.height);
    canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xffdfe3e8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1);
    canvas.drawPath(path, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
