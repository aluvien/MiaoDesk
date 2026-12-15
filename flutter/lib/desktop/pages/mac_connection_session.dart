part of 'server_page.dart';

bool get _separateWindows => isMacOS || isWindows;
Size _closedSize = const Size(300, MacConnectionCard.requestHeight);
Size get cmClosedWindowSize =>
    _separateWindows ? _closedSize : kConnectionManagerWindowSizeClosedChat;

Size get cmOpenWindowSize =>
    _separateWindows && _closedSize != kConnectionManagerWindowSizeClosedChat
        ? const Size(300, 454)
        : kConnectionManagerWindowSizeOpenChat;

void _setClosedSize(Size size) {
  if (size == _closedSize) return;
  _closedSize = size;
  if (!gFFI.chatModel.isShowCMSidePage) windowManager.setSize(size);
}

bool _canCall(Client c) => c.authorized && !c.disconnected &&
    c.type_() == ClientType.remote && !c.fromSwitch;

Size _panelSize(Client client) {
  if (_canCall(client) && (client.incomingVoiceCall || client.inVoiceCall)) {
    return const Size(300, MacConnectionCard.callHeight);
  }
  return Size(300, client.authorized || client.disconnected
      ? MacConnectionCard.connectedHeight
      : MacConnectionCard.requestHeight);
}

bool _compactSession(Client client) =>
    client.type_() == ClientType.remote &&
    (client.disconnected || !client.fromSwitch);

// The transfer log lives in the manager engine. Keep desktop controls in
// independent panels while a file request or transfer owns that engine.
Client? connectionWindowHost(List<Client> clients) {
  Client? file;
  for (final client in clients) {
    if (_compactSession(client)) continue;
    if (!client.isFileTransfer || file != null) return null;
    file = client;
  }
  return file ?? clients.firstOrNull;
}

Client? _windowHost(ServerModel server) =>
    isWindows && server.showElevation && bind.cmCanElevate()
        ? null
        : connectionWindowHost(server.clients);

bool _hideMacSessionWindow() {
  if (!isMacOS) return false;
  final host = _windowHost(gFFI.serverModel);
  if (host == null || !_compactSession(host) || !host.authorized ||
      host.disconnected) return false;
  windowManager.hide();
  return true;
}

void _closeCurrentConnection() {
  final server = gFFI.serverModel;
  final host = _windowHost(server);
  if (host != null) {
    _sessionAction(host, 'end');
    return;
  }
  // Elevation and other specialized controls still use DesktopTab.
  // Closing that window must never disconnect unrelated sessions.
  Client? selected() {
    final state = server.tabController.state.value;
    if (state.selected < 0 || state.selected >= state.tabs.length) return null;
    final key = state.selectedTabInfo.key;
    return server.clients.firstWhereOrNull((c) => c.id.toString() == key);
  }

  final client = selected();
  if (client == null) return;
  checkClickTime(client.id, () {
    if (selected() != client || _windowHost(server) != null) return;
    final panel = _CmControlPanel(client: client);
    if (client.disconnected) {
      panel.handleClose();
    } else {
      panel.handleDisconnect();
    }
  });
}

({String name, String platform}) macConnectionDevice(Client client) {
  final id = client.peerId;
  var alias = bind.mainGetLocalOption(key: 'mac-favorite-alias-$id').trim();
  String host = '', os = '';
  final json = bind.mainGetPeerSync(id: id);
  if (json.isNotEmpty) {
    try {
      final peer = jsonDecode(json);
      final saved = peer['options']?['alias']?.toString().trim() ?? '';
      if (saved.isNotEmpty) alias = saved;
      host = peer['info']?['hostname']?.toString().trim() ?? '';
      os = peer['info']?['platform']?.toString().trim() ?? '';
    } on FormatException {
      debugPrint('CM could not read the saved device name');
    }
  }
  final reported = client.name.trim();
  final raw = reported.isEmpty ? host : reported;
  final friendly = raw.toLowerCase() == 'iphone18,4' ? 'iPhone Air' : raw;
  final name = alias.isNotEmpty
      ? alias
      : friendly.isNotEmpty
          ? friendly
          : id;
  final platform = raw.toLowerCase().startsWith('ipad')
      ? 'iPadOS'
      : os.isNotEmpty
          ? os
          : raw;
  return (name: name, platform: platform);
}

