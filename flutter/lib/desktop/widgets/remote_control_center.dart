part of 'remote_toolbar.dart';

// Keep the display controls mounted while a submenu is being dismissed. The
// SDK runs MenuItemButton callbacks after removing the overlay from the tree.
class _ControlCenter extends _DisplayMenu {
  final RemoteToolbar toolbar;

  _ControlCenter(this.toolbar)
      : super(
          id: toolbar.id,
          ffi: toolbar.ffi,
          state: toolbar.state,
          setFullscreen: (value) => stateGlobal.setFullscreen(value),
        );

  @override
  State<_DisplayMenu> createState() => _ControlCenterState();
}

class _ControlSubmenu extends StatefulWidget {
  const _ControlSubmenu(this.button);
  final SubmenuButton Function(MenuController) button;

  @override
  State<_ControlSubmenu> createState() => _ControlSubmenuState();
}

class _ControlSubmenuState extends State<_ControlSubmenu> {
  final _controller = MenuController();

  @override
  Widget build(BuildContext context) {
    // SubmenuButton opens on hover, then toggles shut on the same mouse click.
    return RawGestureDetector(
      excludeFromSemantics: true,
      gestures: {
        EagerGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
          () => EagerGestureRecognizer(
            supportedDevices: const {PointerDeviceKind.mouse},
            allowedButtonsFilter: (buttons) =>
                buttons == kPrimaryMouseButton && _controller.isOpen,
          ),
          (_) {},
        ),
      },
      child: widget.button(_controller),
    );
  }
}

class _ControlCenterState extends _DisplayMenuState with MultiWindowListener {
  double get _menuWidth {
    if (!isWindows) return 236;
    const actions = [
      kShortcutActionSwitchDisplayNext,
      kShortcutActionToggleFullscreen,
      kShortcutActionCloseTab,
    ];
    return actions.any((id) => ShortcutDisplay.formatFor(id) != null) ? 280 : 236;
  }

  final _controller = MenuController();
  final _focus = FocusNode(debugLabel: 'Remote control center');
  bool _open = false;

  @override
  FFI get ffi => widget.ffi;

  RemoteToolbar get _toolbar => (widget as _ControlCenter).toolbar;
  bool get _voiceAllowed =>
      bind.mainGetBuildinOption(key: kOptionHideToolbarVoiceCall) != 'Y';
  bool get _displayAllowed =>
      bind.mainGetBuildinOption(key: kOptionHideToolbarDisplaySettings) != 'Y';
  bool get _canSelectDisplay {
    final count = pi.displaysCount.value;
    if (count == 0) return false;
    if (count == 1 && CurrentDisplayState.find(id).value != kAllDisplayValue) {
      return false;
    }
    final privacy = PrivacyModeState.find(id);
    return privacy.isEmpty || allowDisplaySwitchInPrivacyMode(pi, privacy.value);
  }

  String get _switchUnavailable {
    if (pi.displays.isEmpty) return translate('No displays');
    if (pi.displays.length == 1) {
      return _unavailableControl('${translate("Display screen")} × 1');
    }
    final privacy = PrivacyModeState.find(id);
    if (privacy.isNotEmpty &&
        !allowDisplaySwitchInPrivacyMode(pi, privacy.value)) {
      return translate('Privacy mode');
    }
    return _unavailableControl(translate('Switch to next screen'));
  }

