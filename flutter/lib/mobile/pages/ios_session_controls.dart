part of 'remote_page.dart';

const _blue = Color(0xff3a7bfd);
const _card = Color(0xff5a5b5f);
const _track = Color(0xff33383e);

class _IosSession extends StatefulWidget {
  const _IosSession(
      {required this.remote,
      required this.child,
      required this.watching,
      required this.ime});
  final _RemotePageState remote;
  final Widget child;
  final bool watching;
  final bool ime;
  @override
  State<_IosSession> createState() => _IosSessionState();
}

class _IosSessionState extends State<_IosSession> with WidgetsBindingObserver {
  _RemotePageState get remote => widget.remote;
  FfiModel get model => gFFI.ffiModel;
  String get id => remote.widget.id;
  SessionID get sid => remote.sessionId;
  bool get control => !widget.watching && model.keyboard && !model.viewOnly;
  bool get isMac => model.pi.platform == kPeerPlatformMacOS;
  bool get displayAllowed =>
      bind.mainGetBuildinOption(key: kOptionHideToolbarDisplaySettings) != 'Y';
  bool get inputAllowed =>
      bind.mainGetBuildinOption(key: kOptionHideToolbarKeyboardSettings) != 'Y';
  bool get canSwitch =>
      model.pi.displays.length > 1 &&
      model.pi.currentDisplay != kAllDisplayValue &&
      (PrivacyModeState.find(id).isEmpty ||
          allowDisplaySwitchInPrivacyMode(
              model.pi, PrivacyModeState.find(id).value));
  String? panel;
  bool keyboard = false, combination = false, secondary = false;
  bool quickDisplay = false, hideBar = false, autoHide = false;
  final Set<String> modifiers = {};
  final scroll = ScrollController();
  double previousOffset = 0;
  Timer? autoHideTimer;
  String? quality;
  int? fps;
  bool fpsAllowed = false;
  bool rotated = false;
  static const root = 'Operations';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    autoHide = bind.mainGetLocalOption(key: 'ios-auto-hide-bar') == 'Y';
    quickDisplay = bind.mainGetLocalOption(key: 'ios-quick-display') == 'Y';
    _scheduleHide();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    autoHideTimer?.cancel();
    scroll.dispose();
    if (rotated) SystemChrome.setPreferredOrientations([]);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && mounted) {
      setState(modifiers.clear);
    }
  }

  @override
  void didUpdateWidget(_IosSession oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!control) {
      keyboard = false;
      modifiers.clear();
    }
    if (widget.ime) {
      panel = null;
      keyboard = false;
    }
  }

  void _scheduleHide() {
    autoHideTimer?.cancel();
    if (autoHide && panel == null && !keyboard) {
      autoHideTimer = Timer(const Duration(seconds: 5), () {
        if (mounted && !widget.ime && !model.waitForFirstImage.value) {
          setState(() => hideBar = true);
        }
      });
    }
  }

  void open(String? name) {
    if (panel == root && scroll.hasClients) previousOffset = scroll.offset;
    if (panel == null) previousOffset = 0;
    setState(() {
      modifiers.clear();
      keyboard = false;
      panel = name;
      hideBar = false;
    });
    _scheduleHide();
    if (name == 'Picture quality') _readQuality();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients && panel == name) {
        scroll.jumpTo(name == root
            ? previousOffset.clamp(0.0, scroll.position.maxScrollExtent)
            : 0);
      }
    });
  }

  Future<void> _readQuality() async {
    final current = await bind.sessionGetImageQuality(sessionId: sid);
    final rate = await bind.sessionGetOption(sessionId: sid, arg: 'custom-fps');
    final direct =
        ConnectionTypeState.find(id).direct.value == ConnectionType.strDirect;
    final allowed = versionCmp(model.pi.version, '1.2.0') >= 0 &&
        (direct || !await bind.mainIsUsingPublicServer());
    if (mounted) {
      setState(() {
        quality = current;
        fps = int.tryParse(rate ?? '') ?? kDefaultFps.toInt();
        fpsAllowed = allowed;
      });
    }
  }

  bool option(String key) =>
      bind.sessionGetToggleOptionSync(sessionId: sid, arg: key);
  Future<void> toggle(String key) async {
    await bind.sessionToggleOption(sessionId: sid, value: key);
    if (!mounted) return;
    if (key == kOptionToggleViewOnly) model.setViewOnly(id, option(key));
    setState(() {});
  }

  void send(String key, {bool ctrl = false, bool cmd = false}) {
    if (!control || !remote.inputModel.keyboardInputAllowed) return;
    final m = remote.inputModel;
    final old = (m.ctrl, m.shift, m.alt, m.command);
    try {
      m.ctrl = ctrl || modifiers.contains('Control');
      m.shift = modifiers.contains('Shift');
      m.alt = modifiers.contains('Option');
      m.command = cmd || modifiers.contains('⌘');
      m.inputKey(key);
    } finally {
      m.ctrl = old.$1;
      m.shift = old.$2;
      m.alt = old.$3;
      m.command = old.$4;
      if (!combination) setState(modifiers.clear);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final inset = MediaQuery.viewPaddingOf(context);
    final bottom = math.max(24.0, inset.bottom);
    final tall = size.height > size.width;
    final barHeight = tall ? 64 + bottom : 52.0;
    final keyHeight = math.min(tall ? 392.0 : 245.0, size.height * .62);
    final keyboardShown = keyboard && control;
    final frame = model.pi.tryGetDisplayIfNotAllDisplay();
    final height = frame == null || frame.width == 0
        ? 0.0
        : size.width * frame.height / frame.width;
    final lift = keyboardShown && height > 0
        ? (keyHeight - (size.height - height) / 2).clamp(0.0, keyHeight / 2)
        : 0.0;
    return Stack(fit: StackFit.expand, children: [
      Transform.translate(offset: Offset(0, -lift), child: widget.child),
      Obx(() {
        if (!model.pi.isSet.value || model.waitForFirstImage.value) {
          return const SizedBox.shrink();
        }
        return Align(
            alignment: Alignment.bottomCenter,
            child: Theme(
                data: ThemeData.dark(useMaterial3: true).copyWith(
                    dividerColor: Colors.white12,
                    splashFactory: NoSplash.splashFactory),
                child: Material(
                  color: Colors.transparent,
                  child: SafeArea(
                      top: false,
                      bottom: false,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        if (widget.ime || keyboardShown)
                          _keyboard(keyboardShown, keyHeight)
                        else if (hideBar)
                          Align(
                              alignment: Alignment.bottomRight,
                              child: SafeArea(
                                  child: IconButton.filledTonal(
                                      onPressed: () => open(null),
                                      icon: const Icon(Icons.keyboard_arrow_up),
                                      tooltip: translate('Operations'))))
                        else ...[
                          if (panel != null)
                            SizedBox(
                                height: math.max(
                                    100,
                                    math.min(
                                        332,
                                        size.height -
                                            barHeight -
                                            inset.top -
                                            12)),
                                child: _sheet()),
                          _bar(barHeight),
                        ]
                      ])),
                )));
      })
    ]);
  }

  Widget _bar(double height) {
    Widget item(String label, IconData icon, VoidCallback? action) {
      return Expanded(
          child: InkWell(
              onTap: action,
              child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon,
                    size: 21,
                    color: action == null ? Colors.white30 : Colors.white70),
                const SizedBox(height: 4),
                FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(translate(label),
                        style: TextStyle(
                            fontSize: 11,
                            color: action == null
                                ? Colors.white38
                                : Colors.white70))),
              ]))));
    }

    return ColoredBox(
        color: Colors.black,
        child: SizedBox(
            height: height,
            child: Padding(
                padding: EdgeInsets.only(bottom: height > 65 ? height - 61 : 0),
                child: Row(children: [
                  item(
                      'Show all windows',
                      Icons.grid_view_outlined,
                      control && isMac
                          ? () => send('VK_UP', ctrl: true)
                          : null),
                  item('Show desktop', Icons.desktop_mac_outlined,
                      control && isMac ? () => send('VK_F3', cmd: true) : null),
                  item(
                      'Keyboard',
                      Icons.keyboard_outlined,
                      control
                          ? () {
                              if (!remote.inputModel.keyboardInputAllowed) {
                                remote.openKeyboard();
                                return;
                              }
                              open(null);
                              setState(() => keyboard = true);
                            }
                          : null),
                  item(root, Icons.tune_rounded,
                      () => open(panel == null ? root : null)),
                ]))));
  }

  Widget _sheet() {
    return DecoratedBox(
        decoration: const BoxDecoration(
            gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xf34d4c4d), Color(0xff1e1e1e)],
                stops: [0, .46])),
        child: Column(children: [
          if (panel != root)
            SizedBox(
                height: 42,
                child: Stack(alignment: Alignment.center, children: [
                  Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                          icon: const Icon(Icons.arrow_back_ios_new_rounded,
                              size: 19),
                          onPressed: () => open(panel == 'Remote privacy mode'
                              ? 'Security'
                              : root))),
                  Text(translate(panel!),
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w600)),
                ])),
          Expanded(
              child: ListView(
            controller: scroll,
            primary: false,
            padding: EdgeInsets.fromLTRB(panel == root ? 15 : 18,
                panel == root ? 12 : 0, panel == root ? 15 : 18, 18),
            children: _content(),
          ))
        ]));
  }

  Widget card(List<Widget> items) {
    return Padding(
        padding: const EdgeInsets.only(bottom: 13),
        child: Material(
            color: _card,
            clipBehavior: Clip.antiAlias,
            borderRadius: BorderRadius.circular(10),
            child: Column(children: [
              for (int i = 0; i < items.length; i++) ...[
                if (i > 0)
                  const Divider(
                      height: 1,
                      indent: 13,
                      endIndent: 13,
                      color: Colors.white12),
                Semantics(container: true, child: items[i]),
              ]
            ])));
  }

  Widget row(String name, IconData? icon,
      {VoidCallback? tap,
      String? value,
      bool? enabled,
      ValueChanged<bool>? change,
      String? reason,
      bool arrow = true}) {
    final inactive = tap == null && change == null && reason != null;
    final color = inactive ? Colors.white54 : Colors.white;
    return InkWell(
        onTap:
            tap ?? (change == null ? null : () => change(!(enabled ?? false))),
        child: Container(
            constraints: const BoxConstraints(minHeight: 53),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            child: Row(children: [
              if (icon != null) ...[
                Icon(icon, size: 21, color: color),
                const SizedBox(width: 11)
              ],
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(translate(name),
                        style: TextStyle(fontSize: 15, color: color)),
                    if (reason != null)
                      Text(translate(reason),
                          style: const TextStyle(
                              fontSize: 12, color: Colors.white60)),
                  ])),
              if (value != null)
                Text(value, style: const TextStyle(color: Colors.white70)),
              if (enabled != null)
                SizedBox(
                    width: 43,
                    height: 27,
                    child: FittedBox(
                        child: CupertinoSwitch(
                            activeColor: _blue,
                            value: enabled,
                            onChanged: change)))
              else if (arrow && tap != null)
                const Icon(Icons.chevron_right,
                    size: 18, color: Colors.white54),
            ])));
  }

  Widget unavailable(String name, IconData? icon,
          {bool asSwitch = false, String? reason}) =>
      row(name, icon,
          reason: reason ?? 'Not available in this version',
          enabled: asSwitch ? false : null);
  Widget link(String name, IconData icon) =>
      row(name, icon, tap: () => open(name));
  Widget segments(List<String> labels, int selected, void Function(int) choose,
      {Set<int> disabled = const {}}) {
    return Container(
        padding: const EdgeInsets.all(4),
        decoration:
            BoxDecoration(color: _card, borderRadius: BorderRadius.circular(9)),
        child: ColoredBox(
            color: _track,
            child: Row(children: [
              for (int i = 0; i < labels.length; i++)
                Expanded(
                    child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: disabled.contains(i) ? null : () => choose(i),
                        child: Container(
                            alignment: Alignment.center,
                            height: 44,
                            decoration: BoxDecoration(
                                color:
                                    selected == i ? _blue : Colors.transparent,
                                borderRadius: BorderRadius.circular(4)),
                            child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 4),
                                child: Text(translate(labels[i]),
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 14,
                                        color: disabled.contains(i)
                                            ? Colors.white30
                                            : selected == i
                                                ? Colors.white
                                                : Colors.white70))))))
            ])));
  }

  Widget _quick(String label, IconData icon, VoidCallback? tap,
      {bool active = false}) {
    return Padding(
        padding: const EdgeInsets.only(right: 9),
        child: Material(
            color: active ? _blue : _card,
            clipBehavior: Clip.antiAlias,
            borderRadius: BorderRadius.circular(11),
            child: InkWell(
                onTap: tap,
                child: SizedBox(
                    width: 84,
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(icon,
                              color:
                                  tap == null ? Colors.white38 : Colors.white,
                              size: 22),
                          const SizedBox(height: 6),
                          Text(translate(label),
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              style: TextStyle(
                                  fontSize: 12,
                                  color: tap == null
                                      ? Colors.white54
                                      : Colors.white)),
                        ])))));
  }

  List<Widget> _content() {
    final pi = model.pi;
    final mouse = model.virtualMouseMode;
    final audio = model.permissions['audio'] != false;
    const gap = SizedBox(height: 12);
    switch (panel) {
      case root:
        return [
          if (widget.watching)
            const Icon(Icons.visibility_outlined, color: Colors.white70),
          if (widget.watching)
            Text(translate('Session is view only'),
                textAlign: TextAlign.center),
          SizedBox(
              height: 84,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                _quick('Exit remote control', Icons.exit_to_app_rounded,
                    remote._requestDisconnect),
                _quick('Rotate screen', Icons.screen_rotation_outlined,
                    () async {
                  rotated = !rotated;
                  await SystemChrome.setPreferredOrientations(rotated
                      ? [
                          DeviceOrientation.landscapeRight,
                          DeviceOrientation.landscapeLeft
                        ]
                      : []);
                }),
                _quick('Sound', Icons.volume_up_rounded,
                    audio ? () => toggle('disable-audio') : null,
                    active: audio && !option('disable-audio')),
                _quick(
                    'View only',
                    Icons.visibility_outlined,
                    !remote._watching &&
                            inputAllowed &&
                            versionCmp(pi.version, '1.2.0') >= 0
                        ? () => toggle(kOptionToggleViewOnly)
                        : null,
                    active: widget.watching),
                _quick('Mini window', Icons.picture_in_picture_alt, null),
                _quick('Full-screen window', Icons.open_in_full, null),
                if (quickDisplay && displayAllowed && canSwitch)
                  _quick(
                      'Quickly switch screens',
                      Icons.switch_video_outlined,
                      () => openMonitorInTheSameTab(
                          (pi.currentDisplay + 1) % pi.displays.length,
                          gFFI,
                          pi)),
              ])),
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(translate(root),
                  style: const TextStyle(color: Colors.white54, fontSize: 13))),
          card([
            unavailable('Enable key mapping', Icons.font_download_outlined,
                asSwitch: true)
          ]),
          if (inputAllowed)
            card([
              segments(
                  ['Screen touch', 'Mouse pointer'], model.touchMode ? 0 : 1,
                  (i) {
                if (!control || model.touchMode == (i == 0)) return;
                remote.inputModel.setRelativeMouseMode(false);
                model.toggleTouchMode();
                bind.mainSetLocalOption(
                    key: kOptionTouchMode, value: model.touchMode ? 'Y' : 'N');
                setState(() {});
              }, disabled: control ? {} : {0, 1}),
              row('Virtual mouse', null,
                  enabled: mouse.showVirtualMouse,
                  change: control && !model.isPeerAndroid
                      ? (v) async {
                          await mouse.toggleVirtualMouse();
                          if (!mouse.showVirtualMouse) {
                            remote.inputModel.setRelativeMouseMode(false);
                          }
                          if (mounted) setState(() {});
                        }
                      : null),
            ]),
          card([
            if (displayAllowed) link('Picture quality', Icons.photo_outlined),
            if (displayAllowed) link('Screen', Icons.crop_landscape_outlined),
            link('Peripherals', Icons.usb_rounded),
            link('Security', Icons.shield_outlined),
            link('Tools', Icons.view_in_ar_outlined),
            link('More', Icons.widgets_outlined),
          ]),
          card(
              [link('System shortcuts', isMac ? Icons.apple : Icons.computer)]),
        ];
      case 'Picture quality':
        const options = [
          kRemoteImageQualityLow,
          kRemoteImageQualityBalanced,
          kRemoteImageQualityBest,
          kRemoteImageQualityCustom
        ];
        return [
          Text(translate('Frame rate and picture'),
              style: const TextStyle(color: Colors.white60)),
          gap,
          segments(['30 FPS', '60 FPS', '90 FPS', '144 FPS'],
              [30, 60, 90, 144].indexOf(fps ?? -1), (i) async {
            final value = [30, 60, 90][i];
            await bind.sessionSetCustomFps(sessionId: sid, fps: value);
            if (mounted) _readQuality();
          }, disabled: fpsAllowed ? {3} : {0, 1, 2, 3}),
          gap,
          segments(['Quality presets', 'Custom bitrate'], 0, (_) {},
              disabled: {1}),
          segments([
            'Optimize reaction time',
            'Balanced',
            'Good image quality',
            'Custom'
          ], options.indexOf(quality ?? ''), (i) async {
            await bind.sessionSetImageQuality(
                sessionId: sid, value: options[i]);
            if (!mounted) return;
            if (i == 3) customImageQualityDialog(sid, id, gFFI);
            _readQuality();
          }),
          gap,
          Text(
              '144 FPS · ${translate("Custom bitrate")} · ${translate("Not available in this version")}',
              style: const TextStyle(color: Colors.white60, fontSize: 12)),
          gap,
          card([
            unavailable('Use a secure relay', Icons.swap_horiz,
                asSwitch: true, reason: 'Requires reconnection')
          ]),
          if (!remote._watching)
            card([
              row('Advanced settings', Icons.tune,
                  tap: () => showOptions(context, id, gFFI.dialogManager))
            ]),
        ];
      case 'Screen':
        final resolution = getResolutionMenu(gFFI, id);
        final screen = pi.tryGetDisplayIfNotAllDisplay();
        return [
          Text(translate('Display management'),
              style: const TextStyle(color: Colors.white60)),
          gap,
          card([
            for (int i = 0; i < pi.displays.length; i++)
              row(
                  '${translate("Display")} ${i + 1}',
                  pi.currentDisplay == i
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  arrow: false,
                  tap: canSwitch && i != pi.currentDisplay
                      ? () => openMonitorInTheSameTab(i, gFFI, pi)
                      : null),
            if (screen != null)
              row('Resolution', null,
                  value: '${screen.width} × ${screen.height}',
                  tap: control ? resolution?.onPressed : null),
          ]),
          card([
            row('Quickly switch screens', Icons.switch_video_outlined,
                enabled: quickDisplay, change: (v) {
              setState(() => quickDisplay = v);
              bind.mainSetLocalOption(
                  key: 'ios-quick-display', value: v ? 'Y' : 'N');
            })
          ]),
        ];
      case 'Peripherals':
        return [
          card([
            unavailable('Keyboard', Icons.keyboard_outlined),
            unavailable('Mouse', Icons.mouse_outlined)
          ]),
          card([
            unavailable('Microphone', Icons.mic_none, asSwitch: true),
            unavailable('Show in the quick actions row', null, asSwitch: true)
          ])
        ];
      case 'Security':
        final clip = control && model.permissions['clipboard'] != false;
        return [
          card([
            row('Unlock remote device automatically', Icons.lock_open_outlined,
                tap: control &&
                        bind.mainGetBuildinOption(
                                key: kOptionHideToolbarOsPassword) !=
                            'Y'
                    ? () => handleOsPasswordEditIcon(sid, gFFI.dialogManager)
                    : null),
            unavailable('Face ID verification', Icons.face, asSwitch: true)
          ]),
          card([
            row('Lock remote device when session ends', Icons.lock_outline,
                enabled: option('lock-after-session-end'),
                change:
                    control ? (_) => toggle('lock-after-session-end') : null)
          ]),
          card([
            unavailable('Mute the remote device', Icons.volume_off_outlined,
                asSwitch: true),
            unavailable('Restore remote audio when session ends', null,
                asSwitch: true)
          ]),
          card([
            row('Remote privacy mode', Icons.visibility_off_outlined,
                value: translate(PrivacyModeState.find(id).isEmpty
                    ? 'Not enabled'
                    : 'Enabled'),
                tap: () => open('Remote privacy mode'))
          ]),
          card([
            row('Sync clipboard', Icons.copy,
                enabled: clip && !option('disable-clipboard'),
                change: clip ? (_) => toggle('disable-clipboard') : null)
          ]),
        ];
      case 'Remote privacy mode':
        final state = PrivacyModeState.find(id);
        final items = pi.features.privacyMode && control
            ? toolbarPrivacyMode(state, context, id, gFFI)
            : <TToggleMenu>[];
        return [
          card([
            row(
                'Not enabled',
                state.isEmpty
                    ? Icons.radio_button_checked
                    : Icons.radio_button_off,
                tap: state.isNotEmpty && items.isNotEmpty
                    ? () => items.first.onChanged?.call(false)
                    : null,
                arrow: false)
          ]),
          if (items.isNotEmpty)
            card([
              for (final entry in items)
                ListTile(
                    leading: Icon(entry.value
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off),
                    title: entry.child,
                    onTap: entry.onChanged == null
                        ? null
                        : () => entry.onChanged?.call(!entry.value)),
            ]),
          card([
            unavailable('Privacy screen', Icons.radio_button_off),
            row('Set privacy screen', null, tap: _privacyEditor)
          ]),
        ];
      case 'Tools':
        return [
          card([
            unavailable('File transfer', Icons.drive_file_move_outline,
                reason: widget.watching
                    ? 'Session is view only'
                    : 'Open file transfers from device details')
          ]),
          card([unavailable('Mini window', Icons.picture_in_picture_alt)])
        ];
      case 'More':
        return [
          card([
            AnimatedBuilder(
                animation: gFFI.qualityMonitorModel,
                builder: (_, __) => row('Network status', Icons.language,
                    value: gFFI.qualityMonitorModel.data.delay ?? '—',
                    tap: () => open('Network status')))
          ]),
          card([
            row('Auto-hide toolbar', Icons.visibility_off_outlined,
                value: translate(autoHide ? '5 s' : 'Never hide'), tap: () {
              setState(() => autoHide = !autoHide);
              bind.mainSetLocalOption(
                  key: 'ios-auto-hide-bar', value: autoHide ? 'Y' : 'N');
            })
          ]),
          card([
            unavailable('Smart mouse', Icons.mouse_outlined, asSwitch: true)
          ]),
          if (inputAllowed)
            card([
              row('Control guide', Icons.touch_app_outlined,
                  tap: () => open('Control guide'))
            ]),
          card([
            if (!widget.watching)
              row('Text chat', Icons.chat_bubble_outline,
                  tap: () => remote.onPressedTextChat(id)),
            if (!widget.watching)
              row('More options', Icons.more_horiz,
                  tap: () => remote.showActions(id)),
          ]),
        ];
      case 'Network status':
        return [
          AnimatedBuilder(
              animation: gFFI.qualityMonitorModel,
              builder: (_, __) {
                final d = gFFI.qualityMonitorModel.data;
                return card([
                  row('Delay', Icons.schedule, value: d.delay ?? '—'),
                  row('Speed', Icons.speed, value: d.speed ?? '—'),
                  row('FPS', Icons.movie_outlined, value: d.fps ?? '—'),
                  row('Codec', Icons.memory, value: d.codecFormat ?? '—')
                ]);
              })
        ];
      case 'Control guide':
        return [
          GestureHelp(
              touchMode: model.touchMode,
              onTouchModeChange: (t) {
                if (control && model.touchMode != t) {
                  model.toggleTouchMode();
                  bind.mainSetLocalOption(
                      key: kOptionTouchMode, value: t ? 'Y' : 'N');
                }
              },
              virtualMouseMode: mouse,
              inputModel: remote.inputModel)
        ];
      case 'System shortcuts':
        final entries =
            control ? toolbarControls(context, id, gFFI) : <TTextMenu>[];
        VoidCallback? action(String key) =>
            entries.where((e) => e.actionId == key).firstOrNull?.onPressed;
        final lock = action(kShortcutActionInsertLock);
        return [
          card([
            row('Lock desktop', Icons.lock_outline,
                tap: lock == null
                    ? null
                    : () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (dialog) => AlertDialog(
                            title: Text('${translate("Lock desktop")}？'),
                            actions: [
                              TextButton(
                                  onPressed: () => Navigator.pop(dialog),
                                  child: Text(translate('Cancel'))),
                              TextButton(
                                  onPressed: () => Navigator.pop(dialog, true),
                                  child: Text(translate('OK'))),
                            ],
                          ),
                        );
                        if (ok == true && mounted && control) lock();
                      },
                reason: lock == null ? 'Unsupported on this device' : null,
                arrow: false),
            row('Restart computer', Icons.restart_alt,
                tap: action(kShortcutActionRestartRemote),
                reason: action(kShortcutActionRestartRemote) == null
                    ? 'Unsupported on this device'
                    : null,
                arrow: false),
            unavailable('Shut down', Icons.power_settings_new),
          ])
        ];
      default:
        return [];
    }
  }

  void _privacyEditor() {
    Navigator.of(context).push(MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (context) {
          return Scaffold(
              backgroundColor: const Color(0xfff0f4f7),
              body: SafeArea(
                  child: ListView(padding: const EdgeInsets.all(18), children: [
                Row(children: [
                  IconButton.filledTonal(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close)),
                  const Spacer(),
                  for (final label in ['Preview', 'Use'])
                    Padding(
                        padding: const EdgeInsets.only(left: 10),
                        child: OutlinedButton(
                            onPressed: null, child: Text(translate(label)))),
                ]),
                const SizedBox(height: 28),
                for (final preset in [false, true]) ...[
                  Text(translate(preset ? 'Preset' : 'Custom'),
                      style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: Colors.black87)),
                  const SizedBox(height: 16),
                  AspectRatio(
                      aspectRatio: 16 / 9,
                      child: DecoratedBox(
                          decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              color: preset
                                  ? Colors.black
                                  : const Color(0xffe4e8ec)),
                          child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                    preset
                                        ? Icons.privacy_tip_outlined
                                        : Icons.add_circle_outline,
                                    size: 34,
                                    color: preset
                                        ? Colors.white54
                                        : Colors.black38),
                                const SizedBox(height: 10),
                                Text(translate('Not available in this version'),
                                    style: TextStyle(
                                        color: preset
                                            ? Colors.white60
                                            : Colors.black54)),
                              ]))),
                  const SizedBox(height: 30),
                ]
              ])));
        }));
  }

  Widget _keyboard(bool visible, double height) {
    const keys = {
      '←': 'VK_LEFT',
      '→': 'VK_RIGHT',
      '↑': 'VK_UP',
      '↓': 'VK_DOWN',
      '⌫': 'VK_BACK',
      'Space': ' ',
      'Enter': 'VK_ENTER',
      'Tab': 'VK_TAB',
      'Esc': 'VK_ESCAPE',
      'Home': 'VK_HOME',
      'End': 'VK_END',
      'PgUp': 'VK_PRIOR',
      'PgDn': 'VK_NEXT',
      'Del': 'VK_DELETE'
    };
    const first = [
      ['-', '=', '[', ']', r'\', ';', "'", ',', '.', '/'],
      ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
      ['Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P'],
      ['A', 'S', 'D', 'F', 'G', 'H', 'J', 'K', 'L', '⌫'],
      ['Z', 'X', 'C', 'V', 'B', 'N', 'M', 'Space', 'Enter'],
    ];
    const second = [
      ['Esc', 'F1', 'F2', 'F3', 'F4', 'F5', 'F6'],
      ['F7', 'F8', 'F9', 'F10', 'F11', 'F12', 'Del'],
      ['Home', 'End', 'PgUp', 'PgDn', 'Tab'],
      ['←', '↑', '↓', '→'],
      ['Space', 'Enter', '⌫'],
    ];
    Widget key(String name, {bool modifier = false}) {
      final active = modifier && modifiers.contains(name);
      return Expanded(
          flex: name == 'Space' || name == 'Enter' ? 3 : 2,
          child: Padding(
              padding: const EdgeInsets.all(2),
              child: Material(
                  borderRadius: BorderRadius.circular(5),
                  color: active ? _blue : const Color(0xff282930),
                  child: InkWell(
                      onTap: () {
                        if (modifier) {
                          setState(() {
                            if (!modifiers.remove(name)) modifiers.add(name);
                          });
                        } else {
                          send(keys[name] ??
                              (name.startsWith('F') && name.length > 1
                                  ? 'VK_$name'
                                  : name.toLowerCase()));
                        }
                      },
                      child: Center(
                          child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 3),
                              child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(name,
                                      style:
                                          const TextStyle(fontSize: 17)))))))));
    }

    Widget tab(String title, bool selected, VoidCallback action) => Expanded(
        child: TextButton(
            onPressed: selected ? null : action,
            child: Text(translate(title),
                style: TextStyle(
                    color: selected ? _blue : Colors.white,
                    fontSize: 16,
                    decoration: selected ? TextDecoration.underline : null))));
    return ColoredBox(
        color: Colors.black,
        child: SizedBox(
            height: visible ? height : 44,
            child: Column(children: [
              ColoredBox(
                  color: const Color(0xff282930),
                  child: SizedBox(
                      height: 44,
                      child: Row(children: [
                        tab('Input method', !visible, () {
                          setState(modifiers.clear);
                          remote.openKeyboard();
                        }),
                        tab('Computer keyboard', visible, () {
                          remote._dismissIosKeyboard();
                          setState(() => keyboard = true);
                        }),
                        IconButton(
                            onPressed: () {
                              remote._dismissIosKeyboard();
                              open(null);
                            },
                            icon: const Icon(Icons.cancel)),
                      ]))),
              if (visible)
                Expanded(
                    child: Padding(
                        padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                        child: Column(children: [
                          Expanded(
                              child: Row(children: [
                            Expanded(
                                flex: 4,
                                child: InkWell(
                                    onTap: () => setState(() {
                                          combination = !combination;
                                          modifiers.clear();
                                        }),
                                    child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Row(children: [
                                          Icon(
                                              combination
                                                  ? Icons.check_box
                                                  : Icons
                                                      .check_box_outline_blank,
                                              size: 17),
                                          const SizedBox(width: 5),
                                          Text(translate('Combination keys'))
                                        ])))),
                            for (final name in [
                              'Control',
                              'Shift',
                              'Option',
                              '⌘'
                            ])
                              key(name, modifier: true),
                          ])),
                          Expanded(
                              flex: 5,
                              child: PageView(
                                  onPageChanged: (i) =>
                                      setState(() => secondary = i == 1),
                                  children: [
                                    for (final page in [first, second])
                                      Column(children: [
                                        for (final line in page)
                                          Expanded(
                                              child: Row(children: [
                                            for (final name in line) key(name)
                                          ]))
                                      ])
                                  ])),
                          SizedBox(
                              height: math.max(
                                  MediaQuery.viewPaddingOf(context).bottom, 24),
                              child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    for (final selected in [
                                      !secondary,
                                      secondary
                                    ])
                                      Container(
                                          width: 22,
                                          height: 4,
                                          margin: const EdgeInsets.all(5),
                                          decoration: BoxDecoration(
                                              color: selected
                                                  ? Colors.white
                                                  : Colors.white30,
                                              borderRadius:
                                                  BorderRadius.circular(2))),
                                  ])),
                        ]))),
            ])));
  }
}
