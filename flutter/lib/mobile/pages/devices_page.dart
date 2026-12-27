import '../../common/widgets/saved_devices.dart';
import 'dart:async';
import 'dart:io' show File;

import 'package:flutter/cupertino.dart' show showCupertinoDialog;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/common/widgets/peer_card.dart';
import 'package:flutter_hbb/common/widgets/peer_tab_page.dart';
import 'package:flutter_hbb/common/widgets/peers_view.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/peer_tab_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';

import '../../common.dart';
import '../../models/miao_account.dart';
import '../../desktop/pages/workspace_directory.dart';
import '../../common/widgets/apple_device_badge.dart';
import '../device_cover.dart';
import '../favorite_devices.dart';
import '../widgets/add_favorite_device_dialog.dart';
import '../widgets/ios_workspace_style.dart';
import '../widgets/device_information.dart';

Future<void> _addFavorite(BuildContext context) async {
  final localId = await bind.mainGetMyId();
  final favorites = await bind.mainGetFav();
  if (!context.mounted) return;
  await showCupertinoDialog<void>(
    context: context,
    builder: (_) => AddFavoriteDeviceDialog(
      localId: localId,
      favorites: favorites,
      save: (id, name) async {
        final error = await addMobileFavorite(id, name);
        if (error == null && context.mounted) {
          peerSearchTextController.clear();
          peerSearchText.value = '';
        }
        return error;
      },
    ),
  );
}

/// Opens the existing peer management page without bypassing its tab settings.
void openMobilePeerList(BuildContext context, [PeerTabIndex? tab]) {
  final peerTabs = gFFI.peerTabModel;
  if (tab != null &&
      peerTabs.visibleEnabledOrderedIndexs.contains(tab.index) &&
      !isOptionFixed(kOptionPeerTabIndex)) {
    peerTabs.setCurrentTab(tab.index);
    unawaited(bind.setLocalFlutterOption(
        k: kOptionPeerTabIndex, v: tab.index.toString()));
  }

  if (isMobile) {
    peerSearchTextController.clear();
    peerSearchText.value = '';
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (context) {
      final theme = Theme.of(context);
      return Theme(
        data: isAndroid ? IosWorkspaceStyle.theme(theme) : theme,
        child: ListenableBuilder(
          listenable: peerTabs,
          child: const SafeArea(
            top: false,
            child: Padding(
              padding:
                  EdgeInsets.symmetric(horizontal: IosWorkspaceStyle.gutter),
              child: PeerTabPage(),
            ),
          ),
          builder: (context, child) {
            final title = tab == null
                ? translate('All devices')
                : switch (PeerTabIndex.values[peerTabs.currentTab]) {
                    PeerTabIndex.recent => translate('Recent connections'),
                    PeerTabIndex.fav => translate('Favorite devices'),
                    _ => peerTabs.tabTooltip(peerTabs.currentTab),
                  };
            return PopScope(
              canPop: !peerTabs.multiSelectionMode,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop && peerTabs.multiSelectionMode) {
                  peerTabs.setMultiSelectionMode(false);
                }
              },
              child: Scaffold(
                appBar: AppBar(
                  leadingWidth: IosWorkspaceStyle.gutter + 44,
                  leading: Padding(
                    padding: const EdgeInsetsDirectional.only(
                        start: IosWorkspaceStyle.gutter),
                    child: Center(
                      child: SizedBox.square(
                        dimension: 44,
                        child: Material(
                          color: Colors.transparent,
                          shape: CircleBorder(
                              side: BorderSide(
                                  color: IosWorkspaceStyle.divider(context))),
                          child: const BackButton(),
                        ),
                      ),
                    ),
                  ),
                  titleSpacing: 10,
                  title: Text(title, overflow: TextOverflow.ellipsis),
                  actions: [
                    if (peerTabs.currentTab == PeerTabIndex.fav.index &&
                        !peerTabs.multiSelectionMode &&
                        peerTabs.isVisibleEnabled[PeerTabIndex.fav.index])
                      Padding(
                        padding: const EdgeInsetsDirectional.only(
                            end: IosWorkspaceStyle.gutter),
                        child: IconButton(
                          tooltip: translate('Add favorite device'),
                          icon: const Icon(Icons.add_rounded),
                          color: IosWorkspaceStyle.accent,
                          onPressed: () => _addFavorite(context),
                        ),
                      ),
                  ],
                ),
                body: ElevatedButtonTheme(
                  data: ElevatedButtonThemeData(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: IosWorkspaceStyle.accent,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(140, 46),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.circular(IosWorkspaceStyle.radius),
                      ),
                    ),
                  ),
                  child: child!,
                ),
              ),
            );
          },
        ),
      );
    }));
    return;
  }

  Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Scaffold(
            appBar: AppBar(title: Text(translate('All devices'))),
            body: const Padding(
              padding: EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: PeerTabPage(),
            ),
          )));
}