  KeyEventResult _handleEscape(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      _controller.close();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void onWindowBlur() => _controller.close();

  @override
  void onWindowMinimize() => _controller.close();

  void _onOpenChanged(bool open) {
    if (_open == open) return;
    if (open) {
      setState(() => _open = true);
      ffi.dialogManager.dismissSessionMenu = _controller.close;
      DesktopMultiWindow.addListener(this);
      FocusManager.instance.addEarlyKeyEventHandler(_handleEscape);
    } else {
      _open = false;
      if (ffi.dialogManager.dismissSessionMenu == _controller.close) {
        ffi.dialogManager.dismissSessionMenu = null;
      }
      DesktopMultiWindow.removeListener(this);
      FocusManager.instance.removeEarlyKeyEventHandler(_handleEscape);
    }
    final notify = _toolbar.onControlCenterOpenChanged;
    final binding = WidgetsBinding.instance;
    if (!open && binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      // On resize MenuAnchor closes during build and hides at frame end.
      // Releasing the canvas sooner can leave its AbsorbPointer stuck.
      binding.addPostFrameCallback((_) => notify?.call(false));
    } else {
      notify?.call(open);
    }
    // The canvas releases its keyboard focus in the callback above.
    if (open && mounted) _focus.requestFocus();
  }

  @override
  void dispose() {
    _onOpenChanged(false);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final menuWidth = _menuWidth;
    final ink = dark ? const Color(0xfff1f2f4) : const Color(0xff26282c);
    const textStyle = TextStyle(fontSize: 13, fontWeight: FontWeight.w400);
    final menuStyle = MenuStyle(
      visualDensity: const VisualDensity(horizontal: -3),
      backgroundColor: WidgetStatePropertyAll(
          dark ? const Color(0xf52e3035) : const Color(0xf5f4f5f7)),
      surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      elevation: const WidgetStatePropertyAll(9),
      shadowColor: const WidgetStatePropertyAll(Colors.black38),
      padding: const WidgetStatePropertyAll(EdgeInsets.all(5)),
      shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(11))),
      side: WidgetStatePropertyAll(BorderSide(
          color: dark ? Colors.white24 : Colors.black12, width: 0.7)),
    );
    final menuButton = ButtonStyle(
      textStyle: const WidgetStatePropertyAll(textStyle),
      foregroundColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.disabled) ? ink.withOpacity(.4) : ink),
      overlayColor: WidgetStatePropertyAll(ink.withOpacity(.09)),
      minimumSize: const WidgetStatePropertyAll(Size(0, 24)),
      padding:
          const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8)),
      visualDensity: VisualDensity.standard,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(6))),
    );
    final button = menuButton.copyWith(
      minimumSize: const WidgetStatePropertyAll(Size(26, 26)),
      foregroundColor: WidgetStateProperty.resolveWith((states) =>
          ink.withOpacity(states.contains(WidgetState.disabled) ? .35 : .82)),
      padding: const WidgetStatePropertyAll(EdgeInsets.zero),
    );
    return Theme(
      data: theme.copyWith(
        menuButtonTheme: MenuButtonThemeData(style: menuButton),
        menuTheme: MenuThemeData(style: menuStyle),
        dividerTheme: DividerThemeData(
            space: 9, thickness: .7, color: ink.withOpacity(.15)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        ListenableBuilder(
          listenable: ffi.recordingModel,
          builder: (context, _) {
            final recording = ffi.recordingModel;
            if (!recording.start) {
              return const SizedBox.shrink();
            }
            return Tooltip(
              message: translate('Stop session recording'),
              child: TextButton(
                style: button,
                onPressed: () {
                  if (recording.start) recording.toggle();
                },
                child: const Icon(Icons.stop_circle,
                    color: Color(0xffe04437), size: 17),
              ),
            );
          },
        ),
        Obx(() => _microphone(button)),
        const SizedBox(width: 6),
        MenuAnchor(
          controller: _controller,
          childFocusNode: _focus,
          consumeOutsideTap: true,
          crossAxisUnconstrained: false,
          onOpen: () => _onOpenChanged(true),
          onClose: () => _onOpenChanged(false),
          style: menuStyle.copyWith(
            alignment: Alignment.bottomRight,
            padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
            fixedSize: WidgetStatePropertyAll(Size.fromWidth(menuWidth)),
          ),
          alignmentOffset: Offset(-menuWidth, 5),
          menuChildren: [
            ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                child: Container(
                  padding: const EdgeInsets.all(5),
                  color:
                      dark ? const Color(0xc92e3035) : const Color(0xcdf4f5f7),
                  child: Builder(
                      builder: (context) =>
                          _buildPointerTrackWidget(_rootMenu(context), ffi)),
                ),
              ),
            ),
          ],
          builder: (context, controller, _) => TextButton.icon(
            focusNode: _focus,
            style: button.copyWith(
              padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 8)),
              backgroundColor: WidgetStatePropertyAll(controller.isOpen
                  ? ink.withOpacity(.16)
                  : Colors.transparent),
            ),
            onPressed: () =>
                controller.isOpen ? controller.close() : controller.open(),
            icon: const SizedBox(
              width: 16,
              height: 16,
              child: Stack(clipBehavior: Clip.none, children: [
                Positioned(
                    top: -4, child: Icon(Icons.toggle_off_outlined, size: 16)),
                Positioned(
                    bottom: -4,
                    child: Icon(Icons.toggle_on_outlined, size: 16)),
              ]),
            ),
            label: Text(translate('Control center'), maxLines: 1),
          ),
        ),
      ]),
    );
  }

  Widget _microphone(ButtonStyle style) {
    final status = ffi.chatModel.voiceCallStatus.value;
    final waiting = status == VoiceCallStatus.waitingForResponse;
    final connected = status == VoiceCallStatus.connected;
    final allowed = _voiceAllowed;
    return Tooltip(
      message: !allowed && !waiting && !connected
          ? _unavailableControl(translate('Voice call'))
          : waiting
              ? '${translate("Waiting")} · ${translate("Stop voice call")}'
              : translate(connected ? 'Stop voice call' : 'Voice call'),
      child: TextButton(
        style: style,
        onPressed: waiting || connected
            ? () => bind.sessionCloseVoiceCall(sessionId: ffi.sessionId)
            : allowed
                ? () => bind.sessionRequestVoiceCall(sessionId: ffi.sessionId)
                : null,
        child: Icon(
            waiting
                ? Icons.more_horiz
                : connected
                    ? Icons.mic
                    : Icons.mic_off_outlined,
            color: connected ? Colors.green : null,
            size: 17),
      ),
    );
  }

  Widget _rootMenu(BuildContext context) {
    // Fullscreen can unmount the toolbar before MenuItemButton runs its action.
    final session = _toolbar;
    final model = Provider.of<FfiModel>(context);
    final displayAllowed = _displayAllowed;
    final cursorAllowed = displayAllowed && !model.isPeerAndroid;
    final keyboardVisible =
        bind.mainGetBuildinOption(key: kOptionHideToolbarKeyboardSettings) !=
            'Y';
    final keyboardAllowed = keyboardVisible && model.keyboard;
    final keyboardHint = keyboardVisible && !model.keyboard
        ? '${translate("Enable keyboard/mouse")} · ${translate("Off")}'
        : null;
    final voiceAllowed = _voiceAllowed;
    return Obx(() {
      final fullscreen = stateGlobal.fullscreen.value;
      final selected = CurrentDisplayState.find(id).value;
      final selectable = _canSelectDisplay;
      final switchable = selectable && pi.displaysCount.value > 1;
      final switchReason = switchable ? null : _switchUnavailable;
      final audioOff = model.permissions['audio'] == false;
      final canHear = displayAllowed && !audioOff;
      final soundOn = canHear && !bind.sessionGetToggleOptionSync(
          sessionId: session.ffi.sessionId, arg: 'disable-audio');
      final audioHint = displayAllowed && audioOff
          ? '${translate("Enable audio")} · ${translate("Off")}'
          : null;
      final inCall =
          ffi.chatModel.voiceCallStatus.value != VoiceCallStatus.notStarted;
      return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _group(
                Icons.crop_landscape_outlined,
                remoteDisplayLabel(pi, selected),
                () => _displays(selectable, displayAllowed),
                displayLabel: true,
                disabledMessage: switchReason,
                enabled:
                    selectable || (displayAllowed && pi.displays.isNotEmpty)),
            _rootItem(
              enabled: switchable,
              child: _action(
                  Icons.switch_video_outlined,
                  'Switch to next screen',
                  switchable
                      ? () {
                          if (_canSelectDisplay) _MonitorCycle(id, ffi).next();
                        }
                      : null,
                  disabledMessage: switchReason,
                  shortcut: kShortcutActionSwitchDisplayNext),
            ),
            const Divider(),
            _group(Icons.photo_outlined, translate('Picture quality'), _quality,
                enabled: displayAllowed),
            _group(Icons.open_in_new, translate('Window'), _window,
                enabled: displayAllowed),
            _group(soundOn ? Icons.volume_up_outlined : Icons.volume_off_outlined,
                translate('Sound'),
                () => _sound(canHear, voiceAllowed, audioHint),
                disabledMessage: audioHint,
                enabled: voiceAllowed || inCall || canHear),
            _group(
                Icons.usb,
                translate('Peripherals'),
                () => [
                      if (keyboardAllowed) ...[
                        if (MacSettingsWindow.canConfigureSessionShortcuts)
                          _heading('Keyboard'),
                        // Restore when system shortcut forwarding is implemented.
                        // _unavailable(_label('Send system shortcuts to remote device',
                        //     '发送系统快捷键到被控端')),
                        if (MacSettingsWindow.canConfigureSessionShortcuts)
                          MenuButton(
                              ffi: ffi,
                              child: Text(translate('Configure shortcuts...')
                                  .replaceFirst(RegExp(r'\.{3}$'), '')),
                              onPressed: () {
                                if (!session.ffi.closed && model.keyboard) {
                                  MacSettingsWindow.requestSessionShortcuts();
                                }
                              }),
                      ] else if (keyboardHint != null)
                        _action(Icons.keyboard_outlined, 'Keyboard Settings',
                            null, disabledMessage: keyboardHint),
                      // Restore when mouse source selection is implemented.
                      // if (cursorAllowed) ...[
                      //   _heading('Mouse'),
                      //   _SubmenuButton(
                      //       ffi: ffi,
                      //       child: Text(translate('Mouse mode')),
                      //       menuChildren: [
                      //         _unavailable(translate('Smart mouse')),
                      //         _unavailable(_label('Use remote mouse', '使用被控端鼠标')),
                      //         _unavailable(_label('Use local mouse', '使用主控端鼠标')),
                      //       ]),
                      // ],
                      if (voiceAllowed || inCall) ...[
                        _heading('Microphone'),
                        if (ffi.chatModel.voiceCallStatus.value ==
                            VoiceCallStatus.connected)
                          _voiceInputs(ffi)
                        else
                          _unavailable(translate('Audio Input Device'),
                              reason: _label('Available during a voice call',
                                  '语音通话接通后可选择麦克风')),
                      ],
                      if ((keyboardAllowed && MacSettingsWindow.canConfigureSessionShortcuts) ||
                          keyboardHint != null || voiceAllowed || inCall)
                        const Divider(),
                      if (keyboardAllowed)
                        ..._KeyboardMenu(id: id, ffi: ffi).menuItems(),
                      if (cursorAllowed) cursorToggles(),
                    ],
                disabledMessage: keyboardHint,
                enabled: keyboardAllowed || cursorAllowed),
            _group(
                Icons.view_in_ar_outlined,
                translate('Tools'),
                () => [
                      if (keyboardVisible)
                        _viewingMode(keyboardHint),
                      // Restore when the toolbar can be toggled here.
                      // _unavailable(translate('Show Toolbar')),
                      if (keyboardVisible)
                        const Divider(),
                      ValueListenableBuilder<Timer?>(
                        valueListenable: model.timerScreenshot,
                        builder: (context, _, __) => Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: _ControlMenu(
                                  id: id, ffi: ffi, state: widget.state)
                              .menuItems(this.context),
                        ),
                      ),
                    ]),
            _group(Icons.widgets_outlined, translate('More'), () => _more(displayAllowed)),
            const Divider(),
            _action(
                fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                fullscreen ? 'Exit Fullscreen' : 'Enter fullscreen',
                () => widget.setFullscreen(!stateGlobal.fullscreen.value),
                shortcut: kShortcutActionToggleFullscreen),
            const Divider(),
            _action(Icons.logout, 'Exit remote control', () async {
              if (await showConnEndAuditDialogCloseCanceled(ffi: session.ffi)) {
                return;
              }
              if (!session.ffi.closed) closeConnection(id: session.id);
            }, shortcut: kShortcutActionCloseTab, destructive: true),
          ]);
    });
  }

  Widget _action(IconData icon, String label, VoidCallback? action,
      {String? shortcut, bool destructive = false, String? disabledMessage}) {
    final button = MenuItemButton(
      leadingIcon: SessionMenuIcon(icon, size: 16),
      style: destructive
          ? const ButtonStyle(
              iconColor: WidgetStatePropertyAll(Color(0xffe04437)),
              foregroundColor: WidgetStatePropertyAll(Color(0xffe04437)))
          : null,
      trailingIcon: action == null ? null : _controlCenterShortcut(context, shortcut),
      onPressed: action,
      child:
          Text(translate(label), maxLines: 1, overflow: TextOverflow.ellipsis),
    );
    return action == null
        ? Tooltip(
            message: disabledMessage ?? _unavailableControl(translate(label)),
            child: button)
        : button;
  }

  // Disabled entries cannot take focus to dismiss the previous submenu.
  Widget _rootItem({required bool enabled, required Widget child}) =>
      enabled
          ? child
          : MouseRegion(onEnter: (_) => _focus.requestFocus(), child: child);

  // Only mount the selected group's settings. Opening the root or hovering
  // over the title must not enumerate audio devices and window geometries.
  Widget _group(IconData icon, String title, List<Widget> Function() items,
      {bool enabled = true, bool displayLabel = false, String? disabledMessage}) {
    SubmenuButton button(MenuController? controller) => SubmenuButton(
      controller: controller,
      leadingIcon: SessionMenuIcon(icon, size: 16),
      menuChildren: !enabled
          ? const []
          : [
              Builder(
                  builder: (context) => _buildPointerTrackWidget(
                      ConstrainedBox(
                        constraints:
                            const BoxConstraints(minWidth: 196, maxWidth: 320),
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: items()),
                      ),
                      ffi)),
            ],
      child: enabled && displayLabel
          ? RemoteDisplayText(title)
          : Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
    if (!enabled) {
      return _rootItem(
        enabled: false,
        child: Tooltip(
            message: disabledMessage ?? _unavailableControl(title),
            child: button(null)),
      );
    }
    return _ControlSubmenu(button);
  }

  List<Widget> _displays(bool selectable, bool displayAllowed) {
    final monitor = _MonitorMenu(
        id: id,
        ffi: ffi,
        edge: _ToolbarEdge.top,
        setRemoteState: _toolbar.setRemoteState);
    final current = CurrentDisplayState.find(id).value;
    final multiple = selectable && pi.displays.length > 1;
    return [
      for (final i in [
        for (int i = 0; i < pi.displays.length; i++)
          if (selectable || i == current) i,
        if (multiple && monitor.supportIndividualWindows) kAllDisplayValue,
      ])
        Tooltip(
          message: selectable ? '' : _switchUnavailable,
          child: RdoMenuButton<int>(
            value: i,
            groupValue: current,
            shortcut: i == kAllDisplayValue ? kShortcutActionSwitchDisplayAll : null,
            child: selectable
                ? RemoteDisplayText(remoteDisplayLabel(pi, i))
                : Text(remoteDisplayLabel(pi, i),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
            onChanged: selectable
                ? (_) {
                    if (!_canSelectDisplay || i >= pi.displays.length) return;
                    // Exit merged mode in this tab even if new screens normally open separately.
                    if (pi.displays.length == 1) {
                      if (i == 0) openMonitorInTheSameTab(0, ffi, pi);
                      return;
                    }
                    if (i == kAllDisplayValue &&
                        !monitor.supportIndividualWindows) {
                      return;
                    }
                    monitor.onPressed(i, pi, false);
                  }
                : null,
          ),
        ),
      if (multiple && monitor.supportIndividualWindows)
        monitor.chooseDisplayBehavior(),
      if (displayAllowed) ...[
        _ResolutionsMenu(
            key: ValueKey(current),
            targetDisplay: current,
            id: id,
            ffi: ffi,
            screenAdjustor: _screenAdjustor,
            localDisplaySize: View.of(context).display.size),
        if (showVirtualDisplayMenu(ffi))
          if (canManageVirtualDisplays(ffi))
            _SubmenuButton(
                ffi: ffi,
                menuChildren: getVirtualDisplayMenuChildren(ffi, id, null),
                child: Text(translate('Virtual display')))
          else
            Tooltip(
                message: _unavailableControl(translate('Virtual display')),
                child: SubmenuButton(
                    menuChildren: const [],
                    child: Text(translate('Virtual display')))),
      ],
    ];
  }

  String _label(String english, String chinese) =>
      translate('Resolution') == '分辨率' ? chinese : english;

  Widget _heading(String key) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
      child: Text(translate(key),
          style: TextStyle(fontSize: 11, color: Theme.of(context).hintColor)));

  Widget _unavailable(String label, {String? reason}) => Tooltip(
      message: reason ?? translate('Not available in this version'),
      child: MenuItemButton(onPressed: null, child: Text(label)));

  Widget _viewingMode(String? disabledReason) {
    final label = _label('Enable viewing mode', '启用观看模式');
    if (disabledReason != null) {
      return _unavailable(label, reason: disabledReason);
    }
    final menu = _KeyboardMenu(id: id, ffi: ffi);
    return menu._viewModeOption(menu.viewMode(label: label));
  }

  List<Widget> _window() => [
        viewStyle(customPercent: _customPercent, controlCenter: true),
        FutureBuilder<bool?>(
          future: RdPlatformChannel.instance.sessionMiniWindow(),
          builder: (context, snapshot) {
            final label = translate('Mini window');
            if (!snapshot.hasData) return _unavailable(label);
            final enabled = SessionMiniWindow.canToggle(ffi);
            return Tooltip(
              message: enabled
                  ? translate('Enter or exit mini window mode')
                  : translate(stateGlobal.fullscreen.value
                      ? 'Exit Fullscreen'
                      : 'Restore'),
              child: _controlCenterChoice(
                selected: snapshot.data!,
                shortcut: _controlCenterShortcut(
                    context, kShortcutActionToggleMiniWindow),
                onPressed: enabled ? () => SessionMiniWindow.toggle(ffi) : null,
                child: Text(label),
              ),
            );
          },
        ),
        _SubmenuButton(
            ffi: ffi,
            child: Text(_label('Opacity', '不透明度')),
            menuChildren: [
              _SessionSlider(
                  key: const ValueKey('session-opacity'),
                  label: _label('Opacity', '不透明度'),
                  minimum: 30,
                  read: RdPlatformChannel.instance.sessionWindowOpacity,
                  write: RdPlatformChannel.instance.sessionWindowOpacity),
            ]),
        const Divider(),
        _screenAdjustor.adjustWindow(context),
        scrollStyle(() {
          if (mounted) setState(() {});
        }, Theme.of(context).colorScheme),
        if (isWindows && stateGlobal.fullscreen.value)
          MenuButton(
              ffi: ffi,
              child: Text(translate('Minimize')),
              onPressed: () =>
                  WindowController.fromWindowId(windowId).minimize()),
      ];

  List<Widget> _quality() => [
        ..._controlCenterQualityChoices(context, ffi, id),
        _SubmenuButton(
            ffi: ffi,
            child: Text(translate('Advanced settings')),
            menuChildren: [
              futureBuilder(
                  future: toolbarImageQuality(context, id, ffi),
                  hasData: (data) => Column(children: [
                        for (final item in data as List<TRadioMenu<String>>)
                          RdoMenuButton<String>(
                              value: item.value,
                              groupValue: item.groupValue,
                              shortcut: item.actionId,
                              onChanged: item.onChanged,
                              child: item.child,
                              ffi: ffi)
                      ])),
              codec(),
              _displayToggles((action) => action == kShortcutActionToggleTrueColor),
            ]),
      ];

  Widget _displayToggles(bool Function(String?) include) => futureBuilder(
        future: toolbarDisplayToggle(context, id, ffi),
        hasData: (data) => Column(children: [
          for (final item in data as List<TToggleMenu>)
            if (include(item.actionId)) _toggle(item),
        ]),
      );

  Widget _toggle(TToggleMenu item) {
    final viewOnly = ffiModel.viewOnly && const {
      kShortcutActionToggleEnableFileCopyPaste,
      kShortcutActionToggleDisableClipboard,
      kShortcutActionToggleLockAfterSessionEnd,
    }.contains(item.actionId);
    final button = CkbMenuButton(
        value: item.value,
        shortcut: viewOnly ? null : item.actionId,
        onChanged: item.onChanged,
        child: item.actionId == kShortcutActionToggleQualityMonitor
            ? Text(_label('Show network status', '显示网络状态'))
            : item.child,
        ffi: ffi);
    return viewOnly
        ? Tooltip(message: translate('Session is view only'), child: button)
        : button;
  }

  List<Widget> _sound(bool canHear, bool voiceAllowed, String? audioHint) {
    final status = ffi.chatModel.voiceCallStatus.value;
    final session = ffi;
    final sid = session.sessionId;
    bool available() => !session.closed && session.sessionId == sid &&
        session.ffiModel.permissions['audio'] != false && _displayAllowed;
    final volume = _label('Volume', '音量');
    return [
      if (canHear)
        _SessionSlider(
            key: ValueKey(('playback-volume', sid)),
            label: volume,
            read: () async {
              if (!available()) return null;
              final value = await bind.sessionGetCommon(
                  sessionId: sid, key: 'playback-volume', param: '');
              return int.tryParse(value ?? '');
            },
            write: (value) async {
              if (!available()) return null;
              await bind.sessionSetCommon(
                  sessionId: sid, key: 'playback-volume', value: value.toString());
              return value;
            })
      else if (audioHint != null)
        _unavailable(volume),
      if (audioHint != null)
        Tooltip(
            message: audioHint,
            child: CkbMenuButton(
                value: bind.sessionGetToggleOptionSync(
                    sessionId: ffi.sessionId, arg: 'disable-audio'),
                onChanged: null,
                child: Text(translate('Mute'))))
      else if (canHear)
        _displayToggles((action) => action == kShortcutActionToggleMute),
      if (status == VoiceCallStatus.connected ||
          status == VoiceCallStatus.waitingForResponse)
        MenuButton(
            ffi: ffi,
            trailingIcon:
                _controlCenterShortcut(context, kShortcutActionToggleVoiceCall),
            child: Text(translate('Stop voice call')),
            onPressed: () =>
                bind.sessionCloseVoiceCall(sessionId: ffi.sessionId))
      else if (voiceAllowed)
        MenuButton(
            ffi: ffi,
            trailingIcon:
                _controlCenterShortcut(context, kShortcutActionToggleVoiceCall),
            child: Text(translate('Voice call')),
            onPressed: () =>
                bind.sessionRequestVoiceCall(sessionId: ffi.sessionId)),
      if (status == VoiceCallStatus.connected) _voiceInputs(ffi),
    ];
  }

  Widget _voiceInputs(FFI session) => FutureBuilder<Map<String, Object>>(
        future: AudioInput.getDevicesInfo(false, true),
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null) {
            final label = translate('Audio Input Device');
            return MenuButton(
                child: Text(snapshot.hasError ? _unavailableControl(label) : label));
          }
          final devices = data['devices'] as List<String>;
          if (devices.isEmpty) {
            return MenuButton(child: Text(translate('no_audio_input_device_tip')));
          }
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final device in devices)
                RdoMenuButton<String>(
                    value: device,
                    groupValue: data['current'] as String,
                    ffi: session,
                    child: Text(device, maxLines: 1, overflow: TextOverflow.ellipsis),
                    onChanged: (value) {
                      if (value != null && !session.closed &&
                          session.chatModel.voiceCallStatus.value ==
                              VoiceCallStatus.connected) {
                        AudioInput.setDevice(value, false, true);
                      }
                    }),
            ],
          );
        },
      );

  List<Widget> _more(bool displayAllowed) {
    final privacy = PrivacyModeState.find(id);
    final session = ffi;
    final recording = session.recordingModel;
    final hideStart =
        bind.mainGetLocalOption(key: kOptionHideRecordingButton) == 'Y';
    return [
      if (displayAllowed)
        _displayToggles((action) => action == kShortcutActionToggleQualityMonitor),
      // Restore when fullscreen floating button visibility is configurable.
      // _unavailable(_label('Hide floating button in fullscreen', '全屏状态隐藏悬浮球')),
      if (displayAllowed)
        const Divider(),
      MenuButton(
          ffi: ffi,
          trailingIcon:
              _controlCenterShortcut(context, kShortcutActionToggleChat),
          child: Text(translate('Text chat')),
          onPressed: () {
            ffi.chatModel
                .changeCurrentKey(MessageKey(ffi.id, ChatModel.clientModeID));
            ffi.chatModel.toggleChatOverlay();
          }),
      ListenableBuilder(
          listenable: recording,
          builder: (context, _) {
            final active = recording.start;
            if (!active && hideStart) return const SizedBox.shrink();
            bool allowed() =>
                active || session.ffiModel.permissions['recording'] != false;
            return _action(
              active
                  ? Icons.stop_circle_outlined
                  : Icons.fiber_manual_record_outlined,
              active ? 'Stop session recording' : 'Start session recording',
              !allowed()
                  ? null
                  : () {
                      // Do not invert a shortcut or peer update during dismissal.
                      if (session.closed ||
                          recording.start != active ||
                          !allowed()) {
                        return;
                      }
                      _menuDismissCallback(session);
                      recording.toggle();
                    },
              disabledMessage:
                  '${translate("Enable recording session")} · ${translate("Off")}',
              shortcut: kShortcutActionToggleRecording,
            );
          }),
      if (ffiModel.isPeerAndroid)
        if (ffiModel.viewOnly)
          Tooltip(
              message: translate('Session is view only'),
              child: MenuButton(child: Text(translate('Mobile Actions'))))
        else if (!ffiModel.keyboard)
          _action(Icons.smartphone_outlined, 'Mobile Actions', null)
        else
          CkbMenuButton(
              value: session.dialogManager.mobileActionsOverlayVisible.value,
              onChanged: (value) {
                if (!session.closed &&
                    session.ffiModel.keyboard && !session.ffiModel.viewOnly) {
                  session.dialogManager.setMobileActionsOverlayVisible(value == true);
                }
              },
              child: Text(translate('Mobile Actions')),
              ffi: session),
      if (displayAllowed) ...[
        _displayToggles((action) =>
            action != kShortcutActionToggleMute &&
            action != kShortcutActionToggleQualityMonitor &&
            action != kShortcutActionToggleTrueColor),
        Obx(() {
          final current = privacy.value;
          final model = session.ffiModel;
          final items = model.pi.features.privacyMode || current.isNotEmpty
              ? toolbarPrivacyMode(privacy, context, id, session)
              : <TToggleMenu>[];
          String? restriction(bool active) {
            if (model.viewOnly) return translate('Session is view only');
            if (active) return null;
            if (!model.pi.features.privacyMode) {
              return translate('Unsupported on this device');
            }
            if (!model.keyboard) {
              return '${translate("Enable keyboard/mouse")} · ${translate("Off")}';
            }
            if (model.permissions['privacy_mode'] == false) {
              return '${translate("Enable privacy mode")} · ${translate("Off")}';
            }
            return null;
          }

          if (items.isEmpty) {
            return _action(Icons.visibility_off_outlined, 'Privacy mode', null,
                disabledMessage: restriction(false) ??
                    translate('Unsupported on this device'));
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: items.map((item) {
              final reason = restriction(item.value);
              final button = CkbMenuButton(
                  value: item.value,
                  child: item.child,
                  ffi: session,
                  onChanged: reason != null || item.onChanged == null
                      ? null
                      : (value) {
                          // A remote update can land during menu dismissal.
                          if (session.closed || privacy.value != current ||
                              restriction(item.value) != null) return;
                          item.onChanged!(value);
                        });
              return reason == null
                  ? button
                  : Tooltip(message: reason, child: button);
            }).toList(),
          );
        }),
      ],
    ];
  }
}

