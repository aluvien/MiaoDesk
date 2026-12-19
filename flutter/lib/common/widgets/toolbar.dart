import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/shared_state.dart';
import 'package:flutter_hbb/common/widgets/dialog.dart';
import 'package:flutter_hbb/common/widgets/login.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/widgets/remote_toolbar.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/shortcut_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

// The edit icon can also trigger its parent action. Only suppress that
// action in the session that owns the editor.
final _editingOsPassword = Expando<bool>();
const String kPeerOptionAllowWaylandKeyboard = 'allow-wayland-keyboard';
const String kWaylandKeyboardIssueUrl =
    'https://github.com/rustdesk/rustdesk/issues/14586';
final Set<String> _waylandKeyboardPromptSuppressedConnectionIds = <String>{};

Future<bool> openWaylandKeyboardIssueUrl() {
  return launchUrl(
    Uri.parse(kWaylandKeyboardIssueUrl),
    mode: LaunchMode.externalApplication,
  );
}

bool isWaylandKeyboardPromptSuppressedForConnection(String connectionId) {
  return _waylandKeyboardPromptSuppressedConnectionIds.contains(connectionId);
}

void setWaylandKeyboardPromptSuppressedForConnection(
    String connectionId, bool suppressed) {
  if (suppressed) {
    _waylandKeyboardPromptSuppressedConnectionIds.add(connectionId);
  } else {
    _waylandKeyboardPromptSuppressedConnectionIds.remove(connectionId);
  }
}

void clearWaylandKeyboardPromptSuppressedForConnection(String connectionId) {
  _waylandKeyboardPromptSuppressedConnectionIds.remove(connectionId);
}

bool shouldShowWaylandKeyboardPrompt({
  required String connectionId,
  required bool isWaylandPeer,
  required bool allowWaylandKeyboardRemembered,
}) {
  return isWaylandPeer &&
      !allowWaylandKeyboardRemembered &&
      !isWaylandKeyboardPromptSuppressedForConnection(connectionId);
}

Widget waylandKeyboardScopeChip(BuildContext context, String text) {
  final colorScheme = Theme.of(context).colorScheme;
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: colorScheme.primary.withOpacity(0.35)),
    ),
    child: Text(
      text,
      style: Theme.of(
        context,
      ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
    ),
  );
}

bool _isWindowsMode1PrivacyImpl(String privacyModeImpl) {
  return privacyModeImpl == kPrivacyModeImplMag ||
      privacyModeImpl == kPrivacyModeImplExcludeFromCapture;
}

(int, int) sessionDisplayResolution(Display display) => (
      (display.width / display.scale).round(),
      (display.height / display.scale).round(),
    );

bool sessionHasAlternateResolution(PeerInfo pi) {
  final display = pi.tryGetDisplayIfNotAllDisplay();
  if (display == null) return false;
  final current = sessionDisplayResolution(display);
  return pi.currentResolutions?.any((r) => (r.width, r.height) != current) ??
      false;
}

String sessionMonitorLabel(PeerInfo pi, int index) {
  final display = pi.displays[index];
  final name = display.name.trim();
  // Quartz and DXGI may report a native handle instead of a monitor model.
  final deviceId = (pi.platform == kPeerPlatformMacOS &&
          RegExp(r'^[0-9]+$').hasMatch(name)) ||
      (pi.platform == kPeerPlatformWindows &&
          RegExp(r'^\\\\\.\\DISPLAY[0-9]+$', caseSensitive: false).hasMatch(name));
  final (width, height) = sessionDisplayResolution(display);
  final detail = name.isEmpty || deviceId ? '$width×$height' : name;
  return "${translate('Display screen')} ${index + 1} ($detail)";
}

// macOS privacy mode blacks out all online displays. Windows Mode 1 also
// covers every local monitor with privacy overlay windows, so remote display
// switching does not weaken local privacy protection.
//
// Keep this separate from the capture backend capability. The legacy Windows
// magnifier capturer is not reliable for multi-monitor capture; WebRTC's
// screen_capturer_win_magnifier also disables it when SM_CMONITORS != 1:
// https://webrtc.googlesource.com/src/+/1845922d5a1bf9c27deeffb4a8c8daea124434c1/modules/desktop_capture/win/screen_capturer_win_magnifier.cc
bool allowDisplaySwitchInPrivacyMode(PeerInfo pi, String privacyModeImpl) {
  return pi.platform == kPeerPlatformMacOS ||
      (pi.platform == kPeerPlatformWindows &&
          _isWindowsMode1PrivacyImpl(privacyModeImpl) &&
          versionCmp(pi.version, '1.4.8') >= 0);
}

/// Action IDs that `toolbarControls` is the sole registrar for. Wiped on
/// every call so stale closures don't outlive the menu entry that owned
/// them. Actions registered by `registerSessionShortcutActions` MUST NOT
/// appear here. `kShortcutActionToggleRecording` is platform-conditional
/// and handled separately in the unregister pass below.
const _kToolbarOwnedActionIds = <String>[
  kShortcutActionOpenFileTransfer,
  kShortcutActionSendCtrlAltDel,
  kShortcutActionRestartRemote,
  kShortcutActionInsertLock,
  kShortcutActionToggleBlockInput,
  kShortcutActionSwitchSides,
  kShortcutActionRefresh,
  kShortcutActionScreenshot,
  kShortcutActionResetCanvas,
  kShortcutActionSendClipboardKeystrokes,
];

const _kToolbarViewStyleActionIds = <String>[
  kShortcutActionViewModeOriginal,
  kShortcutActionViewModeAdaptive,
  kShortcutActionViewModeCustom,
];

const _kToolbarImageQualityActionIds = <String>[
  kShortcutActionImageQualityBest,
  kShortcutActionImageQualityBalanced,
  kShortcutActionImageQualityLow,
];

const _kToolbarCodecActionIds = <String>[
  kShortcutActionCodecAuto,
  kShortcutActionCodecVp8,
  kShortcutActionCodecVp9,
  kShortcutActionCodecAv1,
  kShortcutActionCodecH264,
  kShortcutActionCodecH265,
];

const _kToolbarCursorActionIds = <String>[
  kShortcutActionToggleShowRemoteCursor,
  kShortcutActionToggleFollowRemoteCursor,
  kShortcutActionToggleFollowRemoteWindow,
  kShortcutActionToggleZoomCursor,
];

const _kToolbarDisplayToggleActionIds = <String>[
  kShortcutActionToggleQualityMonitor,
  kShortcutActionToggleMute,
  kShortcutActionToggleEnableFileCopyPaste,
  kShortcutActionToggleDisableClipboard,
  kShortcutActionToggleLockAfterSessionEnd,
  kShortcutActionToggleTrueColor,
];

const _kToolbarKeyboardToggleActionIds = <String>[
  kShortcutActionToggleSwapCtrlCmd,
  kShortcutActionToggleSwapLeftRightMouse,
];

class TTextMenu {
  final Widget child;
  final VoidCallback? onPressed;
  Widget? trailingIcon;
  bool divider;
  final String? actionId;
  TTextMenu(
      {required this.child,
      required this.onPressed,
      this.trailingIcon,
      this.divider = false,
      this.actionId});

  Widget getChild() {
    if (trailingIcon != null) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          child,
          trailingIcon!,
        ],
      );
    } else {
      return child;
    }
  }
}

class TRadioMenu<T> {
  final Widget child;
  final T value;
  final T groupValue;
  final ValueChanged<T?>? onChanged;
  final String? actionId;

  TRadioMenu(
      {required this.child,
      required this.value,
      required this.groupValue,
      required this.onChanged,
      this.actionId});
}

class TToggleMenu {
  final Widget child;
  final bool value;
  final ValueChanged<bool?>? onChanged;
  final String? actionId;
  TToggleMenu(
      {required this.child,
      required this.value,
      required this.onChanged,
      this.actionId});
}