typedef _Permission = ({String label, bool enabled, ValueChanged<bool> set});

Map<String, _Permission> _permissions(Client c) {
  _Permission permission(String label, bool enabled, ValueChanged<bool> set) =>
      (label: translate(label), enabled: enabled, set: set);
  return {
    'keyboard':
        permission('Enable keyboard/mouse', c.keyboard, (v) => c.keyboard = v),
    'clipboard':
        permission('Enable clipboard', c.clipboard, (v) => c.clipboard = v),
    'audio': (
      label: isMacOS && !c.inVoiceCall &&
              (!bind.mainAudioSupportLoopback() ||
                  !bind.mainIsCanScreenRecording(prompt: false))
          ? (translate('Login') == '登录'
              ? '系统声音不可用，请检查 macOS 版本和录屏权限'
              : 'System audio unavailable. Check macOS and screen recording access.')
          : translate('Enable audio'),
      enabled: c.audio,
      set: (v) => c.audio = v,
    ),
    'file': permission('Enable file copy and paste', c.file, (v) => c.file = v),
    'restart':
        permission('Enable remote restart', c.restart, (v) => c.restart = v),
    'recording': permission(
        'Enable recording session', c.recording, (v) => c.recording = v),
    if (bind.mainSupportedPrivacyModeImpls() != '[]')
      'privacy_mode': permission(
          'Enable privacy mode', c.privacyMode, (v) => c.privacyMode = v),
    if (isWindows)
      'block_input': permission(
          'Enable blocking user input', c.blockInput, (v) => c.blockInput = v),
  };
}

bool get _canEdit =>
    bind.mainGetBuildinOption(key: kOptionEnablePermChangeInAcceptWindow) !=
    'N';

void _sessionAction(Client client, String action, {VoidCallback? refresh}) {
  void perform() {
    final server = gFFI.serverModel;
    if (!server.clients.contains(client) ||
        (!_compactSession(client) && !client.isFileTransfer)) return;
    if (action == 'end') {
      if (client.disconnected) {
        _CmControlPanel(client: client).handleClose();
      } else {
        bind.cmCloseConnection(connId: client.id);
      }
    } else if (!client.disconnected) {
      if (action == 'accept') {
        if (!client.authorized && server.approveMode != 'password') {
          server.sendLoginResponse(client, true);
        }
      } else if (action == 'answerCall' || action == 'declineCall') {
        if (_canCall(client) && client.incomingVoiceCall) {
          _CmControlPanel(client: client).handleVoiceCall(action == 'answerCall');
        }
      } else if (action == 'stopCall') {
        if (_canCall(client) && client.inVoiceCall) {
          _CmControlPanel(client: client).closeVoiceCall();
        }
      } else if (action.startsWith('voiceInput:')) {
        if (_canCall(client) && client.inVoiceCall) {
          _selectVoiceInput(client, action.substring('voiceInput:'.length));
        }
      } else if (action == 'chat' && client.authorized) {
        if (client.isFileTransfer) {
          if (_windowHost(server) != client) return;
          server.jumpTo(client.id);
          gFFI.chatModel.toggleCMFilePage();
          return;
        }
        final key = MessageKey(client.peerId, client.id);
        final chat = gFFI.chatModel;
        final switching = chat.isShowCMSidePage && chat.currentKey != key;
        server.jumpTo(client.id);
        if (!switching) chat.toggleCMChatPage(key);
        windowManager.focus();
      } else if (!client.isFileTransfer && _canEdit) {
        final permission = _permissions(client)[action];
        if (permission == null) return;
        final enabled = !permission.enabled;
        bind.cmSwitchPermission(
            connId: client.id, name: action, enabled: enabled);
        permission.set(enabled);
        refresh?.call();
      }
    }
  }
  if (action == 'chat' && client.authorized && !client.disconnected) {
    perform();
  } else {
    checkClickTime(client.id, perform);
  }
}

Future<Map?> _voiceInputs(Client client) async {
  final allowed = Completer<bool>();
  checkClickTime(client.id, () => allowed.complete(true),
      onBlocked: () => allowed.complete(false));
  if (!await allowed.future || !gFFI.serverModel.clients.contains(client) ||
      !_canCall(client) || !client.inVoiceCall) return null;
  return AudioInput.getDevicesInfo(true, true);
}