class MobileDevicesPage extends StatefulWidget {
  const MobileDevicesPage({super.key, required this.onAssist});

  final VoidCallback onAssist;

  @override
  State<MobileDevicesPage> createState() => _MobileDevicesPageState();
}

class _MobileDevicesPageState extends State<MobileDevicesPage>
    with WidgetsBindingObserver {
  final _collapsedGroups = <String>{};
  String _filter = 'All devices';

  Future<void> _filterDevices() async {
    final generation = miaoAccount.generation;
    final selected = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min,
        children: [
          for (final option in ['All devices', 'Online', 'Offline'])
            ListTile(
              title: Text(translate(option)),
              trailing: _filter == option ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(sheet, option),
            ),
        ])),
    );
    if (mounted && selected != null && generation == miaoAccount.generation) {
      setState(() {
        _filter = selected;
        _collapsedGroups.clear();
      });
    }
  }

  Widget _emptyDevices(List<_DeviceEntry> entries) {
    if (entries.isEmpty) return const SavedDevicesPlaceholder();
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    return Center(child: TextButton(
        onPressed: () => setState(() => _filter = 'All devices'),
        child: Text(zh ? '没有符合条件的设备，查看全部设备' : 'No matches. Show all devices')));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance
        .addPostFrameCallback((_) => unawaited(_refreshPeers()));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshPeers());
    }
  }

  Future<void> _refreshPeers() async {
    await gFFI.userModel.refreshCurrentUser();
  }

  List<_DeviceEntry> _entries() {
    final owner = gFFI.userModel.userName.value;
    final directory = miaoAccount.failed ? null : miaoAccount.directoryFor(owner);
    final peers = savedAccountPeers(
        directory, owner, gFFI.serverModel.serverId.text);
    return [
      for (final peer in peers) _DeviceEntry(peer, PeerTabIndex.recent),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        gFFI.peerTabModel,
        gFFI.recentPeersModel,
        gFFI.favoritePeersModel,
        gFFI.lanPeersModel,
        gFFI.serverModel.serverId,
        mobileDeviceCovers,
        miaoAccount,
      ]),
      builder: (context, _) {
        final entries = _entries();
        final groups = <String, List<_DeviceEntry>>{
          'Online': [],
          'Offline': [],
          'Other devices': [],
        };
        for (final entry in entries) {
          final section = entry.peer.online
              ? 'Online'
              : entry.peer.offline
                  ? 'Offline'
                  : 'Other devices';
          if (_filter == 'All devices' || _filter == section) {
            groups[section]!.add(entry);
          }
        }
        if (isIOS || isAndroid) return _buildIosPage(context, entries, groups);
        return ColoredBox(
          color: _pageColor(context),
          child: RefreshIndicator(
            onRefresh: _refreshPeers,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
              children: [
                Row(children: [
                  Expanded(
                    child: Text(translate('My devices'),
                        style: Theme.of(context)
                            .textTheme
                            .headlineMedium
                            ?.copyWith(
                                color: Theme.of(context).colorScheme.onSurface,
                                fontWeight: FontWeight.bold)),
                  ),
                  TextButton.icon(
                    onPressed: _filterDevices,
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: Text(translate(_filter)),
                  ),
                ]),
                const SizedBox(height: 14),
                if (groups.values.every((group) => group.isEmpty)) _emptyDevices(entries),
                for (final group in groups.entries)
                  if (group.value.isNotEmpty) ...[
                    _SectionHeader(
                        title:
                            '${translate(group.key)} (${group.value.length})'),
                    const SizedBox(height: 8),
                    for (final entry in group.value)
                      _DeviceCard(
                          entry: entry,
                          offline: entry.peer.offline,
                          onTap: () => _openDetails(entry)),
                    const SizedBox(height: 16),
                  ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildIosPage(BuildContext context, List<_DeviceEntry> entries,
      Map<String, List<_DeviceEntry>> groups) {
    return ColoredBox(
      color: IosWorkspaceStyle.background(context),
      child: RefreshIndicator(
        onRefresh: _refreshPeers,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(
              IosWorkspaceStyle.gutter, 0, IosWorkspaceStyle.gutter, 28),
          children: [
            IosWorkspaceHeader(
              translate('My devices'),
              trailing: IosDeviceFilterButton(
                label: translate(_filter),
                onTap: _filterDevices,
              ),
            ),
            const SizedBox(height: 13),
            if (groups.values.every((group) => group.isEmpty)) _emptyDevices(entries),
            for (final group in groups.entries)
              if (group.value.isNotEmpty) ...[
                InkWell(
                  onTap: () => setState(() {
                    if (!_collapsedGroups.add(group.key)) {
                      _collapsedGroups.remove(group.key);
                    }
                  }),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                    child: Row(children: [
                      Text('${translate(switch (group.key) {
                        'Online' => 'Online devices',
                        'Offline' => 'Offline devices',
                        _ => group.key,
                      })} ${group.value.length}',
                          style: Theme.of(context)
                              .textTheme
                              .bodyMedium
                              ?.copyWith(
                                  color: IosWorkspaceStyle.secondaryText(
                                      context))),
                      const SizedBox(width: 6),
                      Icon(
                          _collapsedGroups.contains(group.key)
                              ? Icons.keyboard_arrow_down_rounded
                              : Icons.keyboard_arrow_up_rounded,
                          size: 18,
                          color: IosWorkspaceStyle.secondaryText(context)),
                    ]),
                  ),
                ),
                const SizedBox(height: 8),
                if (!_collapsedGroups.contains(group.key))
                  for (final entry in group.value)
                    _IosDeviceCard(
                      entry: entry,
                      onTap: () => _openDetails(entry),
                    ),
                const SizedBox(height: 14),
              ],
          ],
        ),
      ),
    );
  }

  void _openDetails(_DeviceEntry entry) {
    final device = entry.device;
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ListenableBuilder(
            listenable: miaoAccount,
            builder: (context, _) {
              final current = device.current != null
                  ? _entries().where((candidate) =>
                      candidate.peer.id == device.id &&
                      candidate.peer.deviceKey == device.deviceKey).singleOrNull
                  : null;
              if (current == null) {
                return Scaffold(
                    appBar: AppBar(),
                    body: Center(child: Text(translate('Device not found'))));
              }
              return _MobileDeviceDetailsPage(entry: current);
            })));
  }
}

