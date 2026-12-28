part of 'desktop_setting_page.dart';

String desktopProxyStatusLabel(AsyncSnapshot<bool> state) {
  if (state.connectionState != ConnectionState.done) return 'Waiting';
  if (state.hasError || !state.hasData) return 'Operation failed';
  return state.data == true ? 'Socks5/Http(s) Proxy' : 'No proxy';
}

String desktopKeepAwakeSubtitle({required bool locked, required bool fixed}) {
  if (fixed) return 'Read-only';
  if (locked) return 'Unlock Security Settings';
  return 'Prevent sleep from interrupting an incoming remote session.';
}

Widget desktopReadOnlyLock({String reason = 'Settings'}) => Tooltip(
    message: '${translate(reason)} · ${translate("Read-only")}',
    child: const Icon(Icons.lock_outline, size: 14, color: Colors.black45));

Widget desktopAssistanceSwitch(bool enabled, ValueChanged<bool> onChanged,
    {bool locked = false}) {
  final fixed = isOptionFixed(kOptionStopService);
  if (!fixed && !locked) return macSwitch(enabled, onChanged);
  return Row(mainAxisSize: MainAxisSize.min, children: [
    desktopReadOnlyLock(reason: fixed ? 'Settings' : 'Unlock Security Settings'),
    const SizedBox(width: 6),
    macSwitch(enabled, null),
  ]);
}

void _refreshAssistanceState() {
  if (Get.isRegistered<RxBool>(tag: 'stop-service')) {
    Get.find<RxBool>(tag: 'stop-service').value =
        mainGetBoolOptionSync(kOptionStopService);
  }
}

String? desktopPinRestriction(
    {required bool available, required bool locked, required bool fixed}) {
  if (!available) return 'Not available in this version';
  if (fixed) return 'Read-only';
  if (locked) return 'Unlock Security Settings';
  return null;
}

String? desktopFileTransferRestriction(String access,
    {required bool locked, required bool fixed}) {
  if (access == 'full') return 'Full Access';
  if (access == 'view') return 'Screen Share';
  if (fixed) return 'Read-only';
  if (locked) return 'Unlock Security Settings';
  return null;
}

Rect desktopSettingsFrame(Rect frame, Size size, Iterable<Rect> workAreas) {
  Rect? work;
  double largest = 0;
  for (final area in workAreas) {
    final overlap = frame.intersect(area);
    if (overlap.isEmpty) continue;
    final coverage = overlap.width * overlap.height;
    if (coverage > largest) {
      largest = coverage;
      work = area;
    }
  }
  final left = frame.center.dx - size.width / 2;
  if (work == null) return Offset(left, frame.top) & size;
  final width = size.width.clamp(0.0, work.width).toDouble();
  final height = size.height.clamp(0.0, work.height).toDouble();
  return Rect.fromLTWH(
      left.clamp(work.left, work.right - width).toDouble(),
      frame.top.clamp(work.top, work.bottom - height).toDouble(),
      width,
      height);
}

Future<List<Rect>> _settingsWorkAreas(Rect frame) async {
  try {
    if (isMacOS) {
      // The plugins flip Y relative to different screens on a stacked desktop.
      final info = await window_size.getWindowInfo();
      final work = info.screen?.visibleFrame;
      if (work != null) return [work.shift(frame.topLeft - info.frame.topLeft)];
    } else if (isWindows) {
      // Only the main engine registers window_size on Windows. Both plugins
      // report physical pixels, including negative secondary monitor origins.
      final raw = await DesktopMultiWindow.invokeMethod(
          kMainWindowId, kWindowGetScreenList, '');
      return (jsonDecode(raw) as List).map((screen) {
        final area = screen['visibleFrame'];
        return Rect.fromLTRB(area['l'], area['t'], area['r'], area['b']);
      }).toList();
    }
  } catch (e) {
    debugPrint('Cannot read settings window work area: $e');
  }
  return const [];
}

class MacSettingsWindow extends StatefulWidget {
  static const detailSize = Size(640, 628);
  const MacSettingsWindow({super.key, required this.id, required this.page});
  final int id;
  final String page;
  static int? _id;
  static bool _opening = false;

  static const sessionShortcutsMethod = 'openSessionShortcuts';

  // The core also uses its legacy installation check for system services.
  // Recognize the branded bundle for settings without changing those services.
  static bool isInstalledBundle(String executable) =>
      executable == '/Applications/MiaoDesk.app/Contents/MacOS/RustDesk';

  static bool get installed => bind.mainIsInstalled() ||
      (isMacOS && isInstalledBundle(Platform.resolvedExecutable));