/// Register each tagged entry's `onChanged` with the session [ShortcutModel].
/// Passthrough — returns [menus] so a caller can wrap `return [...]` directly.
List<TToggleMenu> _registerToggleMenuShortcuts(
  FFI ffi,
  List<TToggleMenu> menus, {
  List<String> ownedActionIds = const [],
}) {
  for (final actionId in ownedActionIds) {
    ffi.shortcutModel.unregister(actionId);
  }
  for (final menu in menus) {
    final actionId = menu.actionId;
    // These two shortcuts read live session state on every key press.
    // The menu only needs their IDs to display the bindings.
    if (actionId == null ||
        actionId == kShortcutActionToggleReverseMouseWheel ||
        actionId == kShortcutActionToggleRelativeMouseMode) continue;
    final onChanged = menu.onChanged;
    if (onChanged == null) {
      ffi.shortcutModel.unregister(actionId);
    } else {
      final value = menu.value;
      ffi.shortcutModel.register(actionId, () => onChanged(!value));
    }
  }
  return menus;
}

/// Radio variant of [_registerToggleMenuShortcuts].
List<TRadioMenu<T>> _registerRadioMenuShortcuts<T>(
  FFI ffi,
  List<TRadioMenu<T>> menus, {
  List<String> ownedActionIds = const [],
}) {
  for (final actionId in ownedActionIds) {
    ffi.shortcutModel.unregister(actionId);
  }
  for (final menu in menus) {
    final actionId = menu.actionId;
    if (actionId == null) continue;
    final onChanged = menu.onChanged;
    if (onChanged == null) {
      ffi.shortcutModel.unregister(actionId);
    } else {
      final value = menu.value;
      ffi.shortcutModel.register(actionId, () => onChanged(value));
    }
  }
  return menus;
}

handleOsPasswordEditIcon(
    SessionID sessionId, OverlayDialogManager dialogManager) {
  _editingOsPassword[dialogManager] = true;
  showSetOSPassword(sessionId, false, dialogManager, null,
      () => _editingOsPassword[dialogManager] = null);
}

handleOsPasswordAction(SessionID sessionId, OverlayDialogManager dialogManager,
    bool Function() canType) async {
  if (!canType()) return;
  if (_editingOsPassword[dialogManager] == true) {
    _editingOsPassword[dialogManager] = null;
    return;
  }
  final password =
      await bind.sessionGetOption(sessionId: sessionId, arg: 'os-password') ??
          '';
  if (!canType()) return;
  if (password.isEmpty) {
    showSetOSPassword(sessionId, true, dialogManager, password, null,
        canLogin: canType);
  } else {
    bind.sessionInputOsPassword(sessionId: sessionId, value: password);
  }
}

void showWaylandKeyboardInputWarningDialog(
    {required String id,
    required String connectionId,
    required FFI ffi,
    bool Function()? canEnable,
    required Future<void> Function() onEnable}) {
  bool remember = false;
  bool consentInProgress = false;
  bool dialogClosed = false;

  final dialogFuture = ffi.dialogManager.show((setState, close, context) {
    void safeSetState(VoidCallback fn) {
      if (dialogClosed) {
        return;
      }
      try {
        setState(fn);
      } catch (e) {
        debugPrint('Ignore setState after dialog disposal: $e');
      }
    }

    void closeDialog() {
      if (dialogClosed) {
        return;
      }
      dialogClosed = true;
      close();
    }

    Future<void> enableAndContinue() async {
      if (consentInProgress || dialogClosed) {
        return;
      }
      if (canEnable != null && !canEnable()) {
        closeDialog();
        return;
      }
      consentInProgress = true;
      safeSetState(() {});
      try {
        await onEnable();
      } catch (e, st) {
        debugPrint('Failed to enable Wayland keyboard input consent: $e');
        debugPrintStack(stackTrace: st);
        consentInProgress = false;
        safeSetState(() {});
        return;
      }

      ffi.inputModel.keyboardInputAllowed = true;
      var rememberPersisted = true;
      if (remember) {
        try {
          await bind.mainSetPeerOption(
              id: id,
              key: kPeerOptionAllowWaylandKeyboard,
              value: bool2option(kPeerOptionAllowWaylandKeyboard, true));
        } catch (e) {
          rememberPersisted = false;
          debugPrint('Failed to persist Wayland keyboard input consent: $e');
        }
      }
      // Always suppress prompt for current connection after explicit consent.
      setWaylandKeyboardPromptSuppressedForConnection(connectionId, true);
      closeDialog();
      if (remember && !rememberPersisted) {
        // It's a rare edge case that persisting the user's choice fails.
        // Failed to persist the user's choice, but still allow keyboard input for current session.
        showToast(translate('Failed'));
      }
    }

    void cancel() {
      if (consentInProgress) {
        return;
      }
      closeDialog();
    }

    return CustomAlertDialog(
      title: null,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          msgboxContent(
            '',
            'wayland-keyboard-input-disabled-tip',
            'wayland-keyboard-input-consent-tip',
          ),
          SizedBox(height: isMobile ? 2 : 6),
          if (isMobile) ...[
            Text(
              translate('wayland-keyboard-input-applies-to-tip'),
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ).marginOnly(bottom: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                waylandKeyboardScopeChip(
                    context, translate('Send clipboard keystrokes')),
                waylandKeyboardScopeChip(
                    context, translate('wayland-soft-keyboard-input-label')),
              ],
            ).marginOnly(bottom: 10),
          ],
          TextButton(
            onPressed: consentInProgress
                ? null
                : () async {
                    try {
                      final opened = await openWaylandKeyboardIssueUrl();
                      if (!opened) {
                        // Opening this optional help link almost never fails in
                        // normal desktop environments. Keep the result handled
                        // for review hygiene, but avoid a low-value user toast.
                        debugPrint('Failed to open Wayland keyboard issue URL');
                      }
                    } catch (e) {
                      debugPrint(
                          'Failed to open Wayland keyboard issue URL: $e');
                    }
                  },
            style: TextButton.styleFrom(
              foregroundColor: Colors.blue,
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              translate('Why this happens'),
              style: const TextStyle(decoration: TextDecoration.underline),
            ),
          ).marginOnly(bottom: 6),
          CheckboxListTile(
            value: remember,
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(translate('remember-wayland-keyboard-choice-tip')),
            onChanged: consentInProgress
                ? null
                : (v) {
                    safeSetState(() => remember = v == true);
                  },
          ),
        ],
      ),
      actions: [
        dialogButton(
          'Cancel',
          onPressed: consentInProgress ? null : cancel,
          isOutline: true,
        ),
        dialogButton(
          'OK',
          onPressed:
              consentInProgress ? null : () => unawaited(enableAndContinue()),
        ),
      ],
      onCancel: consentInProgress ? null : cancel,
      onSubmit: consentInProgress ? null : () => unawaited(enableAndContinue()),
    );
  }, clickMaskDismiss: false, backDismiss: false);
  unawaited(dialogFuture.whenComplete(() => dialogClosed = true));
}