String _unavailableControl(String title) =>
    "$title · ${translate('Not available')}";

Widget? _controlCenterShortcut(BuildContext context, String? action) {
  final hint = action == null ? null : ShortcutDisplay.formatFor(action);
  if (hint == null) return null;
  final label = isMacOS
      ? hint.split('+').map(ShortcutDisplay.nativeKeyLabel).join()
      : hint;
  return ConstrainedBox(
    constraints: BoxConstraints(maxWidth: isMacOS ? 78 : 116),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(label,
          semanticsLabel: hint,
          textDirection: TextDirection.ltr,
          style: TextStyle(
              fontSize: isMacOS ? 13 : 11,
              color: Theme.of(context).brightness == Brightness.dark
                  ? Colors.white60
                  : Colors.black54)),
    ),
  );
}

Widget _controlCenterChoice({
  required bool selected,
  required Widget? child,
  required VoidCallback? onPressed,
  Widget? shortcut,
  bool exclusive = false,
  bool closeOnActivate = true,
}) {
  return MergeSemantics(
    child: Semantics(
      checked: selected,
      inMutuallyExclusiveGroup: exclusive,
      child: MenuItemButton(
        onPressed: onPressed,
        closeOnActivate: closeOnActivate,
        trailingIcon: shortcut,
        leadingIcon: SizedBox.square(
          dimension: 16,
          child: selected ? const Icon(Icons.check_rounded, size: 16) : null,
        ),
        child: child,
      ),
    ),
  );
}

