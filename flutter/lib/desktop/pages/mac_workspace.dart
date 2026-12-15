part of 'desktop_home_page.dart';

const workspaceCloseKey = 'workspace-close-action';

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

class _MacWorkspaceState extends State<_MacWorkspace> {
  bool devices = true,
      assist = true,
      phones = true,
      computers = true,
      reveal = false;
  late bool guide = bind.mainGetLocalOption(key: 'mac-dismiss-guide') != 'Y';
  final target = TextEditingController();
  final _panel = GlobalKey();
  HomeDestination get page => widget.page;
  bool get settings => !bind.isDisableSettings();
  static const heading = TextStyle(
      fontWeight: FontWeight.w700, fontSize: 17, color: Color(0xff1b1b1b));
  @override
  void dispose() {
    target.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_MacWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.page != oldWidget.page) {
      reveal = false;
      if (page == HomeDestination.favorites || page == HomeDestination.assist) {
        _reloadFavorites();
      }
    }
  }

  void _go(HomeDestination page) => widget.host._navigate(page);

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
              return Row(children: [
                Container(
                    width: tight
                        ? 155
                        : narrow
                            ? 199
                            : 239,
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
                            if (devices) _item(HomeDestination.devices, tight),
                            _group(
                                'Remote assistance',
                                Icons.dashboard_outlined,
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
                      padding:
                          EdgeInsets.only(left: narrow ? 18 : 32, right: 8),
                      child: Row(children: [
                        Expanded(
                            child: _drag(Row(children: [
                          Flexible(
                              child: macLabel(title,
                                  weight: FontWeight.w600, size: 15)),
                          if (page == HomeDestination.devices)
                            macTool(Icons.tune, 'Manage devices',
                                () => _go(HomeDestination.manage),
                                size: 16),
                        ]))),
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
                          ? Padding(
                              padding: const EdgeInsets.all(16),
                              child: PeerTabPage())
                          : AnimatedBuilder(
                              animation: Listenable.merge([
                                gFFI.recentPeersModel,
                                gFFI.favoritePeersModel,
                                gFFI.lanPeersModel
                              ]),
                              builder: (context, _) => ListView(
                                      key: ValueKey(page),
                                      padding: EdgeInsets.fromLTRB(
                                          narrow ? 18 : 40,
                                          page == HomeDestination.favorites
                                              ? 14
                                              : 24,
                                          narrow ? 18 : 40,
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
          child: SizedBox(
              height: 36,
              child: Row(children: [
                const SizedBox(width: 8),
                Icon(icon, size: 19),
                const SizedBox(width: 6),
                Expanded(child: macLabel(title)),
                Icon(
                    expanded
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    size: 16),
                const SizedBox(width: 6)
              ])));

  Widget _item(HomeDestination name, bool tight) => Container(
      height: 34,
      margin: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
          color: page == name ? const Color(0xffdfdfdf) : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
          child: InkWell(
              onTap: () => _go(name),
              child: Row(children: [
                SizedBox(width: tight ? 20 : 35),
                if (name == HomeDestination.devices)
                  SizedBox.square(
                      dimension: 18,
                      child: GridView.count(
                          crossAxisCount: 2,
                          mainAxisSpacing: 1.5,
                          crossAxisSpacing: 1.5,
                          physics: const NeverScrollableScrollPhysics(),
                          padding: EdgeInsets.zero,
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
                    Icon(Icons.bookmark_rounded, color: macBlue, size: 22),
                    Icon(Icons.star, size: 10, color: Colors.white)
                  ])
                else
                  const Icon(Icons.devices_other_rounded,
                      color: macBlue, size: 20),
                const SizedBox(width: 8),
                macLabel(DesktopWorkspace.titles[name]!),
              ]))));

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
            macTool(Icons.notifications_none_rounded, 'Message center',
                () => DesktopMessageCenter.open(context),
                size: 21),
            const SizedBox(width: 6),
            macTool(Icons.account_circle_outlined, 'Account',
                bind.isDisableAccount() ? null : () => _popover(2),
                size: 20),
            const SizedBox(width: 6),
            macTool(Icons.menu_rounded, 'More', () => _popover(3), size: 20),
          ]))));

  void _popover(int index) {
    final anchor = _panel.currentContext!.findRenderObject() as RenderBox;
    final right = MediaQuery.sizeOf(context).width -
        anchor.localToGlobal(Offset(anchor.size.width, 0)).dx;
    final user = gFFI.userModel;
    final username = user.displayNameOrUserName.replaceFirstMapped(
        RegExp(r'^(\d{3})\d{6}(\d{2})$'), (m) => '${m[1]}******${m[2]}');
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
                    borderRadius: BorderRadius.circular(index == 3 ? 13 : 20),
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
                                if (user.isLogin)
                                  Align(
                                      alignment: Alignment.topRight,
                                      child:
                                          macTool(Icons.logout, 'Logout', () {
                                        Navigator.pop(dialog);
                                        logOutConfirmDialog();
                                      })),
                                const CircleAvatar(
                                    radius: 26,
                                    backgroundColor: Color(0xffc6dbff),
                                    child: Icon(Icons.person,
                                        color: macBlue, size: 40)),
                                const SizedBox(height: 10),
                                if (user.isLogin)
                                  Center(child: Text(username, style: heading))
                                else
                                  macButton('Login', () {
                                    Navigator.pop(dialog);
                                    loginDialog();
                                  }),
                                if (user.isLogin)
                                  ListenableBuilder(
                                    listenable: miaoAccount,
                                    builder: (_, __) => !miaoAccount.signedIn
                                        ? const SizedBox.shrink()
                                        : action('My devices', Icons.devices, () {
                                            Navigator.push(context, MaterialPageRoute<void>(
                                                builder: (_) => const AccountDevices()));
                                          }),
                                  ),
                                // Restore when purchase history has a data source.
                                // const Divider(),
                                // action('Purchase history', Icons.receipt_long,
                                //     null),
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

  List<Peer> _peers({bool favorites = false, bool includePending = false}) {
    final visible = gFFI.peerTabModel.isVisibleEnabled;
    final seen = <String>{trimID(gFFI.serverModel.serverId.text)};
    final known = [
      if (visible[PeerTabIndex.recent.index]) ...gFFI.recentPeersModel.peers,
      if (visible[PeerTabIndex.lan.index]) ...gFFI.lanPeersModel.peers,
    ];
    final peers = [
      if (widget.favorites) ...gFFI.favoritePeersModel.peers,
      if (!favorites) ...known,
    ].where((p) => p.id.isNotEmpty && seen.add(p.id)).toList();
    if (favorites) {
      peers.removeWhere((peer) => !storedFavorites.contains(peer.id));
    }
    if (widget.favorites && (favorites || includePending)) {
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
    if (storedFavorites.contains(p.id)) {
      final alias = _pendingName(p.id);
      if (alias.isNotEmpty) return alias;
    }
    return p.hostname.isNotEmpty ? p.hostname : p.id;
  }

  List<Widget> _devices() {
    if (page == HomeDestination.favorites) {
      final peers = _peers(favorites: true);
      return [
        Align(
            alignment: Alignment.centerRight,
            child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 120, minHeight: 24),
                child: macButton('Add favorite device', () => _favorite()))),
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
    final peers = _peers();
    bool mobile(Peer p) =>
        [kPeerPlatformAndroid, 'iOS', 'iPadOS'].contains(p.platform);
    final computer = peers.where((p) => !mobile(p)).toList();
    final phone = peers.where(mobile).toList();
    Widget group(String title, int count, bool expanded, VoidCallback tap) =>
        InkWell(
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
                  macLabel(title, weight: FontWeight.w600),
                  Text(' $count',
                      style:
                          const TextStyle(color: Colors.black54, fontSize: 14)),
                ])));
    return [
      if (guide) ...[
        macPanel(
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.info, color: macBlue, size: 17),
              const SizedBox(width: 8),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    macLabel('Add your other devices', weight: FontWeight.w600),
                    const SizedBox(height: 4),
                    macLabel(
                        'Install MiaoDesk on another device and connect using its device ID.',
                        size: 13,
                        color: Colors.black54),
                  ])),
              macTool(Icons.close, 'Close', () {
                setState(() => guide = false);
                bind.mainSetLocalOption(key: 'mac-dismiss-guide', value: 'Y');
              }, size: 16),
            ]),
            padding: const EdgeInsets.all(14)),
        const SizedBox(height: 16)
      ],
      group('Computers', computer.length + 1, computers,
          () => setState(() => computers = !computers)),
      if (computers) ...[
        _device(null),
        for (final peer in computer) _device(peer)
      ],
      if (phone.isNotEmpty) ...[
        group('Phones and tablets', phone.length, phones,
            () => setState(() => phones = !phones)),
        if (phones)
          for (final peer in phone) _device(peer),
      ],
    ];
  }

  Widget _device(Peer? peer, {bool favorite = false}) {
    final name = peer == null ? Platform.localHostname : _name(peer);
    return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: macPanel(SizedBox(
            height: 54,
            child: Row(children: [
              const SizedBox(width: 15),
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
              if (favorite && peer != null) ...[
                ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 72, minHeight: 22),
                    child: macButton('Connect', () => connect(context, peer.id))),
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
                        onSelected: (i) =>
                            i == 0 ? _favorite(peer) : _remove(peer),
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
                macTool(Icons.info_outline, 'Details', () {
                  if (peer == null) {
                    _go(HomeDestination.assist);
                    return;
                  }
                  showMiaoDesktopDialog<void>(context,
                      builder: (dialog) => MiaoDesktopDialog(
                              title: name,
                              content: SelectableText([
                                if (peer.platform.isNotEmpty) peer.platform,
                                peer.id,
                              ].join(' · ')),
                              actions: [
                                MiaoDesktopDialogButton(
                                    label: translate('Close'),
                                    onPressed: () => Navigator.pop(dialog)),
                                MiaoDesktopDialogButton(
                                    label: translate('Connect'),
                                    primary: true,
                                    onPressed: () {
                                      Navigator.pop(dialog);
                                      connect(context, peer.id);
                                    }),
                              ]));
                }),
                const SizedBox(width: 38),
              ]
            ]))));
  }

  List<String> storedFavorites = [];
  @override
  void initState() {
    super.initState();
    _reloadFavorites();
  }

  Future<void> _reloadFavorites() async {
    if (!widget.favorites) return;
    final ids = await bind.mainGetFav();
    if (mounted) setState(() => storedFavorites = ids);
  }

  String _pendingName(String id) =>
      bind.mainGetLocalOption(key: 'mac-favorite-alias-$id');
  Future<void> _remove(Peer peer) async {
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
    if (ok != true || !mounted) return;
    final ids = (await bind.mainGetFav()).toList()..remove(peer.id);
    await bind.mainStoreFav(favs: ids);
    await bind.mainSetLocalOption(
        key: 'mac-favorite-alias-${peer.id}', value: '');
    bind.mainLoadFavPeers();
    await _reloadFavorites();
  }

  Future<void> _favorite([Peer? peer]) async {
    final alias = peer == null
        ? ''
        : peer.alias.isEmpty
            ? _pendingName(peer.id)
            : peer.alias;
    await showMiaoDesktopDialog<void>(context,
        builder: (_) => FavoriteDeviceDialog(
            localId: gFFI.serverModel.serverId.text,
            favorites: storedFavorites,
            deviceId: peer?.id,
            alias: alias,
            save: (id, name) async {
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
    final partners = _peers(includePending: true);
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
                          !widget.host.svcStopped.value, start_service)),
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
                        canCopy ? () => setState(() => reveal = !reveal) : null,
                        size: 17),
                    macTool(Icons.settings_outlined,
                        'Set custom verification code',
                        edit && !isChangePermanentPasswordDisabled()
                            ? () => editDesktopVerificationCode(context)
                            : null,
                        size: 17),
                    const SizedBox(width: 6),
                    macButton(
                        'Copy and share',
                        !idReady
                            ? null
                            : () async {
                                await Clipboard.setData(ClipboardData(
                                    text:
                                        canCopy && reveal ? '$id\n$code' : id));
                                showToast(translate('Copied'));
                              }),
                  ]),
                  const SizedBox(height: 5),
                  if (canCopy)
                    Center(
                        child: InkWell(
                            onTap: () => bind.mainUpdateTemporaryPassword(),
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
                  child: TextField(
                      controller: target,
                      onSubmitted: (id) => _connect(id),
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
                              itemBuilder: (_) => partners.map(_partnerItem).toList())))),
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
    if (id.isNotEmpty) connect(context, id);
  }
}