List<TTextMenu> toolbarControls(BuildContext context, String id, FFI ffi) {
  final ffiModel = ffi.ffiModel;
  final pi = ffiModel.pi;
  final perms = ffiModel.permissions;
  final sessionId = ffi.sessionId;
  final isDefaultConn = ffi.connType == ConnType.defaultConn;
  final isWaylandPeer = pi.platform == kPeerPlatformLinux && pi.isWayland;

  // Wipe stale registrations from previous menu builds before re-registering
  // below; runs unconditionally so mid-session enable works without reconnect.
  for (final actionId in _kToolbarOwnedActionIds) {
    ffi.shortcutModel.unregister(actionId);
  }
  // toggle_recording is mobile-only here; desktop's registration is owned by
  // `registerSessionShortcutActions` and must not be touched.
  if (!(isDesktop || isWeb)) {
    ffi.shortcutModel.unregister(kShortcutActionToggleRecording);
  }

  List<TTextMenu> v = [];
  // elevation
  if (isDefaultConn &&
      perms['keyboard'] != false &&
      ffi.elevationModel.showRequestMenu) {
    v.add(
      TTextMenu(
          child: Text(translate('Request Elevation')),
          onPressed: () =>
              showRequestElevationDialog(sessionId, ffi.dialogManager)),
    );
  }
  bool canType() => !ffi.closed && ffiModel.keyboard && !ffiModel.viewOnly;
  // osPassword
  if (isDefaultConn &&
      (ffiModel.keyboard || stateGlobal.usesSessionHeader) &&
      bind.mainGetBuildinOption(key: kOptionHideToolbarOsPassword) != 'Y') {
    v.add(
      TTextMenu(
        child: canType()
            ? Text(translate('OS Password'))
            : Tooltip(
                message: translate(ffiModel.viewOnly
                    ? 'Session is view only'
                    : 'Not available'),
                child: Text(translate('OS Password'))),
        // A nested IconButton leaves the desktop menu over the editor.
        trailingIcon: !canType() ? null : stateGlobal.usesSessionHeader
            ? SizedBox.square(
                dimension: 26,
                child: Tooltip(
                  message: translate('Edit'),
                  child: MenuItemButton(
                    style: const ButtonStyle(
                      padding: WidgetStatePropertyAll(EdgeInsets.zero),
                      alignment: Alignment.center,
                    ),
                    onPressed: () =>
                        handleOsPasswordEditIcon(sessionId, ffi.dialogManager),
                    child: const Icon(Icons.edit, size: 16),
                  ),
                ),
              )
            : Transform.scale(
                scale: (isDesktop || isWebDesktop) ? 0.8 : 1,
                child: IconButton(
                  onPressed: () {
                    if (isMobile && Navigator.canPop(context)) {
                      Navigator.pop(context);
                    }
                    handleOsPasswordEditIcon(sessionId, ffi.dialogManager);
                  },
                  icon: Icon(Icons.edit, color: isMobile ? MyTheme.accent : null),
                ),
              ),
        onPressed: canType()
            ? () => handleOsPasswordAction(sessionId, ffi.dialogManager, canType)
            : null,
      ),
    );
  }
  // paste
  if (isDefaultConn &&
      pi.platform != kPeerPlatformAndroid &&
      (ffiModel.keyboard || stateGlobal.usesSessionHeader) &&
      bind.mainGetBuildinOption(key: kOptionHideToolbarSendClipboardKeystrokes) !=
          'Y') {
    Future<void> paste() async {
      if (!canType()) return;
      Future<void> sendClipboardKeystrokes() async {
        if (!canType()) return;
        ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
        if (canType() && data != null && data.text != null) {
          bind.sessionInputString(
              sessionId: sessionId, value: data.text ?? "");
        }
      }

      final allowWaylandKeyboard =
          mainGetPeerBoolOptionSync(id, kPeerOptionAllowWaylandKeyboard);
      if (shouldShowWaylandKeyboardPrompt(
        connectionId: sessionId.toString(),
        isWaylandPeer: isWaylandPeer,
        allowWaylandKeyboardRemembered: allowWaylandKeyboard,
      )) {
        ffi.inputModel.keyboardInputAllowed = false;
        showWaylandKeyboardInputWarningDialog(
          id: id,
          connectionId: sessionId.toString(),
          ffi: ffi,
          onEnable: sendClipboardKeystrokes,
        );
        return;
      }
      await sendClipboardKeystrokes();
    }

    v.add(TTextMenu(
        child: Text(translate('Send clipboard keystrokes')),
        onPressed: canType() ? paste : null,
        actionId: kShortcutActionSendClipboardKeystrokes));
  }
  if (isDefaultConn &&
      isWaylandPeer &&
      (mainGetPeerBoolOptionSync(id, kPeerOptionAllowWaylandKeyboard) ||
          isWaylandKeyboardPromptSuppressedForConnection(
              sessionId.toString()))) {
    v.add(TTextMenu(
        child: Text(translate('wayland-keyboard-input-reset-choice-tip')),
        onPressed: () async {
          var persistedCleared = false;
          try {
            await bind.mainSetPeerOption(
                id: id,
                key: kPeerOptionAllowWaylandKeyboard,
                value: bool2option(kPeerOptionAllowWaylandKeyboard, false));
            persistedCleared = true;
          } catch (e) {
            debugPrint(
                'Failed to clear persisted Wayland keyboard permission: $e');
          } finally {
            clearWaylandKeyboardPromptSuppressedForConnection(
                sessionId.toString());
            ffi.inputModel.keyboardInputAllowed = false;
            if (isMobile) {
              await ffi.invokeMethod("enable_soft_keyboard", false);
            }
          }
          showToast(translate(persistedCleared ? 'Successful' : 'Failed'));
        }));
  }
  // reset canvas
  if (isDefaultConn && isMobile) {
    v.add(TTextMenu(
        child: Text(translate('Reset canvas')),
        onPressed: () => ffi.cursorModel.reset(),
        actionId: kShortcutActionResetCanvas));
  }

  // https://github.com/rustdesk/rustdesk/pull/9731
  // Does not work for connection established by "accept".
  connectWithToken(
      {bool isFileTransfer = false,
      bool isViewCamera = false,
      bool isTcpTunneling = false,
      bool isTerminal = false}) {
    final connToken = bind.sessionGetConnToken(sessionId: ffi.sessionId);
    connect(context, id,
        loginMethod: bind.sessionGetCommonSync(
                sessionId: ffi.sessionId, key: 'login_method', param: '') ??
            '',
        isFileTransfer: isFileTransfer,
        isViewCamera: isViewCamera,
        isTerminal: isTerminal,
        isTcpTunneling: isTcpTunneling,
        connToken: connToken);
  }

  if (isDefaultConn && isDesktop) {
    final mobileHost = stateGlobal.usesSessionHeader && ffiModel.isPeerMobile;
    Widget desktopTool(String title) => mobileHost
        ? Tooltip(
            message: translate('Unsupported on this device'),
            child: Text(title))
        : Text(title);

    v.add(
      TTextMenu(
          child: Text(translate('Transfer file')),
          actionId: kShortcutActionOpenFileTransfer,
          onPressed: () => connectWithToken(isFileTransfer: true)),
    );
    if (bind.mainGetBuildinOption(key: kOptionHideToolbarViewCamera) != 'Y' &&
        !isViewCameraMenuHidden()) {
      v.add(
        TTextMenu(
            child: desktopTool(translate('View camera')),
            onPressed: mobileHost ? null : () => connectWithToken(isViewCamera: true)),
      );
    }
    if (bind.mainGetBuildinOption(key: kOptionHideToolbarTerminal) != 'Y' &&
        !isTerminalMenuHidden()) {
      v.add(
        TTextMenu(
            child: desktopTool('${translate('Terminal')} (beta)'),
            onPressed: mobileHost ? null : () => connectWithToken(isTerminal: true)),
      );
    }
    if (bind.mainGetBuildinOption(key: kOptionHideToolbarTcpTunneling) != 'Y' &&
        !isTcpTunnelingMenuHidden()) {
      v.add(
        TTextMenu(
            child: Text(translate('TCP tunneling')),
            onPressed: () => connectWithToken(isTcpTunneling: true)),
      );
    }
  }
  // note
  if (isDefaultConn && !bind.isDisableAccount()) {
    v.add(
      TTextMenu(
          child: Text(translate('Note')),
          onPressed: () async {
            bool isLogin =
                bind.mainGetLocalOption(key: 'access_token').isNotEmpty;
            if (!isLogin) {
              final res = await loginDialog();
              if (res != true) return;
              // Desktop: send message to main window to refresh login status
              // Web: login is required before connection, so no need to refresh
              // Mobile: same isolate, no need to send message
              if (isDesktop) {
                rustDeskWinManager.call(
                    WindowType.Main, kWindowRefreshCurrentUser, "");
              }
            }
            showAuditDialog(ffi);
          }),
    );
  }
  // divider
  if (isDefaultConn && (isDesktop || isWebDesktop)) {
    v.add(TTextMenu(child: Offstage(), onPressed: () {}, divider: true));
  }
  // ctrlAltDel
  if (isDefaultConn &&
      (canType() || stateGlobal.usesSessionHeader) &&
      (pi.platform == kPeerPlatformLinux || pi.sasEnabled)) {
    v.add(
      TTextMenu(
          child: Text(translate('Insert Ctrl + Alt + Del')),
          onPressed: canType()
              ? () {
                  if (canType()) bind.sessionCtrlAltDel(sessionId: sessionId);
                }
              : null,
          actionId: kShortcutActionSendCtrlAltDel),
    );
  }
  // restart
  if (isDefaultConn &&
      perms['restart'] != false &&
      (pi.platform == kPeerPlatformLinux ||
          pi.platform == kPeerPlatformWindows ||
          pi.platform == kPeerPlatformMacOS)) {
    v.add(
      TTextMenu(
          child: Text(translate('Restart remote device')),
          onPressed: canRestartRemoteDevice(ffi)
              ? () => showRestartRemoteDevice(pi, id, ffi, ffi.dialogManager)
              : null,
          actionId: kShortcutActionRestartRemote),
    );
  }
  // insertLock
  bool canLock() => canType() && !ffiModel.isPeerAndroid;
  if (isDefaultConn && (canType() || stateGlobal.usesSessionHeader)) {
    v.add(
      TTextMenu(
          child: Text(translate('Insert Lock')),
          onPressed: canLock()
              ? () {
                  if (canLock()) bind.sessionLockScreen(sessionId: sessionId);
                }
              : null,
          actionId: kShortcutActionInsertLock),
    );
  }
  // blockUserInput
  if (isDefaultConn &&
      ffi.ffiModel.keyboard &&
      ffi.ffiModel.permissions['block_input'] != false &&
      pi.platform == kPeerPlatformWindows) {
    // A session may still need to restore local input after entering view-only.
    bool canToggleBlock() =>
        !ffi.closed &&
        ffiModel.keyboard &&
        ffiModel.permissions['block_input'] != false &&
        (!ffiModel.viewOnly || BlockInputState.find(id).value);
    void toggleBlock() {
      if (!canToggleBlock()) return;
      final blocked = BlockInputState.find(id);
      bind.sessionToggleOption(
          sessionId: sessionId,
          value: blocked.value ? 'unblock-input' : 'block-input');
      blocked.value = !blocked.value;
    }

    v.add(TTextMenu(
        child: Obx(() => Text(translate(BlockInputState.find(id).value
            ? 'Unblock user input'
            : 'Block user input'))),
        onPressed: canToggleBlock() ? toggleBlock : null,
        actionId: kShortcutActionToggleBlockInput));
  }
  // switchSides
  if (isDefaultConn &&
      isDesktop &&
      (ffiModel.keyboard || stateGlobal.usesSessionHeader) &&
      pi.platform != kPeerPlatformAndroid &&
      versionCmp(pi.version, '1.2.0') >= 0 &&
      bind.mainGetBuildinOption(key: kOptionHideToolbarSwitchSides) != 'Y') {
    bool singleSession() =>
        bind.peerGetSessionsCount(id: id, connType: ffi.connType.index) == 1;
    bool canSwitch() => canType() && singleSession();
    if (singleSession()) {
      v.add(TTextMenu(
          child: Text(translate('Switch Sides')),
          onPressed: canType()
              ? () => showConfirmSwitchSidesDialog(ffi, id, canSwitch)
              : null,
          actionId: kShortcutActionSwitchSides));
    }
  }
  // refresh
  if (pi.version.isNotEmpty) {
    v.add(TTextMenu(
      child: Text(translate('Refresh')),
      onPressed: () => sessionRefreshVideo(sessionId, pi),
      actionId: kShortcutActionRefresh,
    ));
  }
  // record
  if (!(isDesktop || isWeb) &&
      bind.mainGetLocalOption(key: kOptionHideRecordingButton) != 'Y' &&
      (ffi.recordingModel.start || (perms["recording"] != false))) {
    v.add(TTextMenu(
        child: Row(
          children: [
            Text(translate(ffi.recordingModel.start
                ? 'Stop session recording'
                : 'Start session recording')),
            Padding(
              padding: EdgeInsets.only(left: 12),
              child: Icon(
                  ffi.recordingModel.start
                      ? Icons.pause_circle_filled
                      : Icons.videocam_outlined,
                  color: MyTheme.accent),
            )
          ],
        ),
        onPressed: isIOS
            ? null
            : () {
                if (ffi.closed || ffi.id != id) return;
                if (!ffi.recordingModel.start &&
                    (ffiModel.viewOnly || perms['recording'] == false)) {
                  return;
                }
                ffi.recordingModel.toggle();
              },
        actionId: kShortcutActionToggleRecording));
  }

  // to-do:
  // 1. Web desktop
  // 2. Mobile, copy the image to the clipboard
  if ((isDefaultConn || ffi.connType == ConnType.viewCamera) &&
      isDesktop &&
      bind.mainGetBuildinOption(key: kOptionHideToolbarScreenshot) != 'Y') {
    final isScreenshotSupported = bind.sessionGetCommonSync(
        sessionId: sessionId, key: 'is_screenshot_supported', param: '');
    if ('true' == isScreenshotSupported) {
      v.add(TTextMenu(
        child: Text(ffiModel.timerScreenshot.value != null
            ? '${translate('Taking screenshot')} ...'
            : translate('Take screenshot')),
        onPressed: ffiModel.timerScreenshot.value != null
            ? null
            : () {
                // A shortcut may retain this callback while the menu is closed.
                if (ffiModel.timerScreenshot.value != null) return;
                if (pi.currentDisplay == kAllDisplayValue) {
                  msgBox(
                      sessionId,
                      'custom-nook-nocancel-hasclose-info',
                      'Take screenshot',
                      'screenshot-merged-screen-not-supported-tip',
                      '',
                      ffi.dialogManager);
                } else {
                  bind.sessionTakeScreenshot(
                      sessionId: sessionId, display: pi.currentDisplay);
                  ffiModel.timerScreenshot.value =
                      Timer(Duration(seconds: 30), () {
                    ffiModel.timerScreenshot.value = null;
                  });
                }
              },
        actionId: kShortcutActionScreenshot,
      ));
    }
  }
  // fingerprint
  if (!(isDesktop || isWebDesktop)) {
    v.add(TTextMenu(
      child: Text(translate('Copy Fingerprint')),
      onPressed: () => onCopyFingerprint(FingerprintState.find(id).value),
    ));
  }
  // Register tagged TTextMenu callbacks. The else-unregister is defense in
  // depth for actionIds tagged but missing from `_kToolbarOwnedActionIds`.
  for (final menu in v) {
    final actionId = menu.actionId;
    if (actionId == null) continue;
    if (menu.onPressed != null) {
      ffi.shortcutModel.register(actionId, menu.onPressed!);
    } else {
      ffi.shortcutModel.unregister(actionId);
    }
  }
  return v;
}

