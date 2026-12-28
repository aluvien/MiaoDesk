part of 'desktop_home_page.dart';

const workspaceCloseKey = 'workspace-close-action';

Widget workspaceDevicePreview(Uint8List? thumb, File? session, Widget badge) {
  Widget fallback() => session == null ? badge : Image.file(session,
      key: ObjectKey(session), fit: BoxFit.cover, errorBuilder: (_, __, ___) => badge);
  return thumb == null ? fallback() : Image.memory(thumb,
      fit: BoxFit.cover, errorBuilder: (_, __, ___) => fallback());
}

Future<bool> canUseWorkspaceSensitiveAction() async {
  if (!isMacOS) return true;
  try {
    if (!await canBeBlocked()) return true;
    final status = jsonDecode(await bind.mainGetConnectStatus());
    return status['video_conn_count'] == 0;
  } catch (error) {
    debugPrint('Could not verify workspace access: $error');
    return false;
  }
}

void workspaceSensitiveAction(VoidCallback action) async {
  if (await canUseWorkspaceSensitiveAction()) {
    action();
  } else {
    showToast(translate('Operation failed'));
  }
}

String workspaceCloseAction(String saved,
    {required bool windows, required bool hasStatusMenu}) {
  if (windows) return saved == 'minimize' ? 'minimize' : '';
  return hasStatusMenu && saved != 'quit' ? '' : 'quit';
}

String get workspaceQuitLabel => switch (translate('Quit')) {
      '退出' => translate('Verification code') == '驗證碼' ? '退出主程式' : '退出主程序',
      'Quit' => 'Quit the application',
      final other => other,
    };

Future<bool> confirmWorkspaceQuit(BuildContext context) async {
  final quit = translate('Quit');
  final message = switch (quit) {
    '退出' => translate('Verification code') == '驗證碼'
        ? '退出後將無法遠端控制此裝置，是否繼續？'
        : '退出后将无法远控此设备，是否继续退出？',
    _ => 'Quitting will stop remote access to this Mac. Do you want to quit?',
  };
  return await showMiaoDesktopDialog<bool>(context,
          builder: (dialog) => MiaoDesktopDialog(
                title: quit == '退出' ? '退出妙连' : '$quit $appDisplayName',
                content: Text(message),
                actions: [
                  MiaoDesktopDialogButton(
                      label: translate('Cancel'),
                      autofocus: true,
                      onPressed: () => Navigator.pop(dialog, false)),
                  MiaoDesktopDialogButton(
                      label: quit,
                      primary: true,
                      onPressed: () => Navigator.pop(dialog, true)),
                ],
              )) ==
      true;
}

Future<void> _installMacStatusMenu() async {
  const channel = MethodChannel('me.aluvien.miaodesk/status-menu');
  channel.setMethodCallHandler((call) async {
    switch (call.method) {
      case 'show':
        await windowOnTop(null);
        break;
      case 'settings':
        if (!bind.isDisableSettings()) await MacSettingsWindow.openDefault();
        break;
      case 'security':
        await MacSettingsWindow.open(SettingsTabKey.safety);
        break;
    }
  });
  try {
    final zh = WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'zh';
    final installed = await channel.invokeMethod<bool>('install', {
      'show': zh ? '显示主界面' : 'Show main window',
      'sessions': zh ? '显示连接窗口' : 'Show connection windows',
      if (DesktopSettingPage.tabKeys.contains(SettingsTabKey.safety))
        'security': zh ? '安全设置…' : 'Security settings…',
      'help': translate('Help and feedback'),
      'quit': translate('Quit'),
      'keepWindows': zh ? '退出并保留窗口' : 'Quit and Keep Windows',
    });
    if (installed == true) {
      DesktopHomePage.hasStatusMenu = true;
      return;
    }
  } on PlatformException catch (e) {
    debugPrint('Cannot install macOS status menu: $e');
  } on MissingPluginException catch (e) {
    debugPrint('Missing macOS status menu: $e');
  }
  // Without a way back to the main window, preserve the original close behavior.
  channel.setMethodCallHandler(null);
  rustDeskWinManager.registerActiveWindowListener(onActiveWindowChanged);
}

class _MacWorkspace extends StatefulWidget {
  const _MacWorkspace(
      {required this.host, required this.page, required this.favorites});
  final _DesktopHomePageState host;
  final HomeDestination page;
  final bool favorites;

  @override
  State<_MacWorkspace> createState() => _MacWorkspaceState();
}

