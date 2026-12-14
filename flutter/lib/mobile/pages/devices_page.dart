import 'dart:async';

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
import 'package:get/get.dart' show Obx;

import '../../common.dart';
import '../../common/widgets/apple_device_badge.dart';
import '../device_cover.dart';
import '../favorite_devices.dart';
import '../widgets/add_favorite_device_dialog.dart';
import '../widgets/ios_workspace_style.dart';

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
  final _queried = <String>{};
  final _collapsedGroups = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    for (final source in [
      gFFI.recentPeersModel,
      gFFI.favoritePeersModel,
      gFFI.lanPeersModel
    ]) {
      source.addListener(_queryShownPeers);
    }
    WidgetsBinding.instance
        .addPostFrameCallback((_) => unawaited(_refreshPeers()));
  }

  @override
  void dispose() {
    for (final source in [
      gFFI.recentPeersModel,
      gFFI.favoritePeersModel,
      gFFI.lanPeersModel
    ]) {
      source.removeListener(_queryShownPeers);
    }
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
    _queried.clear();
    final visible = gFFI.peerTabModel.isVisibleEnabled;
    final loads = <Future<void>>[];
    if (visible[PeerTabIndex.recent.index]) {
      loads.add(bind.mainLoadRecentPeers());
    }
    if (visible[PeerTabIndex.fav.index]) {
      loads.add(bind.mainLoadFavPeers());
    }
    if (visible[PeerTabIndex.lan.index]) {
      loads.add(bind.mainLoadLanPeers());
    }
    await Future.wait(loads);
    _queryShownPeers();
  }

  void _queryShownPeers() {
    if (!mounted) return;
    final current = _entries().keys;
    _queried.retainAll(current);
    final ids = current.where(_queried.add).toList();
    if (ids.isNotEmpty) {
      unawaited(bind.queryOnlines(ids: ids));
    }
  }

  Map<String, _DeviceEntry> _entries() {
    final visible = gFFI.peerTabModel.isVisibleEnabled;
    final entries = <String, _DeviceEntry>{};

    void add(Peers peers, PeerTabIndex tab) {
      for (final peer in peers.peers) {
        if (peer.id.isEmpty) continue;
        final first = entries[peer.id];
        if (first == null) {
          entries[peer.id] = _DeviceEntry(peer, tab);
          continue;
        }
        // A favorite can arrive with only an ID and an alias.
        final useStatus = !first.peer.hasOnlineStatus && peer.hasOnlineStatus;
        final usePlatform =
            first.peer.platform.isEmpty && peer.platform.isNotEmpty;
        final useHostname =
            first.peer.hostname.isEmpty && peer.hostname.isNotEmpty;
        if (!useStatus && !usePlatform && !useHostname) continue;
        final merged = Peer.copy(first.peer);
        if (useStatus) merged.online = peer.online;
        if (usePlatform) merged.platform = peer.platform;
        if (useHostname) merged.hostname = peer.hostname;
        entries[peer.id] = _DeviceEntry(merged, first.tab);
      }
    }

    if (visible[PeerTabIndex.fav.index]) {
      add(gFFI.favoritePeersModel, PeerTabIndex.fav);
    }
    if (visible[PeerTabIndex.recent.index]) {
      add(gFFI.recentPeersModel, PeerTabIndex.recent);
    }
    if (visible[PeerTabIndex.lan.index]) {
      add(gFFI.lanPeersModel, PeerTabIndex.lan);
    }
    return entries;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        gFFI.peerTabModel,
        gFFI.recentPeersModel,
        gFFI.favoritePeersModel,
        gFFI.lanPeersModel,
        mobileDeviceCovers,
      ]),
      builder: (context, _) {
        final entries = _entries().values.toList();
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
          groups[section]!.add(entry);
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
                    onPressed: () => openMobilePeerList(context),
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: Text(translate('All devices')),
                  ),
                ]),
                const SizedBox(height: 14),
                if (entries.isEmpty) _EmptyDevices(onAssist: widget.onAssist),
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
              translate('Controllable devices'),
              trailing: IosDeviceFilterButton(
                label: translate('All devices'),
                onTap: () => openMobilePeerList(context),
              ),
            ),
            const SizedBox(height: 13),
            if (entries.isEmpty) _EmptyDevices(onAssist: widget.onAssist),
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
    unawaited(bind.queryOnlines(ids: [entry.peer.id]));
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => AnimatedBuilder(
            animation: Listenable.merge([
              gFFI.recentPeersModel,
              gFFI.favoritePeersModel,
              gFFI.lanPeersModel,
              mobileDeviceCovers,
            ]),
            builder: (context, _) => _MobileDeviceDetailsPage(
                entry: isMobile && !isWeb
                    ? _entries()[entry.peer.id] ?? entry
                    : entry))));
  }
}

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
                    Positioned.fill(child: _DevicePreview(peer: peer)),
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
          if (mobileDeviceCovers.coverFor(peer.id) case final cover?) ...[
            const SizedBox(height: 8),
            Text(
                '${translate('Preview updated')}: ${MaterialLocalizations.of(context).formatMediumDate(cover.capturedAt.toLocal())}',
                style: theme.textTheme.bodySmall),
          ],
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
          IconButton(
            tooltip: translate('More'),
            icon: const Icon(Icons.more_vert_rounded),
            onPressed: () => _showMore(context, includeCamera: false),
          ),
        ]),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
            IosWorkspaceStyle.gutter, 19, IosWorkspaceStyle.gutter, 32),
        children: [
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
                      _DevicePreview(peer: peer, contain: true),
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
                        onTap: () => connectInPeerTab(context, entry.peer, entry.tab,
                            loginMethod: iosViewingSession),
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
                    if (!isViewCameraMenuHidden()) ...[
                      VerticalDivider(
                          width: 1,
                          indent: 12,
                          endIndent: 12,
                          color: IosWorkspaceStyle.divider(context)),
                      Expanded(
                        child: _IosActionTile(
                          icon: Icons.videocam_outlined,
                          label: translate('View camera'),
                          onTap: isHandheldPeer(peer)
                              ? null
                              : () => _connect(context, isViewCamera: true),
                        ),
                      ),
                    ],
                  ]),
                ),
              ),
            ]),
          ),
        ],
      ),
    );
  }

  void _showMore(BuildContext context, {bool includeCamera = true}) {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => AnimatedBuilder(
        animation: Listenable.merge([
          mobileDeviceCovers,
          if (isIOS) legacyIosCovers,
        ]),
        builder: (sheetBuildContext, _) {
          final enabled = mobileDeviceCovers.isEnabled(entry.peer.id);
          final cover = mobileDeviceCovers.coverFor(entry.peer.id) ??
              (isIOS ? legacyIosCovers.coverFor(entry.peer.id) : null);
          final canEnable = bind.mainGetBuildinOption(
                      key: kOptionHideToolbarScreenshot) !=
                  'Y' &&
              bind.mainGetLocalOption(key: kOptionHideRecordingButton) != 'Y';
          return SafeArea(
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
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
                if (includeCamera && !isViewCameraMenuHidden())
                  ListTile(
                    leading: const Icon(Icons.videocam_outlined),
                    title: Text(translate('View camera')),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      _connect(context, isViewCamera: true);
                    },
                  ),
                if (!isIOS && (canEnable || enabled))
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
      bool isTerminal = false}) {
    connectInPeerTab(context, entry.peer, entry.tab,
        isFileTransfer: isFileTransfer,
        isViewCamera: isViewCamera,
        isTerminal: isTerminal);
  }
}

