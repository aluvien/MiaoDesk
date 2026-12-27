part of 'desktop_setting_page.dart';

const _verificationMethods = {
  kUseTemporaryPassword: 'Use a temporary code only',
  kUsePermanentPassword: 'Use a custom code only',
  kUseBothPasswords: 'Temporary or custom code',
};

String desktopVerificationLabel(String approval, String method) {
  if (approval == 'click') return 'Accept via click';
  if (approval == 'password') {
    return _verificationMethods[method] ?? _verificationMethods[kUseBothPasswords]!;
  }
  return switch (method) {
    kUseTemporaryPassword => 'Temporary code or approval',
    kUsePermanentPassword => 'Custom code or approval',
    _ => 'Either code or approval',
  };
}

Future<bool> _canEditVerification() async {
  if (!DesktopSettingPage.tabKeys.contains(SettingsTabKey.safety) ||
      bind.isDisableSettings()) return false;
  if (!await canBeBlocked()) return true;
  // The settings engine does not run ConnectionPage's status timer.
  final status = jsonDecode(await bind.mainGetConnectStatus());
  return status['video_conn_count'] == 0;
}

void _withVerificationAccess(
    BuildContext context, bool unlocked, Future<void> Function() action) async {
  Future<void> run() async {
    if (!context.mounted) return;
    try {
      if (await _canEditVerification()) {
        if (context.mounted) await action();
      } else {
        showToast(translate('Operation failed'));
      }
    } catch (_) {
      showToast(translate('Operation failed'));
    }
  }

  if (unlocked || !MacSettingsWindow.installed) {
    await run();
  } else {
    _unlockSettings(run);
  }
}

bool _needsCustomCodeForApproval(String mode) =>
    mode == 'password' &&
    bind.mainGetOptionSync(key: kOptionVerificationMethod) ==
        kUsePermanentPassword;

Future<bool> _prepareVerificationMethod(BuildContext context, String method) async {
  if (isOptionFixed(kOptionVerificationMethod)) return false;
  return method == kUseTemporaryPassword || await _ensureCustomCode(context);
}

Future<bool> _ensureCustomCode(BuildContext context) async {
  if (await bind.mainGetCommon(key: 'permanent-password-set') == 'true') {
    return true;
  }
  if (!context.mounted) return false;
  if (isChangePermanentPasswordDisabled()) {
    showToast(translate('Not available'));
    return false;
  }
  return _showVerificationCode(context, activating: true);
}

bool _editingVerificationCode = false;

Future<bool> _showVerificationCode(BuildContext context,
    {bool activating = false}) async {
  // A duplicate must not run its own activation callback after another edit.
  if (_editingVerificationCode) return false;
  _editingVerificationCode = true;
  try {
    return await _openVerificationCode(context, activating: activating);
  } finally {
    _editingVerificationCode = false;
  }
}

Future<bool> _openVerificationCode(BuildContext context,
    {required bool activating}) async {
  if (isChangePermanentPasswordDisabled()) return false;
  final local =
      await bind.mainGetCommon(key: 'local-permanent-password-set') == 'true';
  final preset = !local &&
      await bind.mainGetCommon(key: 'permanent-password-set') == 'true';
  if (!context.mounted) return false;
  final approval = bind.mainGetOptionSync(key: kOptionApproveMode);
  final method = bind.mainGetOptionSync(key: kOptionVerificationMethod);
  final inactive =
      !activating && (approval == 'click' || method == kUseTemporaryPassword);
  final saved = await showDialog<bool>(
      context: context,
      barrierColor: const Color(0x33000000),
      builder: (_) => CustomVerificationCodeDialog(
          maxLength: bind.mainMaxEncryptLen(),
          localPasswordSet: local,
          presetPassword: preset,
          customCodeRequired:
              approval != 'click' && method == kUsePermanentPassword,
          inactiveMethod:
              inactive ? desktopVerificationLabel(approval, method) : null,
          save: (code) async {
            if (isChangePermanentPasswordDisabled() ||
                !await _canEditVerification()) return false;
            return bind.mainSetPermanentPasswordWithResult(password: code);
          }));
  return saved == true;
}