Future<List<TRadioMenu<String>>> toolbarViewStyle(
    BuildContext context, String id, FFI ffi) async {
  final groupValue =
      await bind.sessionGetViewStyle(sessionId: ffi.sessionId) ?? '';
  void onChanged(String? value) async {
    if (value == null) return;
    bind
        .sessionSetViewStyle(sessionId: ffi.sessionId, value: value)
        .then((_) => ffi.canvasModel.updateViewStyle());
  }

  return _registerRadioMenuShortcuts(ffi, [
    TRadioMenu<String>(
        child: Text(translate('Scale original')),
        value: kRemoteViewStyleOriginal,
        groupValue: groupValue,
        onChanged: onChanged,
        actionId: kShortcutActionViewModeOriginal),
    TRadioMenu<String>(
        child: Text(translate('Scale adaptive')),
        value: kRemoteViewStyleAdaptive,
        groupValue: groupValue,
        onChanged: onChanged,
        actionId: kShortcutActionViewModeAdaptive),
    TRadioMenu<String>(
        child: Text(translate('Scale custom')),
        value: kRemoteViewStyleCustom,
        groupValue: groupValue,
        onChanged: onChanged,
        actionId: kShortcutActionViewModeCustom)
  ], ownedActionIds: _kToolbarViewStyleActionIds);
}