  static Future<void> lockIfOpen() async {
    final id = _id;
    if (!isMacOS || id == null || isUnlockPinDisabled() ||
        bind.mainGetUnlockPin().isEmpty) return;
    if ((await DesktopMultiWindow.getAllSubWindowIds()).contains(id)) {
      await DesktopMultiWindow.invokeMethod(id, 'lockClientSettings', null);
    }
  }

  static bool get _sessionShortcutsAllowed =>
      (isMacOS || isWindows) &&
      !bind.isDisableSettings() &&
      DesktopHomePage.usesWorkspace &&
      bind.mainGetBuildinOption(key: kOptionHideToolbarKeyboardSettings) != 'Y';

  static bool get canConfigureSessionShortcuts =>
      stateGlobal.usesSessionHeader && _sessionShortcutsAllowed;

  static Future<void> requestSessionShortcuts() async {
    if (!canConfigureSessionShortcuts) return;
    // Only the main engine owns the shared settings window ID.
    try {
      await DesktopMultiWindow.invokeMethod(
          kMainWindowId, sessionShortcutsMethod, null);
    } catch (e) {
      debugPrint('Cannot request shortcut settings: $e');
      showToast(translate('Operation failed'));
    }
  }

  static Future<void> openSessionShortcuts() async {
    if (desktopType != DesktopType.main || !_sessionShortcutsAllowed) return;
    await _openPage('keyboard');
  }

  static Map<String, (String, IconData, double)> compactTabs(
          List<SettingsTabKey> visible, {required bool settingsDisabled}) =>
      <String, (String, IconData, double)>{
    if (visible.contains(SettingsTabKey.general))
      'general': ('General', Icons.settings_outlined, 402),
    if (visible.contains(SettingsTabKey.safety))
      'safety': ('Security', Icons.lock_outline_rounded, 388),
    if (!settingsDisabled)
      'keyboard': ('Keyboard', Icons.font_download_outlined, 628),
    if (visible.contains(SettingsTabKey.network))
      'network': ('Network', Icons.language, 168),
  };

  static Future<void> openDefault() async {
    if (bind.isDisableSettings()) return;
    final tabs = compactTabs(DesktopSettingPage.tabKeys, settingsDisabled: false);
    if (tabs.isNotEmpty) await _openPage(tabs.keys.first);
  }

  static Future<void> open(SettingsTabKey tab, {bool advanced = false}) async {
    if (!DesktopSettingPage.tabKeys.contains(tab)) return;
    await _openPage(advanced ? 'advanced-${tab.name}' : tab.name);
  }

  static Future<void> _openPage(String name) async {
    if (_opening) return;
    _opening = true;
    try {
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

// Keep the settings window and its navigator overlays under the same lock.
class DesktopSettingsGuard extends StatefulWidget {
  const DesktopSettingsGuard({
    super.key,
    required this.child,
    required this.onClose,
  });

  final Widget child;
  final VoidCallback onClose;

  @override
  State<DesktopSettingsGuard> createState() => _DesktopSettingsGuardState();
}

class _DesktopSettingsGuardState extends State<DesktopSettingsGuard>
    with WidgetsBindingObserver {
  final _mouseBlocked = false.obs;
  final _sessionBlocked = false.obs;
  late final Timer _timer;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh(checkMouse: true);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh(checkMouse: true);
  }

  Future<void> _refresh({bool checkMouse = false}) async {
    if (_checking) return;
    _checking = true;
    try {
      final restricted = await canBeBlocked();
      // ConnectionPage's video connection counter is in another engine.
      final active = restricted &&
          jsonDecode(await bind.mainGetConnectStatus())['video_conn_count'] != 0;
      if (!mounted) return;
      _sessionBlocked.value = active;
      if (!restricted) {
        _mouseBlocked.value = false;
      } else if (!active && (checkMouse || _mouseBlocked.value)) {
        await shouldBeBlocked(_mouseBlocked, canBeBlocked);
      }
    } catch (_) {
      if (mounted) _sessionBlocked.value = true;
    } finally {
      _checking = false;
    }
    if (mounted) _refreshAssistanceState();
  }

  @override
  void dispose() {
    _timer.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Obx(() {
        final locked = _sessionBlocked.value || _mouseBlocked.value;
        return Stack(fit: StackFit.expand, children: [
          preventMouseKeyBuilder(child: widget.child, block: locked),
          if (locked)
            Material(
              color: const Color(0xf5ffffff),
              child: Stack(alignment: Alignment.center, children: [
                Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.lock_outline, size: 21, color: Colors.black54),
                    const SizedBox(height: 6),
                    macLabel('Security lock', weight: FontWeight.w600),
                    const SizedBox(height: 4),
                    Text(
                        '${translate('Enable remote configuration modification')} · ${translate('Off')}',
                        style: const TextStyle(fontSize: 12, color: Colors.black54)),
                  ]),
                ),
                if (isWindows)
                  Align(
                      alignment: Alignment.topRight,
                      child: IconButton(
                          onPressed: widget.onClose,
                          icon: Icon(Icons.close,
                              size: 18,
                              color: Colors.black54,
                              semanticLabel: translate('Close')))),
              ]),
            ),
        ]);
      });
}