enum _DeviceMenu { details, remove }

class _MobileDeviceDetailsPage extends StatelessWidget {
  const _MobileDeviceDetailsPage({required this.entry});

  final _DeviceEntry entry;

  @override
  Widget build(BuildContext context) {
    if (isMobile && !isWeb) return _buildIosPage(context);
    final peer = entry.peer;
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: _pageColor(context),
      appBar: AppBar(
        backgroundColor: _pageColor(context),
        foregroundColor: theme.colorScheme.onSurface,
        elevation: 0,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_deviceName(peer), maxLines: 1, overflow: TextOverflow.ellipsis),
          _ConnectionStatus(peer: peer, offline: peer.offline),
        ]),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Material(
              color: theme.colorScheme.primaryContainer,
              child: InkWell(
                onTap: () => _connect(context),
                child: AspectRatio(
                  aspectRatio: 16 / 10,
                  child: Stack(children: [
                    Positioned.fill(child: _DevicePreview(entry: entry, detail: true)),
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 16,
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: FilledButton.icon(
                            onPressed: () => _connect(context),
                            icon: const Icon(Icons.desktop_windows_outlined),
                            label: Text(translate('Enter desktop')),
                          ),
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
                child: _ActionTile(
              icon: Icons.folder_outlined,
              label: translate('Transfer file'),
              onTap: () => _connect(context, isFileTransfer: true),
            )),
            if (!isTerminalMenuHidden()) ...[
              const SizedBox(width: 10),
              Expanded(
                  child: _ActionTile(
                icon: Icons.terminal_rounded,
                label: translate('Terminal'),
                onTap: () => _connect(context, isTerminal: true),
              )),
            ],
            const SizedBox(width: 10),
            Expanded(
                child: _ActionTile(
              icon: Icons.more_horiz_rounded,
              label: translate('More'),
              onTap: () => _showMore(context),
            )),
          ]),
          RemoveSavedDevice(peer.id, deviceKey: peer.deviceKey),
        ],
      ),
    );
  }

  Widget _buildIosPage(BuildContext context) {
    final peer = entry.peer;
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: IosWorkspaceStyle.background(context),
      appBar: AppBar(
        backgroundColor: IosWorkspaceStyle.background(context),
        foregroundColor: theme.colorScheme.onSurface,
        elevation: 0,
        toolbarHeight: (MediaQuery.textScalerOf(context).scale(22) * 1.5 + 30)
            .clamp(66.0, double.infinity),
        automaticallyImplyLeading: false,
        titleSpacing: IosWorkspaceStyle.gutter,
        title: Row(children: [
          SizedBox.square(
            dimension: 44,
            child: Material(
              color: Colors.transparent,
              shape: CircleBorder(
                  side: BorderSide(color: IosWorkspaceStyle.divider(context))),
              child: const BackButton(),
            ),
          ),
          const SizedBox(width: 10),
          if (peer.hasOnlineStatus) ...[
            _IosStatusBadge(online: peer.online),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_deviceName(peer),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge
                        ?.copyWith(fontSize: 22, fontWeight: FontWeight.w600)),
                const SizedBox(height: 3),
                AppleDeviceBadge(platform: peer.platform, online: peer.online),
              ],
            ),
          ),
          _deviceMenu(context),
        ]),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
            IosWorkspaceStyle.gutter, 19, IosWorkspaceStyle.gutter, 32),
        children: [
          if (!peer.online) ...[
            if (entry.canPreview &&
                (miaoAccount.sessionWallpaperFor(peer.id) != null ||
                    miaoAccount.wallpaperFor(peer.id) != null))
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(IosWorkspaceStyle.radius),
                  child: AspectRatio(aspectRatio: 16 / 9,
                      child: _DevicePreview(entry: entry, contain: true, detail: true)),
                ),
              ),
            Text(devicePresence(context, peer.id, false, deviceKey: peer.deviceKey), textAlign: TextAlign.center),
          ],
          if (peer.online)
          ClipRRect(
            borderRadius: BorderRadius.circular(IosWorkspaceStyle.radius),
            child: Column(children: [
              Material(
                color: theme.colorScheme.primaryContainer,
                child: InkWell(
                  onTap: () => _connect(context),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Stack(fit: StackFit.expand, children: [
                      _DevicePreview(entry: entry, contain: true, detail: true),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.center,
                            end: Alignment.bottomCenter,
                            colors: [Colors.transparent, Colors.black45],
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: 24,
                        left: 12,
                        right: 12,
                        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Flexible(child: Text(translate('Enter desktop'),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleMedium?.copyWith(
                                color: Colors.white,
                                fontSize: 17, fontWeight: FontWeight.w500))),
                        const Icon(Icons.chevron_right_rounded, color: Colors.white, size: 18),
                        ])),
                    ]),
                  ),
                ),
              ),
              Material(
                color: IosWorkspaceStyle.surface(context),
                child: IntrinsicHeight(
                  child: Row(children: [
                    Expanded(
                      child: _IosActionTile(
                        icon: Icons.drive_file_move_outline,
                        label: translate('File transfer'),
                        onTap: () => _connect(context, isFileTransfer: true),
                      ),
                    ),
                    VerticalDivider(width: 1, indent: 12, endIndent: 12,
                        color: IosWorkspaceStyle.divider(context)),
                    Expanded(
                      child: _IosActionTile(
                        icon: Icons.smart_display_outlined,
                        label: translate('Viewing mode'),
                        onTap: () => _connect(context, loginMethod: iosViewingSession),
                      ),
                    ),
                    if (!isTerminalMenuHidden()) ...[
                      VerticalDivider(
                          width: 1,
                          indent: 12,
                          endIndent: 12,
                          color: IosWorkspaceStyle.divider(context)),
                      Expanded(
                        child: _IosActionTile(
                          icon: Icons.terminal_rounded,
                          label: translate('Terminal'),
                          onTap: isHandheldPeer(peer)
                              ? null
                              : () => _connect(context, isTerminal: true),
                        ),
                      ),
                    ],
                    VerticalDivider(width: 1, indent: 12, endIndent: 12,
                        color: IosWorkspaceStyle.divider(context)),
                    Expanded(
                      child: _IosActionTile(
                        icon: Icons.grid_view_rounded,
                        label: translate('More'),
                        onTap: () => _showMore(context),
                      ),
                    ),
                  ]),
                ),
              ),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _deviceMenu(BuildContext context) {
    final device = entry.device;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    return RemoveSavedDevice(entry.peer.id, deviceKey: entry.peer.deviceKey, menu: (label, confirm) =>
      PopupMenuButton<_DeviceMenu>(
        tooltip: translate('More'),
        icon: const Icon(Icons.more_vert_rounded),
        position: PopupMenuPosition.under,
        color: IosWorkspaceStyle.surface(context),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        onSelected: (action) {
          if (!context.mounted || device.current == null) return;
          if (action == _DeviceMenu.details) {
            openDeviceInformation(context, device);
          } else if (!miaoAccount.busy) {
            confirm?.call();
          }
        },
        itemBuilder: (ctx) => [
          PopupMenuItem(
            value: _DeviceMenu.details,
            child: Row(children: [
              const Icon(Icons.info_outline_rounded, size: 20),
              const SizedBox(width: 12),
              Flexible(child: Text(zh ? '设备详情' : 'Device details')),
            ]),
          ),
          if (device.hasKey) ...[
            const PopupMenuDivider(),
            PopupMenuItem(
              value: _DeviceMenu.remove,
              enabled: confirm != null,
              child: Row(children: [
                Icon(Icons.delete_outline_rounded, size: 20,
                    color: Theme.of(ctx).colorScheme.error),
                const SizedBox(width: 12),
                Flexible(child: Text(label, style: TextStyle(
                    color: Theme.of(ctx).colorScheme.error))),
              ]),
            ),
          ],
        ],
      ));
  }

  void _showMore(BuildContext context) {
    final device = entry.device;
    final mobile = isMobile && !isWeb;
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: mobile,
      showDragHandle: mobile ? true : null,
      builder: (sheetContext) => AnimatedBuilder(
        animation: Listenable.merge([
          if (mobile) miaoAccount,
          mobileDeviceCovers,
          if (isIOS) legacyIosCovers,
        ]),
        builder: (sheetBuildContext, _) {
          if (mobile && device.current == null) {
            return SafeArea(child: ListTile(title: Text(translate('Device not found'))));
          }
          final online = device.canConnect;
          void run(VoidCallback action) {
            Navigator.pop(sheetContext);
            if (context.mounted && device.canConnect) action();
          }
          final preview = device.current != null && !device.routeConflict;
          final enabled = preview && mobileDeviceCovers.isEnabled(entry.peer.id);
          final cover = preview
              ? mobileDeviceCovers.coverFor(entry.peer.id) ??
                  (isIOS ? legacyIosCovers.coverFor(entry.peer.id) : null)
              : null;
          final canEnable = bind.mainGetBuildinOption(
                      key: kOptionHideToolbarScreenshot) !=
                  'Y' &&
              bind.mainGetLocalOption(key: kOptionHideRecordingButton) != 'Y';
          return SafeArea(
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (mobile) ...[
                  Text(zh ? '更多工具' : 'More tools',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 10),
                  ListTile(
                    leading: const Icon(Icons.info_outline_rounded),
                    title: Text(zh ? '设备信息' : 'Device information'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      if (context.mounted) openDeviceInformation(context, device);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.drive_file_move_outline),
                    title: Text(translate('File transfer')),
                    enabled: online,
                    onTap: !online ? null
                        : () => run(() => _connect(context, isFileTransfer: true)),
                  ),
                  ListTile(
                    leading: const Icon(Icons.smart_display_outlined),
                    title: Text(translate('Viewing mode')),
                    enabled: online,
                    onTap: !online ? null : () => run(() =>
                        _connect(context, loginMethod: iosViewingSession)),
                  ),
                  if (!isTerminalMenuHidden() && !isHandheldPeer(entry.peer))
                    ListTile(
                      leading: const Icon(Icons.terminal_rounded),
                      title: Text(translate('Terminal')),
                      enabled: online,
                      onTap: !online ? null
                          : () => run(() => _connect(context, isTerminal: true)),
                    ),
                ],
                ListTile(
                  leading: const Icon(Icons.copy_outlined),
                  title: Text(translate('Copy device ID')),
                  subtitle: Text(formatID(entry.peer.id)),
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: entry.peer.id));
                    showToast(translate('Copied'));
                    Navigator.pop(sheetContext);
                  },
                ),
                if (!isViewCameraMenuHidden() && (!mobile || !isHandheldPeer(entry.peer)))
                  ListTile(
                    leading: const Icon(Icons.videocam_outlined),
                    title: Text(translate('View camera')),
                    enabled: online,
                    onTap: !online ? null
                        : () => run(() => _connect(context, isViewCamera: true)),
                  ),
                if (preview && !isIOS && (canEnable || enabled))
                  SwitchListTile(
                    secondary: const Icon(Icons.image_outlined),
                    title: Text(translate('Save device preview')),
                    value: enabled,
                    onChanged: (value) async {
                      if (value) {
                        final consent = await showDialog<bool>(
                          context: sheetBuildContext,
                          builder: (dialogContext) => AlertDialog(
                            title: Text(translate('Save device preview')),
                            content: Text(translate(
                                'Save the last remote screen on this phone when you disconnect. You can clear the preview or turn this off at any time.')),
                            actions: [
                              TextButton(
                                onPressed: () =>
                                    Navigator.pop(dialogContext, false),
                                child: Text(translate('Cancel')),
                              ),
                              FilledButton(
                                onPressed: () =>
                                    Navigator.pop(dialogContext, true),
                                child: Text(translate('OK')),
                              ),
                            ],
                          ),
                        );
                        if (consent != true) return;
                      }
                      if (device.current == null || device.routeConflict) return;
                      try {
                        await mobileDeviceCovers.setEnabled(
                            entry.peer.id, value);
                      } catch (error) {
                        showToast(translate('Failed'));
                      }
                    },
                  ),
                if (cover != null)
                  ListTile(
                    leading: const Icon(Icons.delete_outline),
                    title: Text(translate('Clear device preview')),
                    subtitle: isIOS
                        ? Text(
                            '${translate('Preview updated')}: ${MaterialLocalizations.of(context).formatMediumDate(cover.capturedAt.toLocal())}')
                        : null,
                    onTap: () async {
                      if (device.current == null || device.routeConflict) return;
                      try {
                        await mobileDeviceCovers.clear(entry.peer.id);
                        if (isIOS) {
                          await legacyIosCovers.setEnabled(
                              entry.peer.id, false);
                        }
                      } catch (error) {
                        showToast(translate('Failed'));
                      }
                    },
                  ),
              ]),
            ),
          );
        },
      ),
    );
  }

  void _connect(BuildContext context,
      {bool isFileTransfer = false,
      bool isViewCamera = false,
      bool isTerminal = false,
      String loginMethod = ''}) {
    if (!entry.device.canConnect) return;
    connectInPeerTab(context, entry.peer, entry.tab,
        loginMethod: loginMethod,
        isFileTransfer: isFileTransfer,
        isViewCamera: isViewCamera,
        isTerminal: isTerminal);
  }
}