class _MacWorkspaceState extends State<_MacWorkspace> with WidgetsBindingObserver {
  bool devices = true,
      assist = true,
      phones = true,
      computers = true,
      reveal = false;
  SavedDeviceRef? _selectedDevice;
  bool _showAddDevice = true;
  String? _updateLabel;
  final _updateIndicator = GlobalKey<MiaoUpdateIndicatorState>();
  void _applyUpdate(MiaoRelease? release) =>
      _updateIndicator.currentState?.applyCheck(release);
  bool _locked = false;
  final target = TextEditingController();
  final _panel = GlobalKey();
  final _inbox = WebsiteInbox();
  Timer? _revealTimer;
  HomeDestination get page => widget.page;
  bool get settings => !bind.isDisableSettings();
  static const heading = TextStyle(
      fontWeight: FontWeight.w700, fontSize: 17, color: Color(0xff1b1b1b));
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _revealTimer?.cancel();
    _inbox.dispose();
    target.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_MacWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.page != oldWidget.page) {
      reveal = false;
      _revealTimer?.cancel();
      if (page == HomeDestination.favorites || page == HomeDestination.assist) {
        _reloadFavorites();
      }
    }
  }

  void _toggleReveal() {
    workspaceSensitiveAction(() {
      if (!mounted) return;
      setState(() => reveal = !reveal);
      _revealTimer?.cancel();
      if (reveal) {
        _revealTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
          if (!await canUseWorkspaceSensitiveAction() && mounted) {
            _revealTimer?.cancel();
            setState(() => reveal = false);
          }
        });
      }
    });
  }

  void _go(HomeDestination page) {
    if (_selectedDevice != null) setState(() => _selectedDevice = null);
    widget.host._navigate(page);
  }

  void _selectDevice(Peer peer) {
    final ref = SavedDeviceRef(peer.id,
        deviceKey: peer is SavedAccountPeer ? peer.deviceKey : null);
    if (ref.current == null) return;
    if (page != HomeDestination.devices) widget.host._navigate(HomeDestination.devices);
    setState(() => _selectedDevice = ref);
  }

  bool _sidebarDeviceSelected(SavedAccountPeer peer) =>
      page == HomeDestination.devices &&
      _selectedDevice?.id == peer.id && _selectedDevice?.deviceKey == peer.deviceKey &&
      _selectedDevice?.current != null;

  Widget _deviceSidebar(bool tight) => ListenableBuilder(
        listenable: miaoAccount,
        builder: (_, __) => Column(children: [
          for (final peer in _savedDevices().where((p) => !isMobileAccountPeer(p)))
            if (isMacOS)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 1),
                child: Material(
                key: ValueKey('device-sidebar-${peer.deviceKey ?? peer.id}'),
                color: _sidebarDeviceSelected(peer)
                    ? const Color(0xffdfdfdf) : Colors.transparent,
                borderRadius: BorderRadius.circular(5),
                child: InkWell(
                  borderRadius: BorderRadius.circular(5),
                  hoverColor: !isMacOS ? null : _sidebarDeviceSelected(peer)
                      ? Colors.transparent : const Color(0x0c000000),
                  onTap: () => _selectDevice(peer),
                  child: Padding(
                    padding: EdgeInsets.only(left: tight ? 20 : 35, right: 8),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 34),
                      child: Row(children: [
                        AppleDeviceBadge(platform: peer.platform, size: 20, online: peer.online),
                        const SizedBox(width: 8),
                        Expanded(child: Tooltip(
                          message: devicePresence(context, peer.id, peer.online, deviceKey: peer.deviceKey),
                          child: Text(_name(peer), maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 14, color: peer.online
                                  ? const Color(0xff1b1b1b) : const Color(0xff5d5d5d))))),
                        if (peer.routeConflict)
                          const Icon(Icons.warning_amber_rounded, color: Colors.deepOrange, size: 15),
                      ]),
                    ),
                  ),
                ),
              ))
            else
            ListTile(
              dense: true, visualDensity: VisualDensity.compact,
              key: ValueKey('device-sidebar-${peer.deviceKey ?? peer.id}'),
              selected: page == HomeDestination.devices &&
                  _selectedDevice?.id == peer.id && _selectedDevice?.deviceKey == peer.deviceKey &&
                  _selectedDevice?.current != null,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
              contentPadding: EdgeInsets.only(left: tight ? 14 : 26, right: 8),
              selectedTileColor: const Color(0xffdce9fc),
              leading: SizedBox(width: 28, child: Stack(clipBehavior: Clip.none, children: [
                Opacity(opacity: peer.online ? 1 : .48,
                    child: AppleDeviceBadge(platform: peer.platform, size: 24)),
                Positioned(right: 0, bottom: 0, child: Container(width: 9, height: 9,
                    decoration: BoxDecoration(shape: BoxShape.circle,
                        color: peer.online ? const Color(0xff168657) : Colors.grey.shade400,
                        border: Border.all(color: const Color(0xfff8f8f8))))),
              ])),
              title: Text(_name(peer), maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: peer.online ? Colors.black87 : Colors.black45)),
              onTap: () => _selectDevice(peer),
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    if (_locked) return _lockedWorkspace();
    final title = page == HomeDestination.assist
        ? 'Remote assistance'
        : DesktopWorkspace.titles[page]!;
    return Theme(
        data: ThemeData.light(useMaterial3: false).copyWith(
            extensions: MyTheme.lightTheme.extensions.values,
            dividerColor: macLine,
            scaffoldBackgroundColor: Colors.white,
            splashFactory: NoSplash.splashFactory),
        child: Material(
            color: Colors.white,
            child: LayoutBuilder(builder: (context, box) {
              final narrow = box.maxWidth < 850;
              final tight = box.maxWidth < 730;
              final deviceGutter = narrow ? 18.0 : 40.0;
              final sidebarWidth = tight ? 155.0 : narrow ? 199.0 : isMacOS ? 240.0 : 239.0;
              final scaledSidebar = sidebarWidth +
                  ((MediaQuery.textScalerOf(context).scale(14) - 14) * 4.5)
                      .clamp(0.0, 44.0);
              return Row(children: [
                Container(
                    width: scaledSidebar.clamp(0.0, box.maxWidth * .46).toDouble(),
                    color: const Color(0xfff8f8f8),
                    child: Column(children: [
                      _drag(const SizedBox(height: 52, width: double.infinity)),
                      Expanded(
                          child: ListView(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                              children: [
                            _group(
                                'My devices',
                                Icons.devices_outlined,
                                devices,
                                () => setState(() => devices = !devices)),
                            if (devices) ...[
                              if (isMacOS || isWindows) _deviceSidebar(tight),
                              _item(HomeDestination.devices, tight),
                            ],
                            _group(
                                'Remote assistance',
                                Icons.space_dashboard_outlined,
                                assist,
                                () => setState(() => assist = !assist)),
                            if (assist) _item(HomeDestination.assist, tight),
                            if (assist && widget.favorites)
                              _item(HomeDestination.favorites, tight),
                          ]))
                    ])),
                Expanded(
                    child: Column(children: [
                  Container(
                      height: 52,
                      decoration: const BoxDecoration(
                          border: Border(
                              bottom: BorderSide(color: macLine, width: .6))),
                      padding: EdgeInsets.only(
                          left: !isMacOS && page == HomeDestination.devices
                              ? deviceGutter
                              : narrow ? 18 : 32,
                          right: isMacOS ? 7.5 : 8),
                      child: Row(children: [
                        Expanded(child: ListenableBuilder(
                          listenable: miaoAccount,
                          builder: (context, _) {
                            final ref = page == HomeDestination.devices ? _selectedDevice : null;
                            final peer = ref?.current == null ? null :
                                _savedDevices().where((p) => p.id == ref!.id && p.deviceKey == ref.deviceKey).firstOrNull;
                            if (isMacOS) {
                              return _macTitle(title, peer, ref);
                            }
                            return Row(children: [
                              Expanded(child: _drag(Row(children: [
                                Flexible(child: Text(peer == null ? translate(title) : _name(peer),
                                    maxLines: 1, overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
                                if (peer != null) ...[
                                  const SizedBox(width: 8),
                                  Icon(Icons.circle, size: 7, color: peer.online ? const Color(0xff168657) : Colors.black38),
                                  const SizedBox(width: 4),
                                  Flexible(child: Text(devicePresence(context, peer.id, peer.online, deviceKey: ref?.deviceKey),
                                      maxLines: 1, overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 11, color: peer.online ? const Color(0xff168657) : Colors.black45))),
                                ],
                              ]))),
                              if (peer != null)
                                PopupMenuButton<String>(
                                  tooltip: translate('More'), icon: const Icon(Icons.more_horiz, size: 19),
                                  onSelected: (value) { if (value == 'info') _deviceInformation(ref!, peer: peer); },
                                  itemBuilder: (_) => [PopupMenuItem(value: 'info', child: Text(translate('Details')))],
                                )
                              else if (page == HomeDestination.devices)
                                macTool(Icons.tune, 'Manage devices', () => _go(HomeDestination.manage), size: 16),
                            ]);
                          },
                        )),
                        MiaoUpdateIndicator(
                            key: isMacOS ? _updateIndicator : null,
                            onAvailable: isMacOS ? (label) => _updateLabel = label : null,
                            enabled: () => mainGetLocalBoolOptionSync(kOptionEnableCheckUpdate)),
                        if (isMacOS)
                          TooltipVisibility(visible: false, child: _tools())
                        else
                          _tools(),
                        if (isWindows && !kUseCompatibleUiMode) ...[
                          const SizedBox(width: 12),
                          ActionIcon(message: 'Minimize', icon: IconFont.min,
                              onTap: windowManager.minimize),
                          Obx(() => ActionIcon(
                              message: stateGlobal.isMaximized.value ? 'Restore' : 'Maximize',
                              icon: stateGlobal.isMaximized.value ? IconFont.restore : IconFont.max,
                              onTap: () => toggleMaximize(true))),
                          ActionIcon(message: 'Close', icon: IconFont.close,
                              isClose: true, onTap: windowManager.close),
                        ],
                      ])),
                  Expanded(
                      child: page == HomeDestination.manage
                          ? isMacOS
                              ? DesktopSettingsGuard(
                                  onClose: () => _go(HomeDestination.devices),
                                  child: Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: PeerTabPage()))
                              : Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: PeerTabPage())
                          : AnimatedBuilder(
                              animation: Listenable.merge([
                                gFFI.recentPeersModel,
                                gFFI.favoritePeersModel,
                                gFFI.lanPeersModel,
                                gFFI.serverModel.serverId,
                                miaoAccount,
                              ]),
                              builder: (context, _) => ListView(
                                      key: ValueKey(page),
                                      padding: EdgeInsets.fromLTRB(
                                          deviceGutter,
                                          page == HomeDestination.favorites
                                              ? 14
                                              : 24,
                                          deviceGutter,
                                          28),
                                      children: [
                                        if (isMacOS) _legacyNotice(),
                                        if (page == HomeDestination.assist)
                                          ..._assistance()
                                        else
                                          ..._devices(),
                                      ]))),
                ])),
              ]);
            })));
  }

  Widget _drag(Widget child) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) => windowManager.startDragging(),
      onDoubleTap: isWindows ? () => toggleMaximize(true) : null,
      onPanEnd: isMacOS ? (_) => windowManager.setMovable(false) : null,
      onPanCancel: isMacOS ? () => windowManager.setMovable(false) : null,
      child: child);

  Widget _group(
          String title, IconData icon, bool expanded, VoidCallback onTap) =>
      InkWell(
          borderRadius: BorderRadius.circular(5),
          onTap: onTap,
          child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 36),
              child: Row(children: [
                const SizedBox(width: 8),
                if (isMacOS)
                  MacWorkspaceIcon(title == 'My devices' ? MacWorkspaceGlyph.devices : MacWorkspaceGlyph.assistance)
                else
                  Icon(icon, size: 18, color: const Color(0xff30343b)),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(translate(title),
                      maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13.5,
                          fontWeight: FontWeight.w500)),
                ),
                if (isMacOS)
                  RotatedBox(quarterTurns: expanded ? 0 : 2,
                      child: const MacWorkspaceIcon(MacWorkspaceGlyph.sectionChevron, size: 20))
                else
                  Icon(expanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down, size: 16),
                SizedBox(width: isMacOS ? 4 : 6)
              ])));

  Widget _item(HomeDestination name, bool tight) {
    final selected = page == name &&
        (name != HomeDestination.devices || _selectedDevice?.current == null);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
          color: selected ? const Color(0xffdfdfdf) : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
          child: InkWell(
              borderRadius: isMacOS ? BorderRadius.circular(5) : null,
              hoverColor: !isMacOS ? null
                  : selected ? Colors.transparent : const Color(0x0c000000),
              onTap: () => _go(name),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 34),
                child: Row(children: [
                SizedBox(width: tight ? 20 : 35),
                if (isMacOS && name == HomeDestination.devices)
                  const MacWorkspaceIcon(MacWorkspaceGlyph.allDevices, size: 20, color: macBlue)
                else if (name == HomeDestination.devices)
                  SizedBox.square(
                      dimension: 20,
                      child: GridView.count(
                          crossAxisCount: 2,
                          mainAxisSpacing: 1.5,
                          crossAxisSpacing: 1.5,
                          physics: const NeverScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(1),
                          children: [
                            for (int i = 0; i < 4; i++)
                              DecoratedBox(
                                  decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: i == 0 || i == 3
                                          ? macBlue
                                          : const Color(0xff83adf2)))
                          ]))
                else if (isMacOS && name == HomeDestination.favorites)
                  const MacWorkspaceIcon(MacWorkspaceGlyph.favorite, size: 20, color: macBlue)
                else if (name == HomeDestination.favorites)
                  const Stack(alignment: Alignment.center, children: [
                    Icon(Icons.bookmark_rounded, color: macBlue, size: 20),
                    Icon(Icons.star, size: 10, color: Colors.white)
                  ])
                else if (isMacOS)
                  const MacWorkspaceIcon(MacWorkspaceGlyph.start, size: 20, color: macBlue)
                else
                  const Icon(Icons.connected_tv_rounded,
                      color: macBlue, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(translate(DesktopWorkspace.titles[name]!),
                      maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14)),
                ),
                const SizedBox(width: 8),
              ])))));
  }

  void _lockOrConfigure() {
    workspaceSensitiveAction(() {
      if (!mounted) return;
      if (bind.mainGetUnlockPin().isEmpty) {
        MacSettingsWindow.open(SettingsTabKey.safety);
        return;
      }
      _revealTimer?.cancel();
      closeMiaoProfileMenu();
      setState(() {
        reveal = false;
        _locked = true;
      });
      MacSettingsWindow.lockIfOpen();
    });
  }

  Widget _lockedWorkspace() {
    final zh = translate('Login') == '登录';
    return Material(color: Colors.white, child: Center(child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.lock_outline, size: 28),
        const SizedBox(height: 12),
        Text(zh ? '主界面已锁定' : 'Main window locked', style: heading),
        const SizedBox(height: 6),
        Text(zh ? '已建立的远控会话不受影响。' : 'Existing remote sessions remain active.'),
        const SizedBox(height: 14),
        macButton('Unlock with PIN', () => workspaceSensitiveAction(() {
          if (!mounted || !_locked) return;
          showSettingsPinDialog(
            submit: (pin) => pin.isNotEmpty && pin == bind.mainGetUnlockPin() ? '' : 'Wrong PIN',
            onSuccess: () => workspaceSensitiveAction(() {
              if (mounted) setState(() => _locked = false);
            }),
          );
        })),
      ],
    )));
  }

  Widget _legacyNotice() {
    final id = trimID(gFFI.serverModel.serverId.text);
    if (id.isEmpty || id == '-') return const SizedBox.shrink();
    const key = 'miaodesk-legacy-owner';
    final status = bind.mainGetLocalOption(key: key);
    if (!const {'confirm', 'conflict', 'unavailable', 'restart'}.contains(status)) {
      return const SizedBox.shrink();
    }
    final zh = translate('Login') == '登录';
    final confirm = status == 'confirm';
    final explanation = status == 'restart'
        ? (zh ? '独立身份已准备好。请退出并重新登录当前 macOS 用户，完成独立配置切换。'
            : 'Independent profile ready. Sign out of macOS and sign back in to switch profiles.')
        : confirm
        ? (zh ? '检测到旧版设备号。确认归属前，这台 Mac 暂停接受远控。'
            : 'Confirm the owner of the previous ID to allow incoming connections.')
        : status == 'conflict'
            ? (zh ? '另一系统用户已保留此旧号。为防止串控，此用户暂停接受连接。'
                : 'Another user owns the previous ID. Incoming connections are blocked.')
            : (zh ? '暂时无法确认旧号归属。请检查本机用户和共享目录权限后重启妙连。'
                : 'Ownership unavailable. Check local users and shared-folder permissions, then restart MiaoDesk.');
    return Padding(padding: const EdgeInsets.only(bottom: 12),
      child: macPanel(Row(children: [
        const Icon(Icons.warning_amber_rounded, color: Colors.deepOrange, size: 19),
        const SizedBox(width: 8),
        Expanded(child: Text(explanation, style: const TextStyle(fontSize: 13))),
        if (confirm || status == 'conflict') TextButton(
          onPressed: () async {
            if (!await canUseWorkspaceSensitiveAction() || !mounted) return;
            final choice = await showMiaoDesktopDialog<String>(context,
                builder: (dialog) => MiaoDesktopDialog(
                  title: zh ? '选择设备身份' : 'Choose this device’s identity',
                  content: SizedBox(width: 408, child: Text(zh
                      ? (confirm ? '仅当设备号 $id 原本属于此用户时才保留。其他用户将无法托管这个号码。\n\n' : '旧号 $id 已由另一用户保留。\n\n') +
                          '新建独立身份后，下次登录 macOS 时将使用新的九位设备号和空白配置。不会复制旧密码、信任授权或连接记录。旧配置保留在此用户的原目录中。'
                      : (confirm ? 'Keep $id only if it belongs to this macOS user.\n\n' : 'Another user owns $id.\n\n') +
                          'A separate profile starts with a new nine-digit ID and fresh settings at next macOS login. Passwords, trusted devices and history stay in the previous profile.')),
                  actions: [
                    MiaoDesktopDialogButton(label: translate('Cancel'), autofocus: true,
                        onPressed: () => Navigator.pop(dialog)),
                    MiaoDesktopDialogButton(label: zh ? '新建独立身份' : 'New profile',
                        onPressed: () => Navigator.pop(dialog, 'separate:$id')),
                    if (confirm)
                      MiaoDesktopDialogButton(label: zh ? '保留原号' : 'Keep my ID',
                          primary: true, onPressed: () => Navigator.pop(dialog, id)),
                  ],
                ));
            if (choice == null || !mounted || !await canUseWorkspaceSensitiveAction() ||
                !mounted || trimID(gFFI.serverModel.serverId.text) != id ||
                bind.mainGetLocalOption(key: key) != status) return;
            await bind.mainSetLocalOption(key: key, value: choice);
            if (!mounted) return;
            setState(() {});
            final next = bind.mainGetLocalOption(key: key);
            if (next != 'restart') {
              showToast(next.isEmpty ? (zh ? '已确认归属' : 'Ownership confirmed') : translate('Operation failed'));
            }
          }, child: Text(zh ? '选择身份' : 'Review')),
      ]), padding: const EdgeInsets.all(12)));
  }

  Widget _macTitle(String title, SavedAccountPeer? peer, SavedDeviceRef? ref) {
    final zh = translate('Login') == '登录';
    const style = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);
    final generation = miaoAccount.generation;
    PopupMenuItem<String> item(String id, IconData icon, String label, {bool enabled = true}) =>
        PopupMenuItem(value: id, height: peer != null && ref != null ? 24 : 27, enabled: enabled,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            Icon(icon, size: 15, color: !enabled ? Colors.black26 :
                id == 'delete' ? Colors.red.shade700 : Colors.black87),
            const SizedBox(width: 7),
            Flexible(child: Text(label, style: TextStyle(fontSize: 13,
                color: !enabled ? Colors.black38 : id == 'delete' ? Colors.red.shade700 : Colors.black87))),
          ]));
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0x26000000)));
    if (peer == null || ref == null) {
      final isList = page == HomeDestination.devices || page == HomeDestination.favorites;
      final imports = page == HomeDestination.favorites && miaoAccount.signedIn
          ? _favoriteImports(_directory(favorites: true)) : <Peer>[];
      return Row(children: [
        Flexible(child: PopupMenuButton<Object>(
          key: const ValueKey('workspace-title-menu'),
          tooltip: isList ? (zh ? '刷新 · 管理设备' : '${translate('Refresh')} · ${translate('Manage devices')}') : translate('Status'),
          shape: shape, elevation: 8, position: PopupMenuPosition.under,
          onSelected: (action) {
            if (!mounted || generation != miaoAccount.generation) return;
            switch (action) {
              case Peer peer:
                if (page == HomeDestination.favorites && miaoAccount.signedIn &&
                    !miaoAccount.busy && miaoAccount.directory != null) {
                  _favorite(peer, true);
                }
              case 'refresh':
                if (page == HomeDestination.favorites) _reloadFavorites();
                gFFI.userModel.refreshCurrentUser();
              case 'manage':
                _go(HomeDestination.manage);
              case 'status':
                _popover(1);
            }
          },
          itemBuilder: (_) => [
            if (isList) ...[
              item('refresh', Icons.refresh, zh ? '刷新' : translate('Refresh'), enabled: !miaoAccount.busy),
              item('manage', Icons.tune, translate('Manage devices')),
              for (final peer in imports)
                PopupMenuItem<Peer>(value: peer, height: 27,
                    enabled: !miaoAccount.busy && miaoAccount.directory != null,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(zh ? '导入本机收藏 · ${_name(peer)}'
                                   : 'Import favorite · ${_name(peer)}',
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13))),
            ],
            item('status', Icons.sensors_outlined, translate('Status')),
          ],
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(translate(title), style: style, maxLines: 1, overflow: TextOverflow.ellipsis)),
        )),
        Expanded(child: _drag(const SizedBox(height: 52))),
      ]);
    }
    final presence = devicePresence(context, peer.id, peer.online, deviceKey: peer.deviceKey);
    final online = peer.online && ref.canConnect;
    return Row(children: [
      const SizedBox(width: 4),
      Tooltip(message: presence, child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12),
            color: online ? const Color(0xffdff6e8) : const Color(0xffe6e6e6)),
        child: Text(peer.routeConflict ? (zh ? '冲突' : 'Conflict') :
            translate(online ? 'Online' : 'Offline'), maxLines: 1,
            style: TextStyle(fontSize: 11, color: online ? const Color(0xff168657) : Colors.black54)),
      )),
      const SizedBox(width: 11),
      Flexible(child: InkWell(onTap: () => _deviceInformation(ref, peer: peer),
        child: Tooltip(message: translate('Details'), child: Text(_name(peer),
            maxLines: 1, overflow: TextOverflow.ellipsis,
            style: online ? style : style.copyWith(color: const Color(0xff656565)))))),
      RemoveSavedDevice(peer.id, deviceKey: ref.deviceKey, closeDetails: false,
        menu: (label, remove) => Builder(builder: (anchor) {
          Future<void> open() async {
            final refresh = zh ? '刷新' : translate('Refresh');
            final rename = zh ? '重命名' : 'Rename';
            final idle = !miaoAccount.busy;
            final canRename = ref.hasKey && idle;
            var action = await _nativeMenu(anchor, 2, [
              _menuEntry('refresh', refresh, enabled: ref.hasKey && idle),
              _menuEntry('rename', rename, enabled: canRename),
              _menuEntry('delete', label, enabled: remove != null),
            ]);
            if (!anchor.mounted || !mounted || _locked || generation != miaoAccount.generation) return;
            if (action == null) {
              final box = anchor.findRenderObject() as RenderBox;
              final overlay = Overlay.of(anchor).context.findRenderObject() as RenderBox;
              final point = box.localToGlobal(box.size.bottomCenter(Offset.zero), ancestor: overlay);
              action = await showMenu<String>(
                context: anchor, shape: shape, elevation: 8,
                position: RelativeRect.fromRect(
                    Rect.fromLTWH(point.dx - 70, point.dy + 2, 140, 0), Offset.zero & overlay.size),
                menuPadding: const EdgeInsets.symmetric(vertical: 5),
                constraints: const BoxConstraints(minWidth: 140, maxWidth: 206),
                items: [
                  item('refresh', Icons.refresh, refresh, enabled: ref.hasKey && idle),
                  item('rename', Icons.edit_outlined, rename, enabled: canRename),
                  item('delete', Icons.delete_outline, label, enabled: remove != null),
                ],
              );
            }
            if (!mounted || !anchor.mounted || _locked || generation != miaoAccount.generation ||
                ref.current == null || miaoAccount.busy) return;
            switch (action) {
              case 'refresh':
                final key = ref.deviceKey;
                if (key == null) return;
                final result = await miaoAccount.refreshDevice(gFFI.userModel.userName.value, key);
                if (!mounted || _locked || generation != miaoAccount.generation) return;
                showToast(switch (result) {
                  DeviceRefreshResult.failed => translate('Operation failed'),
                  DeviceRefreshResult.missing => translate('Device not found'),
                  DeviceRefreshResult.full => zh ? '设备列表已刷新' : 'Device list refreshed',
                  DeviceRefreshResult.device => zh ? '设备状态已刷新' : 'Device refreshed',
                });
              case 'rename':
                await showMacDeviceRename(context, ref);
              case 'delete':
                remove?.call();
            }
          }
          return _popupTrigger('More', open,
              const MacWorkspaceIcon(MacWorkspaceGlyph.dots, size: 26, color: Color(0xff1b1b1b)),
              key: const ValueKey('device-actions'), size: 26);
        })),
    ]);
  }

  Widget _macGuide(bool zh) {
    final url = miaoDeskDownloadPage();
    final titleHeight = (MediaQuery.textScalerOf(context).scale(14) * 1.45)
        .clamp(22.0, double.infinity);
    final compact = MediaQuery.sizeOf(context).width < 730 ||
        MediaQuery.textScalerOf(context).scale(14) > 19;
    Future<void> download() async {
      try {
        if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
      } catch (error) {
        debugPrint('Cannot open MiaoDesk download page: ${error.runtimeType}');
      }
      if (mounted) showToast(translate('Operation failed'));
    }
    return macPanel(Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: EdgeInsets.only(top: (titleHeight - 16) / 2), child: const Icon(Icons.info, color: macBlue, size: 16)),
      const SizedBox(width: 7),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(compact ? (zh ? '添加设备' : 'Add device') : (zh ? '添加你的其他设备' : 'Add your other devices'),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.45)),
        const SizedBox(height: 3),
        DefaultTextStyle(style: const TextStyle(fontSize: 12, height: 1.5, color: Color(0xff656565)),
          child: Text.rich(TextSpan(children: [
            if (!compact) TextSpan(text: zh ? '在另一台设备打开 ' : 'On another device, visit '),
            WidgetSpan(alignment: PlaceholderAlignment.middle, child: InkWell(
              onTap: download,
              child: Text(zh ? '妙连下载页' : (compact ? 'Download' : 'MiaoDesk downloads'),
                  textScaler: TextScaler.noScaling,
                  style: const TextStyle(fontSize: 12, color: Color(0xff236ec5))))),
            if (compact) TextSpan(text: zh ? '，安装并登录同一账号。' : ' and sign in.')
            else TextSpan(text: zh ? ' 下载安装客户端，登录同一账号后即可在这里远程办公、连接桌面或传输文件。'
                : ' to download MiaoDesk. Sign in with the same account to access its desktop and transfer files.'),
          ]))),
      ])),
      SizedBox(width: 22, height: titleHeight, child: TooltipVisibility(
          visible: false, child: IconButton(
          padding: EdgeInsets.zero, iconSize: 16, color: Colors.black54, tooltip: translate('Close'),
          splashRadius: 11, hoverColor: Colors.transparent,
          onPressed: () => setState(() => _showAddDevice = false),
          icon: const MacWorkspaceIcon(MacWorkspaceGlyph.close, size: 16, color: Color(0xff656565))))),
    ]), padding: const EdgeInsets.fromLTRB(14, 11, 13, 11));
  }

  // AppKit tracks the pointer while a popover or menu is open, so Flutter
  // may never receive an exit event for the button that presented it.
  Widget _popupTrigger(String label, VoidCallback? open, Widget icon,
      {Key? key, double size = 32}) {
    if (!isMacOS) {
      return IconButton(
          padding: EdgeInsets.zero, splashRadius: 15, tooltip: translate(label),
          hoverColor: const Color(0x15000000), onPressed: open, icon: icon);
    }
    var hover = false;
    return TooltipVisibility(visible: false, child: Tooltip(
      message: translate(label),
      child: StatefulBuilder(builder: (_, refresh) {
        void highlight(bool value) {
          if (hover != value) refresh(() => hover = value);
        }
        return InkResponse(
            key: key, onTap: open, radius: size == 32 ? 18 : 14,
            onHover: highlight, onTapDown: (_) => highlight(false),
            hoverColor: Colors.transparent, highlightColor: Colors.transparent,
            splashFactory: NoSplash.splashFactory,
            child: Container(
                width: size, height: size, alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [
                  if (hover) BoxShadow(color: const Color(0x10000000), spreadRadius: size == 32 ? 2 : 1),
                ]),
                child: icon));
      })));
  }

  Widget _tools() => Container(
      key: _panel,
      height: 37,
      decoration: BoxDecoration(
          border: Border.all(
              width: isMacOS ? .5 : 1,
              color: isMacOS ? const Color(0xffe8e8ea) : const Color(0xffededed)),
          borderRadius: BorderRadius.circular(23),
          gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.white, Color(0xfffafafa)])),
      child: Material(
          type: MaterialType.transparency,
          child: Padding(
              padding: EdgeInsets.symmetric(horizontal: isMacOS ? 2 : 2.5),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                ListenableBuilder(
                    listenable: _inbox,
                    builder: (_, __) => Badge.count(
                        count: _inbox.unread,
                        isLabelVisible: _inbox.unread > 0,
                        child: macTool(Icons.notifications_none_rounded,
                            'Message center', () => DesktopMessageCenter.open(context, _inbox),
                            size: 20, artwork: isMacOS
                                ? const MacWorkspaceIcon(MacWorkspaceGlyph.bell,
                                    size: 20, color: Color(0xff656565))
                                : null))),
                SizedBox(width: isMacOS ? 12 : 6),
                Obx(() {
                  final signedIn = gFFI.userModel.isLogin;
                  return SizedBox.square(
                      dimension: 32,
                      child: Builder(builder: (anchor) => _popupTrigger('Account',
                          bind.isDisableAccount()
                              ? null
                              : () => workspaceSensitiveAction(() {
                                    if (!mounted) return;
                                    final user = gFFI.userModel;
                                    if (user.isLogin) {
                                      showMiaoProfileMenu(anchor,
                                          onLogout: () => workspaceSensitiveAction(
                                              logOutConfirmDialog));
                                    } else {
                                      _popover(2);
                                    }
                                  }),
                          Stack(clipBehavior: Clip.none, children: [
                            const MemberAvatar(size: 20, fallback: Icon(Icons.account_circle_outlined,
                                size: 20, color: Color(0xff656565))),
                            if (signedIn)
                              Positioned(
                                  bottom: -1,
                                  right: -1,
                                  child: Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          border: Border.all(color: Colors.white, width: 1.3),
                                          color: const Color(0xff28b86a)))),
                          ]))));
                }),
                SizedBox(width: isMacOS ? 12 : 6),
                if (isMacOS)
                  Builder(builder: (anchor) => _popupTrigger('More',
                      () => _showMore(anchor), const MacWorkspaceIcon(MacWorkspaceGlyph.menu,
                          size: 20, color: Color(0xff656565))))
                else
                  macTool(Icons.menu_rounded, 'More', () => _popover(3), size: 20),
              ]))));

  Widget _avatar(double radius) => CircleAvatar(
      radius: radius,
      backgroundColor: const Color(0xff226ce1),
      child:
          Icon(Icons.person_rounded, size: radius * 1.65, color: Colors.white));

  // A native cancellation returns an empty string. Only a missing host uses Flutter.
  Future<String?> _nativeMenu(BuildContext anchor, double offset,
      List<Map<String, Object>> items, {double horizontalOffset = 0}) async {
    final box = anchor.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    final point = box.localToGlobal(box.size.bottomCenter(Offset.zero));
    try {
      return await const MethodChannel('me.aluvien.miaodesk/workspace-menus')
          .invokeMethod<String>('show', {'x': point.dx + horizontalOffset, 'y': point.dy + offset, 'items': items});
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error) {
      debugPrint('Native workspace menu unavailable: ${error.code}');
      return null;
    }
  }

  Map<String, Object> _menuEntry(String id, String title,
      {bool enabled = true, String? subtitle}) =>
      {'id': id, 'title': title, 'enabled': enabled, if (subtitle != null) 'subtitle': subtitle};

  Future<void> _showMore(BuildContext anchor) async {
    final zh = translate('Login') == '登录';
    final generation = miaoAccount.generation;
    // Align the trailing edge of the 140-point menu with the 240-point account
    // popover. The two toolbar buttons are 44 points apart.
    final action = await _nativeMenu(anchor, 9, [
      if (settings && MacSettingsWindow.installed && !isUnlockPinDisabled())
        _menuEntry('lock', bind.mainGetUnlockPin().isNotEmpty
            ? (zh ? '锁定主界面' : 'Lock main window')
            : (zh ? '设置安全锁' : 'Set up PIN')),
      if (settings) _menuEntry('settings', translate('Settings')),
      _menuEntry('help', translate('Help and feedback')),
      _menuEntry('about', translate('About')),
      {'id': 'separator'},
      _menuEntry('update', translate('Check for updates'),
          subtitle: _updateLabel != null && mainGetLocalBoolOptionSync(kOptionEnableCheckUpdate)
              ? _updateLabel : null),
    ], horizontalOffset: 120 - 70 - 44);
    if (!mounted || _locked) return;
    // About is independent of the account restored while the menu is open.
    if (action != 'about' && (!anchor.mounted || generation != miaoAccount.generation)) return;
    switch (action) {
      case null:
        _popover(3);
      case 'lock':
        if (settings && MacSettingsWindow.installed && !isUnlockPinDisabled()) _lockOrConfigure();
      case 'settings':
        if (settings) MacSettingsWindow.openDefault();
      case 'help':
        openMiaoDeskFeedback(context);
      case 'about':
        showMiaoDeskAbout(context, onUpdateChecked: isMacOS ? _applyUpdate : null);
      case 'update':
        checkMiaoDeskUpdate(context, onChecked: isMacOS ? _applyUpdate : null);
    }
  }

  void _popover(int index) {
    final anchor = _panel.currentContext!.findRenderObject() as RenderBox;
    final right = MediaQuery.sizeOf(context).width -
        anchor.localToGlobal(Offset(anchor.size.width, 0)).dx;
    final user = gFFI.userModel;
    showDialog<void>(
        context: context,
        barrierColor: Colors.transparent,
        builder: (dialog) {
          Widget action(String label, IconData icon, VoidCallback? tap) =>
              Tooltip(
                  message: tap == null
                      ? translate('Not available in this version')
                      : '',
                  child: InkWell(
                      onTap: tap == null
                          ? null
                          : () {
                              Navigator.pop(dialog);
                              tap();
                            },
                      child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          child: Row(children: [
                            Icon(icon,
                                size: 16,
                                color: tap == null
                                    ? Colors.black26
                                    : Colors.black87),
                            const SizedBox(width: 6),
                            Flexible(child: macLabel(label,
                                size: 13,
                                color: tap == null
                                    ? Colors.black38
                                    : Colors.black87)),
                          ]))));
          return Stack(children: [
            Positioned(
                top: anchor.localToGlobal(Offset(0, anchor.size.height)).dy + 5,
                right: right,
                child: Material(
                    elevation: 10,
                    color: const Color(0xfffdfdfd),
                    shadowColor: Colors.black38,
                    borderRadius: BorderRadius.circular(index == 3 ? 13 : 15),
                    child: Container(
                        width: switch (index) {
                          1 => 258.0,
                          2 => 240.0,
                          _ => isMacOS ? 155.0 : 176.0,
                        },
                        decoration: isMacOS ? BoxDecoration(
                            border: Border.all(color: const Color(0x30000000)),
                            borderRadius: BorderRadius.circular(index == 3 ? 13 : 15)) : null,
                        padding: EdgeInsets.all(index == 3 ? 6 : 14),
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (index == 1) ...[
                                macLabel('Status',
                                    weight: FontWeight.w600),
                                const Divider(),
                                const OnlineStatusWidget(),
                                widget.host.buildHelpCards(
                                    stateGlobal.updateUrl.value),
                              ] else if (index == 2) ...[
                                Obx(() => Row(children:[
                                  user.isLogin ? MemberAvatar(size: 40, editable: true, fallback: _avatar(20)) : const CircleAvatar(radius:20,
                                    backgroundColor:Color(0xffe6effe),child:Icon(Icons.person_outline_rounded,color:macBlue,size:24)),
                                  const SizedBox(width:12),
                                  if(user.isLogin) ...[
                                    Expanded(child:Text(maskedAccount(user.userName.value),
                                      maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:14,fontWeight:FontWeight.w600))),
                                    macTool(Icons.logout_rounded,'Logout',(){
                                      Navigator.pop(dialog);
                                      workspaceSensitiveAction(logOutConfirmDialog);
                                    }),
                                  ] else ...[
                                    Expanded(child:macLabel('Account',size:13,weight:FontWeight.w600)),
                                    MiaoDesktopDialogButton(label:translate('Login'),primary:true,onPressed:(){
                                      Navigator.pop(dialog);
                                      workspaceSensitiveAction(()=>loginDialog());
                                    }),
                                  ]
                                ])),
                              ] else ...[
                                if (isMacOS && settings && MacSettingsWindow.installed && !isUnlockPinDisabled())
                                  action(bind.mainGetUnlockPin().isNotEmpty
                                      ? (translate('Login') == '登录' ? '锁定主界面' : 'Lock main window')
                                      : (translate('Login') == '登录' ? '设置安全锁' : 'Set up PIN'),
                                    Icons.lock_outline, _lockOrConfigure),
                                if (settings)
                                  action('Settings', Icons.settings_outlined,
                                      MacSettingsWindow.openDefault),
                                if (!isMacOS)
                                  action('Status', Icons.sensors_rounded,
                                      () => _popover(1)),
                                action('Help and feedback', Icons.help_outline,
                                    () => openMiaoDeskFeedback(context)),
                                action(
                                    'About',
                                    Icons.info_outline,
                                    () => showMiaoDeskAbout(context, onUpdateChecked: isMacOS ? _applyUpdate : null)),
                                const Divider(height: 9),
                                action('Check for updates',
                                    Icons.arrow_circle_up_outlined, () {
                                  checkMiaoDeskUpdate(context, onChecked: isMacOS ? _applyUpdate : null);
                                }),
                                if (isMacOS && _updateLabel != null &&
                                    mainGetLocalBoolOptionSync(kOptionEnableCheckUpdate))
                                  Padding(padding: const EdgeInsets.only(left: 30, right: 5, bottom: 3),
                                    child: Text(_updateLabel!, style: const TextStyle(
                                        fontSize: 11, color: macBlue))),
                              ]
                            ]))))
          ]);
        });
  }

  List<Peer> _localFavorites() {
    final visible = gFFI.peerTabModel.isVisibleEnabled;
    final seen = <String>{trimID(gFFI.serverModel.serverId.text)};
    final known = [
      if (visible[PeerTabIndex.recent.index]) ...gFFI.recentPeersModel.peers,
      if (visible[PeerTabIndex.lan.index]) ...gFFI.lanPeersModel.peers,
    ];
    final peers = [
      if (widget.favorites) ...gFFI.favoritePeersModel.peers,
    ].where((p) => p.id.isNotEmpty && seen.add(p.id)).toList();
    peers.removeWhere((peer) => !storedFavorites.contains(peer.id));
    if (widget.favorites) {
      for (final id in storedFavorites) {
        if (id.isNotEmpty && seen.add(id)) {
          peers.add(Peer.fromJson({'id': id, 'alias': _pendingName(id)}));
        }
      }
    }
    return widget.favorites ? withFavoriteDeviceDetails(peers, known) : peers;
  }

  List<Peer> _favoriteImports(List<Peer> peers) => _localFavorites()
      .where((p) => !peers.any((f) => f.id == p.id))
      .toList();

  String _systemName() {
    final local = trimID(gFFI.serverModel.serverId.text);
    try {
      final info = jsonDecode(bind.mainGetLoginDeviceInfo());
      if (info is Map<String, dynamic>) {
        return AccountDirectory.deviceName({...info, 'id': local});
      }
    } catch (error) {
      debugPrint('Computer name unavailable: ${error.runtimeType}');
    }
    return local;
  }

  String _name(Peer p) {
    if (p.alias.isNotEmpty) return p.alias;
    if (!miaoAccount.signedIn && storedFavorites.contains(p.id)) {
      final alias = _pendingName(p.id);
      if (alias.isNotEmpty) return alias;
    }
    return p.hostname.isNotEmpty ? p.hostname : p.id;
  }

  List<Peer> _directory({bool favorites = false}) => accountPeers(
      miaoAccount.directory,
      gFFI.userModel.userName.value,
      trimID(gFFI.serverModel.serverId.text),
      favorites: favorites);

  List<SavedAccountPeer> _savedDevices() {
    final owner = gFFI.userModel.userName.value;
    return savedAccountPeers(
        miaoAccount.failed ? null : miaoAccount.directoryFor(owner),
        owner,
        gFFI.serverModel.serverId.text);
  }

  List<Widget> _devices() {
    final cloud = miaoAccount.signedIn;
    final zh = translate('Login') == '登录';
    final syncing = miaoAccount.busy;
    final refresh = Row(children: [
      if (syncing)
        const SizedBox.square(
            dimension: 14, child: CircularProgressIndicator(strokeWidth: 1.5)),
      Expanded(
          child: Text(
              miaoAccount.conflict
                  ? (zh ? '收藏已在其他设备更新，请重试' : 'Favorites changed. Please retry.')
                  : miaoAccount.failed
                      ? (zh ? '同步失败，请刷新' : 'Sync failed. Refresh to retry.')
                      : '',
              maxLines: 2, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: Colors.black54))),
      if (!isMacOS) macTool(Icons.refresh_rounded, 'Refresh',
          syncing ? null : () {
            gFFI.userModel.refreshCurrentUser();
          }),
    ]);
    if (page == HomeDestination.favorites) {
      final peers = cloud ? _directory(favorites: true) : _localFavorites();
      final generation = miaoAccount.generation;
      final imports = cloud && !isMacOS ? _favoriteImports(peers) : <Peer>[];
      final disabled = cloud && (syncing || miaoAccount.directory == null);
      return [
        Row(children: [
          if (cloud) Expanded(child: refresh) else const Spacer(),
          if (imports.isNotEmpty)
            PopupMenuButton<Peer>(
              enabled: !disabled,
              tooltip: zh ? '导入本机收藏' : 'Import local favorites',
              icon: const Icon(Icons.cloud_upload_outlined, size: 18),
              itemBuilder: (_) => [
                for (final peer in imports)
                  PopupMenuItem(value: peer, child: Text(_name(peer)))
              ],
              onSelected: (peer) {
                if (mounted && generation == miaoAccount.generation) {
                  _favorite(peer, true);
                }
              },
            ),
          macButton('Add favorite device', disabled ? null : () => _favorite()),
        ]),
        const SizedBox(height: 10),
        for (final peer in peers) _device(peer, favorite: true),
        if (peers.isEmpty)
          Padding(
              padding: const EdgeInsets.only(top: 68),
              child: Center(
                  child:
                      macLabel('No favorite devices', color: Colors.black45))),
      ];
    }
    final selected = _selectedDevice;
    if ((isMacOS || isWindows) && selected != null && selected.current != null) {
      final peer = _savedDevices().where((p) => p.id == selected.id && p.deviceKey == selected.deviceKey).firstOrNull;
      if (peer != null) return [_singleDevice(peer, selected, zh)];
    }
    final peers = _savedDevices();
    final desktop = isMacOS || isWindows;
    final computer = peers.where((p) => !isMobileAccountPeer(p)).toList();
    final phone = peers.where(isMobileAccountPeer).toList();
    Widget group(String title, int count, bool expanded, VoidCallback tap,
            {required bool first}) =>
        Row(children: [
          Expanded(flex: 3, child: InkWell(
            hoverColor: isMacOS ? Colors.transparent : null,
            onTap: tap,
            child: SizedBox(
                height: isMacOS && !first ? 48 : 45,
                child: Padding(
                    padding: EdgeInsets.only(bottom: isMacOS && first ? 2 : 0),
                    child: Row(children: [
                  SizedBox(width: isMacOS ? 5 : 4),
                  if (isMacOS)
                    RotatedBox(quarterTurns: expanded ? 1 : 0,
                      child: const MacWorkspaceIcon(MacWorkspaceGlyph.chevron, size: 18))
                  else Icon(
                      expanded
                          ? Icons.keyboard_arrow_down
                          : Icons.chevron_right,
                      size: 19),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(translate(title),
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  ),
                  Text(' $count',
                      style:
                          const TextStyle(color: Colors.black54, fontSize: 14)),
                ]))))),
          if (first) Expanded(flex: 2, child: refresh),
        ]);
    return [
      if (desktop && _showAddDevice)
        Padding(
          padding: EdgeInsets.only(bottom: isMacOS ? 19 : 14),
          child: isMacOS ? _macGuide(zh) : macPanel(ListTile(
            leading: const Icon(Icons.add_to_queue_outlined, size: 21),
            title: Text(zh ? '添加设备' : 'Add a device'),
            subtitle: Text(zh ? '在另一台设备安装妙连并登录同一账号。'
                : 'Install MiaoDesk on another device and sign in to the same account.'),
            onTap: () => launchUrl(miaoDeskDownloadPage(),
                mode: LaunchMode.externalApplication),
            trailing: macTool(Icons.close, 'Close', () => setState(() => _showAddDevice = false)),
          )),
        ),
      if (peers.isEmpty && (!desktop || !cloud)) const SavedDevicesPlaceholder(),
      if (computer.isNotEmpty || desktop) ...[
        group('Computers', computer.length + (desktop ? 1 : 0), computers,
            () => setState(() => computers = !computers), first: true),
        if (computers) ...[
          if (desktop) _device(null),
          for (final peer in computer) _device(peer),
        ],
      ],
      if (phone.isNotEmpty) ...[
        group('Phones and tablets', phone.length, phones,
            () => setState(() => phones = !phones), first: !desktop && computer.isEmpty),
        if (phones)
          for (final peer in phone) _device(peer),
      ],
    ];
  }

  void _deviceInformation(SavedDeviceRef ref, {Peer? peer}) {
    final generation = miaoAccount.generation;
    final zh = translate('Login') == '登录';
    showMiaoDesktopDialog<void>(context,
        builder: (dialog) => ListenableBuilder(
            listenable: miaoAccount,
            builder: (_, __) {
              final current = ref.current;
              final mayShow = generation == miaoAccount.generation;
              final information = DeviceInformation(
                device: ref,
                desktopPresentation: isMacOS,
                sessionName: ref.local && mayShow ? _systemName() : null,
                sessionPlatform: ref.local && mayShow ? (isWindows ? 'Windows' : 'macOS') : null,
              );
              if (isMacOS) {
                return Dialog(
                  backgroundColor: Colors.white, surfaceTintColor: Colors.transparent,
                  insetPadding: const EdgeInsets.all(16), elevation: 20,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16),
                      side: const BorderSide(color: Color(0x30000000), width: .5)),
                  child: Semantics(namesRoute: true, label: translate('Details'), child: SizedBox(
                    width: 640, height: 460,
                    child: Column(children: [
                      Expanded(child: SingleChildScrollView(
                          padding: const EdgeInsets.all(20), child: information)),
                      const Divider(height: 1, thickness: .75, color: Color(0xffececec)),
                      SizedBox(height: 60, child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 2),
                        child: Row(children: [
                          if (mayShow && current != null && peer != null && ref.hasKey)
                            Expanded(child: Align(alignment: Alignment.centerLeft,
                              child: RemoveSavedDevice(peer.id, deviceKey: ref.deviceKey,
                              menu: (label, confirm) => TextButton(
                                style: TextButton.styleFrom(foregroundColor: const Color(0xffce3535),
                                    minimumSize: const Size(0, 24),
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    padding: const EdgeInsets.all(3),
                                    textStyle: const TextStyle(fontSize: 12.5)),
                                onPressed: confirm, child: Text(label),
                              ))))
                          else
                            const Spacer(),
                          MiaoDesktopDialogButton(primary: true, autofocus: true,
                              label: zh ? '完成' : translate('Done'),
                              onPressed: () => Navigator.pop(dialog)),
                        ]),
                      )),
                    ]),
                  )),
                );
              }
              return MiaoDesktopDialog(
                title: zh ? '设备资料' : 'Device information',
                width: 392,
                content: SizedBox(width: 420, child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(dialog).height * .58),
                  child: SingleChildScrollView(child: information),
                )),
                actions: [
                  if (current != null && peer != null)
                    RemoveSavedDevice(peer.id, deviceKey: ref.deviceKey),
                  MiaoDesktopDialogButton(label: translate('Close'), onPressed: () => Navigator.pop(dialog)),
                ],
              );
            }));
  }

  bool _matchesPreview(Peer peer, SavedDeviceRef ref) {
    if (isWindows) {
      final row = ref.current;
      if (row == null || row['route_conflict'] == true || !ref.hasKey) return false;
    }
    return !(isMacOS || isWindows) ||
        ref.deviceKey == miaoAccount.wallpaperDeviceKey(peer.id);
  }

  Widget _singleDevice(Peer peer, SavedDeviceRef ref, bool zh) {
    final sameDevice = _matchesPreview(peer, ref);
    final thumb = sameDevice ? miaoAccount.wallpaperFor(peer.id) : null;
    final detail = sameDevice ? miaoAccount.sessionWallpaperFor(peer.id) : null;
    final fallback = Center(child: AppleDeviceBadge(platform: peer.platform, size: 58));
    final preview = thumb == null ? fallback : Image.memory(thumb,
        fit: BoxFit.cover, errorBuilder: (_, __, ___) => fallback);
    final ordered = miaoAccount.directory?.toolOrder ?? accountDeviceTools;
    final available = ordered.where((key) =>
        key != 'shutdown' || peer.platform == kPeerPlatformWindows ||
        peer.platform == kPeerPlatformMacOS).toList();
    if (isMacOS) {
      return _macDeviceCard(peer, ref, zh,
          detail == null ? preview : Image.file(detail, key: ObjectKey(detail), fit: BoxFit.cover,
              filterQuality: FilterQuality.medium, errorBuilder: (_, __, ___) => preview),
          ordered, available);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AspectRatio(aspectRatio: 2.5, child: Stack(fit: StackFit.expand, children: [
          ColoredBox(color: const Color(0xffeaf0f9),
            child: detail == null ? preview : Image.file(detail,
                key: isWindows ? ObjectKey(detail) : null, fit: BoxFit.cover, filterQuality: FilterQuality.medium,
                errorBuilder: (_, __, ___) => preview)),
          Positioned(left: 16, bottom: 16, child: FilledButton.icon(
            onPressed: peer.online ? () => _deviceTool(peer, ref, 'desktop') : null,
            icon: const Icon(Icons.desktop_windows_outlined),
            label: Text(peer.online ? (zh ? '进入桌面' : 'Enter desktop') : translate('Offline')),
          )),
        ])),
      ),
      const SizedBox(height: 12),
      LayoutBuilder(builder: (context, constraints) {
        final compact = constraints.maxWidth < 420;
        return Row(children: [
          for (final key in available.take(4))
            Expanded(child: Padding(padding: const EdgeInsets.only(right: 4),
              child: Tooltip(message: _toolLabel(key, zh), child: OutlinedButton(
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 3)),
                onPressed: peer.online ? () => _deviceTool(peer, ref, key) : null,
                child: FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(_toolIcon(key), size: 16),
                  if (!compact) ...[const SizedBox(width: 4), Text(_toolLabel(key, zh))],
                ])),
              )),
            )),
          PopupMenuButton<String>(
            tooltip: zh ? '更多工具' : 'More tools',
            onSelected: (key) => key == 'sort' ? _reorderTools(ordered, zh) : _deviceTool(peer, ref, key),
            itemBuilder: (_) => [
              for (final key in ordered)
                PopupMenuItem(value: key, enabled: peer.online && available.contains(key),
                    child: ListTile(dense: true, leading: Icon(_toolIcon(key), size: 18),
                        title: Text(_toolLabel(key, zh)))),
              const PopupMenuDivider(),
              PopupMenuItem(value: 'sort', child: Text(zh ? '调整工具顺序' : 'Reorder tools')),
            ],
            child: const Padding(padding: EdgeInsets.all(10), child: Icon(Icons.grid_view_rounded, size: 20)),
          ),
        ]);
      }),
    ]);
  }

  Widget _macDeviceCard(Peer peer, SavedDeviceRef ref, bool zh, Widget image,
      List<String> ordered, List<String> available) {
    final canUse = peer.online && ref.canConnect;
    final enabled = canUse ? available : const <String>[];
    Future<void> tools() async {
      final generation = miaoAccount.generation;
      final order = await showMacDeviceTools(context, order: ordered,
          enabled: enabled, zh: zh, label: (key) => _toolLabel(key, zh),
          onTool: (key) {
            if (mounted && generation == miaoAccount.generation && enabled.contains(key)) {
              _deviceTool(peer, ref, key);
            }
          });
      if (order == null || !mounted || ref.current == null ||
          generation != miaoAccount.generation || !await canUseWorkspaceSensitiveAction()) return;
      if (!mounted || ref.current == null || generation != miaoAccount.generation) return;
      if (!await miaoAccount.setToolOrder(order) && mounted) {
        showToast(translate('Operation failed'));
      }
    }

    const divider = VerticalDivider(
        width: 1, thickness: .7, color: Color(0xffd9d9db), indent: 16, endIndent: 16);
    final color = canUse ? const Color(0xff313135) : const Color(0xffa2a2a6);
    return Padding(padding: const EdgeInsets.only(top: 6),
      child: Material(
        color: Colors.white, clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6),
            side: const BorderSide(color: macLine)),
        child: Column(children: [
          AspectRatio(aspectRatio: 2.5, child: Stack(fit: StackFit.expand, children: [
            ColoredBox(color: const Color(0xffeaf0f9), child: image),
            if (canUse)
              Positioned(left: 16, bottom: 16, child: FilledButton.icon(
                onPressed: () => _deviceTool(peer, ref, 'desktop'),
                icon: const Icon(Icons.desktop_windows_outlined),
                label: Text(zh ? '进入桌面' : 'Enter desktop'))),
          ])),
          LayoutBuilder(builder: (context, box) {
            final compact = box.maxWidth < 440;
            return SizedBox(height: 52, child: Row(children: [
              for (final key in available.take(4)) ...[
                Expanded(child: Tooltip(message: _toolLabel(key, zh), child: InkWell(
                  onTap: canUse ? () => _deviceTool(peer, ref, key) : null,
                  child: Center(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: [
                      macDeviceToolIcon(key, size: key == 'view_only' ? 17 : 18, color: color),
                      if (!compact) ...[
                        const SizedBox(width: 8),
                        Text(_toolLabel(key, zh), style: TextStyle(fontSize: 15, color: color)),
                      ],
                    ]))),
                  ),
                ))),
                divider,
              ],
              SizedBox(width: 51, height: 52, child: Semantics(
                button: true, label: zh ? '更多工具' : 'More tools',
                child: InkWell(
                  key: const ValueKey('device-tools'),
                  onTap: tools, hoverColor: const Color(0x08000000),
                  child: const Center(child: MacWorkspaceIcon(MacWorkspaceGlyph.more, size: 17)),
                ))),
            ]));
          }),
        ]),
      ));
  }

  IconData _toolIcon(String key) => switch (key) {
    'file_transfer' => Icons.folder_copy_outlined,
    'view_only' => Icons.visibility_outlined,
    'terminal' => Icons.terminal_rounded,
    'port_forward' => Icons.swap_horiz_rounded,
    'restart' => Icons.restart_alt_rounded,
    _ => Icons.power_settings_new_rounded,
  };

  String _toolLabel(String key, bool zh) => switch (key) {
    'file_transfer' => zh ? '文件传输' : 'File transfer',
    'view_only' => zh ? '观看模式' : 'View only',
    'terminal' => zh ? '终端' : 'Terminal',
    'port_forward' => zh ? '端口映射' : 'Port mapping',
    'restart' => zh ? '重启' : 'Restart',
    _ => zh ? '关机' : 'Shut down',
  };

  Future<void> _reorderTools(List<String> order, bool zh) async {
    final generation = miaoAccount.generation;
    final pending = order.toList();
    final result = await showMiaoDesktopDialog<bool>(context,
        builder: (dialog) => StatefulBuilder(builder: (_, refresh) =>
            MiaoDesktopDialog(
              title: zh ? '调整工具顺序' : 'Reorder tools',
              content: SizedBox(width: 350, height: 290, child: ReorderableListView(
                onReorder: (oldIndex, newIndex) {
                  refresh(() {
                    final item = pending.removeAt(oldIndex);
                    pending.insert(newIndex > oldIndex ? newIndex - 1 : newIndex, item);
                  });
                },
                children: [
                  for (final key in pending)
                    ListTile(key: ValueKey(key), dense: true,
                      leading: Icon(_toolIcon(key), size: 17), title: Text(_toolLabel(key, zh))),
                ],
              )),
              actions: [
                MiaoDesktopDialogButton(label: translate('Cancel'),
                    onPressed: () => Navigator.pop(dialog)),
                MiaoDesktopDialogButton(label: zh ? '保存' : 'Save', primary: true,
                    onPressed: () => Navigator.pop(dialog, true)),
              ],
            )));
    if (result == true && mounted && generation == miaoAccount.generation &&
        !await miaoAccount.setToolOrder(pending) && mounted) {
      showToast(translate('Operation failed'));
    }
  }

  void _deviceTool(Peer peer, SavedDeviceRef ref, String key) {
    if (!peer.online || !ref.canConnect) return;
    workspaceSensitiveAction(() {
      if (!mounted || !ref.canConnect) return;
      connect(context, peer.id, isFileTransfer: key == 'file_transfer',
          isTerminal: key == 'terminal', isTcpTunneling: key == 'port_forward',
          loginMethod: switch (key) {
            'view_only' => 'miao-view-only',
            'restart' => 'miao-restart',
            'shutdown' => 'miao-shutdown',
            _ => '',
          });
    });
  }

  Widget _rowTool(String label, Widget icon, VoidCallback onTap) => TooltipVisibility(
      visible: false,
      child: Tooltip(
          message: label == 'Open device' && translate('Login') == '登录'
              ? '打开设备' : translate(label),
          child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(5),
              hoverColor: Colors.transparent,
              child: SizedBox.square(dimension: 32, child: Center(child: icon)))));

  Widget _device(Peer? peer, {bool favorite = false}) {
    final generation = miaoAccount.generation;
    final ref = SavedDeviceRef(peer?.id ?? trimID(gFFI.serverModel.serverId.text),
        local: peer == null, deviceKey: peer is SavedAccountPeer ? peer.deviceKey : null);
    final name = peer == null
        ? (ref.current == null ? _systemName() : AccountDirectory.deviceName(ref.current!))
        : _name(peer);
    final preview = peer != null && !favorite && _matchesPreview(peer, ref);
    final thumb = preview ? miaoAccount.wallpaperFor(peer.id) : null;
    final session = preview && (isMacOS || isWindows)
        ? miaoAccount.sessionWallpaperFor(peer.id) : null;
    final row = SizedBox(
            height: 54,
            child: Row(children: [
              const SizedBox(width: 15),
              if (peer != null && (thumb != null || session != null))
                ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: SizedBox.square(dimension: 32,
                        child: workspaceDevicePreview(thumb, session,
                            AppleDeviceBadge(platform: peer.platform, size: 32))))
              else if (isMacOS && peer?.platform == 'iOS' && !favorite)
                const MacPhoneBadge()
              else
                AppleDeviceBadge(
                    platform: peer?.platform ?? (isWindows ? kPeerPlatformWindows : kPeerPlatformMacOS), size: 32),
              SizedBox(width: isMacOS ? 6 : 7),
              Expanded(
                  child: Row(children: [
                Flexible(
                    child: Text(name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14,
                            fontWeight: isMacOS ? FontWeight.w400 : FontWeight.w500))),
                if (peer == null)
                  Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      margin: const EdgeInsets.only(left: 5),
                      decoration: BoxDecoration(
                          color: const Color(0xffdceeff),
                          borderRadius: BorderRadius.circular(3)),
                      child: macLabel('This device', size: 11, color: macBlue)),
              ])),
              if (!favorite && peer != null && (!isMacOS || ref.routeConflict))
                Expanded(child: Text(devicePresence(context, peer.id, peer.online, deviceKey: ref.deviceKey),
                    overflow: TextOverflow.ellipsis, maxLines: 1,
                    style: TextStyle(fontSize: 12, color: peer.online ? const Color(0xff198754) : Colors.black54))),
              if (favorite && peer != null) ...[
                ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 72, minHeight: 22),
                    child: macButton('Connect', () => _connect(peer.id))),
                SizedBox(
                    width: 42,
                    child: PopupMenuButton<int>(
                        tooltip: translate('More'),
                        position: PopupMenuPosition.under,
                        padding: EdgeInsets.zero,
                        color: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9)),
                        icon: const Icon(Icons.more_horiz,
                            size: 19, color: Colors.black38),
                        onSelected: (i) {
                          if (!mounted || generation != miaoAccount.generation) return;
                          if (i == 0) {
                            _favorite(peer);
                          } else {
                            _remove(peer);
                          }
                        },
                        itemBuilder: (_) => [
                              PopupMenuItem(
                                  value: 0,
                                  height: 30,
                                  child: macLabel('Edit', size: 13)),
                              PopupMenuItem(
                                  value: 1,
                                  height: 30,
                                  child: macLabel('Remove from Favorites',
                                      size: 13, color: Colors.red.shade700))
                            ])),
              ] else ...[
                if (isMacOS) ...[
                  _rowTool('Details',
                      const MacWorkspaceIcon(MacWorkspaceGlyph.info, size: 17, color: Color(0xff646464)),
                      () => _deviceInformation(ref, peer: peer)),
                  if (peer != null && !isMobileAccountPeer(peer))
                    _rowTool('Open device',
                        const MacWorkspaceIcon(MacWorkspaceGlyph.deviceChevron, size: 12, color: Color(0xffa0a0a0)),
                        () => _selectDevice(peer))
                  else
                    const SizedBox(width: 32),
                  const SizedBox(width: 7),
                ] else ...[
                  macTool(Icons.info_outline, 'Details', () => _deviceInformation(ref, peer: peer)),
                  if (peer != null && !isMobileAccountPeer(peer))
                    macTool(Icons.chevron_right_rounded, 'Open device', () => _selectDevice(peer))
                  else
                    const SizedBox(width: 32),
                  const SizedBox(width: 15),
                ],
              ]
            ]));
    return Padding(
        key: ValueKey(peer == null ? 'own-device' : 'device-row-${ref.deviceKey ?? peer.id}'),
        padding: const EdgeInsets.only(bottom: 8),
        child: macPanel(isMacOS && !favorite
            ? Material(
                color: Colors.transparent,
                child: InkWell(
                    borderRadius: BorderRadius.circular(4),
                    hoverColor: const Color(0x05000000),
                    onTap: peer != null && !isMobileAccountPeer(peer)
                        ? () => _selectDevice(peer)
                        : () => _deviceInformation(ref, peer: peer),
                    child: row))
            : row));
  }

  List<String> storedFavorites = [];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _inbox.start();
    _reloadFavorites();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      gFFI.userModel.refreshCurrentUser();
    }
  }

  Future<void> _reloadFavorites() async {
    if (!widget.favorites) return;
    final ids = await bind.mainGetFav();
    if (mounted) setState(() => storedFavorites = ids);
  }

  String _pendingName(String id) =>
      bind.mainGetLocalOption(key: 'mac-favorite-alias-$id');
  Future<void> _remove(Peer peer) async {
    final generation = miaoAccount.generation;
    final ok = await showMiaoDesktopDialog<bool>(context,
        builder: (dialog) => MiaoDesktopDialog(
                title: translate('Remove from Favorites'),
                content: Text(_name(peer)),
                actions: [
                  MiaoDesktopDialogButton(
                      label: translate('Cancel'),
                      autofocus: true,
                      onPressed: () => Navigator.pop(dialog)),
                  MiaoDesktopDialogButton(
                      label: translate('Remove'),
                      onPressed: () => Navigator.pop(dialog, true))
                ]));
    if (ok != true || !mounted || !await canUseWorkspaceSensitiveAction()) return;
    if (generation != miaoAccount.generation) return;
    if (miaoAccount.signedIn) {
      if(miaoAccount.busy) return;
      await miaoAccount.sync(gFFI.userModel.userName.value,id:peer.id);
      return;
    }
    final ids = (await bind.mainGetFav()).toList()..remove(peer.id);
    await bind.mainStoreFav(favs: ids);
    await bind.mainSetLocalOption(
        key: 'mac-favorite-alias-${peer.id}', value: '');
    bind.mainLoadFavPeers();
    await _reloadFavorites();
  }

  Future<void> _favorite([Peer? peer, bool importing = false]) async {
    final generation = miaoAccount.generation;
    final cloud = miaoAccount.signedIn;
    final owner = gFFI.userModel.userName.value;
    final alias = peer == null
        ? ''
        : peer.alias.isEmpty && (!cloud || importing)
            ? _pendingName(peer.id)
            : peer.alias;
    await showMiaoDesktopDialog<void>(context,
        builder: (_) => FavoriteDeviceDialog(
            account: cloud,
            localId: gFFI.serverModel.serverId.text,
            favorites: cloud ? _directory(favorites:true).map((p)=>p.id).toList() : storedFavorites,
            deviceId: peer?.id,
            alias: alias,
            save: (id, name) async {
              if (!await canUseWorkspaceSensitiveAction()) return 'Failed';
              if (!mounted || generation != miaoAccount.generation) return 'Failed';
              if (cloud) {
                if (miaoAccount.busy || miaoAccount.directory?.owner != owner) return 'Failed';
                if (!FavoriteDeviceDialog.validAccountId(id)) return 'Invalid ID';
                if (id == trimID(gFFI.serverModel.serverId.text)) return 'Local device ID';
                if ((importing || peer == null) && _directory(favorites:true).any((p)=>p.id == id)) return 'Already exists';
                await miaoAccount.sync(owner,id:id,alias:name);
                return generation != miaoAccount.generation || miaoAccount.failed || miaoAccount.conflict ? 'Failed' : null;
              }
              final ids = await bind.mainGetFav();
              if (!mounted) return 'Failed';
              if (peer == null && ids.contains(id)) return 'Already exists';
              if (peer != null && !ids.contains(id)) return 'Failed';
              if (id == trimID(gFFI.serverModel.serverId.text)) {
                return 'Local device ID';
              }
              // LAN discovery alone does not create a persistent peer profile.
              final profile = bind.mainGetPeerSync(id: id);
              final known = profile.isNotEmpty &&
                  (jsonDecode(profile)["info"]?["platform"] as String? ?? "")
                      .isNotEmpty;
              if (known && (name.isNotEmpty || peer != null)) {
                await bind.mainSetPeerAlias(id: id, alias: name);
              }
              await bind.mainSetLocalOption(
                  key: 'mac-favorite-alias-$id', value: known ? '' : name);
              if (peer == null) await bind.mainStoreFav(favs: [...ids, id]);
              await bind.mainLoadFavPeers();
              await _reloadFavorites();
              return null;
            }));
  }

  PopupMenuItem<String> _partnerItem(Peer peer) {
    final name = _name(peer);
    final id = formatID(peer.id);
    return PopupMenuItem(
        value: peer.id,
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(children: [
          AppleDeviceBadge(platform: peer.platform, size: 24),
          const SizedBox(width: 8),
          Expanded(
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(name == peer.id ? id : name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13)),
                if (name != peer.id)
                  Text(id,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, color: Colors.black54)),
              ])),
        ]));
  }

  List<Widget> _assistance() {
    final server = gFFI.serverModel;
    final partners = gFFI.peerTabModel.isVisibleEnabled[PeerTabIndex.recent.index]
        ? partnerHistory(gFFI.recentPeersModel.peers, trimID(server.serverId.text)) : <Peer>[];
    final edit =
        settings && DesktopSettingPage.tabKeys.contains(SettingsTabKey.safety);
    return [
      AnimatedBuilder(
          animation:
              Listenable.merge([server, server.serverId, server.serverPasswd]),
          builder: (context, _) {
            final code = server.serverPasswd.text;
            final canCopy = server.approveMode != 'click' &&
                server.verificationMethod != kUsePermanentPassword &&
                code.isNotEmpty &&
                code != '-';
            final id = server.serverId.text;
            final idReady = id.trim().isNotEmpty &&
                id != translate('Generating ...') &&
                id != '-' &&
                id != '—';
            final method = desktopVerificationLabel(
                server.approveMode, server.verificationMethod);
            Widget credentials(String label, String value,
                {bool dropdown = false}) {
              final title = Row(children: [
                Flexible(
                    child: Text(translate(label),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12))),
                if (dropdown) const Icon(Icons.unfold_more, size: 15)
              ]);
              final content = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (dropdown)
                      DesktopVerificationMenu(enabled: edit, child: title)
                    else
                      title,
                    const SizedBox(height: 7),
                    FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(value,
                            style: heading.copyWith(fontSize: 23))),
                  ]);
              if (dropdown || !idReady) return content;
              return Tooltip(
                  message: translate('Copy to clipboard'),
                  child: InkWell(
                      onTap: () async {
                        await Clipboard.setData(ClipboardData(text: id));
                        showToast(translate('Copied'));
                      },
                      child: content));
            }
            return macPanel(
                Column(children: [
                  Row(children: [
                    Text(translate('Local device'), style: heading),
                    const Spacer(),
                    if (bind.mainGetBuildinOption(
                            key: kOptionHideStopService) !=
                        'Y') ...[
                      macLabel(isMacOS && translate('Login') == '登录'
                          ? '允许远程协助' : 'Allow remote assistance', size: 13),
                      const SizedBox(width: 12),
                      Obx(() => desktopAssistanceSwitch(
                          !widget.host.svcStopped.value,
                          (value) => workspaceSensitiveAction(
                              () => start_service(value)))),
                    ],
                  ]),
                  const SizedBox(height: 20),
                  const Divider(height: 1),
                  SizedBox(height: isMacOS ? 27 : 29),
                  Row(children: [
                    Expanded(child: credentials('Local device ID', id)),
                    Expanded(
                        child: credentials(method,
                            canCopy ? (reveal ? code : '••••••••') : '—',
                            dropdown: true)),
                    macTool(
                        reveal
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        'One-time Password',
                        canCopy ? _toggleReveal : null,
                        size: 17),
                    macTool(Icons.settings_outlined,
                        'Set custom verification code',
                        edit && !isChangePermanentPasswordDisabled()
                            ? () => workspaceSensitiveAction(() {
                                if (mounted) editDesktopVerificationCode(context);
                              })
                            : null,
                        size: 17),
                    const SizedBox(width: 6),
                    macButton(
                        'Copy and share',
                            !idReady
                            ? null
                            : () async {
                                final includeCode = canCopy && reveal &&
                                    await canUseWorkspaceSensitiveAction();
                                if (!mounted) return;
                                await Clipboard.setData(ClipboardData(
                                    text:
                                        includeCode ? '$id\n$code' : id));
                                showToast(translate('Copied'));
                              }),
                  ]),
                  const SizedBox(height: 5),
                  if (canCopy)
                    Center(
                        child: InkWell(
                            onTap: () => workspaceSensitiveAction(() {
                              bind.mainUpdateTemporaryPassword();
                            }),
                            child: macLabel('Refresh Password',
                                size: 12, color: Colors.black45))),
                ]),
                padding: EdgeInsets.fromLTRB(15, isMacOS ? 19 : 20, 15, isMacOS ? 13 : 16));
          }),
      const SizedBox(height: 20),
      macPanel(
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(translate('Control a partner device'), style: heading),
            const SizedBox(height: 4),
            macLabel(
                'Enter the partner device ID and use a verification code or request approval to start remote control.',
                size: 12,
                color: Colors.black54),
            SizedBox(height: isMacOS ? 9 : 12),
            const Divider(height: 1),
            SizedBox(height: isMacOS ? 27 : 26),
            macLabel('Partner device ID', size: 12),
            const SizedBox(height: 5),
            Row(children: [
              SizedBox(
                  width: 182,
                  height: 31,
                  child: ImeEnterGuard(child: TextField(
                      controller: target,
                      onEditingComplete: () {
                        if (!ImeEnterGuard.blocksAction) _connect(target.text);
                      },
                      style: const TextStyle(fontSize: 13),
                      decoration: InputDecoration(
                          hintText: translate('Enter partner device ID'),
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 7),
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(5)),
                          enabledBorder: !isMacOS ? null : OutlineInputBorder(
                              borderSide: const BorderSide(color: Color(0xffe5e5e7)),
                              borderRadius: BorderRadius.circular(6)),
                          focusedBorder: !isMacOS ? null : OutlineInputBorder(
                              borderSide: const BorderSide(color: macBlue, width: 1.5),
                              borderRadius: BorderRadius.circular(6)),
                          suffixIconConstraints: isMacOS ? const BoxConstraints.tightFor(width: 30, height: 28) : null,
                          suffixIcon: PopupMenuButton<String>(
                              enabled: partners.isNotEmpty,
                              tooltip: translate('Partner device ID'),
                              icon: !isMacOS ? const Icon(Icons.expand_more, size: 16)
                                  : Center(child: Container(
                                      width: 18, height: 17,
                                      decoration: BoxDecoration(
                                          color: const Color(0xfff5f5f7),
                                          borderRadius: BorderRadius.circular(4)),
                                      child: const Icon(Icons.expand_more, size: 16))),
                              padding: EdgeInsets.zero,
                              position: PopupMenuPosition.under,
                              offset: const Offset(-134, 2),
                              constraints: const BoxConstraints.tightFor(width: 224),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(9)),
                              onSelected: (id) => target.text = formatID(id),
                              itemBuilder: (_) => partners.map(_partnerItem).toList()))))),
              const SizedBox(width: 36),
              ValueListenableBuilder<TextEditingValue>(
                  valueListenable: target,
                  builder: (_, v, __) {
                    final connect = macButton('Connect',
                        trimID(v.text).isEmpty ? null : () => _connect(v.text),
                        width: 80);
                    return isMacOS ? SizedBox(width: 80, height: 28, child: connect) : connect;
                  }),
            ]),
          ]),
          padding: EdgeInsets.fromLTRB(isMacOS ? 14 : 15, isMacOS ? 12 : 14, 15, isMacOS ? 30 : 28)),
      buildPresetPasswordWarning(),
      Obx(() => widget.host.buildHelpCards(stateGlobal.updateUrl.value)),
    ];
  }

  void _connect(String value) {
    final id = trimID(value);
    if (id.isNotEmpty) {
      workspaceSensitiveAction(() {
        if (mounted) connect(context, id);
      });
    }
  }
}