Future<void> _selectVoiceInput(Client client, String name) async {
  // A panel may outlive the call or a device unplug. Only the manager writes.
  final info = await AudioInput.getDevicesInfo(true, true);
  if (!gFFI.serverModel.clients.contains(client) || !_canCall(client) ||
      !client.inVoiceCall || !(info['devices'] as List).contains(name)) return;
  await AudioInput.setDevice(name, true, true);
}

Widget _voiceInput(Map labels, Future<Map?> Function() inputs,
    ValueChanged<String> action) {
  return MenuAnchor(
    menuChildren: [
      Builder(builder: (_) => FutureBuilder<Map?>(
        future: inputs(),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Padding(padding: EdgeInsets.all(10),
                child: SizedBox.square(dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2)));
          }
          final data = snapshot.data;
          final devices = (data?['devices'] as List?)?.cast<String>() ?? [];
          if (devices.isEmpty) {
            return MenuItemButton(child: Text(labels[data == null
                ? 'Not available' : 'no_audio_input_device_tip']));
          }
          return Column(mainAxisSize: MainAxisSize.min, children: [
            for (final name in devices)
              MenuItemButton(
                onPressed: () => action('voiceInput:$name'),
                leadingIcon: Icon(data?['current'] == name ? Icons.check : null,
                    size: 15),
                child: SizedBox(width: 184,
                    child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis)),
              ),
          ]);
        },
      )),
    ],
    builder: (_, controller, __) => TextButton.icon(
        onPressed: () => controller.isOpen ? controller.close() : controller.open(),
        style: TextButton.styleFrom(
            minimumSize: const Size(0, 27), padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        icon: const Icon(Icons.mic_none, size: 16),
        label: Text(labels['Audio Input'], overflow: TextOverflow.ellipsis,
            maxLines: 1, style: const TextStyle(fontSize: 13))),
  );
}

// A connection can move between Flutter engines when the first window closes.
// Tie its monotonic clock to the client, never to a peer ID shared by sessions.
final _connectionClocks = Expando<Stopwatch>();

Map<String, dynamic> _snapshot(Client client) {
  final device = macConnectionDevice(client);
  return {
    'name': device.name,
    'platform': device.platform,
    'peer': client.peerId,
    'fileTransfer': client.isFileTransfer,
    'height': _panelSize(client).height,
    'incoming': _canCall(client) && client.incomingVoiceCall,
    'inCall': _canCall(client) && client.inVoiceCall,
    'connected': client.authorized || client.disconnected,
    'ended': client.disconnected,
    'elapsedMs': client.authorized && !client.disconnected
        ? (_connectionClocks[client] ??= Stopwatch()..start()).elapsedMilliseconds
        : 0,
    'accept': gFFI.serverModel.approveMode != 'password',
    'edit': _canEdit,
    'permissions': [
      if (!client.isFileTransfer)
        for (final p in _permissions(client).entries)
          [p.key, p.value.label, p.value.enabled]
    ],
    'labels': {
      for (final key in [
        'Chat',
        'File transfer',
        'Write a message',
        'Send',
        'Connected',
        'Disconnected',
        'On',
        'Off',
        'Read-only',
        'Voice call',
        'Stop voice call',
        'Audio Input',
        'no_audio_input_device_tip',
        'Not available',
        'Request access to your device',
        'Dismiss',
        'Accept',
        'Disconnect',
        'Close'
      ])
        key: translate(key),
    },
  };
}

Widget _panel(Map data, ValueChanged<String> action, VoidCallback drag,
        Future<Map?> Function() inputs) =>
    MacConnectionCard(
      name: data['name'],
      peerId: data['peer'],
      platform: data['platform'],
      connected: data['connected'],
      ended: data['ended'],
      fileTransfer: data['fileTransfer'],
      elapsed: Duration(milliseconds: data['elapsedMs']),
      label: (key) => data['labels'][key] ?? key,
      onDrag: drag,
      onEnd: () => action('end'),
      onChat: () => action('chat'),
      onAccept: data['accept'] ? () => action('accept') : null,
      onAnswerCall: data['incoming']
          ? (accept) => action(accept ? 'answerCall' : 'declineCall')
          : null,
      activeCall: data['inCall']
          ? (input: _voiceInput(data['labels'], inputs, action),
             stop: () => action('stopCall'))
          : null,
      permissions: [
        for (final item in data['permissions'])
          (
            id: item[0] as String,
            label: item[1] as String,
            enabled: item[2] as bool,
            change: data['edit'] ? (bool _) => action(item[0]) : null
          ),
      ],
    );

