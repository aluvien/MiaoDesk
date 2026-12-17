part of 'remote_page.dart';

void requestMobileKeyboard(FFI session,
    {required bool Function() canOpen, required VoidCallback onOpen}) {
  final peer = session.id;
  final model = session.ffiModel;
  bool available() => !session.closed && session.id == peer &&
      model.keyboard && !model.viewOnly && canOpen();
  if (!available()) return;
  final pi = model.pi;
  final connection = session.sessionId.toString();
  if (pi.platform == kPeerPlatformLinux && pi.isWayland &&
      shouldShowWaylandKeyboardPrompt(
          connectionId: connection,
          isWaylandPeer: true,
          allowWaylandKeyboardRemembered:
              mainGetPeerBoolOptionSync(peer, kPeerOptionAllowWaylandKeyboard))) {
    session.inputModel.keyboardInputAllowed = false;
    showWaylandKeyboardInputWarningDialog(
        id: peer,
        connectionId: connection,
        ffi: session,
        canEnable: available,
        onEnable: () async => onOpen());
    return;
  }
  if (session.inputModel.keyboardInputAllowed) onOpen();
}

VoidCallback? mobileRecordingStop(FFI session) {
  if (session.closed || !session.recordingModel.start) return null;
  final peer = session.id;
  return () {
    // A late tap after revocation must never start another recording.
    if (!session.closed && session.id == peer && session.recordingModel.start) {
      bind.sessionRecordScreen(sessionId: session.sessionId, start: false);
    }
  };
}

Widget mobileRecordingAction(
    FFI session, Widget Function(VoidCallback? stop) builder) {
  return ListenableBuilder(
      listenable: session.recordingModel,
      builder: (_, __) => builder(mobileRecordingStop(session)));
}

int _customFps(String? rate) {
  final value = int.tryParse(rate ?? '');
  return value != null && value >= kMinFps && value <= kMaxFps
      ? value
      : kDefaultFps.toInt();
}

Future<int> restoreMobileCustomFps(SessionID session) async {
  // Presets reset the stream to 30 FPS without changing the saved preference.
  final fps = _customFps(
      await bind.sessionGetOption(sessionId: session, arg: 'custom-fps'));
  await bind.sessionSetCustomFps(sessionId: session, fps: fps);
  return fps;
}

Widget mobileFrameRates(
    int fps, String? restriction, ValueChanged<int> onChanged) {
  const rates = [30, 60, 90];
  final rateIndex = rates.indexOf(fps);
  final heading = translate('Frame rate and picture');
  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(rateIndex < 0 && restriction == null ? '$heading  ·  $fps FPS' : heading,
        style: const TextStyle(color: Colors.white60)),
    const SizedBox(height: 2),
    SessionSegments(
      // Discard an open tooltip when a new connection changes the restriction.
      key: ValueKey(restriction),
      labels: ['30 FPS', '60 FPS', '90 FPS', /* '144 FPS' when the encoder supports it */].map(translate).toList(),
      selected: restriction == null ? rateIndex : -1,
      onSelected: (i) => onChanged(rates[i]),
      disabled: restriction == null ? const {} : const {0, 1, 2},
      unavailable: restriction == 'Relay Connection'
          ? '${translate("Relay Connection")} · ${translate("Not available")}'
          : translate(restriction ?? 'Not available in this version'),
    ),
  ]);
}

