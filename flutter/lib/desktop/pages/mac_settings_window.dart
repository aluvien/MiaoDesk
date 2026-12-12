part of 'desktop_setting_page.dart';

class MacSettingsWindow extends StatefulWidget {
  const MacSettingsWindow({super.key, required this.id, required this.page});
  final int id;
  final String page;
  static int? _id;
  static bool _opening = false;

  static Future<void> open(SettingsTabKey tab, {bool advanced = false}) async {
    if (_opening || !DesktopSettingPage.tabKeys.contains(tab)) return;
    _opening = true;
    try {
      final name = advanced ? 'advanced-${tab.name}' : tab.name;
      final id = _id;
      if (id != null &&
          (await DesktopMultiWindow.getAllSubWindowIds()).contains(id)) {
        final controller = WindowController.fromWindowId(id);
        await controller.show();
        await controller.focus();
        await DesktopMultiWindow.invokeMethod(id, 'settingsPage', name);
        return;
      }
      final controller = await DesktopMultiWindow.createWindow(
          jsonEncode({'macSettings': true, 'page': name}));
      _id = controller.windowId;
      // macOS starts the secondary Flutter engine when the window is shown.
      await controller.show();
    } catch (e) {
      debugPrint('Settings window: $e');
      showToast(translate('Operation failed'));
    } finally {
      _opening = false;
    }
  }

  @override
  State<MacSettingsWindow> createState() => _MacSettingsWindowState();
}

