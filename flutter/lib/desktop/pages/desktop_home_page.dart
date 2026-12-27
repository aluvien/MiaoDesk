import '../../common/widgets/ime_enter_guard.dart';
import '../../common/widgets/member_avatar.dart';
import '../../common/widgets/saved_devices.dart';
import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/favorite_device_details.dart';
import 'package:flutter_hbb/common/miaodesk_release.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart' hide Dialog;
import '../../common/formatter/id_formatter.dart';
import 'package:flutter_hbb/common/widgets/animated_rotation_widget.dart';
import 'package:flutter_hbb/common/widgets/custom_password.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/pages/connection_page.dart';
import 'package:flutter_hbb/desktop/pages/desktop_setting_page.dart';
import 'package:flutter_hbb/desktop/pages/desktop_tab_page.dart';
import 'package:flutter_hbb/desktop/widgets/home_overview.dart';
import 'package:flutter_hbb/desktop/widgets/home_workspace.dart';
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart' show ActionIcon, toggleMaximize;
import 'package:flutter_hbb/common/widgets/peer_tab_page.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/peer_tab_model.dart';
import 'package:flutter_hbb/desktop/widgets/update_progress.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/server_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';
import 'package:flutter_hbb/utils/platform_channel.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:window_manager/window_manager.dart';
import 'package:window_size/window_size.dart' as window_size;

import '../../common/widgets/apple_device_badge.dart';
import '../../common/widgets/login.dart';
import 'workspace_directory.dart';
import '../../models/miao_account.dart';
import '../../mobile/widgets/device_information.dart';
import '../widgets/favorite_device_dialog.dart';
import '../widgets/desktop_credentials.dart' show showSettingsPinDialog;
import '../widgets/miao_profile_menu.dart';
import '../widgets/miaodesk_dialog.dart';
import 'mac_workspace_style.dart';
import 'mac_workspace_icons.dart';
import 'mac_device_tools.dart';
import 'desktop_message_center.dart';
import 'website_inbox.dart';

part 'mac_workspace.dart';

class DesktopHomePage extends StatefulWidget {
  const DesktopHomePage({Key? key}) : super(key: key);

  static bool hasStatusMenu = false;

  static bool get usesWorkspace =>
      !bind.isIncomingOnly() &&
      !bind.isOutgoingOnly() &&
      !bind.isCustomClient();

  @override
  State<DesktopHomePage> createState() => _DesktopHomePageState();
}

const borderColor = Color(0xFF2F65BA);