class RemoteDisplayText extends StatefulWidget {
  const RemoteDisplayText(this.label, {super.key});
  final String label;

  @override
  State<RemoteDisplayText> createState() => _RemoteDisplayTextState();
}

class _RemoteDisplayTextState extends State<RemoteDisplayText> {
  bool _clipped = false;

  @override
  Widget build(BuildContext context) {
    final text = Text(widget.label, maxLines: 1, overflow: TextOverflow.ellipsis);
    return MouseRegion(
      onEnter: (_) {
        final box = context.findRenderObject() as RenderBox;
        if (box.getMaxIntrinsicWidth(double.infinity) > box.size.width) {
          setState(() => _clipped = true);
        }
      },
      onExit: (_) {
        if (_clipped) setState(() => _clipped = false);
      },
      child: !_clipped
          ? text
          : Tooltip(
              message: widget.label,
              excludeFromSemantics: true,
              waitDuration: const Duration(milliseconds: 500),
              preferBelow: false,
              verticalOffset: 12,
              height: 22,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: text,
            ),
    );
  }
}

String remoteDisplayLabel(PeerInfo pi, int index) {
  if (index == kAllDisplayValue) return translate('All monitors');
  if (index < 0 || index >= pi.displays.length) {
    return translate('Display screen');
  }
  return sessionMonitorLabel(pi, index);
}