// Only the manager owns the connection and the authorization checks. A panel
// sends an action, never a target connection ID or an authorization result.
class _ConnectionWindows extends StatefulWidget {
  const _ConnectionWindows(
      {required this.model,
      required this.primary,
      required this.controlBlock,
      required this.chatBlock,
      required this.chat});
  final ServerModel model;
  final Client primary;
  final RxBool controlBlock, chatBlock;
  final Widget Function() chat;
  @override
  State<_ConnectionWindows> createState() => _ConnectionWindowsState();
}

class _ConnectionWindowsState extends State<_ConnectionWindows> {
  final _windows = <int, WindowController>{};
  final _ready = <int>{};
  final _outgoingChat = Expando<({String draft, bool open})>();
  final _blocked = <int, RxBool>{};
  Future<void> _pending = Future.value();
  List<Client> get clients => widget.model.clients;

  @override
  void initState() {
    super.initState();
    DesktopMultiWindow.setMethodHandler(_receive);
    gFFI.chatModel.onConnectionPanelMessage = _incoming;
    if (widget.primary.isFileTransfer) {
      gFFI.cmFileModel.updateCurrentClientId(widget.primary.id);
    }
    _schedule();
  }

  @override
  void didUpdateWidget(_ConnectionWindows oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.primary;
    final chat = gFFI.chatModel;
    if (old != widget.primary &&
        clients.contains(old) &&
        _compactSession(old) &&
        chat.currentKey == MessageKey(old.peerId, old.id)) {
      _outgoingChat[old] =
          (draft: chat.textController.text, open: chat.isShowCMSidePage);
    }
    _schedule();
  }

  void _schedule() {
    _pending = _pending.then((_) => _sync()).catchError((Object error) {
      debugPrint('Connection window update failed: $error');
    });
  }

  bool _incoming(int id, String text) {
    final c = clients.firstWhereOrNull((client) => client.id == id);
    if (c == null || c == widget.primary || !c.authorized || c.disconnected) {
      return false;
    }
    _message(c, text, sent: false);
    return true;
  }

  void _message(Client c, String text, {required bool sent}) {
    final chat = gFFI.chatModel;
    final key = MessageKey(c.peerId, c.id);
    chat.insertMessage(
        key,
        ChatMessage(
            text: text,
            createdAt: DateTime.now(),
            user: sent ? chat.me : ChatUser(id: c.peerId, firstName: c.name)));
    final target = _windows[c.id];
    // Before the first snapshot the message belongs to history, not both
    // history and the panel's live stream.
    if (target == null || !_ready.contains(target.windowId)) {
      if (!sent) c.unreadChatMessageCount.value++;
      return;
    }
    if (sent) bind.cmSendChat(connId: c.id, msg: text);
    DesktopMultiWindow.invokeMethod(target.windowId, 'message', [sent, text]);
  }