class _DesktopHomePageState extends State<DesktopHomePage>
    with AutomaticKeepAliveClientMixin, WidgetsBindingObserver {
  final _leftPaneScrollController = ScrollController();

  @override
  bool get wantKeepAlive => true;
  var systemError = '';
  StreamSubscription? _uniLinksSubscription;
  var svcStopped = false.obs;
  var watchIsCanScreenRecording = false;
  var watchIsProcessTrust = false;
  var watchIsInputMonitoring = false;
  var watchIsCanRecordAudio = false;
  Timer? _updateTimer;
  bool isCardClosed = false;

  final RxBool _editHover = false.obs;
  final RxBool _block = false.obs;

  final GlobalKey _childKey = GlobalKey();
  HomeDestination _destination = HomeDestination.devices;
  void _navigate(HomeDestination value) {
    if (_destination == value) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _destination = value);
    if (value == HomeDestination.assist &&
        gFFI.peerTabModel.isVisibleEnabled[PeerTabIndex.recent.index]) {
      bind.mainLoadRecentPeers();
    }
    if (value == HomeDestination.devices ||
        value == HomeDestination.favorites) {
      _loadWorkspacePeers();
    }
  }

  void _loadWorkspacePeers() {
    final visible = gFFI.peerTabModel.isVisibleEnabled;
    if (visible[PeerTabIndex.recent.index]) bind.mainLoadRecentPeers();
    if (visible[PeerTabIndex.fav.index]) bind.mainLoadFavPeers();
    if (visible[PeerTabIndex.lan.index]) bind.mainLoadLanPeers();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (DesktopHomePage.usesWorkspace) return _buildWorkspace(context);
    final isIncomingOnly = bind.isIncomingOnly();
    return _buildBlock(
        child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        buildLeftPane(context),
        if (!isIncomingOnly) const VerticalDivider(width: 1),
        if (!isIncomingOnly) Expanded(child: buildRightPane(context)),
      ],
    ));
  }

  Widget _buildWorkspace(BuildContext context) {
    final peerModel = gFFI.peerTabModel;
    return _buildBlock(
      child: AnimatedBuilder(
        animation: peerModel,
        builder: (context, _) {
          final favorites = peerModel.isVisibleEnabled[PeerTabIndex.fav.index];
          final destination =
              !favorites && _destination == HomeDestination.favorites
                  ? HomeDestination.devices
                  : _destination;
          if (isMacOS || isWindows) {
            return _MacWorkspace(host: this, page: destination, favorites: favorites);
          }
          return DesktopWorkspace(
            destination: destination,
            onNavigate: _navigate,
            label: translate,
            showFavorites: favorites,
            onSettings:
                bind.isDisableSettings() ? null : DesktopTabPage.onAddSetting,
            onManage: destination == HomeDestination.devices ||
                    destination == HomeDestination.favorites
                ? () => _navigate(HomeDestination.manage)
                : null,
            status: const OnlineStatusWidget(),
            body: Stack(
              fit: StackFit.expand,
              children: [
                Offstage(
                  offstage: destination != HomeDestination.assist,
                  child: ExcludeFocus(
                    excluding: destination != HomeDestination.assist,
                    child: _buildAssistance(context),
                  ),
                ),
                if (destination == HomeDestination.manage)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 14, 0),
                    child: PeerTabPage(),
                  )
                else if (destination != HomeDestination.assist)
                  _buildDevices(context,
                      favoritesOnly: destination == HomeDestination.favorites),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildAssistance(BuildContext context) => WorkspaceAssistance(
        localDevice: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildDeviceHeader(context),
              buildPresetPasswordWarning(),
              LayoutBuilder(builder: (context, constraints) {
                if (constraints.maxWidth < 450) {
                  return Column(children: [
                    buildIDBoard(context),
                    buildPasswordBoard(context),
                  ]);
                }
                return Row(children: [
                  Expanded(child: buildIDBoard(context)),
                  Expanded(child: buildPasswordBoard(context)),
                ]);
              }),
              Obx(() => buildHelpCards(stateGlobal.updateUrl.value)),
              const SizedBox(height: 4),
            ],
          ),
        ),
        remoteDevice: const ConnectionPage(assistOnly: true),
      );

  Widget _savedDeviceRow(BuildContext context, SavedAccountPeer peer) {
    final ref = SavedDeviceRef(peer.id, deviceKey: peer.deviceKey);
    final status = devicePresence(context, peer.id, peer.online,
        deviceKey: peer.deviceKey);
    return WorkspaceDeviceRow(
      name: peer.hostname.isEmpty ? peer.id : peer.hostname,
      detail: '${peer.platform} · ${peer.id} · $status',
      icon: isMobileAccountPeer(peer)
          ? Icons.phone_android_outlined
          : Icons.desktop_windows_outlined,
      action: Row(mainAxisSize: MainAxisSize.min, children: [
        if (peer.routeConflict)
          IconButton(
            tooltip: translate('Details'),
            icon: const Icon(Icons.info_outline),
            onPressed: () => openDeviceInformation(context, ref),
          ),
        RemoveSavedDevice(peer.id, deviceKey: peer.deviceKey, closeDetails: false),
        TextButton(
          onPressed: peer.online ? () {
            if (ref.canConnect) connect(context, peer.id);
          } : null,
          child: Text(translate('Connect')),
        ),
      ]),
    );
  }

  Widget _buildDevices(BuildContext context, {required bool favoritesOnly}) {
    final favorites = gFFI.favoritePeersModel;
    final visible = gFFI.peerTabModel.isVisibleEnabled;
    if (!favoritesOnly) {
      return ListenableBuilder(
        listenable: Listenable.merge([miaoAccount, gFFI.serverModel.serverId]),
        builder: (context, _) {
          final owner = gFFI.userModel.userName.value;
          final peers = savedAccountPeers(
              miaoAccount.failed ? null : miaoAccount.directoryFor(owner),
              owner,
              gFFI.serverModel.serverId.text);
          return ListView(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 24),
            children: [
              if (peers.isEmpty) const SavedDevicesPlaceholder(),
              if (peers.isNotEmpty)
                WorkspaceDeviceSection(
                  title: '${translate('My devices')} (${peers.length})',
                  rows: [
                    for (final peer in peers) _savedDeviceRow(context, peer),
                  ],
                ),
            ],
          );
        },
      );
    }
    return AnimatedBuilder(
      animation: favorites,
      builder: (context, _) {
        final seen = <String>{};
        final entries = <Widget>[];
        void section(String name, Iterable<Widget> rows) {
          if (rows.isEmpty) return;
          entries.add(WorkspaceDeviceSection(
              title: translate(name), rows: rows.toList()));
        }

        Iterable<Widget> peerRows(Peers model, String source) => model.peers
                .where((peer) => peer.id.isNotEmpty && seen.add(peer.id))
                .map((peer) {
              final name = peer.alias.isNotEmpty
                  ? peer.alias
                  : (peer.hostname.isNotEmpty ? peer.hostname : peer.id);
              return WorkspaceDeviceRow(
                name: name,
                detail: '${translate(source)} · ${peer.id}',
                icon: peer.platform.toLowerCase() == 'android'
                    ? Icons.phone_android_outlined
                    : Icons.desktop_windows_outlined,
                action: TextButton(
                  onPressed: () => connect(context, peer.id),
                  child: Text(translate('Connect')),
                ),
              );
            }).toList();

        if (visible[PeerTabIndex.fav.index]) {
          section('Favorite devices', peerRows(favorites, 'Favorites'));
        }
        if (entries.isEmpty) {
          entries.add(Padding(
            padding: const EdgeInsets.symmetric(vertical: 72),
            child: Center(
                child: Text(
              translate('No favorite devices'),
              style: Theme.of(context).textTheme.bodySmall,
            )),
          ));
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 24),
          children: entries,
        );
      },
    );
  }

  Widget _buildBlock({required Widget child}) {
    // The workspace keeps browsing available and checks sensitive actions
    // individually. Other home layouts retain the existing protection.
    if (isMacOS && DesktopHomePage.usesWorkspace) return child;
    final protected = buildRemoteBlock(
        block: _block, mask: true, use: canBeBlocked, child: child);
    if (!isMacOS) return protected;
    return Stack(fit: StackFit.expand, children: [
      protected,
      Obx(() => !_block.value ? const SizedBox.shrink() : IgnorePointer(
        child: Center(child: Card(child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(Localizations.localeOf(context).languageCode == 'zh'
              ? '此窗口受远程操作保护。请在 Mac 本机检查「设置 → 安全 → 允许远程修改配置」和访问权限。'
              : 'Remote interaction is restricted. Check Settings → Security → Enable remote configuration modification and access permissions on this Mac.',
              textAlign: TextAlign.center),
        ))),
      )),
    ]);
  }

  Widget buildLeftPane(BuildContext context) {
    final isIncomingOnly = bind.isIncomingOnly();
    final isOutgoingOnly = bind.isOutgoingOnly();
    final children = <Widget>[
      if (!isOutgoingOnly) buildPresetPasswordWarning(),
      if (bind.isCustomClient()) ...[
        Align(alignment: Alignment.center, child: loadPowered(context)),
        Align(alignment: Alignment.center, child: loadLogo()),
      ],
      if (isOutgoingOnly)
        Padding(
          padding: const EdgeInsets.all(18),
          child: Text(translate("outgoing_only_desk_tip"),
              style: Theme.of(context).textTheme.bodySmall),
        )
      else ...[
        _buildDeviceHeader(context),
        buildIDBoard(context),
        buildPasswordBoard(context),
      ],
      FutureBuilder<Widget>(
        future: Future.value(
            Obx(() => buildHelpCards(stateGlobal.updateUrl.value))),
        builder: (_, data) {
          if (data.hasData) {
            if (isIncomingOnly) {
              if (isInHomePage()) {
                Future.delayed(Duration(milliseconds: 300), () {
                  _updateWindowSize();
                });
              }
            }
            return data.data!;
          } else {
            return const Offstage();
          }
        },
      ),
    ];
    if (isIncomingOnly) {
      children.addAll([
        Divider(),
        OnlineStatusWidget(
          onSvcStatusChanged: () {
            if (isInHomePage()) {
              Future.delayed(Duration(milliseconds: 300), () {
                _updateWindowSize();
              });
            }
          },
        ).marginOnly(bottom: 6, right: 6)
      ]);
    }
    final textColor = Theme.of(context).textTheme.titleLarge?.color;
    return ChangeNotifierProvider.value(
      value: gFFI.serverModel,
      child: Container(
        width: isIncomingOnly ? 280.0 : 200.0,
        color: Theme.of(context).colorScheme.background,
        child: Stack(
          children: [
            SingleChildScrollView(
              controller: _leftPaneScrollController,
              padding: EdgeInsets.only(bottom: isOutgoingOnly ? 34 : 8),
              child: Column(key: _childKey, children: children),
            ),
            if (isOutgoingOnly)
              Positioned(
                bottom: 6,
                left: 12,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: InkWell(
                    child: Obx(
                      () => Icon(
                        Icons.settings,
                        color: _editHover.value
                            ? textColor
                            : Colors.grey.withOpacity(0.5),
                        size: 22,
                      ),
                    ),
                    onTap: () => {
                      if (DesktopSettingPage.tabKeys.isNotEmpty)
                        {
                          DesktopSettingPage.switch2page(
                              DesktopSettingPage.tabKeys[0])
                        }
                    },
                    onHover: (value) => _editHover.value = value,
                  ),
                ),
              )
          ],
        ),
      ),
    );
  }

  buildRightPane(BuildContext context) {
    return Container(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: ConnectionPage(),
    );
  }

  Widget _buildDeviceHeader(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 10, 10),
      child: Row(
        children: [
          Icon(Icons.desktop_windows_outlined,
              size: 17, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(translate("Your Desktop"),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w600)),
          ),
          buildPopupMenu(context),
        ],
      ),
    );
  }

  Widget buildIDBoard(BuildContext context) {
    final model = gFFI.serverModel;
    final theme = Theme.of(context);
    void copy() {
      final id = model.serverId.text;
      if (id.isEmpty) return;
      Clipboard.setData(ClipboardData(text: id));
      showToast(translate("Copied"));
    }

    return DesktopHomeDeviceCard(
      label: translate("ID"),
      copyLabel: translate('Copy to clipboard'),
      onCopy: copy,
      idField: GestureDetector(
        onDoubleTap: copy,
        child: TextFormField(
          controller: model.serverId,
          readOnly: true,
          decoration: const InputDecoration(
              isDense: true,
              border: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(vertical: 5)),
          style: theme.textTheme.titleLarge?.copyWith(fontSize: 18),
        ).workaroundFreezeLinuxMint(),
      ),
    );
  }

  Widget buildPopupMenu(BuildContext context) {
    final textColor = Theme.of(context).textTheme.titleLarge?.color;
    RxBool hover = false.obs;
    return InkWell(
      onTap: DesktopTabPage.onAddSetting,
      child: Tooltip(
        message: translate('Settings'),
        child: Obx(
          () => CircleAvatar(
            radius: 15,
            backgroundColor: hover.value
                ? Theme.of(context).scaffoldBackgroundColor
                : Theme.of(context).colorScheme.background,
            child: Icon(
              Icons.more_vert_outlined,
              size: 20,
              color: hover.value ? textColor : textColor?.withOpacity(0.5),
            ),
          ),
        ),
      ),
      onHover: (value) => hover.value = value,
    );
  }

  buildPasswordBoard(BuildContext context) {
    return ChangeNotifierProvider.value(
        value: gFFI.serverModel,
        child: Consumer<ServerModel>(
          builder: (context, model, child) {
            return buildPasswordBoard2(context, model);
          },
        ));
  }

  buildPasswordBoard2(BuildContext context, ServerModel model) {
    RxBool refreshHover = false.obs;
    RxBool editHover = false.obs;
    final textColor = Theme.of(context).textTheme.titleLarge?.color;
    final showOneTime = model.approveMode != 'click' &&
        model.verificationMethod != kUsePermanentPassword;
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 10, 11, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AutoSizeText(
                    translate("One-time Password"),
                    style: TextStyle(
                        fontSize: 14, color: textColor?.withOpacity(0.5)),
                    maxLines: 1,
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onDoubleTap: () {
                            if (showOneTime) {
                              Clipboard.setData(
                                  ClipboardData(text: model.serverPasswd.text));
                              showToast(translate("Copied"));
                            }
                          },
                          child: TextFormField(
                            controller: model.serverPasswd,
                            readOnly: true,
                            decoration: InputDecoration(
                              border: InputBorder.none,
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(vertical: 6),
                            ),
                            style: TextStyle(fontSize: 15),
                          ).workaroundFreezeLinuxMint(),
                        ),
                      ),
                      if (showOneTime && DesktopHomePage.usesWorkspace)
                        IconButton(
                          tooltip: translate('Copy to clipboard'),
                          icon:
                              const Icon(Icons.content_copy_outlined, size: 16),
                          onPressed: () {
                            Clipboard.setData(
                                ClipboardData(text: model.serverPasswd.text));
                            showToast(translate('Copied'));
                          },
                        ),
                      if (showOneTime)
                        AnimatedRotationWidget(
                          onPressed: () => bind.mainUpdateTemporaryPassword(),
                          child: Tooltip(
                            message: translate('Refresh Password'),
                            child: Obx(() => RotatedBox(
                                quarterTurns: 2,
                                child: Icon(
                                  Icons.refresh,
                                  color: refreshHover.value
                                      ? textColor
                                      : Color(0xFFDDDDDD),
                                  size: 22,
                                ))),
                          ),
                          onHover: (value) => refreshHover.value = value,
                        ).marginOnly(right: 8, top: 4),
                      if (!bind.isDisableSettings() &&
                          (!(isMacOS || isWindows) ||
                              (DesktopSettingPage.tabKeys.contains(SettingsTabKey.safety) &&
                                  !isChangePermanentPasswordDisabled())))
                        InkWell(
                          child: Tooltip(
                            message: translate(isMacOS || isWindows
                                ? 'Set custom verification code'
                                : 'Change Password'),
                            child: Obx(
                              () => Icon(
                                Icons.edit,
                                color: editHover.value
                                    ? textColor
                                    : Color(0xFFDDDDDD),
                                size: 22,
                              ).marginOnly(right: 8, top: 4),
                            ),
                          ),
                          onTap: isMacOS || isWindows
                              ? () => editDesktopVerificationCode(context)
                              : () => DesktopSettingPage.switch2page(
                                  SettingsTabKey.safety),
                          onHover: (value) => editHover.value = value,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget buildHelpCards(String updateUrl) {
    if (isWindows &&
        !bind.isDisableInstallation() &&
        bind.mainIsInstalled() &&
        !bind.isOutgoingOnly() &&
        !mainGetBoolOptionSync(kOptionStopService) &&
        !bind.mainIsInstalledDaemon(prompt: false)) {
      return buildInstallCard("", "install_daemon_tip", "Install", () async {
        await rustDeskWinManager.closeAllSubWindows();
        await start_service(true);
      });
    }
    if (!bind.isCustomClient() &&
        updateUrl.isNotEmpty &&
        !isCardClosed &&
        bind.mainUriPrefixSync().contains('rustdesk')) {
      final isToUpdate = (isWindows || isMacOS) && bind.mainIsInstalled();
      String btnText = isToUpdate ? 'Update' : 'Download';
      GestureTapCallback onPressed = () async {
        final Uri url = Uri.parse('https://rustdesk.com/download');
        await launchUrl(url);
      };
      if (isToUpdate) {
        onPressed = () {
          handleUpdate(updateUrl);
        };
      }
      return buildInstallCard(
          "Status",
          "${translate("new-version-of-{$appDisplayName}-tip")} (${bind.mainGetNewVersion()}).",
          btnText,
          onPressed,
          closeButton: true,
          help: isToUpdate ? 'Changelog' : null,
          link: isToUpdate
              ? 'https://github.com/rustdesk/rustdesk/releases/tag/${bind.mainGetNewVersion()}'
              : null);
    }
    if (systemError.isNotEmpty) {
      return buildInstallCard("", systemError, "", () {});
    }

    if (isWindows && !bind.isDisableInstallation()) {
      if (!bind.mainIsInstalled()) {
        return buildInstallCard(
            "", bind.isOutgoingOnly() ? "" : "install_tip", "Install",
            () async {
          await rustDeskWinManager.closeAllSubWindows();
          bind.mainGotoInstall();
        });
      } else if (bind.mainIsInstalledLowerVersion()) {
        return buildInstallCard(
            "Status", "Your installation is lower version.", "Click to upgrade",
            () async {
          await rustDeskWinManager.closeAllSubWindows();
          bind.mainUpdateMe();
        });
      }
    } else if (isMacOS) {
      final isOutgoingOnly = bind.isOutgoingOnly();
      if (!(isOutgoingOnly || bind.mainIsCanScreenRecording(prompt: false))) {
        return buildInstallCard("Permissions", "config_screen", "Configure",
            () async {
          bind.mainIsCanScreenRecording(prompt: true);
          // macOS shows the request prompt only once per app, so later
          // presses would do nothing without opening the settings pane.
          launchUrl(Uri.parse(
              'x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture'));
          watchIsCanScreenRecording = true;
        }, help: 'Help', link: translate("doc_mac_permission"));
      } else if (!isOutgoingOnly && !bind.mainIsProcessTrusted(prompt: false)) {
        return buildInstallCard("Permissions", "config_acc", "Configure",
            () async {
          bind.mainIsProcessTrusted(prompt: true);
          watchIsProcessTrust = true;
        }, help: 'Help', link: translate("doc_mac_permission"));
      } else if (!bind.mainIsCanInputMonitoring(prompt: false)) {
        return buildInstallCard("Permissions", "config_input", "Configure",
            () async {
          bind.mainIsCanInputMonitoring(prompt: true);
          watchIsInputMonitoring = true;
        }, help: 'Help', link: translate("doc_mac_permission"));
      } else if (!isOutgoingOnly &&
          !svcStopped.value &&
          bind.mainIsInstalled() &&
          !bind.mainIsInstalledDaemon(prompt: false)) {
        return buildInstallCard("", "install_daemon_tip", "Install", () async {
          bind.mainIsInstalledDaemon(prompt: true);
        });
      }
      //// Disable microphone configuration for macOS. We will request the permission when needed.
      // else if ((await osxCanRecordAudio() !=
      //     PermissionAuthorizeType.authorized)) {
      //   return buildInstallCard("Permissions", "config_microphone", "Configure",
      //       () async {
      //     osxRequestAudio();
      //     watchIsCanRecordAudio = true;
      //   });
      // }
    } else if (isLinux) {
      if (bind.isOutgoingOnly()) {
        return Container();
      }
      final LinuxCards = <Widget>[];
      final drmSupported = bind.mainIsInstalled() &&
          bind.mainGetCommonSync(key: 'is-drm-capture-supported') == 'true';
      if (drmSupported && mainGetBoolOptionSync(kOptionAllowDrmCapture)) {
        // DRM capture reaches the session and the login screen: no warning.
      } else if (drmSupported &&
          !isOptionFixed(kOptionAllowDrmCapture) &&
          !bind.isDisableSettings()) {
        final currentIsWayland = bind.mainCurrentIsWayland();
        if (currentIsWayland || bind.mainIsLoginWayland()) {
          LinuxCards.add(buildInstallCard(
              "Warning",
              currentIsWayland ? "wayland-drm-tip" : "login-wayland-drm-tip",
              "Enable", () async {
            await mainSetBoolOption(kOptionAllowDrmCapture, true);
            setState(() {});
          },
              marginTop: LinuxCards.isEmpty ? 20.0 : 5.0,
              help: 'Help',
              link: currentIsWayland
                  ? 'https://rustdesk.com/docs/en/client/linux/#x11-required'
                  : 'https://rustdesk.com/docs/en/client/linux/#login-screen'));
        }
      } else if (bind.mainCurrentIsWayland()) {
        LinuxCards.add(buildInstallCard(
            "Warning", "wayland_experiment_tip", "", () async {},
            marginTop: LinuxCards.isEmpty ? 20.0 : 5.0,
            help: 'Help',
            link: 'https://rustdesk.com/docs/en/client/linux/#x11-required'));
      } else if (bind.mainIsLoginWayland()) {
        LinuxCards.add(buildInstallCard("Warning",
            "Login screen using Wayland is not supported", "", () async {},
            marginTop: LinuxCards.isEmpty ? 20.0 : 5.0,
            help: 'Help',
            link: 'https://rustdesk.com/docs/en/client/linux/#login-screen'));
      }
      if (LinuxCards.isNotEmpty) {
        return Column(
          children: LinuxCards,
        );
      }
    }
    if (bind.isIncomingOnly()) {
      final quitButtonText =
          bind.mainGetBuildinOption(key: kOptionQuitButtonText).trim();
      return Align(
        alignment: Alignment.centerRight,
        child: OutlinedButton(
          onPressed: () {
            SystemNavigator.pop(); // Close the application
            // https://github.com/flutter/flutter/issues/66631
            if (isWindows) {
              exit(0);
            }
          },
          child:
              Text(quitButtonText.isEmpty ? translate('Quit') : quitButtonText),
        ),
      ).marginAll(14);
    }
    return Container();
  }

  Widget buildInstallCard(String title, String content, String btnText,
      GestureTapCallback onPressed,
      {double marginTop = 20.0,
      String? help,
      String? link,
      bool? closeButton,
      String? closeOption}) {
    if (bind.mainGetBuildinOption(key: kOptionHideHelpCards) == 'Y' &&
        content != 'install_daemon_tip') {
      return const SizedBox();
    }
    void closeCard() async {
      if (closeOption != null) {
        await bind.mainSetLocalOption(key: closeOption, value: 'N');
        if (bind.mainGetLocalOption(key: closeOption) == 'N') {
          setState(() {
            isCardClosed = true;
          });
        }
      } else {
        setState(() {
          isCardClosed = true;
        });
      }
    }

    return DesktopHomeNotice(
      title: translate(title.isEmpty ? 'Status' : title),
      content: content.isEmpty ? '' : translate(content),
      onClose: closeButton == true ? closeCard : null,
      closeLabel: translate('Close'),
      topSpacing: marginTop.clamp(6, 12).toDouble(),
      actions: [
        if (btnText.isNotEmpty)
          TextButton(onPressed: onPressed, child: Text(translate(btnText))),
        if (help != null && link != null)
          TextButton(
            onPressed: () async => launchUrl(Uri.parse(link)),
            child: Text(translate(help)),
          ),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    if (DesktopHomePage.usesWorkspace) _loadWorkspacePeers();
    _updateTimer = periodic_immediate(const Duration(seconds: 1), () async {
      await gFFI.serverModel.fetchID();
      final error = await bind.mainGetError();
      if (systemError != error) {
        systemError = error;
        setState(() {});
      }
      final v = await mainGetBoolOption(kOptionStopService);
      if (v != svcStopped.value) {
        svcStopped.value = v;
        setState(() {});
      }
      if (watchIsCanScreenRecording) {
        if (bind.mainIsCanScreenRecording(prompt: false)) {
          watchIsCanScreenRecording = false;
          setState(() {});
        }
      }
      if (watchIsProcessTrust) {
        if (bind.mainIsProcessTrusted(prompt: false)) {
          watchIsProcessTrust = false;
          setState(() {});
        }
      }
      if (watchIsInputMonitoring) {
        if (bind.mainIsCanInputMonitoring(prompt: false)) {
          watchIsInputMonitoring = false;
          // Do not notify for now.
          // Monitoring may not take effect until the process is restarted.
          // rustDeskWinManager.call(
          //     WindowType.RemoteDesktop, kWindowDisableGrabKeyboard, '');
          setState(() {});
        }
      }
      if (watchIsCanRecordAudio) {
        if (isMacOS) {
          Future.microtask(() async {
            if ((await osxCanRecordAudio() ==
                PermissionAuthorizeType.authorized)) {
              watchIsCanRecordAudio = false;
              setState(() {});
            }
          });
        } else {
          watchIsCanRecordAudio = false;
          setState(() {});
        }
      }
    });
    Get.put<RxBool>(svcStopped, tag: 'stop-service');
    if (isMacOS && DesktopHomePage.usesWorkspace &&
        !bind.mainIsInstalledDaemon(prompt: false)) {
      _installMacStatusMenu();
    } else {
      rustDeskWinManager.registerActiveWindowListener(onActiveWindowChanged);
    }

    screenToMap(window_size.Screen screen) => {
          'frame': {
            'l': screen.frame.left,
            't': screen.frame.top,
            'r': screen.frame.right,
            'b': screen.frame.bottom,
          },
          'visibleFrame': {
            'l': screen.visibleFrame.left,
            't': screen.visibleFrame.top,
            'r': screen.visibleFrame.right,
            'b': screen.visibleFrame.bottom,
          },
          'scaleFactor': screen.scaleFactor,
        };

    bool isChattyMethod(String methodName) {
      switch (methodName) {
        case kWindowBumpMouse:
          return true;
      }

      return false;
    }

    rustDeskWinManager.setMethodHandler((call, fromWindowId) async {
      // Wallpaper bytes are private session data and must never reach the window log.
      if (call.method == 'miaoWallpaperScope') {
        if (fromWindowId <= 0 || call.arguments is! String) return null;
        final id = call.arguments as String;
        return isMacOS || isWindows
            ? miaoAccount.verifiedSessionWallpaperScope(id)
            : miaoAccount.sessionWallpaperScope(id);
      }
      if (call.method == 'miaoSessionWallpaper') {
        final args = call.arguments;
        if (fromWindowId > 0 && args is Map && args['id'] is String &&
            args['key'] is String && args['generation'] is int && args['jpeg'] is String) {
          await miaoAccount.cacheSessionWallpaper(args['id'] as String,
              args['key'] as String, args['generation'] as int, args['jpeg'] as String);
        }
        return null;
      }
      if (!isChattyMethod(call.method)) {
        debugPrint(
            "[Main] call ${call.method} with args ${call.arguments} from window $fromWindowId");
      }
      if (call.method == kWindowMainWindowOnTop) {
        windowOnTop(null);
      } else if (call.method == 'hasStatusMenu') {
        return DesktopHomePage.hasStatusMenu;
      } else if (call.method == MacSettingsWindow.sessionShortcutsMethod) {
        await MacSettingsWindow.openSessionShortcuts();
      } else if (call.method == kWindowRefreshCurrentUser) {
        gFFI.userModel.refreshCurrentUser();
      } else if (call.method == kWindowGetScreenList) {
        return jsonEncode(
            (await window_size.getScreenList()).map(screenToMap).toList());
      } else if (call.method == kWindowActionRebuild) {
        reloadCurrentWindow();
      } else if (call.method == kWindowEventShow) {
        await rustDeskWinManager.registerActiveWindow(call.arguments["id"]);
      } else if (call.method == kWindowEventHide) {
        await rustDeskWinManager.unregisterActiveWindow(call.arguments['id']);
      } else if (call.method == kWindowConnect) {
        await connectMainDesktop(
          call.arguments['id'],
          isFileTransfer: call.arguments['isFileTransfer'],
          isViewCamera: call.arguments['isViewCamera'],
          isTerminal: call.arguments['isTerminal'],
          isTcpTunneling: call.arguments['isTcpTunneling'],
          isRDP: call.arguments['isRDP'],
          password: call.arguments['password'],
          forceRelay: call.arguments['forceRelay'],
          connToken: call.arguments['connToken'],
          loginMethod: call.arguments['loginMethod'] ?? '',
        );
      } else if (call.method == kWindowBumpMouse) {
        return RdPlatformChannel.instance
            .bumpMouse(dx: call.arguments['dx'], dy: call.arguments['dy']);
      } else if (call.method == kWindowEventMoveTabToNewWindow) {
        final args = call.arguments.split(',');
        int? windowId;
        try {
          windowId = int.parse(args[0]);
        } catch (e) {
          debugPrint("Failed to parse window id '${call.arguments}': $e");
        }
        WindowType? windowType;
        try {
          windowType = WindowType.values.byName(args[3]);
        } catch (e) {
          debugPrint("Failed to parse window type '${call.arguments}': $e");
        }
        if (windowId != null && windowType != null) {
          await rustDeskWinManager.moveTabToNewWindow(
              windowId, args[1], args[2], windowType);
        }
      } else if (call.method == kWindowEventOpenMonitorSession) {
        final args = jsonDecode(call.arguments);
        final windowId = args['window_id'] as int;
        final peerId = args['peer_id'] as String;
        final display = args['display'] as int;
        final displayCount = args['display_count'] as int;
        final windowType = args['window_type'] as int;
        final screenRect = parseParamScreenRect(args);
        await rustDeskWinManager.openMonitorSession(
            windowId, peerId, display, displayCount, screenRect, windowType);
      } else if (call.method == kWindowEventRemoteWindowCoords) {
        final windowId = int.tryParse(call.arguments);
        if (windowId != null) {
          return jsonEncode(
              await rustDeskWinManager.getOtherRemoteWindowCoords(windowId));
        }
      }
    });
    _uniLinksSubscription = listenUniLinks();

    if (bind.isIncomingOnly()) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _updateWindowSize();
      });
    }
    WidgetsBinding.instance.addObserver(this);
  }

  _updateWindowSize() {
    RenderObject? renderObject = _childKey.currentContext?.findRenderObject();
    if (renderObject == null) {
      return;
    }
    if (renderObject is RenderBox) {
      final size = renderObject.size;
      if (size != imcomingOnlyHomeSize) {
        imcomingOnlyHomeSize = size;
        windowManager.setSize(getIncomingOnlyHomeSize());
      }
    }
  }

  @override
  void dispose() {
    _uniLinksSubscription?.cancel();
    Get.delete<RxBool>(tag: 'stop-service');
    _updateTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      if (!isMacOS || !DesktopHomePage.usesWorkspace) {
        shouldBeBlocked(_block, canBeBlocked);
      }
    }
  }
}