class _MacSettingsWindowState extends State<MacSettingsWindow>
    with WidgetsBindingObserver {
  static const _mobilePathKey = 'miaodesk-mobile-transfer-directory';
  String? _loginStatus;
  bool? _keepAwake;
  String _mobilePath = '';
  bool _changingLogin = false;
  bool _changingAwake = false;
  bool _choosingPath = false;
  late bool _clientLocked = isMacOS && MacSettingsWindow.installed &&
      !isUnlockPinDisabled() && bind.mainGetUnlockPin().isNotEmpty;

  String _text(String zh, String en) =>
      Localizations.localeOf(context).languageCode == 'zh' ? zh : en;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (isMacOS && state == AppLifecycleState.resumed && selected == 'general') {
      _refreshGeneral();
    }
  }

  Future<void> _refreshGeneral() async {
    Future<void> read<T>(String label, Future<T> Function() load,
        ValueChanged<T> apply, T fallback) async {
      T value;
      try {
        value = await load();
      } catch (e) {
        debugPrint('Cannot read $label: $e');
        value = fallback;
      }
      if (mounted) setState(() => apply(value));
    }

    await Future.wait([
      read<String?>('login item',
          () => kMacOSPermChannel.invokeMethod<String>('loginItemStatus'),
          (status) {
            if (!_changingLogin) _loginStatus = status ?? 'unavailable';
          }, 'unavailable'),
      read<bool?>('sleep preference',
          () => kMacOSPermChannel.invokeMethod<bool>('keepSystemAwake'),
          (awake) {
            if (!_changingAwake) _keepAwake = awake;
          }, null),
      read<String>('mobile transfer directory', () async {
        final home = await bind.mainGetHomeDir();
        final path = bind.mainGetLocalOption(key: _mobilePathKey);
        return path.isEmpty ? home : path;
      }, (path) {
        if (!_choosingPath) _mobilePath = path;
      }, ''),
    ]);
  }

  Future<void> _setLogin(bool value) async {
    if (_changingLogin) return;
    setState(() => _changingLogin = true);
    try {
      final status = await kMacOSPermChannel.invokeMethod<String>('setLoginItem', value);
      if (!mounted) return;
      setState(() => _loginStatus = status);
      if (value ? status != 'enabled' && status != 'approval'
          : status != 'disabled' && status != 'missing') {
        showToast(translate('Operation failed'));
      }
    } catch (e) {
      debugPrint('Cannot change login item: $e');
      if (mounted) showToast(translate('Operation failed'));
    } finally {
      if (mounted) {
        setState(() => _changingLogin = false);
        await _refreshGeneral();
      }
    }
  }

  Future<void> _setAwake(bool value) async {
    if (_changingAwake) return;
    setState(() => _changingAwake = true);
    try {
      final enabled = await kMacOSPermChannel.invokeMethod<bool>('keepSystemAwake', value);
      if (mounted) setState(() => _keepAwake = enabled);
    } catch (e) {
      debugPrint('Cannot change sleep preference: $e');
      if (mounted) showToast(translate('Operation failed'));
    } finally {
      if (mounted) setState(() => _changingAwake = false);
    }
  }

  Future<void> _chooseMobilePath() async {
    if (_choosingPath) return;
    setState(() => _choosingPath = true);
    try {
      final path = await kMacOSPermChannel.invokeMethod<String>(
          'selectMobileTransferDirectory', _mobilePath);
      if (!mounted || path == null || path.isEmpty) return;
      final home = await bind.mainGetHomeDir();
      final previous = bind.mainGetLocalOption(key: _mobilePathKey);
      final value = path == home ? '' : path;
      await bind.mainSetLocalOption(key: _mobilePathKey, value: value);
      if (bind.mainGetLocalOption(key: _mobilePathKey) != value) {
        await bind.mainSetLocalOption(key: _mobilePathKey, value: previous);
        throw StateError('Directory preference could not be saved');
      }
      if (mounted) setState(() => _mobilePath = path);
    } catch (e) {
      debugPrint('Cannot set mobile transfer directory: $e');
      if (mounted) showToast(translate('Operation failed'));
    } finally {
      if (mounted) setState(() => _choosingPath = false);
    }
  }

  Future<void> _openMobilePath() async {
    try {
      if (await kMacOSPermChannel.invokeMethod<bool>(
          'openMobileTransferDirectory', _mobilePath) == true) return;
    } catch (e) {
      debugPrint('Cannot open mobile transfer directory: $e');
    }
    if (mounted) showToast(translate('Operation failed'));
  }

  Widget _mobileDirectory() => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: macLabel('Mobile file storage location', size: 13)),
          macButton('Change path', _choosingPath ? null : _chooseMobilePath),
          const SizedBox(width: 7),
          macButton('Open folder', _mobilePath.isEmpty ? null : _openMobilePath),
        ]),
        SizedBox(height: isMacOS ? 7 : 3),
        Tooltip(
            message: '$_mobilePath\n${_text('用于移动设备首次连接时的默认目录，已保存的目录优先。',
                'Default directory for a new mobile connection. A saved directory takes precedence.')}',
            child: Text(_mobilePath, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Colors.black54))),
      ]));
  late final controller = WindowController.fromWindowId(widget.id);
  late String selected;
  late bool advanced;
  bool securityLocked = MacSettingsWindow.installed,
      networkLocked = MacSettingsWindow.installed;
  bool _editingNetwork = false;
  Future<bool>? _proxyStatus;
  late final _statusMenu = DesktopMultiWindow.invokeMethod(
      kMainWindowId, 'hasStatusMenu', null);
  final tabs = MacSettingsWindow.compactTabs(DesktopSettingPage.tabKeys,
      settingsDisabled: bind.isDisableSettings());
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
      if (call.method == 'lockClientSettings' && mounted && isMacOS &&
          !isUnlockPinDisabled() && bind.mainGetUnlockPin().isNotEmpty) {
        Navigator.of(context).popUntil((route) => route.isFirst);
        gFFI.dialogManager.dismissAll();
        setState(() {
          _clientLocked = true;
          securityLocked = true;
          networkLocked = true;
        });
        return;
      }
      if (call.method == 'settingsPage' && mounted) {
        // A second Settings command must not discard an open code editor.
        if (ModalRoute.of(context)?.isCurrent == false) return;
        await _select(call.arguments as String);
      }
    });
    _select(widget.page, first: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    DesktopMultiWindow.setMethodHandler(null);
    super.dispose();
  }

  Future<void> _select(String name, {bool first = false}) async {
    if (_editingNetwork) return;
    setState(() {
      if (name == 'network') _proxyStatus = null;
      selected = name.replaceFirst('advanced-', '');
      advanced = name.startsWith('advanced-') || !tabs.containsKey(selected);
    });
    if (isMacOS && selected == 'general' && !advanced) _refreshGeneral();
    final showUnlock = (selected == 'safety' && securityLocked) ||
        (selected == 'network' && networkLocked);
    final size = advanced
        ? MacSettingsWindow.detailSize
        : Size(640, (isMacOS && selected == 'safety' ? 434 : tabs[selected]!.$3) +
            (showUnlock ? 50 : 0));
    final frame = await controller.getFrame();
    final areas = first ? const <Rect>[] : await _settingsWorkAreas(frame);
    if (!mounted || _editingNetwork ||
        name.replaceFirst('advanced-', '') != selected) return;
    final scale = isWindows ? View.of(context).devicePixelRatio : 1.0;
    await controller.setFrame(desktopSettingsFrame(frame, size * scale, areas));
    if (first) {
      await controller.center();
      // Windows centers on the full monitor, including the taskbar.
      final centered = await controller.getFrame();
      final workAreas = await _settingsWorkAreas(centered);
      if (!mounted) return;
      if (!_editingNetwork && name.replaceFirst('advanced-', '') == selected) {
        final fitted = desktopSettingsFrame(centered, centered.size, workAreas);
        if (fitted != centered) await controller.setFrame(fitted);
      }
      await controller.setTitle(translate('Settings'));
      await controller.setPreventClose(false);
      await controller.show();
      await controller.focus();
      if (isMacOS) {
        try {
          await kMacOSPermChannel.invokeMethod<void>('enableSettingsCloseShortcut');
        } catch (error) {
          debugPrint('Settings close shortcut unavailable: $error');
        }
      }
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
        data: MyTheme.lightTheme.copyWith(
            dividerColor: macLine,
            visualDensity: isMacOS && !advanced ? VisualDensity.standard : null),
        child: Material(
            color: Colors.white,
            child: Column(children: [
                  GestureDetector(
                      onPanStart: (_) => controller.startDragging(),
                      behavior: HitTestBehavior.opaque,
                      child: SizedBox(
                          height: 32,
                          child: Stack(alignment: Alignment.center, children: [
                            Center(
                                child: macLabel(
                                    advanced ? 'Advanced settings' : 'Settings',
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
                  if (_clientLocked)
                    Expanded(child: Center(child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.lock_outline, size: 26, color: Colors.black54),
                        const SizedBox(height: 10),
                        macLabel('Lock client settings', weight: FontWeight.w600),
                        const SizedBox(height: 12),
                        macButton('Unlock Security Settings', () => _unlockSettings(() {
                          if (!mounted) return;
                          setState(() {
                            _clientLocked = false;
                            securityLocked = false;
                            networkLocked = false;
                          });
                        })),
                      ],
                    )))
                  else if (advanced)
                    Expanded(
                        child: DesktopSettingPage._detail(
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
                                padding: EdgeInsets.fromLTRB(
                                    20, 20, 20, selected == 'safety' ? 9 : 10),
                                children: switch (selected) {
                                  'safety' => _security(),
                                  'network' => _network(),
                                  _ => _general(),
                                })),
                  ]
                ])));
  }

  Widget _tab(String name, String label, IconData icon) {
    final active = name == selected;
    final color = active ? const Color(0xff0069f7) : const Color(0xff666666);
    return Padding(
        padding: isMacOS
            ? const EdgeInsets.only(top: 1, bottom: 8)
            : const EdgeInsets.only(bottom: 9),
        child: Material(
            surfaceTintColor: isMacOS ? Colors.transparent : null,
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
                          if (isMacOS)
                            CustomPaint(size: const Size.square(23),
                                painter: _SettingsIcon(name, color))
                          else
                            Icon(icon, size: 23, color: color),
                          if (isMacOS) const SizedBox(height: 2),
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
          {String? subtitle, VoidCallback? onTap, bool dim = false, double? minHeight}) =>
      InkWell(
          onTap: onTap,
          child: Container(
              constraints:
                  BoxConstraints(minHeight: minHeight ?? (subtitle == null ? 38 : 54)),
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
  Widget _unavailableSwitch(String label, {String? subtitle}) => _row(
      label,
      Row(mainAxisSize: MainAxisSize.min, children: [
        macLabel('Not available in this version', size: 11, color: Colors.black45),
        const SizedBox(width: 10),
        macSwitch(false, null)
      ]),
      subtitle: subtitle,
      minHeight: isMacOS && subtitle != null ? 55 : null,
      dim: true);

  Widget _choice(String label, {bool disabled = false}) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        macLabel(label, size: isMacOS ? 13 : 12,
            color: disabled ? Colors.black38 : Colors.black87),
        const SizedBox(width: 10),
        const CircleAvatar(
            radius: 8,
            backgroundColor: Color(0xffefefef),
            child: Icon(Icons.unfold_more, size: 15, color: Colors.black54)),
      ]);

  void _unlockSection(String section) {
    _unlockSettings(() {
      if (!mounted) return;
      setState(() {
        if (section == 'safety') {
          securityLocked = false;
        } else {
          networkLocked = false;
        }
      });
      if (!advanced && selected == section) _select(section);
    });
  }

  Widget _unlockRow(String section, String label) => _group([
        _row(label, const Icon(Icons.lock_outline, size: 16, color: macBlue),
            onTap: () => _unlockSection(section)),
      ]);

  Widget _closePreference(bool hasStatusMenu) {
    final choices = <String, String>{
      if (isWindows) 'minimize': 'Minimize' else '': 'Hide in menu bar',
      isWindows ? '' : 'quit': workspaceQuitLabel,
    };
    final selected = workspaceCloseAction(
        bind.mainGetLocalOption(key: workspaceCloseKey),
        windows: isWindows, hasStatusMenu: hasStatusMenu);
    final enabled = isWindows || hasStatusMenu;
    return PopupMenuButton<String>(
        enabled: enabled,
        color: Colors.white,
        tooltip: translate('When closing the window'),
        initialValue: selected,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        itemBuilder: (_) => [
              for (final item in choices.entries)
                PopupMenuItem(
                    height: 32,
                    value: item.key,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(item.key == selected ? Icons.check : null,
                          color: macBlue, size: 15),
                      const SizedBox(width: 6),
                      macLabel(item.value, size: 13),
                    ])),
            ],
        onSelected: (value) async {
          if (value == selected) return;
          try {
            await bind.mainSetLocalOption(key: workspaceCloseKey, value: value);
            if (mounted) setState(() {});
          } catch (_) {
            if (mounted) showToast(translate('Operation failed'));
          }
        },
        child: _row('When closing the window',
            enabled
                ? _choice(choices[selected]!)
                : Tooltip(
                    message: translate('Not available in this version'),
                    child: macLabel('Default', size: 12, color: Colors.black45)),
            dim: !enabled));
  }

  List<Widget> _general() {
    final keepAwakeFixed = tabs.containsKey('safety') &&
        isOptionFixed(kOptionKeepAwakeDuringIncomingSessions);
    return [
        _group([
          if (isMacOS)
            _row('Start at login',
                macSwitch(_loginStatus == 'enabled' || _loginStatus == 'approval',
                    _changingLogin || !const {'enabled', 'disabled', 'missing', 'approval'}.contains(_loginStatus)
                        ? null : _setLogin),
                subtitle: switch (_loginStatus) {
                  'approval' => _text('请在系统设置的“登录项”中允许妙连启动。',
                      'Allow MiaoDesk in Login Items in System Settings.'),
                  'unsupported' => _text('需要 macOS 13 或更高版本。', 'Requires macOS 13 or later.'),
                  'unavailable' => translate('Not available in this version'),
                  _ => null,
                }),
          if (isMacOS && tabs.containsKey('safety'))
            _row(_text('让这台 Mac 保持唤醒状态', 'Keep this Mac awake'),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  if (securityLocked || keepAwakeFixed) ...[
                    desktopReadOnlyLock(reason: keepAwakeFixed ? 'Settings' : 'Unlock Security Settings'),
                    const SizedBox(width: 6),
                  ],
                  macSwitch(_keepAwake == true,
                      _keepAwake == null || _changingAwake || securityLocked || keepAwakeFixed
                          ? null : _setAwake),
                ]),
                minHeight: 57,
                onTap: securityLocked && !keepAwakeFixed
                    ? () => _unlockSection('safety') : null,
                subtitle: _text('妙连运行时防止电脑自动睡眠，保持远程访问。屏幕仍可休眠。',
                    'Prevent automatic sleep while MiaoDesk runs. The display can still sleep.'))
          else if (tabs.containsKey('safety'))
            _row(
                isWindows ? 'keep-awake-during-incoming-sessions-label' : 'Keep this Mac awake during remote sessions',
                macSwitch(
                    mainGetBoolOptionSync(
                        kOptionKeepAwakeDuringIncomingSessions),
                    securityLocked || keepAwakeFixed
                        ? null
                        : (v) async {
                            await mainSetBoolOption(
                                kOptionKeepAwakeDuringIncomingSessions, v);
                            if (mounted) setState(() {});
                          }),
                onTap: securityLocked && !keepAwakeFixed
                    ? () => _unlockSection('safety')
                    : null,
                subtitle: desktopKeepAwakeSubtitle(
                    locked: securityLocked, fixed: keepAwakeFixed)),
          if (isWindows)
            _closePreference(false)
          else
            FutureBuilder(
                future: _statusMenu,
                builder: (_, state) => _closePreference(state.data == true)),
        ]),
        if (isMacOS) ...[
          _group([
            _unavailableSwitch('Show a file drop window during remote control',
                subtitle: _text('可在独立的文件传输窗口中拖拽文件。',
                    'Drag files in the separate file transfer window.')),
          ]),
          _group([_mobileDirectory()]),
        ],
    ];
  }

  List<Widget> _security() {
    final access = bind.mainGetOptionSync(key: kOptionAccessMode);
    final pinAvailable = MacSettingsWindow.installed && !isUnlockPinDisabled();
    final pinSet = pinAvailable && bind.mainGetUnlockPin().isNotEmpty;
    final pinRestriction = desktopPinRestriction(
        available: pinAvailable,
        locked: securityLocked,
        fixed: pinAvailable && isOptionFixed(kOptionWhitelist));
    final fileRestriction = desktopFileTransferRestriction(access,
        locked: securityLocked, fixed: isOptionFixed(kOptionEnableFileTransfer));
    final file = access == 'full' ||
        (access != 'view' && mainGetBoolOptionSync(kOptionEnableFileTransfer));
    return [
      if (securityLocked) _unlockRow('safety', 'Unlock Security Settings'),
      if (bind.mainGetBuildinOption(key: kOptionHideStopService) != 'Y')
        _group([
          _row(
              isMacOS ? _text('允许远程协助', 'Allow remote assistance') : 'Allow remote assistance',
              Obx(() => desktopAssistanceSwitch(
                      !Get.find<RxBool>(tag: 'stop-service').value, (v) async {
                    await start_service(v);
                    if (mounted) _refreshAssistanceState();
                  }, locked: securityLocked)),
              subtitle: isMacOS
                  ? _text('开启后，同账号设备也可发起连接，仍需按下方方式验证。',
                      'Devices on this account can also request access when enabled. The verification method below still applies.')
                  : null),
      ]),
      _group([
        AnimatedBuilder(
            animation: gFFI.serverModel,
            builder: (context, _) {
              final label = desktopVerificationLabel(
                  bind.mainGetOptionSync(key: kOptionApproveMode),
                  bind.mainGetOptionSync(key: kOptionVerificationMethod));
              return DesktopVerificationMenu(
                  enabled: !securityLocked,
                  unlocked: !securityLocked,
                  onAdvanced: () => _select('advanced-safety'),
                  child: _row(
                      'Verification for incoming assistance',
                      _choice(label, disabled: securityLocked),
                      dim: securityLocked));
            }),
        if (isMacOS)
          _row(_text('自定义验证码', 'Custom verification code'),
              macButton(_text('修改', 'Change'), securityLocked ||
                  isChangePermanentPasswordDisabled() ? null : () =>
                  editDesktopVerificationCode(context, unlocked: true), width: 72),
              dim: securityLocked || isChangePermanentPasswordDisabled()),
      ]),
      _group([
        _row(
            'Lock client settings',
            macSwitch(
                pinSet,
                pinRestriction != null
                    ? null
                    : (_) => _withVerificationAccess(context, true, () async {
                          changeUnlockPinDialog(bind.mainGetUnlockPin(), () {
                            if (mounted) setState(() {});
                          });
                        })),
            subtitle: pinRestriction ??
                'Protect client settings from unauthorized changes.',
            dim: pinRestriction != null)
      ]),
      _group([
        _row(
            'Allow file transfer during remote assistance',
            Row(mainAxisSize: MainAxisSize.min, children: [
              if (fileRestriction != null) ...[
                Tooltip(
                    message: '${translate(fileRestriction)} · ${translate("Read-only")}',
                    child: const Icon(Icons.lock_outline,
                        size: 14, color: Colors.black45)),
                const SizedBox(width: 6),
              ],
              macSwitch(
                  file,
                  fileRestriction != null
                      ? null
                      : (v) async {
                          await mainSetBoolOption(kOptionEnableFileTransfer, v);
                          if (mounted) setState(() {});
                        }),
            ]),
            subtitle: isMacOS
                ? _text('允许双向传输，可在文件窗口拖拽。复制粘贴还需双方支持文件剪贴板。',
                    'Transfer in both directions by dragging files in the transfer window. Copy and paste requires file clipboard support on both devices.')
                : fileRestriction ?? 'Allow file transfers between the two devices during remote assistance.')
      ]),
    ];
  }

  Future<void> _networkDialog(Future<void> Function() open) async {
    if (_editingNetwork || selected != 'network' || advanced) return;
    // Network forms use overlay entries, so ModalRoute.isCurrent stays true.
    _editingNetwork = true;
    try {
      final frame = await controller.getFrame();
      final areas = await _settingsWorkAreas(frame);
      if (!mounted) return;
      final scale = isWindows ? View.of(context).devicePixelRatio : 1.0;
      await controller.setFrame(
          desktopSettingsFrame(frame, Size(frame.width, 438 * scale), areas));
      if (mounted) await open();
    } finally {
      _editingNetwork = false;
      if (mounted && selected == 'network' && !advanced) {
        await _select('network');
      }
    }
  }

  List<Widget> _network() {
    final proxy = bind.mainGetBuildinOption(key: kOptionHideProxySetting) != 'Y';
    final server = bind.mainGetBuildinOption(key: kOptionHideServerSetting) != 'Y';
    if (isMacOS && !proxy && !server) {
      return [
        _group([
          _row(_text('网络设置由管理员管理', 'Network settings are managed by your administrator'),
              desktopReadOnlyLock(), dim: true),
        ]),
      ];
    }
    return [
      if (networkLocked) _unlockRow('network', 'Unlock Network Settings'),
      if (proxy || server)
        FutureBuilder<bool>(
            future: proxy ? (_proxyStatus ??= bind.mainGetProxyStatus()) : null,
            builder: (_, state) => _group([
                  PopupMenuButton<String>(
                      enabled: !networkLocked,
                      color: Colors.white,
                      tooltip: translate('Network'),
                      offset: const Offset(1, 0),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                      itemBuilder: (_) => [
                            for (final label in [
                              if (proxy) 'Proxy settings',
                              if (server) 'ID/Relay Server',
                            ])
                              PopupMenuItem(
                                  value: label,
                                  height: 32,
                                  child: macLabel(label, size: 13)),
                          ],
                      onSelected: (label) => _networkDialog(
                          label == 'Proxy settings'
                              ? changeSocks5Proxy
                              : () => showServerSettings(gFFI.dialogManager, setState)),
                      child: _row(
                          proxy ? 'Proxy settings' : 'ID/Relay Server',
                          _choice(proxy ? desktopProxyStatusLabel(state) : 'Settings',
                              disabled: networkLocked),
                          dim: networkLocked))
                ]))
    ];
  }

  Widget _keyboard() {
    final enabled = ShortcutModel.isEnabled();
    if (isMacOS) {
      return KeyboardShortcutsPageBody(
          workspace: true,
          macSettings: true,
          showMasterToggles: false,
          headerBanner: _group([
            _row('Enable keyboard shortcuts in remote session',
                macSwitch(enabled, (v) async {
                  await ShortcutModel.setEnabled(v);
                  if (mounted) setState(() {});
                })),
            _row('Pass-through to remote',
                macSwitch(ShortcutModel.isPassThrough(), enabled ? (v) async {
                  await ShortcutModel.setPassThrough(v);
                  if (mounted) setState(() {});
                } : null),
                subtitle: 'shortcut-passthrough-tip',
                dim: !enabled),
          ]));
    }
    return KeyboardShortcutsPageBody(
        workspace: true,
        showMasterToggles: false,
        headerBanner: Row(mainAxisSize: MainAxisSize.min, children: [
          if (enabled) ...[
            macLabel('Pass-through to remote', size: 11, color: Colors.black54),
            const SizedBox(width: 6),
            macSwitch(ShortcutModel.isPassThrough(), (v) async {
              await ShortcutModel.setPassThrough(v);
              if (mounted) setState(() {});
            }),
            const SizedBox(width: 12),
          ],
          Tooltip(
              message: translate('Enable keyboard shortcuts in remote session'),
              child: macSwitch(enabled, (v) async {
                await ShortcutModel.setEnabled(v);
                if (mounted) setState(() {});
              })),
        ]));
  }
}