  Future<dynamic> _receive(MethodCall call, int sender) async {
    final c =
        clients.firstWhereOrNull((c) => _windows[c.id]?.windowId == sender);
    if (!mounted || c == null) return null;
    if (call.method == 'ready') {
      final win = _windows[c.id]!;
      final host = await WindowController.main().getFrame();
      if (!mounted || _windows[c.id] != win || !clients.contains(c)) {
        return null;
      }
      final view = View.of(context);
      final scale = isWindows ? view.devicePixelRatio : 1.0;
      final columns = max(
          1,
          ((view.display.size.width / view.devicePixelRatio - 12) / 310)
              .floor());
      final index = clients.indexOf(c);
      final slot = index == 0 ? clients.indexOf(widget.primary) : index;
      final origin = Offset(host.right - 300 * scale, host.top);
      final offset =
          Offset(-310.0 * (slot % columns), 225.0 * (slot ~/ columns));
      await win.setFrame((origin + offset * scale) & (_panelSize(c) * scale));
      if (!mounted || _windows[c.id] != win) return null;
      await win.setTitle(macConnectionDevice(c).name);
      if (!mounted || _windows[c.id] != win || !clients.contains(c)) {
        return null;
      }
      final chat = gFFI.chatModel;
      final history = chat.messages[MessageKey(c.peerId, c.id)]?.chatMessages;
      final outgoing = _outgoingChat[c];
      _outgoingChat[c] = null;
      final openChat =
          c.unreadChatMessageCount.value > 0 || outgoing?.open == true;
      c.unreadChatMessageCount.value = 0;
      _ready.add(sender);
      return {
        ..._snapshot(c),
        'openChat': openChat,
        if (outgoing != null) 'draft': outgoing.draft,
        if (history != null)
          'history': [
            for (final m in history) [m.user.id == chat.me.id, m.text]
          ]
      };
    }
    if (call.method == 'voiceInputs' && _blocked[sender]?.value != true &&
        _canCall(c) && c.inVoiceCall) {
      return _voiceInputs(c);
    }
    if (call.method == 'enter' && !allowRemoteCMModification()) {
      await shouldBeBlocked(
          _blocked.putIfAbsent(sender, () => false.obs), null);
    } else if (call.method == 'exit') {
      _blocked.remove(sender);
    } else if ((call.method == 'send' ||
            (call.method == 'action' && call.arguments == 'chat')) &&
        c.authorized && !c.disconnected) {
      void sendOrOpenChat() {
        if (!mounted ||
            !clients.contains(c) ||
            !c.authorized ||
            c.disconnected ||
            _windows[c.id]?.windowId != sender) return;
        if (call.method == 'action') {
          DesktopMultiWindow.invokeMethod(sender, 'toggleChat');
        } else if (call.arguments is String &&
            call.arguments.trim().isNotEmpty) {
          _message(c, call.arguments.trim(), sent: true);
        }
      }
      sendOrOpenChat();
    } else if (call.method == 'action' &&
        call.arguments is String &&
        _blocked[sender]?.value != true) {
      _sessionAction(c, call.arguments, refresh: () {
        if (mounted && _windows[c.id]?.windowId == sender) _send(c, sender);
      });
    }
    return null;
  }

  Future<void> _send(Client c, int id) async {
    if (!_ready.contains(id)) return;
    await DesktopMultiWindow.invokeMethod(id, 'update', _snapshot(c));
  }

  Future<void> _close(WindowController window) async {
    _ready.remove(window.windowId);
    _blocked.remove(window.windowId);
    await window.setPreventClose(false);
    await window.close();
  }

  Future<void> _moveChatToMain(Client client, WindowController window) async {
    final outgoing = _outgoingChat[client];
    _outgoingChat[client] = null;
    final panel = _ready.contains(window.windowId)
        ? await DesktopMultiWindow.invokeMethod(window.windowId, 'conversation')
        : outgoing == null
            ? null
            : {'open': outgoing.open, 'draft': outgoing.draft};
    if (!mounted || widget.primary != client || panel is! Map ||
        !clients.contains(client) || !client.authorized || client.disconnected) {
      return;
    }
    final chat = gFFI.chatModel;
    widget.model.jumpTo(client.id);
    if (chat.currentKey != MessageKey(client.peerId, client.id)) return;
    if (chat.textController.text.isEmpty && panel['draft'] is String) {
      chat.textController.text = panel['draft'];
    }
    if (chat.isShowCMSidePage != (panel['open'] == true)) {
      await chat.toggleCMSidePage();
    }
  }

  Future<void> _sync() async {
    if (!mounted) return;
    final primary = widget.primary;
    if (!clients.contains(primary)) return;
    final extra = widget.model.hideCm
        ? <Client>[]
        : clients.where((c) => c != primary).toList();
    if (extra.isNotEmpty) {
      widget.model.cmHiddenTimer?.cancel();
      widget.model.cmHiddenTimer = null;
    }
    final chat = gFFI.chatModel;
    if (primary.isFileTransfer && chat.currentKey.connId != primary.id) {
      widget.model.jumpTo(primary.id);
      if (chat.isShowCMSidePage) await chat.toggleCMSidePage();
      if (!mounted || widget.primary != primary) return;
    }
    for (final id in _windows.keys.toList()) {
      if (extra.any((c) => c.id == id)) continue;
      final window = _windows.remove(id)!;
      try {
        if (!widget.model.hideCm && primary.id == id) {
          await _moveChatToMain(primary, window);
        }
      } catch (error) {
        debugPrint('Could not restore the connection chat: $error');
      } finally {
        await _close(window);
      }
      if (!mounted) return;
    }
    for (final c in extra) {
      if (!mounted || widget.primary != primary || !clients.contains(c)) return;
      final existing = _windows[c.id];
      if (existing != null) {
        await _send(c, existing.windowId);
        continue;
      }
      final win =
          await DesktopMultiWindow.createWindow('{"connectionPanel":true}');
      if (!mounted || widget.primary != primary || !clients.contains(c)) {
        await _close(win);
        return;
      }
      _windows[c.id] = win;
      await win.setPreventClose(true);
      if (mounted && _windows[c.id] == win) await win.show();
    }
  }