class _DeviceEntry {
  _DeviceEntry(this.peer, this.tab)
      : device = SavedDeviceRef(peer.id, deviceKey: peer.deviceKey);

  final SavedAccountPeer peer;
  final SavedDeviceRef device;
  final PeerTabIndex tab;

  bool get canPreview {
    final row = device.current;
    return row != null && row['route_conflict'] != true && device.hasKey &&
        device.deviceKey == miaoAccount.wallpaperDeviceKey(peer.id);
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) =>
      Text(title, style: Theme.of(context).textTheme.titleMedium);
}

class _IosDeviceCard extends StatelessWidget {
  const _IosDeviceCard({required this.entry, required this.onTap});

  final _DeviceEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final peer = entry.peer;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Material(
          color: IosWorkspaceStyle.surface(context),
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: 79,
              child: LayoutBuilder(builder: (context, constraints) {
                return Row(children: [
                  SizedBox(
                    width: constraints.maxWidth * .357,
                    height: double.infinity,
                    child: Stack(fit: StackFit.expand, children: [
                      _DevicePreview(entry: entry, contain: true),
                      Positioned(
                            left: 4,
                            top: 4,
                            child: _IosStatusBadge(online: peer.online)),
                    ]),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const SizedBox(height: 3),
                        Text(_deviceName(peer),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                                fontSize: 16, fontWeight: FontWeight.w500, color: peer.online ? null : IosWorkspaceStyle.secondaryText(context))),
                        const SizedBox(height: 5),
                        Row(children: [
                          AppleDeviceBadge(platform: peer.platform, online: peer.online),
                          if (!peer.online) Expanded(child: Text('  ${devicePresence(context, peer.id, false, deviceKey: peer.deviceKey)}',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall)),
                        ]),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Icon(Icons.chevron_right_rounded,
                        size: 18,
                        color: peer.online ? const Color(0xffaaaaae) : const Color(0xffcbcbcf)),
                  ),
                ]);
              }),
            ),
          ),
        ),
      ),
    );
  }
}