Future<(
  List<TRadioMenu<String>>,
  List<TRadioMenu<String>>,
  List<TToggleMenu>,
  List<TToggleMenu>
)> mobileAdvancedMenus(BuildContext context, String id, FFI session,
    {required bool viewing}) async {
  final views = toolbarViewStyle(context, id, session);
  // A viewing login must not register shortcuts for remote settings.
  if (viewing) {
    return (
      await views,
      const <TRadioMenu<String>>[],
      const <TToggleMenu>[],
      [
        TToggleMenu(
          actionId: kShortcutActionToggleQualityMonitor,
          value: session.qualityMonitorModel.show,
          child: Text(translate('Show quality monitor')),
          onChanged: (value) {
            // A viewing login changes only this session's overlay.
            if (value != null) {
              session.qualityMonitorModel.setMonitorVisible(value);
            }
          },
        ),
      ],
    );
  }
  return (
    views,
    toolbarCodec(context, id, session),
    toolbarCursor(context, id, session),
    toolbarDisplayToggle(context, id, session),
  ).wait;
}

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
  static const _blue = Color(0xff3a7bfd);
  static const _card = Color(0xff5a5b5f);
  static const _ink = Colors.white;
  static const _secondary = Colors.white70;
  static const _disabled = Colors.white38;
  static const _warning = Color(0xffffa33c);
  static const _keyColor = Color(0xff282930);
  static final _overlayTheme = ThemeData.dark(useMaterial3: true).copyWith(
      dividerColor: Colors.white12, splashFactory: NoSplash.splashFactory);

  late final SavedDeviceRef _sessionDevice;
  _RemotePageState get remote => widget.remote;
  FfiModel get model => gFFI.ffiModel;
  String get id => remote.widget.id;
  SessionID get sid => remote.sessionId;
  bool get control => !widget.watching && model.keyboard && !model.viewOnly;
  bool get isMac => model.pi.platform == kPeerPlatformMacOS;
  bool get isWindowsPeer => model.pi.platform == kPeerPlatformWindows;
  bool get displayAllowed =>
      bind.mainGetBuildinOption(key: kOptionHideToolbarDisplaySettings) != 'Y';
  bool get inputAllowed =>
      bind.mainGetBuildinOption(key: kOptionHideToolbarKeyboardSettings) != 'Y';
  String permissionOff(String name) =>
      '${translate(name)} · ${translate("Off")}';

  String? get controlReason {
    if (widget.watching || model.viewOnly) return 'Session is view only';
    return model.keyboard ? null : permissionOff('Enable keyboard/mouse');
  }

  String? get _unlockReason => controlReason ??
      (bind.mainGetBuildinOption(key: kOptionHideToolbarOsPassword) == 'Y'
          ? 'Not available'
          : model.isPeerAndroid && !option('lock-after-session-end')
              ? 'Unsupported on this device'
              : null);

  String? get _privacyRestriction {
    final modes =
        model.pi.platformAdditions[kPlatformAdditionsSupportedPrivacyModeImpl];
    if (!model.pi.features.privacyMode || (modes is List && modes.isEmpty)) {
      return 'Unsupported on this device';
    }
    return controlReason ??
        (model.permissions['privacy_mode'] == false
            ? permissionOff('Enable privacy mode')
            : null);
  }

  String? get resolutionReason {
    final reason = controlReason;
    if (reason != null) return reason;
    final sizes = model.pi.currentResolutions;
    if (sizes == null || !displayAllowed) return 'Not available';
    return sessionHasAlternateResolution(model.pi)
        ? null
        : 'Unsupported on this device';
  }

  String? get _switchRestriction {
    final pi = model.pi;
    if (!displayAllowed) return 'Not available';
    if (pi.displays.isEmpty) return 'No displays';
    if (pi.displays.length == 1) return 'Not available';
    if (pi.currentDisplay == kAllDisplayValue) return 'All monitors';
    final privacy = PrivacyModeState.find(id);
    if (privacy.isNotEmpty &&
        !allowDisplaySwitchInPrivacyMode(pi, privacy.value)) {
      return 'Privacy mode';
    }
    return null;
  }

  void _switchDisplay([int? target]) {
    if (_switchRestriction != null) return;
    final pi = model.pi;
    final index = target ?? (pi.currentDisplay + 1) % pi.displays.length;
    if (index < 0 || index >= pi.displays.length || index == pi.currentDisplay) {
      return;
    }
    openMonitorInTheSameTab(index, gFFI, pi);
    setState(() {});
  }

  String? get _viewOnlyRestriction {
    if (remote._watching) return translate('Session is view only');
    if (!inputAllowed) return permissionOff('Keyboard Settings');
    if (!model.keyboard) return permissionOff('Enable keyboard/mouse');
    if (versionCmp(model.pi.version, '1.2.0') < 0) {
      return translate('Not available in this version');
    }
    return null;
  }

  String? panel;
  bool keyboard = false, combination = false, secondary = false;
  bool quickDisplay = false, hideBar = false, autoHide = false;
  bool? _autoLogin;
  final Set<String> modifiers = {};
  final scroll = ScrollController();
  final _keyboardPages = PageController(keepPage: false);
  final _parentOffsets = <String, double>{};
  Timer? autoHideTimer;
  late final Worker _toolbarReadiness;
  String? quality;
  int fps = kDefaultFps.toInt();
  String? fpsRestriction = 'Waiting';
  bool get fpsAllowed => fpsRestriction == null;
  bool extendedQuality = false;
  double customQuality = kDefaultQuality;
  List<TRadioMenu<String>>? scales;
  List<TRadioMenu<String>> codecs = [];
  String? scale, codec;
  final Map<TToggleMenu, bool> advancedOptions = {};
  static const _rotation = MethodChannel('me.aluvien.miaodesk/session-rotation');
  static const _window = MethodChannel('me.aluvien.miaodesk/session-window');
  bool _miniAvailable = false;
  bool _inMiniWindow = false;
  static final _peripherals =
      const EventChannel('me.aluvien.miaodesk/session-peripherals')
          .receiveBroadcastStream();
  bool? _initialLandscape;
  static const _audio = MethodChannel('me.aluvien.miaodesk/session-audio');
  Timer? _audioPoll;
  bool _rendered = false;
  bool? _outputAvailable;

  Future<void> _checkOutput() async {
    _audioPoll?.cancel();
    if (!mounted || panel != root || gFFI.closed) return;
    final session = sid;
    bool? available;
    try {
      available = await (isIOS ? _audio : _window)
          .invokeMethod<bool>('outputAvailable');
    } on PlatformException {
      available = false;
    } on MissingPluginException {
      available = false;
    }
    if (!mounted || panel != root || gFFI.closed || sid != session) return;
    final rendered = option('mobile-audio-rendered');
    if (_rendered != rendered || _outputAvailable != available) {
      setState(() {
        _rendered = rendered;
        _outputAvailable = available;
      });
    }
    _audioPoll?.cancel();
    _audioPoll = Timer(const Duration(seconds: 1), _checkOutput);
  }

  static const root = 'Operations';
  static const _quickGap = 9.0;
  Timer? _rotationTimer;
  Timer? _resizeTimeout;
  (int, int)? _pendingSize;
  bool _followPhone = true;
  bool? _lastPortrait;

  void _queueRotation() {
    _rotationTimer?.cancel();
    _rotationTimer = Timer(const Duration(milliseconds: 350), () {
      if (!mounted || _inMiniWindow || !_followPhone || !control ||
          !model.pi.isSet.value || model.waitForFirstImage.value ||
          !displayAllowed || gFFI.closed) return;
      final pi = model.pi;
      final screen = pi.tryGetDisplayIfNotAllDisplay();
      final modes = pi.currentResolutions;
      final view = View.of(context).physicalSize;
      if (screen == null || modes == null || view.isEmpty ||
          pi.platformAdditions['miaodesk_virtual_display'] != screen.name) return;
      final portrait = view.height > view.width;
      if (portrait == _lastPortrait || _pendingSize != null) return;
      _lastPortrait = portrait;
      final target = sessionRotationTarget(
          display: screen.name,
          virtualDisplay: pi.platformAdditions['miaodesk_virtual_display'],
          current: sessionDisplayResolution(screen),
          portrait: portrait,
          available: modes.map((r) => (r.width, r.height)));
      if (target != null) _requestSize(target);
    });
  }

  void _requestSize((int, int) size) {
    _resizeTimeout?.cancel();
    setState(() => _pendingSize = size);
    _resizeTimeout = Timer(const Duration(seconds: 5), () {
      if (!mounted) return;
      setState(() => _pendingSize = null);
      gFFI.canvasModel.updateViewStyle();
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
          content: Text(_chinese ? '分辨率切换未确认，请检查远端屏幕。' :
              'Display change not confirmed. Check the remote screen.')));
    });
    bind.sessionChangeResolution(sessionId: sid, display: model.pi.currentDisplay,
        width: size.$1, height: size.$2);
  }

  void _displayChanged() {
    final screen = model.pi.tryGetDisplayIfNotAllDisplay();
    if (_pendingSize == null || screen == null ||
        sessionDisplayResolution(screen) != _pendingSize) return;
    _resizeTimeout?.cancel();
    final confirmed = _pendingSize;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pendingSize != confirmed) return;
      gFFI.canvasModel.updateViewStyle();
      setState(() => _pendingSize = null);
      _queueRotation();
    });
    WidgetsBinding.instance.scheduleFrame();
  }


  @override
  void initState() {
    super.initState();
    _sessionDevice = SavedDeviceRef(id);
    WidgetsBinding.instance.addObserver(this);
    model.addListener(_displayChanged);
    _queueRotation();
    if (isAndroid) {
      _window.setMethodCallHandler(_windowChanged);
      _checkMiniWindow();
    }
    autoHide = bind.mainGetLocalOption(key: 'ios-auto-hide-bar') == 'Y';
    quickDisplay = bind.mainGetLocalOption(key: 'ios-quick-display') == 'Y';
    _toolbarReadiness = everAll([model.pi.isSet, model.waitForFirstImage], (_) {
      if (!model.pi.isSet.value || model.waitForFirstImage.value) {
        _lastPortrait = null;
        _pendingSize = null;
        _resizeTimeout?.cancel();
        // The keyboard remounts on page one after a reconnect.
        modifiers.clear();
        secondary = false;
        // A reconnect can negotiate a different relay, codec or peer version.
        quality = null;
        fpsRestriction = 'Waiting';
        fps = kDefaultFps.toInt();
        extendedQuality = false;
        scales = null;
        _autoLogin = null;
      } else if (panel == 'Security') {
        _readAutoLogin();
      } else if (_showingQuality) {
        _readQuality();
      } else if (panel == 'Advanced settings') {
        _readAdvanced();
      }
      _queueRotation();
      _scheduleHide();
    });
    _scheduleHide();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    model.removeListener(_displayChanged);
    _rotationTimer?.cancel();
    _resizeTimeout?.cancel();
    if (isAndroid) _window.setMethodCallHandler(null);
    _audioPoll?.cancel();
    _toolbarReadiness.dispose();
    autoHideTimer?.cancel();
    scroll.dispose();
    _keyboardPages.dispose();
    final initial = _initialLandscape;
    if (initial != null) _setOrientation(initial, restore: true);
    super.dispose();
  }

  Future<void> _setOrientation(bool landscape, {bool restore = false}) async {
    if (isIOS &&
        await _rotation.invokeMethod<bool>('setLandscape', landscape) == true) {
      return;
    }
    if (!mounted && !restore) return;
    await SystemChrome.setPreferredOrientations(restore
        ? []
        : landscape
            ? [DeviceOrientation.landscapeRight, DeviceOrientation.landscapeLeft]
            : [DeviceOrientation.portraitUp]);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (isAndroid && state == AppLifecycleState.resumed) _checkMiniWindow();
    // Android keeps a visible PiP window inactive. Fully dismissing it must
    // not leave a remote session streaming on an invisible route.
    if (_inMiniWindow && state == AppLifecycleState.paused &&
        !gFFI.closed && gFFI.id == id) {
      unawaited(bind.sessionClose(sessionId: sid));
      closeConnection();
    }
    if (state != AppLifecycleState.resumed && mounted) {
      setState(modifiers.clear);
    }
  }

  Future<void> _checkMiniWindow() async {
    final available = await _window.invokeMethod<bool>('available') == true;
    if (mounted && _miniAvailable != available) {
      setState(() => _miniAvailable = available);
    }
  }

  Future<void> _windowChanged(MethodCall call) async {
    if (!mounted || call.method != 'modeChanged') return;
    _inMiniWindow = call.arguments == true;
    open(null);
  }

  Future<void> _enterMiniWindow() async {
    final frame = gFFI.imageModel.image;
    if (!_miniAvailable || _inMiniWindow || gFFI.closed || gFFI.id != id ||
        !model.pi.isSet.value || model.waitForFirstImage.value || frame == null ||
        ModalRoute.of(context)?.isCurrent != true) return;
    final aspect = (1000 * frame.width / frame.height).round();
    final entered = await _window.invokeMethod<bool>('enter', aspect);
    if (mounted && entered != true) {
      showToast('${translate("Mini window")} · ${translate("Not available")}');
      _checkMiniWindow();
    }
  }

  @override
  void didChangeMetrics() {
    _queueRotation();
    // iOS can report a transient keyboard inset while receiving the first frame.
    if (!isIOS || !mounted || widget.ime || remote._showEdit ||
        !model.pi.isSet.value || View.of(context).viewInsets.bottom != 0) return;
    final canvas = gFFI.canvasModel;
    final available = canvas.getSize();
    if (!canvas.isMobileCanvasChanged && canvas.size.width == available.width &&
        canvas.size.height < available.height) {
      canvas.updateViewStyle();
    }
  }

  @override
  void didUpdateWidget(_IosSession oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasKeyboard = keyboard;
    if (!control) {
      keyboard = false;
      modifiers.clear();
    }
    if (widget.ime) {
      modifiers.clear();
      hideBar = false;
      panel = null;
      keyboard = false;
      secondary = false;
    }
    if (oldWidget.ime != widget.ime || wasKeyboard != keyboard) {
      _scheduleHide();
    }
  }

  bool get _canHide =>
      autoHide &&
      !_inMiniWindow &&
      !hideBar &&
      panel == null &&
      !keyboard &&
      !widget.ime &&
      model.pi.isSet.value &&
      !model.waitForFirstImage.value;

  void _scheduleHide() {
    autoHideTimer?.cancel();
    if (_canHide) {
      autoHideTimer = Timer(const Duration(seconds: 5), () {
        if (mounted && _canHide) {
          setState(() => hideBar = true);
        }
      });
    }
  }

  void open(String? name, {bool showKeyboard = false}) {
    final current = panel;
    if (current == null || name == null) {
      _parentOffsets.clear();
    } else if (!_parentOffsets.containsKey(name) && scroll.hasClients) {
      _parentOffsets[current] = scroll.offset;
    }
    final offset = _parentOffsets.remove(name) ?? 0.0;
    setState(() {
      modifiers.clear();
      keyboard = showKeyboard;
      secondary = false;
      panel = name;
      hideBar = false;
    });
    _scheduleHide();
    if (name == root) {
      _rendered = false;
      _checkOutput();
    }
    if (name == 'Security') _readAutoLogin();
    if (name == 'Picture quality') _readQuality();
    if (name == 'Advanced settings') _readAdvanced();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients && panel == name) {
        scroll.jumpTo(offset.clamp(0.0, scroll.position.maxScrollExtent));
      }
    });
  }

  void _back() {
    if (gFFI.dialogManager.existing(mobileSessionConfirmationTag)) {
      gFFI.dialogManager.dismissByTag(mobileSessionConfirmationTag);
    } else if (widget.ime) {
      remote._dismissIosKeyboard();
    } else if (keyboard || panel == root) {
      open(null);
    } else if (panel != null) {
      open(switch (panel) {
        'Keyboard' || 'Mouse' => 'Peripherals',
        'Remote privacy mode' => 'Security',
        'Resolution' => 'Screen',
        'Advanced settings' || 'Custom Image Quality' => 'Picture quality',
        'Network status' || 'Auto-hide toolbar' || 'Control guide' ||
        'More options' || 'Device information' => 'More',
        _ => root,
      });
    } else {
      remote._requestDisconnect();
    }
  }

  bool get _showingQuality =>
      panel == 'Picture quality' || panel == 'Custom Image Quality';

  Future<void> _readQuality() async {
    final session = sid;
    final version = model.pi.version;
    final direct =
        ConnectionTypeState.find(id).direct.value == ConnectionType.strDirect;
    final (current, saved, rate, restricted) = await (
      bind.sessionGetImageQuality(sessionId: session),
      bind.sessionGetCustomImageQuality(sessionId: session),
      bind.sessionGetOption(sessionId: session, arg: 'custom-fps'),
      bind.mainIsUsingPublicServer(),
    ).wait;
    if (!mounted || sid != session || !_showingQuality ||
        !model.pi.isSet.value || model.waitForFirstImage.value) return;
    setState(() {
      quality = current ?? kRemoteImageQualityBalanced;
      fpsRestriction = versionCmp(version, '1.2.0') < 0
          ? 'Unsupported on this device'
          : !direct && restricted
              ? 'Relay Connection'
              : null;
      extendedQuality =
          (direct || !restricted) && versionCmp(version, '1.2.2') >= 0;
      final value = saved?.firstOrNull?.toDouble() ?? kDefaultQuality;
      final max = extendedQuality ? kMaxMoreQuality : kMaxQuality;
      customQuality =
          value >= kMinQuality && value <= max ? value : kDefaultQuality;
      if (quality == kRemoteImageQualityCustom && fpsAllowed) {
        fps = _customFps(rate);
      }
    });
  }

  Future<void> _setFps(int value) async {
    if (!fpsAllowed || !displayAllowed || value == fps) return;
    await bind.sessionSetCustomFps(sessionId: sid, fps: value);
    if (mounted && fpsAllowed) setState(() => fps = value);
  }

  Future<void> _setQuality(String value, [int? percent]) async {
    if (!displayAllowed || quality == null ||
        (value == quality && percent == null)) return;
    final session = sid;
    final custom = value == kRemoteImageQualityCustom;
    int? restoredFps;
    if (custom) {
      await bind.sessionSetCustomImageQuality(
          sessionId: session, value: percent ?? customQuality.round());
      if (mounted && sid == session && fpsAllowed && quality != value) {
        restoredFps = await restoreMobileCustomFps(session);
      }
    } else {
      await bind.sessionSetImageQuality(sessionId: session, value: value);
      // A preset resets the stream to 30 FPS even when the user has
      // explicitly selected a different frame rate for this session.
      if (mounted &&
          sid == session &&
          displayAllowed &&
          fpsAllowed &&
          fps != kDefaultFps) {
        await bind.sessionSetCustomFps(sessionId: session, fps: fps);
      }
    }
    if (!mounted || sid != session || quality == null) return;
    setState(() {
      quality = value;
      if (percent != null) customQuality = percent.toDouble();
      if (restoredFps != null) fps = restoredFps;
    });
  }

  Future<void> _readAdvanced() async {
    scales = null;
    final session = sid;
    final (views, formats, cursors, display) =
        await mobileAdvancedMenus(context, id, gFFI, viewing: remote._watching);
    if (!mounted || sid != session || panel != 'Advanced settings' ||
        !model.pi.isSet.value || model.waitForFirstImage.value) return;
    setState(() {
      scales = views;
      scale = views.firstOrNull?.groupValue;
      codecs = formats;
      final configured = formats.firstOrNull?.groupValue;
      codec = configured == null || configured.isEmpty ? 'auto' : configured;
      advancedOptions.clear();
      for (final item in [
        ...cursors,
        ...display.where((entry) => const {
              kShortcutActionToggleQualityMonitor,
              kShortcutActionToggleEnableFileCopyPaste,
            }.contains(entry.actionId))
      ]) {
        advancedOptions[item] = item.value;
      }
    });
  }

  Widget _withVideoCodec(Widget Function(String? format) build) =>
      ChangeNotifierProvider.value(
        value: gFFI.qualityMonitorModel,
        child: Selector<QualityMonitorModel, String?>(
          selector: (_, monitor) => monitor.data.codecFormat,
          builder: (_, format, __) => build(format),
        ),
      );

  Widget _trueColor(String? format) {
    const name = 'True color (4:4:4)';
    if (!sessionSupportsTrueColor(gFFI)) {
      return unavailable(name, null, asSwitch: true, reason: format == null
          ? 'Waiting'
          : versionCmp(model.pi.version, '1.2.4') < 0
              ? 'Not available in this version'
              : '${translate("Codec")} · $format · ${translate("Unsupported")}');
    }
    return row(name, null, enabled: option(kOptionI444), change: (_) async {
      await toggleSessionTrueColor(gFFI);
      if (mounted) setState(() {});
    });
  }

  Widget _advancedToggle(TToggleMenu item) {
    if (item.actionId == kShortcutActionToggleShowRemoteCursor) {
      final state = ShowRemoteCursorState.find(id);
      return Obx(() {
        final locked = ShowRemoteCursorLockState.find(id).value;
        final reason = widget.watching || model.viewOnly
            ? 'Session is view only'
            : locked
                ? advancedOptions.keys.any((entry) =>
                        entry.actionId == kShortcutActionToggleFollowRemoteCursor)
                    ? '${translate("Follow remote cursor")} · ${translate("Enabled")}'
                    : 'Not available'
                : null;
        return row('', null,
            label: item.child,
            enabled: state.value,
            reason: reason,
            change: reason != null
                ? null
                : (_) async {
                    await toggle('show-remote-cursor');
                    if (mounted) state.value = option('show-remote-cursor');
                  });
      });
    }
    final file = item.actionId == kShortcutActionToggleEnableFileCopyPaste;
    final reason = file
        ? controlReason ??
            (model.permissions['file'] == false
                ? 'No permission of file transfer'
                : null)
        : null;
    return row('', null,
        label: item.child,
        enabled: advancedOptions[item],
        reason: reason,
        change: reason != null || item.onChanged == null
            ? null
            : (value) {
                item.onChanged!(value);
                setState(() => advancedOptions[item] = value);
              });
  }

  bool option(String key) =>
      bind.sessionGetToggleOptionSync(sessionId: sid, arg: key);

  Future<void> _readAutoLogin() async {
    if (!mounted || panel != 'Security' || gFFI.closed) return;
    final session = sid;
    final value = await bind.sessionGetOption(
        sessionId: session, arg: 'auto-login');
    if (mounted && panel == 'Security' && sid == session && !gFFI.closed) {
      setState(() => _autoLogin = value?.isNotEmpty);
    }
  }

  bool get _canEditAutoLogin => mounted && panel == 'Security' && !gFFI.closed &&
      model.pi.isSet.value && !model.waitForFirstImage.value &&
      _unlockReason == null && _autoLogin != null;

  void _editAutoLogin({bool enable = false}) {
    if (!_canEditAutoLogin) return;
    final session = sid;
    // Editing a login preference must never type a password into the session.
    showSetOSPassword(session, false, gFFI.dialogManager, null, _readAutoLogin,
        canLogin: () => _canEditAutoLogin && sid == session,
        initialAutoLogin: enable || _autoLogin == true);
  }

  Future<void> _changeAutoLogin(bool enabled) async {
    if (!_canEditAutoLogin || enabled == _autoLogin) return;
    if (enabled) return _editAutoLogin(enable: true);
    await bind.sessionPeerOption(sessionId: sid, name: 'auto-login', value: '');
    await _readAutoLogin();
  }

  Future<void> toggle(String key) async {
    await bind.sessionToggleOption(sessionId: sid, value: key);
    if (!mounted) return;
    if (key == kOptionToggleViewOnly) model.setViewOnly(id, option(key));
    setState(() {});
  }

  void send(String key, {bool ctrl = false, bool cmd = false}) {
    if (!control || !remote.inputModel.keyboardInputAllowed) return;
    // The two desktop actions target OS shortcuts even when Ctrl/Meta swap.
    if ((ctrl || cmd) && option('allow_swap_key')) {
      (ctrl, cmd) = (cmd, ctrl);
    }
    final stroke = sessionKeyboardStroke(key, modifiers,
        literalText: (isMac || isWindowsPeer) && !ctrl && !cmd);
    final m = remote.inputModel;
    final old = (m.ctrl, m.shift, m.alt, m.command);
    try {
      m.ctrl = ctrl || modifiers.contains('Control');
      m.shift = stroke.shift;
      m.alt = modifiers.contains('Option');
      m.command = cmd || modifiers.contains('⌘');
      m.inputKey(stroke.key);
      if (ctrl || cmd) _scheduleHide();
      if (panel != null) open(null);
    } finally {
      m.ctrl = old.$1;
      m.shift = old.$2;
      m.alt = old.$3;
      m.command = old.$4;
      if (!combination) setState(modifiers.clear);
    }
  }

  Widget _networkSignal() {
    final monitor = gFFI.qualityMonitorModel;
    return AnimatedBuilder(
      animation: monitor,
      builder: (_, __) {
        final delay = int.tryParse(monitor.data.delay ?? '');
        if (delay == null || delay < 150) return const SizedBox.shrink();
        final poor = delay >= 300;
        return IgnorePointer(
          child: Semantics(
            label:
                '${translate("Network status")} · ${sessionDelay(monitor.data.delay)}',
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                  color: const Color(0xdd171719),
                  borderRadius: BorderRadius.circular(5)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (int i = 0; i < 3; i++)
                    Container(
                      margin: EdgeInsets.only(left: i == 0 ? 0 : 2),
                      width: 3,
                      height: 5.0 + 4 * i,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(1),
                        color: i >= (poor ? 1 : 2)
                            ? Colors.white24
                            : poor
                                ? const Color(0xffff453a)
                                : _warning,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_inMiniWindow) {
      // Render only the received image, without a focusable keyboard,
      // gesture detector, virtual mouse or remote control bar.
      return Consumer<ImageModel>(builder: (_, image, __) => Obx(() =>
          model.waitForFirstImage.value
              ? const SizedBox.shrink()
              : RawImage(image: image.image, fit: BoxFit.contain)));
    }
    final size = MediaQuery.sizeOf(context);
    final inset = MediaQuery.viewPaddingOf(context);
    final tall = size.height > size.width;
    final barHeight = mobileSessionBarHeight(size, inset);
    final keyHeight = math.min(tall ? 392.0 : 245.0, size.height * .62);
    final keyboardShown = keyboard && control;
    final frame = model.pi.tryGetDisplayIfNotAllDisplay();
    final height = frame == null || frame.width == 0
        ? 0.0
        : size.width * frame.height / frame.width;
    final lift = keyboardShown && height > 0
        ? (keyHeight - (size.height - height) / 2).clamp(0.0, keyHeight / 2)
        : 0.0;
    final view = Stack(fit: StackFit.expand, children: [
      Transform.translate(
        offset: Offset(0, -lift),
        child: LayoutBuilder(builder: (context, constraints) {
          final padding = MediaQuery.paddingOf(context);
          final origin = tall ? padding.top / 2 : 0.0;
          // The scaffold already excludes the system IME. The computer
          // keyboard overlays the canvas, which is translated independently.
          final bottom = constraints.maxHeight -
              (keyboardShown ? keyHeight : 44.0);
          final top = padding.top + lift - origin;
          return MobileMouseViewport(
            bounds: keyboardShown || widget.ime
                ? Rect.fromLTRB(0, top, size.width - padding.horizontal,
                    math.max(top + 1, bottom + lift - origin))
                : null,
            child: AbsorbPointer(
                absorbing: _pendingSize != null, child: widget.child),
          );
        }),
      ),
      Positioned(
        left: inset.left + 16,
        top: inset.top + 14,
        child: Obx(() => model.pi.isSet.value && !model.waitForFirstImage.value
            ? _networkSignal()
            : const SizedBox.shrink()),
      ),
      Obx(() {
        if (!model.pi.isSet.value || model.waitForFirstImage.value) {
          return const SizedBox.shrink();
        }
        return Align(
            alignment: Alignment.bottomCenter,
            child: Theme(
                data: _overlayTheme,
                child: Material(
                  color: Colors.transparent,
                  child: panel != null
                      ? SessionOperationsPanel(
                          sheet: _sheet(),
                          toolbar: _bar(barHeight),
                          onDismiss: () => open(null),
                        )
                      : SafeArea(
                          top: false,
                          bottom: false,
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                            if (widget.ime || keyboardShown)
                              _keyboard(keyboardShown, keyHeight)
                            else if (hideBar)
                              Align(
                                  alignment: Alignment.bottomRight,
                                  child: SafeArea(
                                      child: IconButton.filledTonal(
                                          onPressed: () => open(null),
                                          icon: const Icon(
                                              Icons.keyboard_arrow_up),
                                          tooltip: translate('Operations'))))
                            else
                              _bar(barHeight),
                          ])),
                )));
      })
    ]);
    if (!isAndroid) return view;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: view,
    );
  }

  void _requestKeyboard({bool inputMethod = false}) {
    final session = gFFI;
    requestMobileKeyboard(session,
        canOpen: () => mounted && remote.mounted && identical(session, gFFI) &&
            session.id == id && control && inputAllowed &&
            remote._canUseRemoteKeyboard && model.pi.isSet.value &&
            !model.waitForFirstImage.value,
        onOpen: () {
          if (inputMethod) {
            if (panel != null) open(null);
            remote._openKeyboardUnlocked();
          } else {
            open(null, showKeyboard: true);
          }
        });
  }

  Widget _bar(double height) {
    Widget item(String label, IconData icon, VoidCallback? action) {
      final color = action == null ? _disabled : _secondary;
      final button = InkWell(
              onTap: action,
              child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (label == root)
                  SizedBox.square(
                      dimension: 19,
                      child: Stack(clipBehavior: Clip.none, children: [
                        Positioned(
                            top: -4,
                            child: Icon(Icons.toggle_off_outlined,
                                size: 19, color: color)),
                        Positioned(
                            bottom: -4,
                            child: Icon(icon, size: 19, color: color)),
                      ]))
                else
                  SessionMenuIcon(icon, size: 19, color: color),
                const SizedBox(height: 4),
                FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(translate(label),
                        style: TextStyle(
                            fontSize: 11,
                            color: color))),
              ])));
      if (action != null) return Expanded(child: button);
      return Expanded(
          child: Semantics(
              button: true,
              enabled: false,
              child: Tooltip(
                  triggerMode: TooltipTriggerMode.tap,
                  message: translate(controlReason ??
                      (inputAllowed ? 'Unsupported on this device' : 'Not available')),
                  child: button)));
    }

    return ColoredBox(
        color: Colors.black,
        child: SizedBox(
            height: height,
            child: Padding(
                padding: EdgeInsets.only(bottom: height > 65 ? height - 54 : 0),
                child: Row(children: [
                  item('Show all windows', Icons.grid_view_outlined,
                      !control || !inputAllowed
                          ? null
                          : isMac
                              ? () => send('VK_UP', ctrl: true)
                              : isWindowsPeer
                                  ? () => send('VK_TAB', cmd: true)
                                  : null),
                  item('Show desktop', Icons.desktop_mac_outlined,
                      !control || !inputAllowed
                          ? null
                          : isMac
                              ? () => send('VK_F3', cmd: true)
                              : isWindowsPeer
                                  ? () => send('d', cmd: true)
                                  : null),
                  item(
                      'Keyboard',
                      Icons.keyboard_outlined,
                      control && inputAllowed ? _requestKeyboard : null),
                  item(root, Icons.toggle_on_outlined,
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
                          tooltip: translate('Back'),
                          onPressed: _back)),
                  Text(panel == 'Device information' && _chinese
                      ? '设备信息' : translate(panel!),
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w600)),
                ])),
          Expanded(
              child: ListView(
            controller: scroll,
            primary: false,
            padding: panel == root
                ? const EdgeInsets.only(top: 6, bottom: 18)
                : const EdgeInsets.fromLTRB(18, 0, 18, 18),
            children: _content(),
          ))
        ]));
  }

  Widget card(List<Widget> items, {bool highlight = false}) {
    return Padding(
        padding: const EdgeInsets.only(bottom: 13),
        child: Material(
            color: _card,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: highlight
                    ? const BorderSide(color: Color(0x99ffa33c))
                    : BorderSide.none),
            child: Column(children: [
              for (int i = 0; i < items.length; i++) ...[
                if (i > 0)
                  Divider(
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
      Widget? label,
      String? value,
      bool? enabled,
      ValueChanged<bool>? change,
      String? reason,
      String? detail,
      bool arrow = true,
      bool selected = false,
      Color? tint}) {
    final inactive = tap == null && change == null &&
        (reason != null || enabled != null);
    final color = inactive ? Colors.white54 : tint ?? _ink;
    final leading = [
      if (icon != null) ...[
        SessionMenuIcon(icon, size: 19,
            color: selected ? _blue : name == 'Security' ? _ink : color),
        const SizedBox(width: 11),
      ]
    ];
    final title = DefaultTextStyle.merge(
        style: TextStyle(fontSize: 14, color: color),
        child: label ?? Text(translate(name)));
    return InkWell(
        onTap:
            tap ?? (change == null ? null : () => change(!(enabled ?? false))),
        child: Container(
            color: selected ? Colors.white.withOpacity(.09) : null,
            constraints: BoxConstraints(minHeight: detail == null ? 52 : 68),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            child: Row(children: [
              if (detail == null) ...leading,
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    if (detail != null && icon != null)
                      Row(children: [...leading, Expanded(child: title)])
                    else
                      title,
                    if (detail != null) const SizedBox(height: 3),
                    if (reason != null || detail != null)
                      Text(translate(reason ?? detail!),
                          style: const TextStyle(
                              fontSize: 12, color: Colors.white60)),
                  ])),
              if (value != null)
                Expanded(
                    child: Text(value,
                        textAlign: TextAlign.end, maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _secondary))),
              if (enabled != null)
                SizedBox(
                    width: 36,
                    height: 23,
                    child: FittedBox(
                        child: CupertinoSwitch(
                            activeColor: _blue,
                            trackColor: const Color(0xff33383e),
                            value: enabled,
                            onChanged: change)))
              else if (arrow && tap != null)
                Icon(Icons.chevron_right,
                    size: 18, color: Colors.white54),
            ])));
  }

  Widget unavailable(String name, IconData? icon,
      {bool asSwitch = false, String? reason, bool showReason = false,
      String? explanation}) {
    if (reason != null) {
      return row(name, icon, reason: reason, enabled: asSwitch ? false : null);
    }
    final message = translate('Not available in this version');
    final hint = explanation == null ? message : '$explanation · $message';
    return Semantics(
        excludeSemantics: true,
        enabled: false,
        toggled: asSwitch ? false : null,
        label: translate(name),
        hint: hint,
        child: Tooltip(
            triggerMode: TooltipTriggerMode.tap,
            message: message,
            child: row(name, icon,
                detail: showReason ? hint : null,
                tint: Colors.white54, enabled: asSwitch ? false : null)));
  }

  Widget link(String name, IconData icon) =>
      row(name, icon, tap: () => open(name));

  Widget _viewOnlyMoreOptions() {
    if (!remote._watching && model.viewOnly && isWindowsPeer &&
        BlockInputState.find(id).value) {
      final session = sid;
      final unblock = toolbarControls(context, id, gFFI)
          .where((item) => item.actionId == kShortcutActionToggleBlockInput)
          .firstOrNull?.onPressed;
      if (unblock != null) {
        return row('Unblock user input', Icons.mouse_outlined,
            arrow: false, tap: () {
          // The shared action toggles, so a stale tap must never block input.
          if (!mounted || sid != session || remote._watching ||
              !model.viewOnly || !isWindowsPeer ||
              !BlockInputState.find(id).value) return;
          unblock();
        });
      }
    }
    return unavailable('More options', Icons.more_horiz,
        reason: 'Session is view only');
  }

  Widget _recordingAction({TTextMenu? menu}) {
    if (isIOS) {
      return unavailable('Start session recording', Icons.videocam_outlined,
          reason: 'Not available in this version');
    }
    final session = sid;
    final recording = gFFI.recordingModel;
    return mobileRecordingAction(
        gFFI, (onStop) {
          if (onStop != null) {
            final stop = row('Stop session recording', Icons.stop_circle_outlined,
                tint: Colors.redAccent, arrow: false, tap: () {
              if (mounted && sid == session) onStop();
            });
            return menu == null ? card([stop]) : stop;
          }
          if (menu == null) return const SizedBox.shrink();
          if (model.permissions['recording'] == false) {
            return unavailable('Start session recording', Icons.videocam_outlined,
                reason: permissionOff('Enable recording session'));
          }
          return row('Start session recording', Icons.videocam_outlined,
              arrow: false, tap: () {
            if (!mounted || sid != session || gFFI.closed || recording.start ||
                widget.watching || model.viewOnly ||
                model.permissions['recording'] == false) {
              return;
            }
            open(null);
            menu.onPressed?.call();
          });
        });
  }

  Widget _voiceCall() {
    if (remote._callInProgress) {
      final waiting = gFFI.chatModel.voiceCallStatus.value ==
          VoiceCallStatus.waitingForResponse;
      return row('Stop voice call', Icons.call_end_outlined,
          value: translate(waiting ? 'Waiting' : 'Connected'),
          tint: Colors.redAccent,
          arrow: false,
          tap: () => remote._mobileVoiceCall(end: true));
    }
    if (!isAndroid || widget.watching) {
      return unavailable('Voice call', Icons.call_outlined,
          reason: widget.watching ? 'Session is view only' : null);
    }
    return FutureBuilder<bool>(
        future: remote._supportsVoiceCall,
        builder: (_, result) => result.data == true
            ? row('Voice call', Icons.call_outlined,
                arrow: false, tap: () => remote._mobileVoiceCall(end: false))
            : unavailable('Voice call', Icons.call_outlined,
                reason: result.connectionState == ConnectionState.done
                    ? 'Unsupported on this device'
                    : 'Waiting'));
  }

  Widget _choice(String name, bool selected, VoidCallback? onTap,
      {Widget? label, String? reason}) {
    return Semantics(
      checked: selected,
      inMutuallyExclusiveGroup: true,
      child: row(name,
          selected ? Icons.radio_button_checked : Icons.radio_button_off,
          label: label, reason: reason,
          selected: selected, tap: onTap, arrow: false),
    );
  }

  bool get _chinese {
    final lang = bind.mainGetLocalOption(key: kCommConfKeyLang);
    return (lang.isEmpty || lang == 'default' ? localeName : lang).startsWith('zh');
  }

  Widget _trafficEstimate() {
    final chinese = _chinese;
    final monitor = gFFI.qualityMonitorModel;
    return AnimatedBuilder(
      animation: monitor,
      builder: (_, __) {
        final speed = monitor.data.speed;
        final rate = sessionMegabytesPerMinute(speed);
        return Text(
          chinese
              ? '使用流量时，预估消耗：$rate MB/分钟'
              : '${translate("Speed")}  ${speed ?? "—"}  ≈ $rate MB/min',
          style: const TextStyle(color: Colors.white60, fontSize: 12),
        );
      },
    );
  }

  Widget segments(List<String> labels, int selected, ValueChanged<int> choose,
      {Set<int> disabled = const {}, List<String>? captions}) {
    return SessionSegments(
      labels: labels.map(translate).toList(),
      captions: captions,
      selected: selected,
      onSelected: choose,
      disabled: disabled,
      unavailable: translate('Not available in this version'),
    );
  }

  Widget _quick(String label, IconData icon, VoidCallback? tap,
      {bool active = false, String? disabledMessage, double width = 84}) {
    final color = tap == null ? _disabled : _ink;
    return Padding(
        padding: const EdgeInsetsDirectional.only(end: _quickGap),
        child: Semantics(
            button: true,
            enabled: tap != null,
            selected: active,
            child: Tooltip(
                triggerMode: TooltipTriggerMode.tap,
                message: tap == null
                    ? disabledMessage ?? translate('Not available in this version')
                    : '',
                child: Material(
                    color: active && tap != null ? _blue : _card,
                    clipBehavior: Clip.antiAlias,
                    borderRadius: BorderRadius.circular(11),
                    child: InkWell(
                        onTap: tap,
                        child: SizedBox(
                            width: width,
                            child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  SessionMenuIcon(icon, color: color, size: 20),
                                  const SizedBox(height: 6),
                                  SizedBox(
                                    height: 30,
                                    child: Text(translate(label),
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 12, color: color))),
                                ])))))));
  }

  Widget _mouseOptions({bool guide = false}) {
    final mouse = model.virtualMouseMode;
    final input = remote.inputModel;
    final reason = controlReason ??
        (model.isPeerAndroid ? 'Unsupported on this device' : null);
    final canEdit = inputAllowed && remote.canShowVirtualMouse;
    final visible = canEdit && mouse.showVirtualMouse;
    final touch = model.touchMode;
    return card([
      SessionSegments(
        labels: [translate('Screen touch'), translate('Mouse pointer')],
        selected: touch ? 0 : 1,
        unavailable: translate(reason ?? 'Not available'),
        disabled: !control
            ? const {0, 1}
            : model.isPeerAndroid
                ? const {1}
                : const {},
        onSelected: (index) {
          if (!inputAllowed || !remote.canShowVirtualMouse ||
              model.touchMode == (index == 0)) return;
          input.setRelativeMouseMode(false);
          model.toggleTouchMode();
          bind.mainSetLocalOption(
              key: kOptionTouchMode, value: model.touchMode ? 'Y' : 'N');
        },
      ),
      row('Virtual mouse', null,
          reason: reason,
          enabled: visible,
          change: !canEdit ? null : (value) async {
            if (!remote.canShowVirtualMouse || value == mouse.showVirtualMouse) {
              return;
            }
            await mouse.toggleVirtualMouse();
            if (!mounted) return;
            if (!mouse.showVirtualMouse) input.setRelativeMouseMode(false);
            setState(() {});
          }),
      if (guide && visible && touch)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
          child: Row(children: [
            Text(translate('Virtual mouse size'),
                style: const TextStyle(fontSize: 14)),
            Expanded(
              child: Slider.adaptive(
                value: mouse.virtualMouseScale.clamp(.8, 1.8),
                min: .8,
                max: 1.8,
                divisions: 10,
                activeColor: _blue,
                onChanged: (value) {
                  if (remote.canShowVirtualMouse && mouse.showVirtualMouse) {
                    setState(() => mouse.setVirtualMouseScale(value));
                  }
                },
              ),
            ),
            Text('${(mouse.virtualMouseScale * 100).round()}%',
                style: const TextStyle(fontSize: 12, color: _secondary)),
          ]),
        ),
      if (guide && visible && !touch) ...[
        row('Show virtual joystick', null,
            enabled: mouse.showVirtualJoystick,
            change: (value) async {
              if (!remote.canShowVirtualMouse || !mouse.showVirtualMouse ||
                  value == mouse.showVirtualJoystick) return;
              await mouse.toggleVirtualJoystick();
              if (!mounted) return;
              if (!mouse.showVirtualJoystick) input.setRelativeMouseMode(false);
              setState(() {});
            }),
        if (mouse.showVirtualJoystick)
          Obx(() => row('Relative mouse mode', null,
              enabled: input.relativeMouseMode.value,
              reason: input.isRelativeMouseModeSupported
                  ? null : 'Unsupported on this device',
              change: !input.isRelativeMouseModeSupported ? null : (value) {
                if (remote.canShowVirtualMouse && mouse.showVirtualMouse &&
                    mouse.showVirtualJoystick) {
                  input.setRelativeMouseMode(value);
                }
              })),
      ],
    ]);
  }

  Widget _gestureHints() {
    final touch = model.touchMode;
    final android = model.isPeerAndroid;
    final chinese = _chinese;
    final hints = [
      if (control)
        (GestureIcons.iconMobileTouch, 'One-Finger Tap',
            android ? 'Screen touch' : 'Left Mouse'),
      if (control && !android) ...[
        (GestureIcons.iconGestureFdoubleTap, chinese ? '单指双击' : 'Double tap',
            chinese ? '左键双击' : 'Double left-click'),
        if (!touch) ...[
          if (model.virtualMouseMode.showVirtualMouse)
            (GestureIcons.iconGestureFDrag,
                chinese ? '按住虚拟左键，另一指滑动' : 'Hold the virtual left button and slide another finger',
                'Mouse Drag'),
          (GestureIcons.iconGestureFSwipeRight, 'One-Finger Move', 'Mouse pointer'),
          (GestureIcons.iconGestureFTap_, 'Two-Finger Tap', 'Right Mouse'),
        ],
        (GestureIcons.iconGesturePressHold, 'One-Long Tap', 'Right Mouse'),
        (GestureIcons.iconGestureFSwipeRight,
            touch ? 'One-Finger Move' : 'Double Tap & Move', 'Mouse Drag'),
        (GestureIcons.iconGestureFThreeFingers, 'Three-Finger vertically', 'Mouse Wheel'),
      ],
      if (!gFFI.canvasModel.locked) ...[
        (GestureIcons.iconGestureFDrag, 'Two-Finger Move', 'Canvas Move'),
        (GestureIcons.iconGesturePinch, 'Pinch to Zoom', 'Canvas Zoom'),
      ],
    ];
    return LayoutBuilder(builder: (context, constraints) {
      final cellWidth = math.max(88.0, MediaQuery.textScalerOf(context).scale(12) * 7);
      final columns = hints.length == 2 || constraints.maxWidth < 3 * cellWidth
          ? 2
          : hints.length % 4 == 0 && constraints.maxWidth >= 4 * cellWidth
              ? 4
              : 3;
      return Wrap(
        runSpacing: 12,
        children: [
          for (final (icon, from, to) in hints)
            Semantics(
              container: true,
              child: GestureInfo(constraints.maxWidth / columns,
                  icon, translate(from), translate(to)),
            ),
        ],
      );
    });
  }

  List<Widget> _content() {
    final pi = model.pi;
    final audio = model.permissions['audio'] != false;
    final reviewPrivacy = PrivacyModeState.find(id).isEmpty;
    const gap = SizedBox(height: 12);
    switch (panel) {
      case root:
        final requested = audio && !option('disable-audio');
        final soundOn = requested && _rendered && _outputAvailable == true;
        final viewRestriction = _viewOnlyRestriction;
        final showSwitch = quickDisplay && displayAllowed;
        final restriction = showSwitch ? _switchRestriction : null;
        return [
          if (reviewPrivacy || widget.watching)
            InkWell(
                onTap: reviewPrivacy ? () => open('Security') : null,
                child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 15, 12),
                    child: Row(children: [
                      SessionMenuIcon(reviewPrivacy ? Icons.shield_outlined : Icons.visibility_outlined,
                          size: 16, color: _secondary),
                      const SizedBox(width: 4),
                      Expanded(child: Text(translate(reviewPrivacy
                          ? 'Review privacy settings' : 'Session is view only'),
                          style: TextStyle(fontSize: 12, color: reviewPrivacy ? _warning : _secondary))),
                      if (reviewPrivacy && widget.watching)
                        Text(translate('View only'), style: const TextStyle(fontSize: 12, color: _secondary)),
                    ]))),
          SizedBox(
              height: 84,
              child: LayoutBuilder(builder: (context, constraints) {
                final quickWidth = (constraints.maxWidth - 30 + _quickGap) / 4 - _quickGap;
                return ListView(
                scrollDirection: Axis.horizontal,
                // The final tile already includes the gap between actions.
                padding: const EdgeInsetsDirectional.only(
                    start: 15, end: 15 - _quickGap),
                children: [
                _quick('Exit remote control', Icons.exit_to_app_rounded,
                    remote._requestDisconnect, width: quickWidth),
                _quick('Rotate screen', Icons.screen_rotation_outlined,
                    () async {
                  final landscape = MediaQuery.orientationOf(context) ==
                      Orientation.landscape;
                  _initialLandscape ??= landscape;
                  await _setOrientation(!landscape);
                }, active: _initialLandscape != null &&
                    (MediaQuery.orientationOf(context) == Orientation.landscape) != _initialLandscape,
                    width: quickWidth),
                _quick('Sound',
                    requested ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                    audio
                        ? () {
                            if (model.permissions['audio'] != false) {
                              _rendered = false;
                              toggle('disable-audio');
                            }
                          }
                        : null,
                    disabledMessage: audio ? null : permissionOff('Enable audio'),
                    active: soundOn, width: quickWidth),
                _quick('View only', Icons.visibility_outlined,
                    viewRestriction == null
                        ? () {
                            if (_viewOnlyRestriction == null) {
                              toggle(kOptionToggleViewOnly);
                            }
                          }
                        : null,
                    disabledMessage: viewRestriction,
                    active: widget.watching, width: quickWidth),
                if (showSwitch)
                  _quick('Quickly switch screens', Icons.switch_video_outlined,
                      restriction == null ? _switchDisplay : null,
                      width: quickWidth,
                      disabledMessage: pi.displays.length == 1
                          ? '${translate("Display screen")} × 1 · ${translate("Not available")}'
                          : restriction == null ? null : translate(restriction)),
                // Restore when iOS implements picture in picture.
                if (isAndroid)
                  _quick('Mini window', Icons.picture_in_picture_alt,
                    _miniAvailable ? _enterMiniWindow : null,
                    disabledMessage: isAndroid ? translate('Not available') : null,
                    width: quickWidth),
                // Restore when mobile fullscreen switching is implemented.
                // _quick('Full-screen window', Icons.open_in_full, null),
              ]);
              })),
          for (final item in [
            if (!audio)
              Text(permissionOff('Enable audio'),
                  style: const TextStyle(fontSize: 12, color: _secondary)),
            if (requested && !soundOn)
              Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(_outputAvailable == false
                      ? (_chinese ? '手机无可用声音输出，请检查媒体音量和耳机。'
                          : 'Check media volume and audio output on this phone.')
                      : (_chinese ? '声音已请求，尚未检测到播放。请检查远端播放和录屏权限。'
                          : 'Waiting for audio. Check remote playback and capture permission.'),
                      style: const TextStyle(fontSize: 12, color: _secondary))),
            if (isAndroid) _recordingAction(),
            Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Text(translate(root),
                    style: const TextStyle(color: Colors.white54, fontSize: 13))),
            // Restore when key mapping is wired.
            // card([
            //   unavailable('Enable key mapping', Icons.font_download_outlined,
            //       asSwitch: true, showReason: true)
            // ]),
            if (inputAllowed) _mouseOptions(),
            card([
              if (displayAllowed) link('Picture quality', Icons.photo_outlined),
              if (displayAllowed) link('Screen', Icons.crop_landscape_outlined),
              link('Peripherals', Icons.usb_rounded),
              row('Security', Icons.shield_outlined,
                  tint: reviewPrivacy ? _warning : null,
                  tap: () => open('Security')),
              link('Tools', Icons.view_in_ar_outlined),
              link('More', Icons.widgets_outlined),
            ]),
            card(
                [link('System shortcuts', isMac ? Icons.apple : Icons.computer)]),
          ])
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 15),
                child: item),
        ];
      case 'Picture quality':
        final custom = quality == kRemoteImageQualityCustom;
        const presets = [
          kRemoteImageQualityLow,
          kRemoteImageQualityBalanced,
          kRemoteImageQualityBest,
          kRemoteImageQualityCustom,
        ];
        const presetNames = [
          'Optimize reaction time',
          'Balanced',
          'Good image quality',
          'Custom',
        ];
        final preset = presets.indexOf(quality ?? '');
        final relay = mobileRelayState(gFFI);
        return [
          mobileFrameRates(fps, fpsRestriction, _setFps),
          gap,
          segments(
              ['Quality presets', /* 'Custom bitrate' when writable */],
              preset < 0 || custom ? -1 : 0,
              (_) {
                if (custom) _setQuality(kRemoteImageQualityBalanced);
              },
              captions: [
                preset == 0 || preset == 2 ? translate(presetNames[preset]) : '',
                // Restore when custom bitrate is writable.
                // translate('Not available in this version'),
              ],
              disabled: quality == null ? {0} : {}),
          segments(
              ['Auto', /* 'High definition', 'Ultra HD', 'Original quality' when fixed rates work */],
              quality == kRemoteImageQualityBalanced ? 0 : -1,
              (_) => _setQuality(kRemoteImageQualityBalanced),
              disabled: quality == null ? {0} : {},
              captions: const ['--', /* '8M', '14M', '30M' */]),
          const SizedBox(height: 6),
          _trafficEstimate(),
          gap,
          card([
            row('Use a secure relay', Icons.swap_horiz,
                enabled: relay == MobileRelayState.encryptedRelay,
                detail: switch (relay) {
                  MobileRelayState.direct => 'Requires reconnection',
                  MobileRelayState.address =>
                    '${translate("Direct Connection")} · '
                    '${translate("Relay Connection")} (${translate("Unsupported")})',
                  MobileRelayState.encryptedRelay =>
                    'Relayed and encrypted connection',
                  MobileRelayState.unencryptedRelay =>
                    'Relayed and unencrypted connection',
                  MobileRelayState.unavailable => 'Not available',
                },
                change: relay != MobileRelayState.direct
                    ? null
                    : (_) async {
                        if (await requestMobileRelay(gFFI) && mounted) {
                          open(null);
                        }
                      })
          ]),
          gap,
          Text(translate('Adaptive stream'),
              style: const TextStyle(color: Colors.white60, fontSize: 13)),
          const SizedBox(height: 5),
          segments(presetNames, preset, (i) async {
            final selected = presets[i];
            await _setQuality(selected);
            if (mounted &&
                panel == 'Picture quality' &&
                selected == kRemoteImageQualityCustom &&
                quality == selected) {
              open('Custom Image Quality');
            }
          },
              captions: custom ? ['', '', '', '${customQuality.round()}%'] : null,
              disabled: quality == null ? {0, 1, 2, 3} : {}),
          gap,
          card([link('Advanced settings', Icons.tune)]),
        ];
      case 'Custom Image Quality':
        if (quality == null) {
          return [const Center(child: CircularProgressIndicator())];
        }
        return [
          card([
            Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                child: SessionQualityControls(
                    initialQuality: customQuality,
                    initialFps: fps.toDouble(),
                    allowMoreQuality: extendedQuality,
                    allowFps: fpsAllowed,
                    onQualityChanged: (value) =>
                        _setQuality(kRemoteImageQualityCustom, value),
                    onFpsChanged: _setFps))
          ]),
        ];
      case 'Advanced settings':
        if (scales == null) {
          return [const Center(child: CircularProgressIndicator())];
        }
        return [
          card([
            for (final item in scales!)
              _choice(
                  '',
                  scale == item.value,
                  item.onChanged == null
                      ? null
                      : () {
                          item.onChanged!(item.value);
                          setState(() => scale = item.value);
                        },
                  label: item.child),
            if (scale == kRemoteViewStyleCustom)
              SliderTheme(
                  data: const SliderThemeData(
                      activeTrackColor: _blue,
                      inactiveTrackColor: Colors.white24,
                      thumbColor: Colors.white),
                  child: MobileCustomScaleControls(ffi: gFFI)),
            row('Lock canvas', Icons.lock_outline,
                enabled: gFFI.canvasModel.locked,
                change: (value) =>
                    setState(() => gFFI.canvasModel.setLocked(value))),
          ]),
          if (!remote._watching && codecs.isNotEmpty) ...[
            Text(translate('Codec'),
                style: const TextStyle(color: Colors.white60, fontSize: 13)),
            const SizedBox(height: 5),
            card([
              for (final item in codecs)
                _choice(
                    '',
                    codec == item.value,
                    item.onChanged == null
                        ? null
                        : () {
                            item.onChanged!(item.value);
                            setState(() => codec = item.value);
                          },
                    label: item.value == 'auto'
                        ? _withVideoCodec((format) => Text(format == null
                            ? translate('Auto')
                            : '${translate("Auto")} ($format)'))
                        : item.child),
            ]),
          ] else
            card([
              _withVideoCodec((format) => row('Codec', Icons.memory,
                  value: format,
                  reason: format == null || format.isEmpty
                      ? 'Waiting'
                      : remote._watching
                          ? 'Session is view only'
                          : _chinese ? '暂无其他可选编码' : 'No other codec available'))
            ]),
          card([
            for (final item in advancedOptions.keys) _advancedToggle(item),
            if (!remote._watching) _withVideoCodec(_trueColor),
          ]),
        ];
      case 'Screen':
        final screen = pi.tryGetDisplayIfNotAllDisplay();
        final current = screen == null ? null : sessionDisplayResolution(screen);
        final reason = resolutionReason;
        final restriction = _switchRestriction;
        final virtualDisplay = getVirtualDisplayMenu(gFFI, id);
        final virtualReason = controlReason ??
            (gFFI.closed
                ? 'Disconnected'
                : PrivacyModeState.find(id).isNotEmpty
                    ? 'Privacy mode'
                    : null);
        return [
          Text(translate('Display management'),
              style: TextStyle(color: Colors.white60)),
          gap,
          card([
            if (pi.displays.isEmpty)
              unavailable('Display screen', Icons.crop_landscape_outlined,
                  reason: 'No displays'),
            for (int i = 0; i < pi.displays.length; i++)
              _choice(
                  '',
                  pi.currentDisplay == i,
                  restriction == null && i != pi.currentDisplay
                      ? () => _switchDisplay(i)
                      : null,
                  label: Text(sessionMonitorLabel(pi, i)),
                  reason: i == pi.currentDisplay ? null : restriction),
            if (screen != null && screen.name.isNotEmpty &&
                pi.platformAdditions['miaodesk_virtual_display'] == screen.name &&
                reason == null)
              row('', Icons.screen_rotation_outlined,
                  label: Text(_chinese ? '跟随手机旋转' : 'Follow phone rotation'),
                  enabled: _followPhone, change: (v) {
                setState(() => _followPhone = v);
                _lastPortrait = null;
                _queueRotation();
              }),
            if (current != null)
              row('Resolution', null,
                  value: '${current.$1} × ${current.$2}',
                  reason: reason,
                  tap: reason == null ? () => open('Resolution') : null),
          ]),
          if (virtualDisplay != null)
            card([
              row('Virtual display', Icons.desktop_windows_outlined,
                  reason: virtualReason,
                  tap: virtualReason == null
                      ? () {
                          if (!control || !canManageVirtualDisplays(gFFI) ||
                              PrivacyModeState.find(id).isNotEmpty) return;
                          open(null);
                          virtualDisplay.onPressed?.call();
                        }
                      : null)
            ]),
          card([
            row('Quickly switch screens', Icons.switch_video_outlined,
                detail: 'Show a shortcut in Operations to switch to the next screen.',
                enabled: quickDisplay, change: (v) {
              setState(() => quickDisplay = v);
              bind.mainSetLocalOption(
                  key: 'ios-quick-display', value: v ? 'Y' : 'N');
            })
          ]),
        ];
      case 'Resolution':
        final screen = pi.tryGetDisplayIfNotAllDisplay();
        final resolutions = pi.currentResolutions;
        final reason = resolutionReason;
        if (screen == null || resolutions == null || reason != null) {
          return [
            card([unavailable('Resolution', null, reason: reason)])
          ];
        }
        final display = pi.currentDisplay;
        final current = sessionDisplayResolution(screen);
        final sizes = {
          current,
          for (final r in resolutions) (r.width, r.height)
        };
        return [
          card([
            for (final size in sizes)
              _choice('${size.$1} × ${size.$2}', size == current, () {
                open('Screen');
                if (size == current ||
                    pi.currentDisplay != display ||
                    pi.currentResolutions != resolutions ||
                    resolutionReason != null) return;
                _rotationTimer?.cancel();
                final view = View.of(context).physicalSize;
                _lastPortrait = view.height > view.width;
                _requestSize(size);
              }),
          ])
        ];
      case 'Peripherals':
        final reason = inputAllowed ? controlReason : 'Not available';
        return [
          StreamBuilder<dynamic>(
              stream: _peripherals,
              builder: (context, snapshot) {
                String status(String key) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return '…';
                  }
                  final data = snapshot.data;
                  final present = data is Map ? data[key] : null;
                  if (present is! bool) return translate('Not available');
                  if (present) return translate('Connected');
                  return _chinese ? '无' : 'None';
                }

                return card([
                  row('Keyboard', Icons.keyboard_outlined,
                      value: status('keyboard'),
                      reason: reason,
                      tap: reason == null ? () => open('Keyboard') : null),
                  row('Mouse', Icons.mouse_outlined,
                      value: status('mouse'),
                      reason: reason,
                      tap: reason == null ? () => open('Mouse') : null)
                ]);
              }),
          // Restore when microphone redirection and its shortcut are wired.
          // card([
          //   unavailable('Microphone', Icons.mic_none,
          //       asSwitch: true, showReason: true,
          //       explanation: _chinese
          //           ? '将手机麦克风用作远端输入设备'
          //           : 'Use this microphone for remote input'),
          //   unavailable('Show in the quick actions row', null,
          //       asSwitch: true, showReason: true)
          // ]),
        ];
      case 'Keyboard':
      case 'Mouse':
        final reason = inputAllowed ? controlReason : 'Not available';
        final keyboardPage = panel == 'Keyboard';
        if (reason != null) {
          return [
            card([
              unavailable(panel!,
                  keyboardPage ? Icons.keyboard_outlined : Icons.mouse_outlined,
                  reason: reason)
            ])
          ];
        }
        final inputs = toolbarKeyboardToggles(gFFI).where((item) =>
            (item.actionId == kShortcutActionToggleSwapCtrlCmd) == keyboardPage);
        return [
          if (keyboardPage)
            card([
              row('Input method', Icons.text_fields,
                  tap: () => _requestKeyboard(inputMethod: true)),
              row('Computer keyboard', Icons.keyboard_outlined,
                  tap: _requestKeyboard),
            ])
          else
            _mouseOptions(guide: true),
          if (inputs.isNotEmpty)
            card([
              for (final item in inputs)
                row('', null,
                    label: item.child,
                    enabled: item.value,
                    change: item.onChanged == null
                        ? null
                        : (value) {
                            if (!control || !inputAllowed) return;
                            item.onChanged!(value);
                            setState(() {});
                          })
            ])
        ];
      case 'Security':
        final unlockReason = _unlockReason ??
            (_autoLogin == null ? 'Waiting' : null);
        final locked = option('lock-after-session-end');
        final lockReason = controlReason ??
            (model.isPeerAndroid ? 'Unsupported on this device' : null);
        final clipReason = controlReason ??
            (model.permissions['clipboard'] == false
                ? permissionOff('Enable clipboard')
                : null);
        final syncClipboard = clipReason == null && !option('disable-clipboard');
        return [
          card([
            row('Unlock remote device automatically', Icons.lock_open_outlined,
                detail: _chinese
                    ? '使用已保存的系统密码登录，需开启远程结束后锁屏。'
                    : translate('Auto Login'),
                reason: unlockReason,
                enabled: unlockReason == null && _autoLogin == true,
                tap: unlockReason == null ? _editAutoLogin : null,
                change: unlockReason == null ? _changeAutoLogin : null),
            // Restore when biometrics protect the saved login.
            // unavailable(
            //     isAndroid ? 'Authentication Required' : 'Face ID verification',
            //     isAndroid ? Icons.fingerprint : Icons.face,
            //     asSwitch: true, showReason: true,
            //     explanation: _chinese ? '验证身份，保护登录密码' : null)
          ]),
          if (unlockReason == null && _chinese)
            const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('轻点「自动解锁被控端」可修改密码。关闭开关会保留密码。',
                    style: TextStyle(fontSize: 12, color: Colors.white60))),
          card([
            row('Lock remote device when session ends', Icons.lock_person_outlined,
                reason: lockReason,
                enabled: lockReason == null && locked,
                change: lockReason == null
                    ? (_) => toggle('lock-after-session-end')
                    : null)
          ], highlight: lockReason == null && !locked),
          // Restore when remote mute and restoration are supported.
          // card([
          //   unavailable('Mute the remote device', Icons.volume_off_outlined,
          //       asSwitch: true, showReason: true),
          //   unavailable('Restore remote audio when session ends', null,
          //       asSwitch: true, showReason: true)
          // ]),
          card([
            row('Remote privacy mode', Icons.screen_lock_landscape_outlined,
                value: translate(PrivacyModeState.find(id).isNotEmpty
                    ? 'Enabled'
                    : _privacyRestriction ?? 'Not enabled'),
                tap: () => open('Remote privacy mode'))
          ], highlight: reviewPrivacy && _privacyRestriction == null),
          card([
            row('Sync clipboard', Icons.copy,
                detail: 'Copy and paste text between this device and the remote device.',
                reason: clipReason,
                enabled: syncClipboard,
                change: clipReason == null
                    ? (_) => toggle('disable-clipboard')
                    : null),
            if (isIOS && syncClipboard && !gFFI.closed)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 13),
                child: SizedBox(
                  height: 52,
                  child: UiKitView(
                    viewType: 'me.aluvien.miaodesk/session-paste',
                    creationParamsCodec: const StandardMessageCodec(),
                    creationParams: {
                      'session': sid.toString(),
                      'direction': '${translate("This device")} → ${translate("Remote")}',
                      'paste': translate('Paste'),
                      'queued': _chinese ? '已提交到远端剪贴板' : 'Clipboard text queued',
                      'failed': '${translate("Paste")} · ${translate("Failed")}',
                    },
                  ),
                ),
              ),
          ]),
        ];
      case 'Remote privacy mode':
        final state = PrivacyModeState.find(id);
        final covered = state.value == macScreenKey;
        final shared = pi.platformAdditions[kSharedScreen] == true;
        final saved = remote._screen;
        final screenReason = remote._screenReason;
        final canStop = state.isNotEmpty && !widget.watching && !model.viewOnly;
        // Keep the peer's modes in place while control is read-only.
        final items = pi.features.privacyMode
            ? toolbarPrivacyMode(state, context, id, gFFI)
            : <TToggleMenu>[];
        final active = items.where((e) => e.value).firstOrNull;
        final stop = canStop ? active?.onChanged : null;
        final privacyReason = _privacyRestriction ?? 'Unsupported on this device';
        return [
          card([
            _choice('Not enabled', state.isEmpty,
                isIOS && (covered || (state.isEmpty && saved.enabled))
                    ? () => remote._saveScreen(PrivacyScreen(saved.image))
                    : stop == null ? null : () {
                  if (state.isNotEmpty && !widget.watching && !model.viewOnly) {
                    stop(false);
                  }
                },
                reason: !covered && state.isNotEmpty && stop == null ? privacyReason : null)
          ]),
          if (isIOS && shared && screenReason == null)
            card([
              _choice('Privacy screen', covered, state.isNotEmpty ? null :
                  () => remote._saveScreen(PrivacyScreen(saved.image, enabled: true)),
                  label: Text(_chinese ? '防窥屏保（允许协作）' : 'Privacy screen (shared)'))
            ]),
          if (covered && shared)
            card([_choice('Privacy mode', false, null,
                label: Text(_chinese ? '独占模式（断开其他人）' : 'Exclusive (disconnect others)'),
                reason: 'Not available')])
          else if (covered)
            card([_choice('Privacy mode', false, null, reason: 'Not available')])
          else if (state.isNotEmpty && active == null)
            card([_choice('Privacy mode', true, null, reason: privacyReason)])
          else if (items.isNotEmpty)
            card([
              for (final entry in items)
                _choice('Privacy mode', entry.value,
                    entry.value || entry.onChanged == null || !control || saved.enabled
                        ? null
                        : () {
                            if (control && model.permissions['privacy_mode'] != false) {
                              entry.onChanged!(true);
                            }
                          },
                    reason: entry.value && canStop ? null : controlReason,
                    label: entry.child),
            ])
          else if (state.isEmpty)
            card([unavailable('Privacy mode', Icons.radio_button_off,
                reason: privacyReason)]),
          // Restore when Android supports applying a screen instead of preview only.
          if (isIOS)
            card([
              if (!shared && screenReason == null)
                _choice('Privacy screen', covered, state.isNotEmpty ? null :
                    () => remote._saveScreen(PrivacyScreen(saved.image, enabled: true)),
                    label: Text(_chinese ? '旧版屏保（独占）' : 'Legacy screen (exclusive)'))
              else if (screenReason != null)
                unavailable('Privacy screen', Icons.radio_button_off,
                    reason: isIOS ? screenReason : null, showReason: true),
              if (isIOS && saved.enabled && !covered)
                row('Privacy screen', null, arrow: false,
                    value: _chinese ? '未确认保护 · 点不启用可取消自动开启' : 'Unconfirmed · choose Off to cancel auto-start'),
              row('Set privacy screen', null, tap: _privacyEditor,
                  detail: isIOS && state.isNotEmpty
                      ? (_chinese ? '请先关闭当前防窥模式再更换图片。' : 'Turn off the current mode before changing the image.')
                      : null)
            ]),
        ];
      case 'Tools':
        final reason = widget.watching || model.viewOnly
            ? 'Session is view only'
            : model.permissions['file'] == false
                ? 'No permission of file transfer'
                : null;
        return [
          card([
            row('File transfer', Icons.drive_file_move_outline,
                reason: reason,
                tap: reason == null ? remote._openFileTransfer : null)
          ]),
          // Restore when iOS implements picture in picture.
          if (isAndroid)
            card([
              if (_miniAvailable)
                row('Mini window', Icons.picture_in_picture_alt, tap: _enterMiniWindow)
              else
                unavailable('Mini window', Icons.picture_in_picture_alt,
                    reason: isAndroid ? 'Not available' : null, showReason: true)
            ])
        ];
      case 'Device information':
        return [
          DeviceInformation(device: _sessionDevice,
              sessionName: model.pi.hostname, sessionPlatform: model.pi.platform),
        ];
      case 'More':
        return [
          card([
            row('Device information', Icons.info_outline_rounded,
                label: Text(_chinese ? '设备信息' : 'Device information'),
                tap: () => open('Device information')),
            AnimatedBuilder(
                animation: gFFI.qualityMonitorModel,
                builder: (_, __) => row('Network status', Icons.language,
                    value: sessionDelay(gFFI.qualityMonitorModel.data.delay),
                    tap: () => open('Network status')))
          ]),
          card([
            row('Auto-hide toolbar', Icons.visibility_off_outlined,
                value: translate(autoHide ? '5 s' : 'Never hide'),
                tap: () => open('Auto-hide toolbar'))
          ]),
          // Restore when smart mouse mode can be applied.
          // card([
          //   unavailable('Smart mouse', Icons.mouse_rounded,
          //       asSwitch: true, showReason: true,
          //       explanation: _chinese ? '根据使用场景自动调整鼠标操作。' : null)
          // ]),
          if (inputAllowed)
            card([
              row('Control guide', Icons.touch_app_outlined,
                  tap: () => open('Control guide'))
            ]),
          if (isAndroid) _recordingAction(),
          card([
            if (widget.watching)
              unavailable('Text chat', Icons.chat_bubble_outline,
                  reason: 'Session is view only')
            else
              row('Text chat', Icons.chat_bubble_outline,
                  tap: () {
                    open(null);
                    remote.onPressedTextChat(id);
                  }),
            // Restore when iOS voice calls are implemented.
            if (isAndroid)
              if (remote._callInProgress ||
                  bind.mainGetBuildinOption(key: kOptionHideToolbarVoiceCall) != 'Y')
                _voiceCall(),
            if (widget.watching)
              _viewOnlyMoreOptions()
            else
              link('More options', Icons.more_horiz),
          ]),
        ];
      case 'More options':
        if (widget.watching) {
          return [
            card([
              unavailable('More options', null, reason: 'Session is view only')
            ])
          ];
        }
        final mobile = control ? remote._getMobileActionMenus() : <TTextMenu>[];
        final actions = toolbarControls(context, id, gFFI).where((item) =>
            !item.divider &&
            !const {
              kShortcutActionInsertLock,
              kShortcutActionSendCtrlAltDel,
              kShortcutActionRestartRemote,
            }.contains(item.actionId));
        Widget action(TTextMenu item) {
          if (item.actionId == kShortcutActionToggleRecording) {
            return _recordingAction(menu: item);
          }
          // The old edit icon pops a Navigator menu before opening its dialog.
          // This sheet belongs to the session route, so keep that route open.
          return row('', null,
              label: item.trailingIcon == null
                  ? item.child
                  : Row(children: [
                      Expanded(child: item.child),
                      IconButton(
                        icon: const Icon(Icons.edit_outlined,
                            color: _ink, size: 18),
                        tooltip: translate('Edit'),
                        onPressed: () {
                          open(null);
                          handleOsPasswordEditIcon(sid, gFFI.dialogManager);
                        },
                      )
                    ]),
              arrow: false,
              tap: item.onPressed == null
                  ? null
                  : () {
                      open(null);
                      item.onPressed!();
                    });
        }
        return [
          if (mobile.isNotEmpty) card(mobile.map(action).toList()),
          card(actions.map(action).toList()),
        ];
      case 'Auto-hide toolbar':
        return [
          card([
            for (final hide in [false, true])
              _choice(hide ? '5 s' : 'Never hide', hide == autoHide, () {
                if (hide != autoHide) {
                  autoHide = hide;
                  bind.mainSetLocalOption(
                      key: 'ios-auto-hide-bar', value: hide ? 'Y' : 'N');
                }
                open('More');
              })
          ])
        ];
      case 'Network status':
        return [
          AnimatedBuilder(
              animation: gFFI.qualityMonitorModel,
              builder: (_, __) {
                final d = gFFI.qualityMonitorModel.data;
                return card([
                  if (model.secure != null && model.direct != null)
                    row('', Icons.lan_outlined,
                        label: Text(getConnectionText(model.secure!,
                            model.direct!, model.cachedPeerData.streamType))),
                  row('Delay', Icons.schedule, value: sessionDelay(d.delay)),
                  row('Speed', Icons.speed, value: d.speed ?? '—'),
                  row('FPS', Icons.movie_outlined, value: d.fps ?? '—'),
                  row('Codec', Icons.memory, value: d.codecFormat ?? '—')
                ]);
              })
        ];
      case 'Control guide':
        return [
          if (control && inputAllowed)
            _mouseOptions(guide: true)
          else if (!control)
            card([
              row('', Icons.touch_app_outlined,
                  label: Text(
                      '${translate("Screen touch")} · ${translate("Mouse pointer")}'),
                  reason: controlReason),
            ]),
          if (gFFI.canvasModel.locked)
            card([
              row('', Icons.lock_outline,
                  label: Text(
                      '${translate("Two-Finger Move")} · ${translate("Pinch to Zoom")}'),
                  reason: displayAllowed
                      ? '${translate("Picture quality")} → ${translate("Advanced settings")} → '
                          '${translate("Lock canvas")} → ${translate("Off")}'
                      : 'Lock canvas'),
            ]),
          if (control || !gFFI.canvasModel.locked) _gestureHints(),
        ];
      case 'System shortcuts':
        final entries =
            widget.watching ? <TTextMenu>[] : toolbarControls(context, id, gFFI);
        VoidCallback? action(String key) =>
            entries.where((e) => e.actionId == key).firstOrNull?.onPressed;
        final lock = action(kShortcutActionInsertLock);
        final restart = action(kShortcutActionRestartRemote);
        final sas = action(kShortcutActionSendCtrlAltDel);
        final disabled = controlReason ?? 'Unsupported on this device';
        return [
          card([
            if (isWindowsPeer || model.isPeerLinux || pi.sasEnabled)
              row('Insert Ctrl + Alt + Del', Icons.keyboard_outlined,
                  tap: sas, reason: sas == null ? disabled : null, arrow: false),
            row('Lock desktop', Icons.lock_outline,
                tap: lock == null
                    ? null
                    : () async {
                        final ok = await confirmMobileSessionAction(
                            gFFI, 'Insert Lock', 'Lock desktop');
                        if (ok && mounted && control) lock();
                      },
                reason: lock == null ? disabled : null,
                arrow: false),
            row('Restart computer', Icons.restart_alt,
                tap: restart,
                reason: restart != null
                    ? null
                    : widget.watching
                        ? 'Session is view only'
                        : (model.permissions['restart'] == false
                            ? permissionOff('Enable remote restart')
                            : 'Unsupported on this device'),
                arrow: false),
            // Restore when the peer supports a shutdown request.
            // unavailable('Shut down', Icons.power_settings_new, showReason: true),
          ])
        ];
      default:
        return [];
    }
  }

  void _privacyEditor() {
    if (isIOS && PrivacyModeState.find(id).isNotEmpty) {
      showToast(_chinese ? '请先选择「不启用」再更换图片。' : 'Turn off privacy mode first.');
      return;
    }
    Navigator.of(context).push(MaterialPageRoute<void>(
        fullscreenDialog: true, builder: (_) => PrivacyScreenEditor(
          initialImage: remote._screen.image,
          onUse: !isIOS || remote._screenReason != null
              ? null : (image) => remote._saveScreen(PrivacyScreen(image, enabled: true)),
        )));
  }

  Widget _keyboard(bool visible, double height) {
    final view = View.of(context);
    final bottomInset = isAndroid
        ? math.max(view.viewPadding.bottom, view.systemGestureInsets.bottom) /
            view.devicePixelRatio
        : MediaQuery.viewPaddingOf(context).bottom;
    const keys = {
      '←': 'VK_LEFT',
      '→': 'VK_RIGHT',
      '↑': 'VK_UP',
      '↓': 'VK_DOWN',
      '⌫': 'VK_BACK',
      'Space': 'VK_SPACE',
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
      ['Home', 'End', 'PgUp', 'PgDn', 'Tab', '`'],
      ['←', '↑', '↓', '→'],
      ['Space', 'Enter', '⌫'],
    ];
    Widget key(String name, {bool modifier = false, bool navigation = false}) {
      final active = modifier && modifiers.contains(name);
      final symbol = sessionShiftSymbols[name];
      final showPair = symbol != null && int.tryParse(name) == null;
      var label = name;
      if (symbol != null && modifiers.contains('Shift')) {
        label = symbol;
      } else if (name == '-' || name == '=') {
        label = name == '-' ? '-\n_' : '+\n=';
      } else if (showPair) {
        label = name == '[' || name == ']' || name == ';'
            ? '$name  $symbol'
            : '$symbol  $name';
      } else if (modifier && !isMac) {
        label = switch (name) {
          'Control' => 'Ctrl',
          'Option' => 'Alt',
          '⌘' => isWindowsPeer ? 'Win' : 'Meta',
          _ => name,
        };
      }
      final button = Padding(
              padding: const EdgeInsets.all(2),
              child: Material(
                  borderRadius: BorderRadius.circular(5),
                  color: active ? _blue : _keyColor,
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
                                  child: name == '⌫'
                                      ? Icon(
                                          navigation
                                              ? Icons.backspace_outlined
                                              : Icons.keyboard_backspace_rounded,
                                          size: 20,
                                          color: _ink,
                                          semanticLabel: MaterialLocalizations.of(
                                                  context)
                                              .deleteButtonTooltip)
                                      : Text(label,
                                          semanticsLabel: switch (label) {
                                            '⌘' => 'Command',
                                            'Ctrl' => 'Control',
                                            'Win' => 'Windows',
                                            _ => null,
                                          },
                                          textAlign: TextAlign.center,
                                          textDirection: TextDirection.ltr,
                                          style: TextStyle(
                                              height: label.contains('\n') ? .9 : null,
                                              fontSize: showPair ? 14 : 17,
                                              color: _ink))))))));
      return Expanded(
          flex: name == 'Space' || name == 'Enter' ? 3 : 2,
          child: modifier
              ? Semantics(button: true, selected: active, child: button)
              : button);
    }

    Widget pageButton(int page) {
      final selected = secondary == (page == 1);
      return Semantics(
        button: true,
        selected: selected,
        label: MaterialLocalizations.of(context)
            .tabLabel(tabIndex: page + 1, tabCount: 2),
        child: InkWell(
          onTap: () => _keyboardPages.animateToPage(page,
              duration: const Duration(milliseconds: 180), curve: Curves.easeOut),
          child: SizedBox(
            width: 44,
            child: Align(
              alignment: page == 0 ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: 22,
                height: 4,
                margin: const EdgeInsets.symmetric(horizontal: 5),
                decoration: BoxDecoration(
                    color: selected ? Colors.white : Colors.white30,
                    borderRadius: BorderRadius.circular(2)),
              ),
            ),
          ),
        ),
      );
    }

    final wide = visible &&
        MediaQuery.orientationOf(context) == Orientation.landscape &&
        MediaQuery.sizeOf(context).width -
                MediaQuery.viewPaddingOf(context).horizontal >=
            580;
    Widget modifierKeys() => Row(children: [
          Expanded(
              flex: 4,
              child: Semantics(
                  checked: combination,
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
                                    : Icons.check_box_outline_blank,
                                size: 17),
                            const SizedBox(width: 5),
                            Text(translate('Combination keys'),
                                style: TextStyle(fontSize: wide ? 14 : 17))
                          ]))))),
          for (final name in ['Control', 'Shift', 'Option', '⌘'])
            key(name, modifier: true),
        ]);

    Widget tab(String title, bool selected, VoidCallback action) => Expanded(
        child: Semantics(
            selected: selected,
            child: InkWell(
                onTap: selected ? null : action,
                child: Center(
                    child: DecoratedBox(
                        decoration: BoxDecoration(
                            border: Border(
                                bottom: BorderSide(
                                    color: selected
                                        ? _blue
                                        : Colors.transparent))),
                        child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(translate(title),
                                    style: TextStyle(
                                        color: selected ? _blue : _ink,
                                        fontSize: wide ? 14 : 16)))))))));
    final tabs = Row(children: [
      tab('Input method', !visible, () {
        setState(modifiers.clear);
        _requestKeyboard(inputMethod: true);
      }),
      tab('Computer keyboard', visible, () {
        remote._dismissIosKeyboard();
        setState(() => keyboard = true);
      }),
    ]);
    final close = IconButton(
        tooltip: translate('Close'),
        onPressed: () {
          remote._dismissIosKeyboard();
          open(null);
        },
        icon: const Icon(Icons.cancel, size: 23));
    return ColoredBox(
        color: Colors.black,
        child: SizedBox(
            height: visible ? height : 44,
            child: Column(children: [
              ColoredBox(
                  color: _keyColor,
                  child: SizedBox(
                      height: 44,
                      child: wide
                          ? Row(children: [
                              Expanded(flex: 3, child: tabs),
                              Expanded(
                                  flex: 7,
                                  child: ColoredBox(
                                      color: Colors.black,
                                      child: modifierKeys())),
                              close,
                            ])
                          : Stack(
                              alignment: Alignment.centerRight,
                              children: [
                                tabs,
                                if (!visible)
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: IconButton(
                                      tooltip: translate('Keyboard shortcuts'),
                                      isSelected: remote._showInputShortcuts,
                                      onPressed: remote._toggleInputShortcuts,
                                      icon: const Icon(Icons.more_horiz),
                                      selectedIcon: const Icon(
                                          Icons.more_horiz, color: _blue),
                                    ),
                                  ),
                                close,
                              ]))),
              if (visible)
                Expanded(
                    child: Padding(
                        padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                        child: Column(children: [
                          if (wide)
                            const SizedBox.shrink()
                          else
                            Expanded(child: modifierKeys()),
                          Expanded(
                              flex: 5,
                              child: PageView(
                                  controller: _keyboardPages,
                                  onPageChanged: (i) =>
                                      setState(() => secondary = i == 1),
                                  children: [
                                    for (final page in [first, second])
                                      Column(children: [
                                        for (final line in page)
                                          Expanded(
                                              child: Row(children: [
                                            for (final name in line)
                                              key(name, navigation: page == second)
                                          ]))
                                      ])
                                  ])),
                          Container(
                              height: wide
                                  ? 14 + bottomInset
                                  : isAndroid
                                      ? 24 + bottomInset
                                      : math.max(bottomInset, 24),
                              padding: EdgeInsets.only(
                                  bottom: wide || isAndroid ? bottomInset : 0),
                              child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [pageButton(0), pageButton(1)])),
                        ]))),
            ])));
  }
}