void setPasswordDialog({VoidCallback? notEmptyCallback}) async {
  final p0 = TextEditingController(text: "");
  final p1 = TextEditingController(text: "");
  var errMsg0 = "";
  var errMsg1 = "";
  final localPasswordSet =
      (await bind.mainGetCommon(key: "local-permanent-password-set")) == "true";
  final permanentPasswordSet =
      (await bind.mainGetCommon(key: "permanent-password-set")) == "true";
  final presetPassword = permanentPasswordSet && !localPasswordSet;
  var canSubmit = false;
  final RxString rxPass = "".obs;
  final rules = [
    DigitValidationRule(),
    UppercaseValidationRule(),
    LowercaseValidationRule(),
    // SpecialCharacterValidationRule(),
    MinCharactersValidationRule(8),
  ];
  final maxLength = bind.mainMaxEncryptLen();
  final statusTip = localPasswordSet
      ? translate('password-hidden-tip')
      : (presetPassword ? translate('preset-password-in-use-tip') : '');
  final showStatusTipOnMobile =
      statusTip.isNotEmpty && !isDesktop && !isWebDesktop;

  gFFI.dialogManager.show((setState, close, context) {
    updateCanSubmit() {
      canSubmit = p0.text.trim().isNotEmpty || p1.text.trim().isNotEmpty;
    }

    submit() async {
      if (!canSubmit) {
        return;
      }
      setState(() {
        errMsg0 = "";
        errMsg1 = "";
      });
      final pass = p0.text.trim();
      if (pass.isNotEmpty) {
        final Iterable violations = rules.where((r) => !r.validate(pass));
        if (violations.isNotEmpty) {
          setState(() {
            errMsg0 =
                '${translate('Prompt')}: ${violations.map((r) => r.name).join(', ')}';
          });
          return;
        }
      }
      if (p1.text.trim() != pass) {
        setState(() {
          errMsg1 =
              '${translate('Prompt')}: ${translate("The confirmation is not identical.")}';
        });
        return;
      }
      final ok = await bind.mainSetPermanentPasswordWithResult(password: pass);
      if (!ok) {
        setState(() {
          errMsg0 = '${translate('Prompt')}: ${translate("Failed")}';
        });
        return;
      }
      if (pass.isNotEmpty) {
        notEmptyCallback?.call();
      }
      close();
    }

    return CustomAlertDialog(
      title: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.key, color: MyTheme.accent),
          Text(translate("Set Password")).paddingOnly(left: 10),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 500),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: showStatusTipOnMobile ? 0.0 : 6.0,
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    obscureText: true,
                    decoration: InputDecoration(
                        labelText: translate('Password'),
                        errorText: errMsg0.isNotEmpty ? errMsg0 : null),
                    controller: p0,
                    autofocus: true,
                    onChanged: (value) {
                      rxPass.value = value.trim();
                      setState(() {
                        errMsg0 = '';
                        updateCanSubmit();
                      });
                    },
                    maxLength: maxLength,
                  ).workaroundFreezeLinuxMint(),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(child: PasswordStrengthIndicator(password: rxPass)),
              ],
            ).marginOnly(top: 2, bottom: showStatusTipOnMobile ? 2 : 8),
            SizedBox(
              height: showStatusTipOnMobile ? 0.0 : 8.0,
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    obscureText: true,
                    decoration: InputDecoration(
                        labelText: translate('Confirmation'),
                        errorText: errMsg1.isNotEmpty ? errMsg1 : null),
                    controller: p1,
                    onChanged: (value) {
                      setState(() {
                        errMsg1 = '';
                        updateCanSubmit();
                      });
                    },
                    maxLength: maxLength,
                  ).workaroundFreezeLinuxMint(),
                ),
              ],
            ),
            if (statusTip.isNotEmpty)
              Row(
                children: [
                  Icon(Icons.info, color: Colors.amber, size: 18)
                      .marginOnly(right: 6),
                  Expanded(
                      child: Text(
                    statusTip,
                    style: const TextStyle(fontSize: 13, height: 1.1),
                  ))
                ],
              ).marginOnly(top: 6, bottom: 2),
            SizedBox(
              height: showStatusTipOnMobile ? 0.0 : 8.0,
            ),
            Obx(() => Wrap(
                  runSpacing: showStatusTipOnMobile ? 2.0 : 8.0,
                  spacing: 4,
                  children: rules.map((e) {
                    var checked = e.validate(rxPass.value.trim());
                    return Chip(
                        label: Text(
                          e.name,
                          style: TextStyle(
                              color: checked
                                  ? const Color(0xFF0A9471)
                                  : Color.fromARGB(255, 198, 86, 157)),
                        ),
                        backgroundColor: checked
                            ? const Color(0xFFD0F7ED)
                            : Color.fromARGB(255, 247, 205, 232));
                  }).toList(),
                ))
          ],
        ),
      ),
      actions: (() {
        final cancelButton = dialogButton(
          "Cancel",
          icon: Icon(Icons.close_rounded),
          onPressed: close,
          isOutline: true,
        );
        final removeButton = dialogButton(
          "Remove",
          icon: Icon(Icons.delete_outline_rounded),
          onPressed: () async {
            setState(() {
              errMsg0 = "";
              errMsg1 = "";
            });
            final ok =
                await bind.mainSetPermanentPasswordWithResult(password: "");
            if (!ok) {
              setState(() {
                errMsg0 = '${translate('Prompt')}: ${translate("Failed")}';
              });
              return;
            }
            close();
          },
          buttonStyle: ButtonStyle(
              backgroundColor: MaterialStatePropertyAll(Colors.red)),
        );
        final okButton = dialogButton(
          "OK",
          icon: Icon(Icons.done_rounded),
          onPressed: canSubmit ? submit : null,
        );
        if (!isDesktop && !isWebDesktop && localPasswordSet) {
          return [
            Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    cancelButton,
                    const SizedBox(width: 4),
                    removeButton,
                    const SizedBox(width: 4),
                    okButton,
                  ],
                ),
              ),
            ),
          ];
        }
        return [
          cancelButton,
          if (localPasswordSet) removeButton,
          okButton,
        ];
      })(),
      onSubmit: canSubmit ? submit : null,
      onCancel: close,
    );
  });
}