void editDesktopVerificationCode(BuildContext context,
    {bool unlocked = false, VoidCallback? onSaved}) {
  _withVerificationAccess(context, unlocked, () async {
    if (await _showVerificationCode(context, activating: onSaved != null)) {
      onSaved?.call();
    }
  });
}

class DesktopVerificationMenu extends StatelessWidget {
  const DesktopVerificationMenu({
    super.key,
    required this.child,
    this.unlocked = false,
    this.enabled = true,
    this.onAdvanced,
  });

  final Widget child;
  final bool unlocked, enabled;
  final VoidCallback? onAdvanced;

  @override
  Widget build(BuildContext context) {
    final approval = bind.mainGetOptionSync(key: kOptionApproveMode);
    final method = bind.mainGetOptionSync(key: kOptionVerificationMethod);
    final approvals = {
      'password': 'Accept sessions via password',
      'click': isMacOS || isWindows
          ? 'Accept via click'
          : 'Accept sessions via click',
      defaultOptionApproveMode as String: 'Accept sessions via both',
    };
    final canApprove = !isOptionFixed(kOptionApproveMode);
    final methodFixed = isOptionFixed(kOptionVerificationMethod);
    final canSelect = approval != 'click' && !methodFixed;
    final canEdit = !isChangePermanentPasswordDisabled();
    PopupMenuItem<String> item(String value, String label,
            {bool selected = false, bool active = true}) =>
        PopupMenuItem<String>(
            value: value,
            height: 30,
            enabled: active,
            child: Row(children: [
              SizedBox(
                  width: 20,
                  child: selected
                      ? Icon(Icons.check,
                          size: 15, color: active ? macBlue : Colors.black38)
                      : null),
              Flexible(
                  child: macLabel(label,
                      size: 13,
                      color: active ? Colors.black87 : Colors.black38)),
              if (!active) ...[
                const SizedBox(width: 6),
                desktopReadOnlyLock(
                    reason: _verificationMethods.containsKey(value) && !methodFixed
                        ? 'Accept via click'
                        : 'Settings'),
              ],
            ]));
    return PopupMenuButton<String>(
        enabled: enabled,
        tooltip: translate('Verification method'),
        offset: onAdvanced == null ? Offset.zero : const Offset(1, 0),
        color: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        itemBuilder: (_) => [
              for (final entry in approvals.entries)
                item(entry.key, entry.value,
                    active: canApprove,
                    selected: entry.key ==
                        (approvals.containsKey(approval)
                            ? approval
                            : defaultOptionApproveMode)),
              const PopupMenuDivider(height: 8),
              for (final entry in _verificationMethods.entries)
                item(entry.key, entry.value,
                    active: canSelect,
                    selected: entry.key ==
                        (_verificationMethods.containsKey(method)
                            ? method
                            : kUseBothPasswords)),
              if (canEdit || onAdvanced != null)
                const PopupMenuDivider(height: 8),
              if (canEdit) item('edit', 'Set custom verification code'),
              if (onAdvanced != null) item('advanced', 'Advanced settings'),
            ],
        onSelected: (value) {
          if (value == 'advanced') return onAdvanced?.call();
          if (value == 'edit') {
            return editDesktopVerificationCode(context, unlocked: unlocked);
          }
          _withVerificationAccess(context, unlocked, () async {
            final model = gFFI.serverModel;
            if (approvals.containsKey(value)) {
              if (!canApprove ||
                  (_needsCustomCodeForApproval(value) &&
                      !await _ensureCustomCode(context))) return;
              await model.setApproveMode(value);
            } else {
              if (!canSelect ||
                  !await _prepareVerificationMethod(context, value)) return;
              await model.setVerificationMethod(value);
            }
            await model.updatePasswordModel();
          });
        },
        child: child);
  }
}