Future<List<TRadioMenu<String>>> toolbarImageQuality(
    BuildContext context, String id, FFI ffi) async {
  final groupValue =
      await bind.sessionGetImageQuality(sessionId: ffi.sessionId) ?? '';
  onChanged(String? value) async {
    if (value == null) return;
    await bind.sessionSetImageQuality(sessionId: ffi.sessionId, value: value);
  }

  return _registerRadioMenuShortcuts(ffi, [
    TRadioMenu<String>(
        child: Text(translate('Good image quality')),
        value: kRemoteImageQualityBest,
        groupValue: groupValue,
        onChanged: onChanged,
        actionId: kShortcutActionImageQualityBest),
    TRadioMenu<String>(
        child: Text(translate('Balanced')),
        value: kRemoteImageQualityBalanced,
        groupValue: groupValue,
        onChanged: onChanged,
        actionId: kShortcutActionImageQualityBalanced),
    TRadioMenu<String>(
        child: Text(translate('Optimize reaction time')),
        value: kRemoteImageQualityLow,
        groupValue: groupValue,
        onChanged: onChanged,
        actionId: kShortcutActionImageQualityLow),
    TRadioMenu<String>(
      child: Text(translate('Custom')),
      value: kRemoteImageQualityCustom,
      groupValue: groupValue,
      onChanged: (value) {
        onChanged(value);
        customImageQualityDialog(ffi.sessionId, id, ffi);
      },
    ),
  ], ownedActionIds: _kToolbarImageQualityActionIds);
}

Future<List<TRadioMenu<String>>> toolbarCodec(
    BuildContext context, String id, FFI ffi) async {
  final sessionId = ffi.sessionId;
  final alternativeCodecs =
      await bind.sessionAlternativeCodecs(sessionId: sessionId);
  final groupValue = await bind.sessionGetOption(
          sessionId: sessionId, arg: kOptionCodecPreference) ??
      '';
  final List<bool> codecs = [];
  try {
    final Map codecsJson = jsonDecode(alternativeCodecs);
    final vp8 = codecsJson['vp8'] ?? false;
    final av1 = codecsJson['av1'] ?? false;
    final h264 = codecsJson['h264'] ?? false;
    final h265 = codecsJson['h265'] ?? false;
    codecs.add(vp8);
    codecs.add(av1);
    codecs.add(h264);
    codecs.add(h265);
  } catch (e) {
    debugPrint("Show Codec Preference err=$e");
  }
  final visible =
      codecs.length == 4 && (codecs[0] || codecs[1] || codecs[2] || codecs[3]);
  if (!visible) {
    return _registerRadioMenuShortcuts<String>(ffi, [],
        ownedActionIds: _kToolbarCodecActionIds);
  }
  onChanged(String? value) async {
    if (value == null) return;
    await bind.sessionPeerOption(
        sessionId: sessionId, name: kOptionCodecPreference, value: value);
    bind.sessionChangePreferCodec(sessionId: sessionId);
  }

  TRadioMenu<String> radio(
      String label, String value, bool enabled, String actionId) {
    return TRadioMenu<String>(
        child: Text(label),
        value: value,
        groupValue: groupValue,
        onChanged: enabled ? onChanged : null,
        actionId: actionId);
  }

  var autoLabel = translate('Auto');
  if (groupValue == 'auto' &&
      ffi.qualityMonitorModel.data.codecFormat != null) {
    autoLabel = '$autoLabel (${ffi.qualityMonitorModel.data.codecFormat})';
  }
  return _registerRadioMenuShortcuts(ffi, [
    radio(autoLabel, 'auto', true, kShortcutActionCodecAuto),
    if (codecs[0]) radio('VP8', 'vp8', codecs[0], kShortcutActionCodecVp8),
    radio('VP9', 'vp9', true, kShortcutActionCodecVp9),
    if (codecs[1]) radio('AV1', 'av1', codecs[1], kShortcutActionCodecAv1),
    if (codecs[2]) radio('H264', 'h264', codecs[2], kShortcutActionCodecH264),
    if (codecs[3]) radio('H265', 'h265', codecs[3], kShortcutActionCodecH265),
  ], ownedActionIds: _kToolbarCodecActionIds);
}

Future<List<TToggleMenu>> toolbarCursor(
    BuildContext context, String id, FFI ffi) async {
  List<TToggleMenu> v = [];
  final ffiModel = ffi.ffiModel;
  final pi = ffiModel.pi;
  final sessionId = ffi.sessionId;

  // Read the current follow setting before deciding whether visibility is editable.
  bool? following;
  const followOption = 'follow-remote-cursor';
  if (pi.platform != kPeerPlatformAndroid &&
      !ffi.canvasModel.cursorEmbedded &&
      !pi.isWayland) {
    final state = ShowRemoteCursorState.find(id);
    final lockState = ShowRemoteCursorLockState.find(id);
    final enabled = !ffiModel.viewOnly;
    final option = 'show-remote-cursor';
    if (pi.displays.length > 1 &&
        versionCmp(pi.version, "1.2.4") >= 0 &&
        pi.currentDisplay != kAllDisplayValue &&
        !bind.sessionIsMultiUiSession(sessionId: sessionId)) {
      following = bind.sessionGetToggleOptionSync(
          sessionId: sessionId, arg: followOption);
    }
    lockState.value = following ?? false;
    v.add(TToggleMenu(
        child: Text(translate('Show remote cursor')),
        value: state.value,
        actionId: kShortcutActionToggleShowRemoteCursor,
        onChanged: enabled && !lockState.value
            ? (value) async {
                if (value == null) return;
                await bind.sessionToggleOption(
                    sessionId: sessionId, value: option);
                state.value = bind.sessionGetToggleOptionSync(
                    sessionId: sessionId, arg: option);
              }
            : null));
  }
  // follow remote cursor
  if (following != null) {
    final value = following;
    final showCursorOption = 'show-remote-cursor';
    final showCursorState = ShowRemoteCursorState.find(id);
    final showCursorLockState = ShowRemoteCursorLockState.find(id);
    var showCursorEnabled = bind.sessionGetToggleOptionSync(
        sessionId: sessionId, arg: showCursorOption);
    if (value && !showCursorEnabled) {
      await bind.sessionToggleOption(
          sessionId: sessionId, value: showCursorOption);
      showCursorState.value = bind.sessionGetToggleOptionSync(
          sessionId: sessionId, arg: showCursorOption);
    }
    v.add(TToggleMenu(
        child: Text(translate('Follow remote cursor')),
        value: value,
        actionId: kShortcutActionToggleFollowRemoteCursor,
        onChanged: (value) async {
          if (value == null) return;
          await bind.sessionToggleOption(sessionId: sessionId, value: followOption);
          value = bind.sessionGetToggleOptionSync(
              sessionId: sessionId, arg: followOption);
          showCursorLockState.value = value;
          // A persistent menu can change visibility between follow cycles.
          if (value) {
            showCursorEnabled = bind.sessionGetToggleOptionSync(
                sessionId: sessionId, arg: showCursorOption);
          }
          if (!showCursorEnabled) {
            await bind.sessionToggleOption(
                sessionId: sessionId, value: showCursorOption);
            showCursorState.value = bind.sessionGetToggleOptionSync(
                sessionId: sessionId, arg: showCursorOption);
          }
        }));
  }
  // follow remote window focus
  if (pi.platform != kPeerPlatformAndroid &&
      !ffi.canvasModel.cursorEmbedded &&
      !pi.isWayland &&
      versionCmp(pi.version, "1.2.4") >= 0 &&
      pi.displays.length > 1 &&
      pi.currentDisplay != kAllDisplayValue &&
      !bind.sessionIsMultiUiSession(sessionId: sessionId)) {
    final option = 'follow-remote-window';
    final value =
        bind.sessionGetToggleOptionSync(sessionId: sessionId, arg: option);
    v.add(TToggleMenu(
        child: Text(translate('Follow remote window focus')),
        value: value,
        actionId: kShortcutActionToggleFollowRemoteWindow,
        onChanged: (value) async {
          if (value == null) return;
          await bind.sessionToggleOption(sessionId: sessionId, value: option);
          value = bind.sessionGetToggleOptionSync(
              sessionId: sessionId, arg: option);
        }));
  }
  // zoom cursor
  final viewStyle = await bind.sessionGetViewStyle(sessionId: sessionId) ?? '';
  if (!isMobile &&
      pi.platform != kPeerPlatformAndroid &&
      viewStyle != kRemoteViewStyleOriginal) {
    final option = 'zoom-cursor';
    final peerState = PeerBoolOption.find(id, option);
    v.add(TToggleMenu(
      child: Text(translate('Zoom cursor')),
      value: peerState.value,
      actionId: kShortcutActionToggleZoomCursor,
      onChanged: (value) async {
        if (value == null) return;
        await bind.sessionToggleOption(sessionId: sessionId, value: option);
        peerState.value =
            bind.sessionGetToggleOptionSync(sessionId: sessionId, arg: option);
      },
    ));
  }
  return _registerToggleMenuShortcuts(ffi, v,
      ownedActionIds: _kToolbarCursorActionIds);
}