class _IosStatusBadge extends StatelessWidget {
  const _IosStatusBadge({required this.online});

  final bool online;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.7),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: online ? const Color(0xff43cf5b) : Colors.grey,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 4),
          Text(translate(online ? 'Online' : 'Offline'),
              style: Theme.of(context)
                  .textTheme
                  .labelSmall
                  ?.copyWith(color: Colors.white)),
        ]),
      );
}

class _IosActionTile extends StatelessWidget {
  const _IosActionTile(
      {required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = onTap == null ? theme.disabledColor : null;
    final tile = InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 5),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 23, color: muted),
            const SizedBox(height: 5),
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelMedium?.copyWith(color: muted)),
          ]),
        ),
      );
    if (onTap != null) return tile;
    return Semantics(
      enabled: false,
      button: true,
      child: Tooltip(
          triggerMode: TooltipTriggerMode.tap,
          message: translate('Unsupported on this device'),
          child: tile),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard(
      {required this.entry, required this.offline, required this.onTap});

  final _DeviceEntry entry;
  final bool offline;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final peer = entry.peer;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: _cardColor(context),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              Expanded(
                flex: 1,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: AspectRatio(
                    aspectRatio: 16 / 10,
                    child: _DevicePreview(entry: entry),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                flex: 2,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_deviceName(peer),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(
                                  fontSize: 16, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 4),
                      Text(_deviceDetail(peer),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall),
                      const SizedBox(height: 6),
                      _ConnectionStatus(peer: peer, offline: offline),
                    ]),
              ),
              Icon(Icons.chevron_right_rounded,
                  color: Theme.of(context).colorScheme.outline),
            ]),
          ),
        ),
      ),
    );
  }
}