  @override
  void dispose() {
    gFFI.chatModel.onConnectionPanelMessage = null;
    DesktopMultiWindow.setMethodHandler(null);
    for (final win in _windows.values) {
      unawaited(_close(win));
    }
    _windows.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = widget.primary;
    _setClosedSize(_panelSize(primary));
    final allow = allowRemoteCMModification();
    final card = KeyedSubtree(
        key: ValueKey(primary.id),
        child: _panel(_snapshot(primary), (action) {
          _sessionAction(primary, action, refresh: () {
            if (mounted) setState(() {});
          });
        }, windowManager.startDragging, () => _voiceInputs(primary)));
    return LayoutBuilder(builder: (context, box) {
      final height = _panelSize(primary).height;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
            height: min(height, box.maxHeight),
            child: allow || (_compactSession(primary) && primary.authorized)
                ? card
                : buildRemoteBlock(
                    child: ExcludeFocus(child: SizedBox.expand(child: card)),
                    block: widget.controlBlock,
                    mask: false)),
        if (box.maxHeight > height + 100)
          Expanded(child: Consumer<ChatModel>(builder: (_, model, __) {
            if (model.currentKey.connId != primary.id ||
                !primary.authorized || primary.disconnected) {
              return const SizedBox.shrink();
            }
            final chat = Column(children: [
              _conversationHeader(macConnectionDevice(primary).name,
                  translate('Close'), model.toggleCMSidePage),
              Expanded(
                  child: primary.isFileTransfer
                      ? _FileTransferLogPage()
                      : widget.chat()),
            ]);
            return allow
                ? chat
                : buildRemoteBlock(
                    child: chat, block: widget.chatBlock, mask: true);
          })),
      ]);
    });
  }
}