bool sessionSupportsTrueColor(FFI ffi) {
  final codec = ffi.qualityMonitorModel.data.codecFormat;
  return (codec == 'AV1' || codec == 'VP9') &&
      versionCmp(ffi.ffiModel.pi.version, '1.2.4') >= 0;
}

Future<void> toggleSessionTrueColor(FFI ffi) async {
  // The active stream can change while the menu is still open.
  if (ffi.closed || !sessionSupportsTrueColor(ffi)) return;
  final sessionId = ffi.sessionId;
  await bind.sessionToggleOption(sessionId: sessionId, value: 'i444');
  if (!ffi.closed && ffi.sessionId == sessionId) {
    await bind.sessionChangePreferCodec(sessionId: sessionId);
  }
}

Future<List<TToggleMenu>> toolbarDisplayToggle(
    BuildContext context, String id, FFI ffi) async {
  List<TToggleMenu> v = [];
  final ffiModel = ffi.ffiModel;
  final pi = ffiModel.pi;
  final perms = ffiModel.permissions;
  final sessionId = ffi.sessionId;
  final isDefaultConn = ffi.connType == ConnType.defaultConn;

  // show quality monitor
  final option = 'show-quality-monitor';
  v.add(TToggleMenu(
      value: bind.sessionGetToggleOptionSync(sessionId: sessionId, arg: option),
      actionId: kShortcutActionToggleQualityMonitor,
      onChanged: (value) async {
        if (value == null) return;
        await bind.sessionToggleOption(sessionId: sessionId, value: option);
        ffi.qualityMonitorModel.checkShowQualityMonitor(sessionId);
      },
      child: Text(translate('Show quality monitor'))));
  // mute
  if (isDefaultConn && perms['audio'] != false) {
    final option = 'disable-audio';
    final value =
        bind.sessionGetToggleOptionSync(sessionId: sessionId, arg: option);
    v.add(TToggleMenu(
        value: value,
        actionId: kShortcutActionToggleMute,
        onChanged: (value) {
          if (value == null || ffi.closed || perms['audio'] == false) return;
          bind.sessionToggleOption(sessionId: sessionId, value: option);
        },
        child: Text(translate('Mute'))));
  }

  bool canChangeControlOption([String? permission]) =>
      !stateGlobal.usesSessionHeader ||
      (!ffi.closed &&
          ffiModel.keyboard &&
          !ffiModel.viewOnly &&
          (permission == null || ffiModel.permissions[permission] != false));

  // file copy and paste
  // If the version is less than 1.2.4, file copy and paste is supported on Windows only.
  final isSupportIfPeer_1_2_3 = versionCmp(pi.version, '1.2.4') < 0 &&
      isWindows &&
      pi.platform == kPeerPlatformWindows;
  // If the version is 1.2.4 or later, file copy and paste is supported when kPlatformAdditionsHasFileClipboard is set.
  final isSupportIfPeer_1_2_4 = versionCmp(pi.version, '1.2.4') >= 0 &&
      bind.mainHasFileClipboard() &&
      pi.platformAdditions.containsKey(kPlatformAdditionsHasFileClipboard);
  if (isDefaultConn &&
      ffiModel.keyboard &&
      perms['file'] != false &&
      (isSupportIfPeer_1_2_3 || isSupportIfPeer_1_2_4)) {
    final enabled = !ffiModel.viewOnly;
    final value = (enabled || !stateGlobal.usesSessionHeader) &&
        bind.sessionGetToggleOptionSync(
            sessionId: sessionId, arg: kOptionEnableFileCopyPaste);
    v.add(TToggleMenu(
        value: value,
        actionId: kShortcutActionToggleEnableFileCopyPaste,
        onChanged: enabled
            ? (value) {
                if (value == null || !canChangeControlOption('file')) {
                  return;
                }
                bind.sessionToggleOption(
                    sessionId: sessionId, value: kOptionEnableFileCopyPaste);
              }
            : null,
        child: Text(translate('Enable file copy and paste'))));
  }
  // disable clipboard
  if (isDefaultConn && ffiModel.keyboard && perms['clipboard'] != false) {
    final enabled = !ffiModel.viewOnly;
    final option = 'disable-clipboard';
    var value =
        bind.sessionGetToggleOptionSync(sessionId: sessionId, arg: option);
    if (ffiModel.viewOnly) value = true;
    v.add(TToggleMenu(
        value: value,
        actionId: kShortcutActionToggleDisableClipboard,
        onChanged: enabled
            ? (value) {
                if (value == null || !canChangeControlOption('clipboard')) {
                  return;
                }
                bind.sessionToggleOption(sessionId: sessionId, value: option);
              }
            : null,
        child: Text(translate('Disable clipboard'))));
  }
  // lock after session end
  if (isDefaultConn && ffiModel.keyboard && !ffiModel.isPeerAndroid) {
    final enabled = !ffiModel.viewOnly;
    final option = 'lock-after-session-end';
    final value = enabled &&
        bind.sessionGetToggleOptionSync(sessionId: sessionId, arg: option);
    v.add(TToggleMenu(
        value: value,
        actionId: kShortcutActionToggleLockAfterSessionEnd,
        onChanged: enabled
            ? (value) {
                if (value == null || !canChangeControlOption()) return;
                bind.sessionToggleOption(sessionId: sessionId, value: option);
              }
            : null,
        child: Text(translate('Lock after session end'))));
  }

  final privacyModeState = PrivacyModeState.find(id);
  // The session header already offers this under Displays. Avoid reading the
  // legacy toolbar preference from disk for each control center submenu.
  if (pi.isSupportMultiDisplay &&
      !stateGlobal.usesSessionHeader &&
      (privacyModeState.isEmpty ||
          allowDisplaySwitchInPrivacyMode(pi, privacyModeState.value)) &&
      pi.displaysCount.value > 1 &&
      bind.mainGetUserDefaultOption(key: kKeyShowMonitorsToolbar) == 'Y') {
    final value =
        bind.sessionGetDisplaysAsIndividualWindows(sessionId: ffi.sessionId) ==
            'Y';
    v.add(TToggleMenu(
        value: value,
        onChanged: (value) {
          if (value == null) return;
          bind.sessionSetDisplaysAsIndividualWindows(
              sessionId: sessionId, value: value ? 'Y' : 'N');
        },
        child: Text(translate('Show displays as individual windows'))));
  }

  // This runs on menu open. Avoid synchronous native display enumeration on
  // the UI isolate when Flutter already tracks the attached screens.
  final isMultiScreens = pi.isSupportMultiDisplay &&
      !isWeb &&
      (isMacOS || isWindows
          ? WidgetsBinding.instance.platformDispatcher.displays.length > 1
          : (await getScreenRectList()).length > 1);
  if (pi.isSupportMultiDisplay && isMultiScreens) {
    final value = bind.sessionGetUseAllMyDisplaysForTheRemoteSession(
            sessionId: ffi.sessionId) ==
        'Y';
    v.add(TToggleMenu(
        value: value,
        onChanged: (value) {
          if (value == null) return;
          bind.sessionSetUseAllMyDisplaysForTheRemoteSession(
              sessionId: sessionId, value: value ? 'Y' : 'N');
        },
        child: Text(translate('Use all my displays for the remote session'))));
  }

  if (sessionSupportsTrueColor(ffi)) {
    final option = 'i444';
    final value =
        bind.sessionGetToggleOptionSync(sessionId: sessionId, arg: option);
    v.add(TToggleMenu(
        value: value,
        actionId: kShortcutActionToggleTrueColor,
        onChanged: (value) {
          if (value != null) toggleSessionTrueColor(ffi);
        },
        child: Text(translate('True color (4:4:4)'))));
  }

  final showMobileKeyboardSettings = isDefaultConn &&
      isMobile &&
      bind.mainGetBuildinOption(key: kOptionHideToolbarKeyboardSettings) !=
          'Y';
  if (showMobileKeyboardSettings) {
    v.addAll(toolbarKeyboardToggles(ffi));
  }

  // view mode (mobile only, desktop is in keyboard menu)
  if (showMobileKeyboardSettings && versionCmp(pi.version, '1.2.0') >= 0) {
    v.add(TToggleMenu(
        value: ffiModel.viewOnly,
        onChanged: (value) async {
          if (value == null) return;
          await bind.sessionToggleOption(
              sessionId: ffi.sessionId, value: kOptionToggleViewOnly);
          ffiModel.setViewOnly(id, value);
        },
        child: Text(translate('View Mode'))));
  }
  return _registerToggleMenuShortcuts(ffi, v,
      ownedActionIds: _kToolbarDisplayToggleActionIds);
}