class _SettingsIcon extends CustomPainter {
  const _SettingsIcon(this.name, this.color);
  final String name;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    switch (name) {
      case 'general':
        final tooth = Path()
          ..moveTo(-1.5, -10)
          ..lineTo(1.5, -10)
          ..lineTo(2, -8.4)
          ..lineTo(4.5, -7.4)
          ..lineTo(6.01, -8.13);
        for (int i = 0; i < 8; i++) {
          canvas.drawPath(tooth, pen);
          canvas.rotate(0.7853981633974483);
        }
        canvas.drawCircle(Offset.zero, 2.5, pen);
      case 'safety':
        canvas.drawRRect(RRect.fromRectAndRadius(
            const Rect.fromLTWH(-6.1, -1.5, 12.2, 10.5), const Radius.circular(2)), pen);
        canvas.drawPath(Path()
          ..moveTo(-4.4, -1.5)
          ..lineTo(-4.4, -5.5)
          ..cubicTo(-4.4, -11.5, 4.4, -11.5, 4.4, -5.5)
          ..lineTo(4.4, -1.5), pen);
      case 'keyboard':
        canvas.drawRRect(RRect.fromRectAndRadius(
            const Rect.fromLTWH(-8.6, -9.2, 17.2, 18.4), const Radius.circular(2)), pen);
        canvas.drawPath(Path()
          ..moveTo(-3.5, 4)
          ..lineTo(0, -4)
          ..lineTo(3.5, 4)
          ..moveTo(-2.4, 1.5)
          ..lineTo(2.4, 1.5), pen);
      case 'network':
        canvas.drawCircle(Offset.zero, 9.8, pen);
        canvas.rotate(.31);
        canvas.drawOval(const Rect.fromLTWH(-4.9, -9.8, 9.8, 19.6), pen);
        canvas.drawLine(const Offset(0, -9.8), const Offset(0, 9.8), pen);
        canvas.drawPath(Path()..moveTo(-9.8, 0)..quadraticBezierTo(0, 5, 9.8, 0), pen);
        for (final y in [-5.0, 5.0]) {
          canvas.drawPath(Path()..moveTo(-8.4, y)..quadraticBezierTo(0, y + 4, 8.4, y), pen);
        }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SettingsIcon oldDelegate) =>
      name != oldDelegate.name || color != oldDelegate.color;
}