class _DeviceEntry {
  const _DeviceEntry(this.peer, this.tab);

  final Peer peer;
  final PeerTabIndex tab;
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
                      _DevicePreview(peer: peer, contain: true),
                      if (peer.online)
                        const Positioned(
                            left: 4,
                            top: 4,
                            child: _IosStatusBadge(online: true)),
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
                        AppleDeviceBadge(platform: peer.platform, online: peer.online),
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
                    child: _DevicePreview(peer: peer),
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
  const _DevicePreview({required this.peer, this.contain = false});

  final Peer peer;
  final bool contain;

  @override
  Widget build(BuildContext context) {
    if (isIOS) return Obx(() => _preview(context));
    return _preview(context);
  }

  Widget _preview(BuildContext context) {
    final theme = Theme.of(context);
    final cover = mobileDeviceCovers.coverFor(peer.id);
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
      child: cover == null
          ? (isMobile && peer.platform == kPeerPlatformAndroid
              ? const DecoratedBox(
                decoration: BoxDecoration(gradient: LinearGradient(
                  colors: [Color(0xffaad6ef),Color(0xffbdd0fd)],
                  begin: Alignment.topLeft, end: Alignment.bottomRight)),
                child: Center(child: AspectRatio(aspectRatio: .55, child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.all(Radius.circular(5)),
                    gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft,
                      colors: [Color(0xff5898e8),Color(0xff8cd3ff),Color(0xff4369b7),Color(0xff304780)],
                      stops: [0,.38,.39,1]))))))
              : fallback)
          : Image.file(cover.file,
              key: ValueKey(cover.capturedAt),
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => fallback),
    );
  }
}

class _ConnectionStatus extends StatelessWidget {
  const _ConnectionStatus({required this.peer, this.offline = false});

  final Peer peer;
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
        Text(translate(peer.online ? 'Online' : 'Offline'),
            style: Theme.of(context)
                .textTheme
                .labelMedium
                ?.copyWith(color: color)),
      ],
    );
  }
}

class _EmptyDevices extends StatelessWidget {
  const _EmptyDevices({required this.onAssist});

  final VoidCallback onAssist;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
        decoration: BoxDecoration(
          color: _cardColor(context),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(children: [
          Icon(Icons.devices_other_outlined,
              size: 36, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 10),
          Text(translate('empty_recent_tip'), textAlign: TextAlign.center),
          const SizedBox(height: 8),
          TextButton(
              onPressed: onAssist, child: Text(translate('Start assistance'))),
        ]),
      );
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