class _MacSettingsWindowState extends State<MacSettingsWindow>
    with WidgetsBindingObserver {
  late final controller = WindowController.fromWindowId(widget.id);
  late String selected;
  late bool advanced;
  bool securityLocked = bind.mainIsInstalled(),
      networkLocked = bind.mainIsInstalled();
  final blocked = false.obs;
  final tabs = <String, (String, IconData, double)>{
    if (DesktopSettingPage.tabKeys.contains(SettingsTabKey.general))
      'general': ('General', Icons.settings_outlined, 402),
    if (DesktopSettingPage.tabKeys.contains(SettingsTabKey.safety))
      'safety': ('Security', Icons.lock_outline_rounded, 388),
    if (!bind.isDisableSettings())
      'keyboard': ('Keyboard', Icons.font_download_outlined, 208),
    if (DesktopSettingPage.tabKeys.contains(SettingsTabKey.network))
      'network': ('Network', Icons.language, 218),
  };
  SettingsTabKey get keyForPage =>
      SettingsTabKey.values.firstWhere((k) => k.name == selected,
          orElse: () => SettingsTabKey.general);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Get.put<RxBool>(mainGetBoolOptionSync(kOptionStopService).obs,
        tag: 'stop-service');
    DesktopMultiWindow.setMethodHandler((call, from) async {
      if (call.method == 'settingsPage' && mounted) {
        Navigator.of(context).popUntil((r) => r.isFirst);
        await _select(call.arguments as String);
      }
    });
    _select(widget.page, first: true);
    shouldBeBlocked(blocked, canBeBlocked);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      shouldBeBlocked(blocked, canBeBlocked);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    DesktopMultiWindow.setMethodHandler(null);
    super.dispose();
  }

  Future<void> _select(String name, {bool first = false}) async {
    setState(() {
      selected = name.replaceFirst('advanced-', '');
      advanced = name.startsWith('advanced-') || !tabs.containsKey(selected);
    });
    final size = advanced
        ? const Size(890, 656)
        : Size(640, selected == 'keyboard' && ShortcutModel.isEnabled()
            ? 492
            : tabs[selected]!.$3 + (selected == 'network' && networkLocked ? 54 : 0));
    final frame = await controller.getFrame();
    if (!mounted || name.replaceFirst('advanced-', '') != selected) return;
    final scale = isWindows ? View.of(context).devicePixelRatio : 1.0;
    await controller.setFrame(Rect.fromLTWH(
        frame.left + (frame.width - size.width * scale) / 2,
        frame.top,
        size.width * scale,
        size.height * scale));
    if (first) {
      await controller.center();
      await controller.setTitle(translate('Settings'));
      await controller.setPreventClose(false);
      await controller.show();
      await controller.focus();
    }
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyW, meta: true):
            controller.close,
      },
      child: Focus(autofocus: true, child: _contents()),
    );
  }

  Widget _contents() {
    final standard = keyForPage;
    return Theme(
        data: MyTheme.lightTheme.copyWith(dividerColor: macLine),
        child: Material(
            color: Colors.white,
            child: Obx(() => preventMouseKeyBuilder(
                block: blocked.value,
                child: Column(children: [
                  GestureDetector(
                      onPanStart: (_) => controller.startDragging(),
                      behavior: HitTestBehavior.opaque,
                      child: SizedBox(
                          height: 32,
                          child: Stack(alignment: Alignment.center, children: [
                            Center(
                                child: macLabel('Settings',
                                    size: 13,
                                    color: Colors.black54,
                                    weight: FontWeight.bold)),
                            if (advanced && tabs.isNotEmpty)
                              Align(
                                  alignment: Alignment.centerLeft,
                                  child: Padding(
                                      padding: const EdgeInsets.only(left: 82),
                                      child: macTool(Icons.arrow_back_ios_new_rounded,
                                          'Back', () => _select(tabs.containsKey(selected)
                                              ? selected : tabs.keys.first), size: 15))),
                            if (isWindows)
                              Align(alignment: Alignment.centerRight,
                                  child: macTool(Icons.close, 'Close', controller.close)),
                          ]))),
                  if (advanced)
                    Expanded(
                        child: DesktopSettingPage(
                            key: ValueKey(standard), initialTabkey: standard))
                  else ...[
                    SizedBox(
                        height: 55,
                        child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              for (final tab in tabs.entries)
                                _tab(tab.key, tab.value.$1, tab.value.$2),
                            ])),
                    const Divider(height: 1),
                    Expanded(
                        child: selected == 'keyboard'
                            ? _keyboard()
                            : ListView(
                                key: ValueKey(selected),
                                padding: const EdgeInsets.all(20),
                                children: switch (selected) {
                                  'safety' => _security(),
                                  'network' => _network(),
                                  _ => _general(),
                                })),
                  ]
                ])))));
  }

  Widget _tab(String name, String label, IconData icon) {
    final active = name == selected;
    final color = active ? const Color(0xff0069f7) : const Color(0xff666666);
    return Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: Material(
            color: Colors.white,
            elevation: active ? 5 : 0,
            shadowColor: Colors.black26,
            borderRadius: BorderRadius.circular(7),
            child: InkWell(
                borderRadius: BorderRadius.circular(7),
                hoverColor: const Color(0x0e000000),
                onTap: () => _select(name),
                child: SizedBox(
                    width: 60,
                    height: 46,
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(icon, size: 23, color: color),
                          macLabel(label,
                              size: 11, weight: FontWeight.w600, color: color)
                        ])))));
  }

  Widget _group(List<Widget> rows) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: macPanel(
          Column(children: [
            for (int i = 0; i < rows.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              rows[i]
            ]
          ]),
          padding: const EdgeInsets.symmetric(horizontal: 9)));
  Widget _row(String title, Widget control,
          {String? subtitle, VoidCallback? onTap, bool dim = false}) =>
      InkWell(
          onTap: onTap,
          child: Container(
              constraints:
                  BoxConstraints(minHeight: subtitle == null ? 38 : 54),
              child: Row(children: [
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                      macLabel(title,
                          size: 13,
                          color: dim ? Colors.black45 : Colors.black87),
                      if (subtitle != null)
                        macLabel(subtitle, size: 11, color: Colors.black54),
                    ])),
                control,
              ])));
  Widget _unsupported(String label) => _row(label, macSwitch(false, null),
      subtitle: 'Not available in this version', dim: true);

  Widget _advancedRow(String label, String value, SettingsTabKey page) => _row(
      label,
      Row(mainAxisSize: MainAxisSize.min, children: [
        macLabel(value, size: 12),
        const SizedBox(width: 7),
        const Icon(Icons.unfold_more, size: 17)
      ]),
      onTap: () => _select('advanced-${page.name}'));

  List<Widget> _general() => [
        _group([
          _unsupported('Start at login'),
          if (tabs.containsKey('safety'))
            _row(
                isWindows ? 'keep-awake-during-incoming-sessions-label' : 'Keep this Mac awake during remote sessions',
                macSwitch(
                    mainGetBoolOptionSync(
                        kOptionKeepAwakeDuringIncomingSessions),
                    securityLocked ||
                            isOptionFixed(
                                kOptionKeepAwakeDuringIncomingSessions)
                        ? null
                        : (v) async {
                            await mainSetBoolOption(
                                kOptionKeepAwakeDuringIncomingSessions, v);
                            if (mounted) setState(() {});
                          }),
                onTap: securityLocked ? () => _select('advanced-safety') : null,
                subtitle: securityLocked ? 'Unlock Security Settings' : null),
          _row('When closing the window',
              macLabel(isWindows ? 'Minimize' : 'Hide in menu bar', size: 12)),
        ]),
        _group([_unsupported('Show a file drop window during remote control')]),
        _group([
          _row(
              'Mobile file storage location',
              Row(children: [
                macButton('Change path', null),
                const SizedBox(width: 7),
                macButton('Open folder', null)
              ]),
              subtitle: 'Not available in this version',
              dim: true)
        ]),
      ];

  List<Widget> _security() {
    final method = bind.mainGetOptionSync(key: kOptionVerificationMethod);
    final access = bind.mainGetOptionSync(key: kOptionAccessMode);
    final file = access == 'full' ||
        (access != 'view' && mainGetBoolOptionSync(kOptionEnableFileTransfer));
    return [
      if (securityLocked)
        _lock(true, 'Unlock Security Settings',
            () => setState(() => securityLocked = false)),
      _group([
        if (isMacOS) _unsupported('Allow devices on this account to control this Mac'),
        if (bind.mainGetBuildinOption(key: kOptionHideStopService) != 'Y')
          _row(
              'Allow remote assistance',
              macSwitch(
                  !mainGetBoolOptionSync(kOptionStopService),
                  securityLocked || isOptionFixed(kOptionStopService)
                      ? null
                      : (v) async {
                          await start_service(v);
                          if (mounted) setState(() {});
                        })),
      ]),
      _group([
        _advancedRow(
            'Verification method',
            bind.mainGetOptionSync(key: kOptionApproveMode) == 'click'
                ? 'Accept via click'
                : method == kUsePermanentPassword
                    ? 'Use a permanent password only'
                    : method == kUseTemporaryPassword
                        ? 'Use a temporary code only'
                        : 'Both verification methods',
            SettingsTabKey.safety)
      ]),
      _group([
        if (bind.mainIsInstalled() && !isUnlockPinDisabled())
          _advancedRow(
              'Lock client settings', 'Unlock with PIN', SettingsTabKey.safety)
        else
          _unsupported('Lock client settings')
      ]),
      _group([
        _row(
            'Allow file transfer during remote assistance',
            macSwitch(
                file,
                securityLocked ||
                        access == 'full' ||
                        access == 'view' ||
                        isOptionFixed(kOptionEnableFileTransfer)
                    ? null
                    : (v) async {
                        await mainSetBoolOption(kOptionEnableFileTransfer, v);
                        if (mounted) setState(() {});
                      }))
      ]),
    ];
  }

  Future<void> _networkDialog(Future<void> Function() open) async {
    final frame = await controller.getFrame();
    if (!mounted || selected != 'network' || advanced) return;
    final scale = isWindows ? View.of(context).devicePixelRatio : 1.0;
    await controller.setFrame(frame.topLeft & Size(frame.width, 438 * scale));
    if (!mounted || selected != 'network' || advanced) return;
    try {
      await open();
    } finally {
      if (mounted && selected == 'network' && !advanced) {
        await _select('network');
      }
    }
  }

  List<Widget> _network() => [
        if (networkLocked)
          _lock(true, 'Unlock Network Settings',
              () => setState(() => networkLocked = false)),
        if (bind.mainGetBuildinOption(key: kOptionHideServerSetting) != 'Y')
          _group([
            _row('ID/Relay Server',
                const Icon(Icons.chevron_right, size: 17, color: Colors.black45),
                dim: networkLocked,
                onTap: networkLocked
                    ? null
                    : () => _networkDialog(() =>
                        showServerSettings(gFFI.dialogManager, setState))),
          ]),
        if (bind.mainGetBuildinOption(key: kOptionHideProxySetting) != 'Y')
          FutureBuilder<bool>(
              future: bind.mainGetProxyStatus(),
              builder: (_, state) => _group([
                    _row(
                        'Proxy settings',
                        Row(children: [
                          macLabel(
                              state.data == true
                                  ? 'Socks5/Http(s) Proxy'
                                  : 'No proxy',
                              size: 13),
                          const SizedBox(width: 6),
                          const Icon(Icons.unfold_more, size: 16)
                        ]),
                        onTap: networkLocked
                            ? null
                            : () => _networkDialog(changeSocks5Proxy)),
                  ])),
      ];
  Widget _keyboard() {
    final enabled = ShortcutModel.isEnabled();
    return KeyboardShortcutsPageBody(
        workspace: true,
        showMasterToggles: false,
        headerBanner: _group([
          _row('Enable keyboard shortcuts in remote session',
              macSwitch(enabled, (v) async {
                await ShortcutModel.setEnabled(v);
                if (mounted && selected == 'keyboard') await _select('keyboard');
              }), subtitle: enabled ? null : 'Keyboard shortcuts are handled locally.'),
          if (enabled)
            _row('Pass-through to remote',
                macSwitch(ShortcutModel.isPassThrough(), (v) async {
                  await ShortcutModel.setPassThrough(v);
                  if (mounted) setState(() {});
                })),
        ]));
  }
}