var togglePrivacyModeTime = DateTime.now().subtract(const Duration(hours: 1));

List<TToggleMenu> toolbarPrivacyMode(
    RxString privacyModeState, BuildContext context, String id, FFI ffi) {
  final ffiModel = ffi.ffiModel;
  final pi = ffiModel.pi;
  final sessionId = ffi.sessionId;
  final hasPrivacyModePermission =
      ffiModel.permissions['privacy_mode'] != false;

  // Backend revocation already attempts to turn privacy mode off.
  // Still keep this menu when privacy mode is active, so users can turn it off
  // if there is a sync delay, version mismatch, or off attempt failure.
  if (!hasPrivacyModePermission && privacyModeState.isEmpty) {
    return []; // No permission and not active, hide options.
  }

  bool checkDisplayAllowedForPrivacyMode(String targetImplKey, bool turnOn) {
    if (!turnOn ||
        allowDisplaySwitchInPrivacyMode(pi, targetImplKey) ||
        (ffiModel.pi.currentDisplay == 0 &&
            !bind.sessionIsMultiUiSession(sessionId: sessionId))) {
      return true;
    }
    msgBox(sessionId, 'custom-nook-nocancel-hasclose', 'info',
        'Please switch to Display 1 first', '', ffi.dialogManager);
    return false;
  }

  getDefaultMenu(Future<void> Function(SessionID sid, String opt) toggleFunc,
      String targetImplKey) {
    final enabled = !ffiModel.viewOnly &&
        (hasPrivacyModePermission || privacyModeState.isNotEmpty);
    return TToggleMenu(
        value: privacyModeState.isNotEmpty,
        onChanged: enabled
            ? (value) {
                if (value == null) return;
                if (!checkDisplayAllowedForPrivacyMode(targetImplKey, value)) {
                  return;
                }
                final option = 'privacy-mode';
                toggleFunc(sessionId, option);
              }
            : null,
        child: Text(translate('Privacy mode')));
  }

  final privacyModeImpls =
      pi.platformAdditions[kPlatformAdditionsSupportedPrivacyModeImpl]
          as List<dynamic>?;
  if (privacyModeImpls == null) {
    return [
      getDefaultMenu((sid, opt) async {
        bind.sessionToggleOption(sessionId: sid, value: opt);
        togglePrivacyModeTime = DateTime.now();
      }, kPrivacyModeImplMag)
    ];
  }
  if (privacyModeImpls.isEmpty) {
    return [];
  }

  if (pi.platform == kPeerPlatformMacOS &&
      pi.platformAdditions[kSharedScreen] == true) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    const exclusiveCover = 'miaodesk_mac_screen_v1';
    final canTransition = pi.platformAdditions['miaodesk_cover_transition'] == true;
    final nativeExclusive = privacyModeImpls.first[0] as String;
    final exclusive = canTransition && privacyModeState.value != nativeExclusive
        ? exclusiveCover
        : nativeExclusive;
    bool canEnter(String key) => hasPrivacyModePermission && ffiModel.keyboard &&
        (privacyModeState.isEmpty || (canTransition &&
            (privacyModeState.value == kSharedScreen ||
             privacyModeState.value == exclusiveCover) &&
            (key == kSharedScreen || key == exclusiveCover)));
    TToggleMenu mode(String key, String title) {
      final active = privacyModeState.value == key;
      final enabled = !ffiModel.viewOnly &&
          (active || canEnter(key));
      return TToggleMenu(
          child: Text(title),
          value: active,
          onChanged: !enabled ? null : (value) {
            if (value == null || ffiModel.viewOnly) return;
            if (value && !canEnter(key)) return;
            if (!value && privacyModeState.value != key) return;
            togglePrivacyModeTime = DateTime.now();
            bind.sessionTogglePrivacyMode(sessionId: sessionId, implKey: key, on: value);
          });
    }

    return [
      if (!isMobile)
        mode(kSharedScreen, zh ? '防窥屏保（允许协作）' : 'Privacy screen (shared)'),
      mode(exclusive,
          zh ? '独占模式（断开其他人）' : 'Exclusive (disconnect others)'),
    ];
  }

  if (privacyModeImpls.length == 1) {
    final implKey = (privacyModeImpls[0] as List<dynamic>)[0] as String;
    return [
      getDefaultMenu((sid, opt) async {
        bind.sessionTogglePrivacyMode(
            sessionId: sid, implKey: implKey, on: privacyModeState.isEmpty);
        togglePrivacyModeTime = DateTime.now();
      }, implKey)
    ];
  } else {
    final visibleImpls = hasPrivacyModePermission
        ? privacyModeImpls
        : privacyModeImpls.where((e) {
            final implKey = (e as List<dynamic>)[0] as String;
            return privacyModeState.value == implKey;
          }).toList();
    return visibleImpls.map((e) {
      final implKey = (e as List<dynamic>)[0] as String;
      final implName = (e)[1] as String;
      final enabled = !ffiModel.viewOnly &&
          (hasPrivacyModePermission || privacyModeState.value == implKey);
      return TToggleMenu(
          child: Text(translate(implName)),
          value: privacyModeState.value == implKey,
          onChanged: enabled
              ? (value) {
                  if (value == null) return;
                  if (value && !hasPrivacyModePermission) return;
                  if (!checkDisplayAllowedForPrivacyMode(implKey, value)) {
                    return;
                  }
                  togglePrivacyModeTime = DateTime.now();
                  bind.sessionTogglePrivacyMode(
                      sessionId: sessionId, implKey: implKey, on: value);
                }
              : null);
    }).toList();
  }
}