class _DevicePreview extends StatelessWidget {
  const _DevicePreview({required this.entry, this.contain = false, this.detail = false});

  final _DeviceEntry entry;
  final bool contain, detail;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
        listenable: miaoAccount, builder: (context, _) => _preview(context));
  }

  Widget _preview(BuildContext context) {
    final theme = Theme.of(context);
    final peer = entry.peer;
    final preview = entry.canPreview;
    final wallpaper = preview ? miaoAccount.wallpaperFor(peer.id) : null;
    final highResolution = preview ? miaoAccount.sessionWallpaperFor(peer.id) : null;
    final color = switch (peer.platform) {
      kPeerPlatformAndroid => const Color(0xff2b8778),
      kPeerPlatformMacOS => const Color(0xff6557a8),
      _ => const Color(0xff2c659a),
    };
    final dark = theme.brightness == Brightness.dark;
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(
                color.withOpacity(dark ? 0.4 : 0.18), theme.cardColor),
            Color.alphaBlend(
                color.withOpacity(dark ? 0.75 : 0.06), theme.cardColor),
          ],
        ),
      ),
      child: Center(
        child: Icon(mobileDeviceIcon(peer.platform),
            size: 36, color: dark ? const Color(0xffdae9fc) : color),
      ),
    );
    return ColoredBox(
      color: contain
          ? IosWorkspaceStyle.controlFill(context)
          : theme.colorScheme.primaryContainer,
      child: mobileDevicePreview(wallpaper, highResolution, fallback, detail: detail),
    );
  }
}

