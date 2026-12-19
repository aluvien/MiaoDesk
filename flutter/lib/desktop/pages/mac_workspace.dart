part of 'desktop_home_page.dart';

const workspaceCloseKey = 'workspace-close-action';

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
    final ref = SavedDeviceRef(peer.id);
    if (ref.current == null) return;
    if (page != HomeDestination.devices) widget.host._navigate(HomeDestination.devices);
    setState(() => _selectedDevice = ref);
  }

  Widget _deviceSidebar(bool tight) => ListenableBuilder(
        listenable: miaoAccount,
        builder: (_, __) => Column(children: [
          for (final peer in _savedDevices().where((p) => !isMobileAccountPeer(p)))
            ListTile(
              dense: true, visualDensity: VisualDensity.compact,
              key: ValueKey('device-sidebar-${peer.id}'),
              selected: page == HomeDestination.devices &&
                  _selectedDevice?.id == peer.id && _selectedDevice?.current != null,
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
              final sidebarWidth = tight ? 155.0 : narrow ? 199.0 : 239.0;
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
                          left: page == HomeDestination.devices
                              ? deviceGutter
                              : narrow ? 18 : 32,
                          right: 8),
                      child: Row(children: [
                        Expanded(child: ListenableBuilder(
                          listenable: miaoAccount,
                          builder: (context, _) {
                            final ref = page == HomeDestination.devices ? _selectedDevice : null;
                            final peer = ref?.current == null ? null :
                                _savedDevices().where((p) => p.id == ref!.id).firstOrNull;
                            return Row(children: [
                              Expanded(child: _drag(Row(children: [
                                Flexible(child: Text(peer == null ? translate(title) : _name(peer),
                                    maxLines: 1, overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
                                if (peer != null) ...[
                                  const SizedBox(width: 8),
                                  Icon(Icons.circle, size: 7, color: peer.online ? const Color(0xff168657) : Colors.black38),
                                  const SizedBox(width: 4),
                                  Flexible(child: Text(devicePresence(context, peer.id, peer.online),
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
                            enabled: () => mainGetLocalBoolOptionSync(kOptionEnableCheckUpdate)),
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
                Icon(icon, size: 18, color: const Color(0xff30343b)),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(translate(title),
                      maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13.5,
                          fontWeight: FontWeight.w500)),
                ),
                Icon(
                    expanded
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    size: 16),
                const SizedBox(width: 6)
              ])));

  Widget _item(HomeDestination name, bool tight) => Container(
      margin: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
          color: page == name &&
                  (name != HomeDestination.devices || _selectedDevice?.current == null)
              ? const Color(0xffdfdfdf) : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
          child: InkWell(
              onTap: () => _go(name),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 34),
                child: Row(children: [
                SizedBox(width: tight ? 20 : 35),
                if (name == HomeDestination.devices)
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
                else if (name == HomeDestination.favorites)
                  const Stack(alignment: Alignment.center, children: [
                    Icon(Icons.bookmark_rounded, color: macBlue, size: 20),
                    Icon(Icons.star, size: 10, color: Colors.white)
                  ])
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

  Widget _tools() => Container(
      key: _panel,
      height: 37,
      decoration: BoxDecoration(
          border: Border.all(color: const Color(0xffededed)),
          borderRadius: BorderRadius.circular(23),
          gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.white, Color(0xfffafafa)])),
      child: Material(
          type: MaterialType.transparency,
          child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2.5),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                // Restore when wireless display discovery and layout are connected.
                // macTool(Icons.filter_none_rounded, 'Wireless second screen', () => _popover(0)),
                ListenableBuilder(
                    listenable: _inbox,
                    builder: (_, __) => Badge.count(
                        count: _inbox.unread,
                        isLabelVisible: _inbox.unread > 0,
                        child: macTool(Icons.notifications_none_rounded,
                            'Message center', () => DesktopMessageCenter.open(context, _inbox),
                            size: 20))),
                const SizedBox(width: 6),
                Obx(() {
                  final signedIn = gFFI.userModel.isLogin;
                  return SizedBox.square(
                      dimension: 32,
                      child: Builder(builder: (anchor) => IconButton(
                          padding: EdgeInsets.zero,
                          splashRadius: 15,
                          tooltip: translate('Account'),
                          hoverColor: const Color(0x15000000),
                          onPressed: bind.isDisableAccount()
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
                          icon: Stack(clipBehavior: Clip.none, children: [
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
                const SizedBox(width: 6),
                macTool(Icons.menu_rounded, 'More', () => _popover(3),
                    size: 20),
              ]))));

  Widget _avatar(double radius) => CircleAvatar(
      radius: radius,
      backgroundColor: const Color(0xff226ce1),
      child:
          Icon(Icons.person_rounded, size: radius * 1.65, color: Colors.white));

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
                              horizontal: 8, vertical: 5),
                          child: Row(children: [
                            Icon(icon,
                                size: 16,
                                color: tap == null
                                    ? Colors.black26
                                    : Colors.black87),
                            const SizedBox(width: 6),
                            macLabel(label,
                                size: 13,
                                color: tap == null
                                    ? Colors.black38
                                    : Colors.black87),
                          ]))));
          return Stack(children: [
            Positioned(
                top: anchor.localToGlobal(Offset(0, anchor.size.height)).dy + 5,
                right: right + (index == 0 ? 9 : 0),
                child: Material(
                    elevation: 10,
                    color: const Color(0xfffdfdfd),
                    shadowColor: Colors.black38,
                    borderRadius: BorderRadius.circular(index == 3 ? 13 : 15),
                    child: Container(
                        width: [282.0, 258.0, 240.0, 176.0][index],
                        padding: EdgeInsets.all(index == 3 ? 6 : 14),
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (index == 0) ...[
                                macLabel('Wireless second screen',
                                    weight: FontWeight.w600),
                                const SizedBox(height: 5),
                                macLabel('Not available in this version',
                                    size: 12, color: Colors.black54),
                                const Divider(),
                                action(
                                    'Connectable devices', Icons.refresh, null),
                                const Divider(),
                                action('Layout direction',
                                    Icons.screen_rotation_outlined, null)
                              ] else if (index == 1) ...[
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
                                // Restore when this shortcut opens the security lock.
                                // action(
                                //     'Security lock', Icons.lock_outline, null),
                                if (settings)
                                  action('Settings', Icons.settings_outlined,
                                      MacSettingsWindow.openDefault),
                                action('Status', Icons.sensors_rounded,
                                    () => _popover(1)),
                                action('Help and feedback', Icons.help_outline,
                                    () => openMiaoDeskFeedback(context)),
                                // Restore when online support has a destination.
                                // action('Online support',
                                //     Icons.headset_mic_outlined, null),
                                action(
                                    'About',
                                    Icons.info_outline,
                                    () => showMiaoDeskAbout(context)),
                                const Divider(height: 9),
                                action('Check for updates',
                                    Icons.arrow_circle_up_outlined, () {
                                  checkMiaoDeskUpdate(context);
                                }),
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

  List<Peer> _savedDevices() {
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
    void updateWallpaper() => workspaceSensitiveAction(() async {
      if (!mounted) return;
      final ok = await miaoAccount.authorizeWallpaper(zh
          ? '请选择当前桌面正在使用的壁纸原图。妙连只同步缩略图，不会更改墙纸。'
          : 'Select the current wallpaper. Only a thumbnail will be shared. Your wallpaper will not change.');
      if (!mounted || ok == null) return;
      showToast(ok
          ? (zh ? '缩略图已同步，请在手机上刷新设备列表' : 'Preview synced. Refresh the device list on your phone.')
          : (zh ? '未同步，请确认选中了当前壁纸原图并重试' : 'Sync failed. Check the selected wallpaper and retry.'));
    });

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
      if (isMacOS && cloud && !miaoAccount.wallpaperUnavailable &&
          page != HomeDestination.favorites)
        macTool(Icons.wallpaper_outlined,
            zh ? '更新壁纸预览' : 'Refresh wallpaper preview',
            syncing ? null : updateWallpaper),
      macTool(Icons.refresh_rounded, 'Refresh',
          syncing ? null : () {
            gFFI.userModel.refreshCurrentUser();
          }),
    ]);
    if (page == HomeDestination.favorites) {
      final peers = cloud ? _directory(favorites: true) : _localFavorites();
      final generation = miaoAccount.generation;
      final imports = cloud
          ? _localFavorites()
              .where((p) => !peers.any((f) => f.id == p.id))
              .toList()
          : <Peer>[];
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
      final peer = _savedDevices().where((p) => p.id == selected.id).firstOrNull;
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
            onTap: tap,
            child: SizedBox(
                height: 45,
                child: Row(children: [
                  const SizedBox(width: 4),
                  Icon(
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
                ])))),
          if (first) Expanded(flex: 2, child: refresh),
        ]);
    return [
      if (isMacOS && cloud && miaoAccount.wallpaperUnavailable)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(children: [
            const Icon(Icons.wallpaper_outlined, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                zh
                    ? '本机壁纸缩略图未同步。选择当前壁纸原图，仅向同账号设备同步缩略图。'
                    : 'Wallpaper preview unavailable. Select your current wallpaper to share its thumbnail with your devices.',
                style: const TextStyle(fontSize: 12),
              ),
            ),
            const SizedBox(width: 8),
            macButton(zh ? '授权当前壁纸' : 'Select wallpaper',
                syncing ? null : updateWallpaper),
          ]),
        ),
      if (desktop && _showAddDevice)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: macPanel(ListTile(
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
              return MiaoDesktopDialog(
                title: zh ? '设备资料' : 'Device information',
                content: SizedBox(width: 420, child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(dialog).height * .58),
                  child: SingleChildScrollView(
                    child: DeviceInformation(
                      device: ref,
                      sessionName: ref.local && mayShow ? Platform.localHostname : null,
                      sessionPlatform: ref.local && mayShow ? (isWindows ? 'Windows' : 'macOS') : null,
                    ),
                  ),
                )),
                actions: [
                  if (current != null && peer != null)
                    RemoveSavedDevice(peer.id),
                  MiaoDesktopDialogButton(
                    label: translate('Close'), onPressed: () => Navigator.pop(dialog)),
                ],
              );
            }));
  }

  Widget _singleDevice(Peer peer, SavedDeviceRef ref, bool zh) {
    final thumb = miaoAccount.wallpaperFor(peer.id);
    final detail = miaoAccount.sessionWallpaperFor(peer.id);
    final fallback = Center(child: AppleDeviceBadge(platform: peer.platform, size: 58));
    final preview = thumb == null ? fallback : Image.memory(thumb,
        fit: BoxFit.cover, errorBuilder: (_, __, ___) => fallback);
    final ordered = miaoAccount.directory?.toolOrder ?? accountDeviceTools;
    final available = ordered.where((key) =>
        key != 'shutdown' || peer.platform == kPeerPlatformWindows ||
        peer.platform == kPeerPlatformMacOS).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AspectRatio(aspectRatio: 2.5, child: Stack(fit: StackFit.expand, children: [
          ColoredBox(color: const Color(0xffeaf0f9),
            child: detail == null ? preview : Image.file(detail,
                fit: BoxFit.cover, filterQuality: FilterQuality.medium,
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
    if (!peer.online || ref.current?['online'] != true) return;
    workspaceSensitiveAction(() {
      if (!mounted || ref.current?['online'] != true) return;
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

  Widget _device(Peer? peer, {bool favorite = false}) {
    final generation = miaoAccount.generation;
    final ref = SavedDeviceRef(peer?.id ?? trimID(gFFI.serverModel.serverId.text),
        local: peer == null);
    final name = peer == null
        ? (ref.current == null ? Platform.localHostname : AccountDirectory.deviceName(ref.current!))
        : _name(peer);
    return Padding(
        key: ValueKey(peer == null ? 'own-device' : 'device-row-${peer.id}'),
        padding: const EdgeInsets.only(bottom: 8),
        child: macPanel(SizedBox(
            height: 54,
            child: Row(children: [
              const SizedBox(width: 15),
              if (peer != null && miaoAccount.wallpaperFor(peer.id) != null && !favorite)
                ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Image.memory(miaoAccount.wallpaperFor(peer.id)!,
                        width: 32, height: 32, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => AppleDeviceBadge(platform: peer.platform, size: 32)))
              else
                AppleDeviceBadge(
                    platform: peer?.platform ?? (isWindows ? kPeerPlatformWindows : kPeerPlatformMacOS), size: 32),
              const SizedBox(width: 7),
              Expanded(
                  child: Row(children: [
                Flexible(
                    child: Text(name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w500))),
                if (peer == null)
                  Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      margin: const EdgeInsets.only(left: 5),
                      decoration: BoxDecoration(
                          color: const Color(0xffdceeff),
                          borderRadius: BorderRadius.circular(3)),
                      child: macLabel('This device', size: 11, color: macBlue)),
              ])),
              if (!favorite && peer != null)
                Expanded(child: Text(devicePresence(context, peer.id, peer.online),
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
                macTool(Icons.info_outline, 'Details', () => _deviceInformation(ref, peer: peer)),
                if (peer != null && !isMobileAccountPeer(peer))
                  macTool(Icons.chevron_right_rounded, 'Open device', () => _selectDevice(peer))
                else
                  const SizedBox(width: 32),
                const SizedBox(width: 15),
              ]
            ]))));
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
            localId: gFFI.serverModel.serverId.text,
            favorites: cloud ? _directory(favorites:true).map((p)=>p.id).toList() : storedFavorites,
            deviceId: peer?.id,
            alias: alias,
            save: (id, name) async {
              if (!await canUseWorkspaceSensitiveAction()) return 'Failed';
              if (!mounted || generation != miaoAccount.generation) return 'Failed';
              if (cloud) {
                if (miaoAccount.busy || miaoAccount.directory?.owner != owner) return 'Failed';
                if (!RegExp(r'^[a-zA-Z0-9_-]{1,32}$').hasMatch(id)) return 'Invalid ID';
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
                      macLabel('Allow remote assistance', size: 13),
                      const SizedBox(width: 12),
                      Obx(() => desktopAssistanceSwitch(
                          !widget.host.svcStopped.value,
                          (value) => workspaceSensitiveAction(
                              () => start_service(value)))),
                    ],
                  ]),
                  const SizedBox(height: 20),
                  const Divider(height: 1),
                  const SizedBox(height: 29),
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
                padding: const EdgeInsets.fromLTRB(15, 20, 15, 16));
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
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 26),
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
                          suffixIcon: PopupMenuButton<String>(
                              enabled: partners.isNotEmpty,
                              tooltip: translate('Partner device ID'),
                              icon: const Icon(Icons.expand_more, size: 16),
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
                  builder: (_, v, __) => macButton('Connect',
                      trimID(v.text).isEmpty ? null : () => _connect(v.text),
                      width: 80)),
            ]),
          ]),
          padding: const EdgeInsets.fromLTRB(15, 14, 15, 28)),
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