List<TToggleMenu> toolbarKeyboardToggles(FFI ffi) {
  final ffiModel = ffi.ffiModel;
  final pi = ffiModel.pi;
  final sessionId = ffi.sessionId;
  final isDefaultConn = ffi.connType == ConnType.defaultConn;
  List<TToggleMenu> v = [];

  // swap key
  if (ffiModel.keyboard &&
      ((isMacOS && pi.platform != kPeerPlatformMacOS) ||
          (!isMacOS && pi.platform == kPeerPlatformMacOS))) {
    final option = 'allow_swap_key';
    final value =
        bind.sessionGetToggleOptionSync(sessionId: sessionId, arg: option);
    onChanged(bool? value) {
      if (value == null) return;
      bind.sessionToggleOption(sessionId: sessionId, value: option);
    }

    final enabled = !ffi.ffiModel.viewOnly;
    v.add(TToggleMenu(
        value: value,
        actionId: kShortcutActionToggleSwapCtrlCmd,
        onChanged: enabled ? onChanged : null,
        child: Text(translate('Swap control-command key'))));
  }

  // Relative mouse mode (gaming mode).
  // Only show when server supports MOUSE_TYPE_MOVE_RELATIVE (version >= 1.4.5)
  // Note: This feature is only available in Flutter client. Sciter client does not support this.
  // Web client is not supported yet due to Pointer Lock API integration complexity with Flutter's input system.
  // Wayland is not supported due to cursor warping limitations.
  // Mobile: This option is now in GestureHelp widget, shown only when joystick is visible.
  final isWayland = isDesktop && isLinux && bind.mainCurrentIsWayland();
  if (isDesktop &&
      isDefaultConn &&
      !isWeb &&
      !isWayland &&
      ffiModel.keyboard &&
      !ffiModel.viewOnly &&
      ffi.inputModel.isRelativeMouseModeSupported) {
    v.add(TToggleMenu(
        value: ffi.inputModel.relativeMouseMode.value,
        actionId: stateGlobal.usesSessionHeader
            ? kShortcutActionToggleRelativeMouseMode
            : null,
        onChanged: (value) {
          if (value == null) return;
          final previousValue = ffi.inputModel.relativeMouseMode.value;
          final success = ffi.inputModel.setRelativeMouseMode(value);
          if (!success) {
            // Revert the observable toggle to reflect the actual state
            ffi.inputModel.relativeMouseMode.value = previousValue;
          }
        },
        child: Text(translate('Relative mouse mode'))));
  }

  // reverse mouse wheel
  if (ffiModel.keyboard) {
    var optionValue =
        bind.sessionGetReverseMouseWheelSync(sessionId: sessionId) ?? '';
    // PeerConfig already applied defaults when the session loaded. The live
    // input path reverses only 'Y', even if the global default changed later.
    if (optionValue == '' && !isMobile && !stateGlobal.usesSessionHeader) {
      optionValue = bind.mainGetUserDefaultOption(key: kKeyReverseMouseWheel);
    }
    onChanged(bool? value) async {
      if (value == null) return;
      await bind.sessionSetReverseMouseWheel(
          sessionId: sessionId, value: value ? 'Y' : 'N');
    }

    final enabled = !ffi.ffiModel.viewOnly;
    v.add(TToggleMenu(
        value: optionValue == 'Y',
        actionId: stateGlobal.usesSessionHeader
            ? kShortcutActionToggleReverseMouseWheel
            : null,
        onChanged: enabled ? onChanged : null,
        child: Text(translate('Reverse mouse wheel'))));
  }

  // swap left right mouse
  if (ffiModel.keyboard) {
    final option = 'swap-left-right-mouse';
    final value =
        bind.sessionGetToggleOptionSync(sessionId: sessionId, arg: option);
    onChanged(bool? value) {
      if (value == null) return;
      bind.sessionToggleOption(sessionId: sessionId, value: option);
    }

    final enabled = !ffi.ffiModel.viewOnly;
    v.add(TToggleMenu(
        value: value,
        actionId: kShortcutActionToggleSwapLeftRightMouse,
        onChanged: enabled ? onChanged : null,
        child: Text(translate('swap-left-right-mouse'))));
  }
  return _registerToggleMenuShortcuts(ffi, v,
      ownedActionIds: _kToolbarKeyboardToggleActionIds);
}

/// Drive each toolbar helper for its registration side effect, so a shortcut
/// fires from the first keystroke without needing the user to open the
/// matching submenu. Mobile gets `toolbarKeyboardToggles` via
/// `toolbarDisplayToggle`'s `isMobile` branch — calling it explicitly there
/// would double-register.
void registerToolbarShortcuts(BuildContext context, String id, FFI ffi) {
  // Rebuild only the triggered action's menu, so permission/capability changes
  // and temporary disabled states take effect without opening the toolbar.
  void register(List<String> actions, FutureOr<Object> Function() refresh) {
    ffi.shortcutModel.registerRefresher(actions, () async {
      if (!context.mounted || ffi.closed) {
        ffi.shortcutModel.clear();
        return;
      }
      await refresh();
    });
  }

  register([
    ..._kToolbarOwnedActionIds,
    if (!(isDesktop || isWeb)) kShortcutActionToggleRecording,
  ], () => toolbarControls(context, id, ffi));
  register(_kToolbarKeyboardToggleActionIds, () => toolbarKeyboardToggles(ffi));
  register(_kToolbarCursorActionIds, () => toolbarCursor(context, id, ffi));
  register(_kToolbarDisplayToggleActionIds,
      () => toolbarDisplayToggle(context, id, ffi));
  register(_kToolbarViewStyleActionIds, () => toolbarViewStyle(context, id, ffi));
  register(_kToolbarImageQualityActionIds,
      () => toolbarImageQuality(context, id, ffi));
  register(_kToolbarCodecActionIds, () => toolbarCodec(context, id, ffi));

  if (isDesktop) toolbarKeyboardToggles(ffi);
  unawaited(toolbarCursor(context, id, ffi));
  unawaited(toolbarDisplayToggle(context, id, ffi));
  unawaited(toolbarViewStyle(context, id, ffi));
  unawaited(toolbarImageQuality(context, id, ffi));
  unawaited(toolbarCodec(context, id, ffi));
  toolbarPrivacyMode(PrivacyModeState.find(id), context, id, ffi);
}

bool showVirtualDisplayMenu(FFI ffi) {
  if (ffi.ffiModel.pi.platform != kPeerPlatformWindows) {
    return false;
  }
  if (!ffi.ffiModel.pi.isInstalled) {
    return false;
  }
  if (ffi.ffiModel.pi.isRustDeskIdd || ffi.ffiModel.pi.isAmyuniIdd) {
    return true;
  }
  return false;
}

bool canManageVirtualDisplays(FFI ffi) =>
    !ffi.closed && ffi.ffiModel.keyboard && !ffi.ffiModel.viewOnly;

List<Widget> getVirtualDisplayMenuChildren(
    FFI ffi, String id, VoidCallback? clickCallBack) {
  if (!showVirtualDisplayMenu(ffi)) {
    return [];
  }
  final pi = ffi.ffiModel.pi;
  final privacyModeState = PrivacyModeState.find(id);
  bool disabled() =>
      privacyModeState.isNotEmpty || !canManageVirtualDisplays(ffi);

  void toggle(int index, bool on) {
    if (disabled() || !showVirtualDisplayMenu(ffi)) {
      return;
    }
    bind.sessionToggleVirtualDisplay(
        sessionId: ffi.sessionId, index: index, on: on);
    clickCallBack?.call();
  }

  if (pi.isRustDeskIdd) {
    final virtualDisplays = ffi.ffiModel.pi.RustDeskVirtualDisplays;
    final children = <Widget>[];
    for (var i = 0; i < kMaxVirtualDisplayCount; i++) {
      children.add(Obx(() => CkbMenuButton(
            value: virtualDisplays.contains(i + 1),
            onChanged: disabled()
                ? null
                : (value) {
                    if (value != null) toggle(i + 1, value);
                  },
            child: Text('${translate('Virtual display')} ${i + 1}'),
            ffi: ffi,
          )));
    }
    children.add(Divider());
    children.add(Obx(() => MenuButton(
          onPressed:
              disabled() ? null : () => toggle(kAllVirtualDisplay, false),
          ffi: ffi,
          child: Text(translate('Plug out all')),
        )));
    return children;
  }
  if (pi.isAmyuniIdd) {
    final count = ffi.ffiModel.pi.amyuniVirtualDisplayCount;
    final children = <Widget>[
      Obx(() => Row(
            children: [
              TextButton(
                onPressed:
                    disabled() || count == 0 ? null : () => toggle(0, false),
                child: Icon(Icons.remove),
              ),
              Text(count.toString()),
              TextButton(
                onPressed:
                    disabled() || count == 4 ? null : () => toggle(0, true),
                child: Icon(Icons.add),
              ),
            ],
          )),
      Divider(),
      Obx(() => MenuButton(
            onPressed: disabled() || count == 0
                ? null
                : () => toggle(kAllVirtualDisplay, false),
            ffi: ffi,
            child: Text(translate('Plug out all')),
          )),
    ];
    return children;
  }
  return [];
}