/// Prefer the smaller account image in a list and the session image in details.
Widget mobileDevicePreview(Uint8List? thumbnail, File? session, Widget fallback,
    {required bool detail}) {
  Widget filePreview(Widget Function() onError) => session == null
      ? onError()
      : Image.file(session,
          key: ObjectKey(session),
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => onError());
  Widget accountPreview(Widget Function() onError) => thumbnail == null
      ? onError()
      : Image.memory(thumbnail, fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => onError());

  return detail
      ? filePreview(() => accountPreview(() => fallback))
      : accountPreview(() => filePreview(() => fallback));
}

class _ConnectionStatus extends StatelessWidget {
  const _ConnectionStatus({required this.peer, this.offline = false});

  final SavedAccountPeer peer;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    if (!peer.online && !offline) return const SizedBox.shrink();
    final color = peer.online
        ? const Color(0xFF21A366)
        : Theme.of(context).colorScheme.onSurface.withOpacity(0.6);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Flexible(child: Text(
            peer.routeConflict
                ? devicePresence(context, peer.id, false, deviceKey: peer.deviceKey)
                : translate(peer.online ? 'Online' : 'Offline'),
            maxLines: 1, overflow: TextOverflow.ellipsis,
            style: Theme.of(context)
                .textTheme
                .labelMedium
                ?.copyWith(color: color))),
      ],
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({required this.icon, required this.label, this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: _cardColor(context),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon,
                  color: onTap == null
                      ? Theme.of(context).disabledColor
                      : Theme.of(context).colorScheme.primary),
              const SizedBox(height: 8),
              Text(label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelMedium),
            ]),
          ),
        ),
      );
}

Color _pageColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? Theme.of(context).scaffoldBackgroundColor
        : const Color(0xFFF3F6F9);

Color _cardColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? Theme.of(context).colorScheme.surface
        : Colors.white;

String _deviceName(Peer peer) {
  if (peer.alias.isNotEmpty) return peer.alias;
  if (peer.hostname.isNotEmpty) return peer.hostname;
  return formatID(peer.id);
}

String _deviceDetail(Peer peer) {
  if (peer.platform.isNotEmpty) {
    return peer.platform;
  }
  return formatID(peer.id);
}