Widget _conversationHeader(String name, String close, VoidCallback onClose) =>
    SizedBox(
        height: 35,
        child: Row(children: [
          const SizedBox(width: 36),
          Expanded(
              child: Text(name,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
          IconButton(
              tooltip: close,
              onPressed: onClose,
              icon: const Icon(Icons.close, size: 17)),
        ]));

void runConnectionPanel(int id) {
  runApp(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.light(useMaterial3: false),
      darkTheme: ThemeData.dark(useMaterial3: false),
      home: _ConnectionPanel(controller: WindowController.fromWindowId(id))));
}

class _ConnectionPanel extends StatefulWidget {
  const _ConnectionPanel({required this.controller});
  final WindowController controller;
  @override
  State<_ConnectionPanel> createState() => _ConnectionPanelState();
}

class _ConnectionPanelState extends State<_ConnectionPanel>
    with MultiWindowListener {
  Map? _data;
  final _draft = TextEditingController();
  final _messages = <List>[];
  bool _showChat = false;

  @override
  void initState() {
    super.initState();
    DesktopMultiWindow.addListener(this);
    DesktopMultiWindow.setMethodHandler((call, sender) async {
      if (sender != 0 || !mounted) return null;
      if (call.method == 'conversation') {
        return {'open': _showChat, 'draft': _draft.text};
      }
      if (call.method == 'update') _update(call.arguments);
      if (call.method == 'toggleChat') _chat(!_showChat);
      if (call.method == 'message') {
        final row = call.arguments as List;
        if (row.first == true && _draft.text.trim() == row.last) _draft.clear();
        setState(() => _messages.insert(0, row));
        if (!_showChat) _chat(true);
      }
      return null;
    });
    DesktopMultiWindow.invokeMethod(0, 'ready').then((data) {
      if (mounted && _data == null && data != null) _update(data);
    });
  }

  void _update(Map data) async {
    if (!mounted) return;
    final previous = _data;
    setState(() => _data = data);
    if (previous == null) {
      if (data['draft'] is String) _draft.text = data['draft'];
      _messages.addAll((data['history'] as List? ?? []).cast<List>());
      // AppKit hides the first orderFront while the Flutter engine starts.
      if (isMacOS) await widget.controller.show();
      if (mounted && data['openChat'] == true && !_showChat) _chat(true);
    } else if (data['connected'] != previous['connected'] || data['ended']) {
      _chat(false);
    } else if (!_showChat && previous['height'] != data['height']) {
      _chat(false);
    }
    if (data['incoming'] && previous?['incoming'] != true && mounted) {
      await widget.controller.show();
    }
  }

  Future<void> _chat(bool show) async {
    if (_data == null || (show && _data!['ended'])) return;
    setState(() => _showChat = show);
    final scale = isWindows ? View.of(context).devicePixelRatio : 1.0;
    final frame = await widget.controller.getFrame();
    final h = show ? 454.0 : _data!['height'] as double;
    if (mounted && _showChat == show) {
      await widget.controller
          .setFrame(frame.topLeft & Size(300 * scale, h * scale));
    }
  }

  void _sendMessage() {
    if (_draft.text.trim().isNotEmpty) {
      DesktopMultiWindow.invokeMethod(0, 'send', _draft.text.trim());
    }
  }

  Widget _conversation() => Material(
        child: Column(children: [
          _conversationHeader(_data!['name'], _data!['labels']['Close'],
              () => _act('chat')),
          Expanded(
              child: ListView.builder(
                  padding: const EdgeInsets.all(10),
                  reverse: true,
                  itemCount: _messages.length,
                  itemBuilder: (_, i) {
                    final sent = _messages[i].first == true;
                    return Align(
                        alignment:
                            sent ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                            constraints: const BoxConstraints(maxWidth: 230),
                            margin: const EdgeInsets.symmetric(vertical: 3),
                            padding: const EdgeInsets.symmetric(
                                vertical: 6, horizontal: 10),
                            decoration: BoxDecoration(
                                color: sent
                                    ? const Color(0xff087afa)
                                    : Colors.blueGrey,
                                borderRadius: BorderRadius.circular(8)),
                            child: SelectableText(_messages[i].last,
                                style: const TextStyle(
                                    fontSize: 13, color: Colors.white))));
                  })),
          Padding(
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                Expanded(
                    child: TextField(
                        autofocus: true,
                        controller: _draft,
                        style: const TextStyle(fontSize: 14),
                        decoration: InputDecoration(
                            isDense: true,
                            hintText: _data!['labels']['Write a message'],
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(9))),
                        onSubmitted: (_) => _sendMessage())),
                IconButton(
                    tooltip: _data!['labels']['Send'],
                    icon: const Icon(Icons.send_rounded, size: 22, color: Color(0xff087afa)),
                    onPressed: _sendMessage),
              ])),
        ]),
      );

  void _act(String action) =>
      DesktopMultiWindow.invokeMethod(0, 'action', action);

  @override
  void onWindowClose() {
    if (isMacOS && _data?['connected'] == true && _data?['ended'] == false) {
      widget.controller.hide();
      return;
    }
    _act('end');
  }

  @override
  void onWindowFocus() => DesktopMultiWindow.invokeMethod(0, 'enter');

  @override
  void dispose() {
    _draft.dispose();
    DesktopMultiWindow.removeListener(this);
    DesktopMultiWindow.setMethodHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _data == null
      ? const SizedBox.shrink()
      : MouseRegion(
          onEnter: (_) => DesktopMultiWindow.invokeMethod(0, 'enter'),
          onExit: (_) => DesktopMultiWindow.invokeMethod(0, 'exit'),
          child: LayoutBuilder(builder: (_, bounds) {
            final height = _data!['height'] as double;
            return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                      height: min(bounds.maxHeight, height),
                      child: ExcludeFocus(
                          child: _panel(
                              _data!, _act, widget.controller.startDragging,
                              () async => (await DesktopMultiWindow.invokeMethod(
                                  0, 'voiceInputs')) as Map?))),
                  if (_showChat && bounds.maxHeight > height + 100)
                    Expanded(child: _conversation()),
                ]);
          }));
}
