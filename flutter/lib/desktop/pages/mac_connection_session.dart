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

Size _panelSize(Client client) => Size(
    300,
    client.authorized || client.disconnected
        ? MacConnectionCard.connectedHeight
        : MacConnectionCard.requestHeight);

bool _compactSession(Client client) =>
    client.type_() == ClientType.remote &&
    (client.disconnected ||
        (!client.fromSwitch &&
            !client.incomingVoiceCall &&
            !client.inVoiceCall));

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
    'audio': permission('Enable audio', c.audio, (v) => c.audio = v),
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
  checkClickTime(client.id, () {
    final server = gFFI.serverModel;
    if (!server.clients.contains(client) || !_compactSession(client)) return;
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
      } else if (action == 'chat' && client.authorized) {
        final key = MessageKey(client.peerId, client.id);
        final chat = gFFI.chatModel;
        final switching = chat.isShowCMSidePage && chat.currentKey != key;
        server.jumpTo(client.id);
        if (!switching) chat.toggleCMChatPage(key);
        windowManager.focus();
      } else if (_canEdit) {
        final permission = _permissions(client)[action];
        if (permission == null) return;
        final enabled = !permission.enabled;
        bind.cmSwitchPermission(
            connId: client.id, name: action, enabled: enabled);
        permission.set(enabled);
        refresh?.call();
      }
    }
  });
}

Map<String, dynamic> _snapshot(Client client) {
  final device = macConnectionDevice(client);
  return {
    'name': device.name,
    'platform': device.platform,
    'peer': client.peerId,
    'connected': client.authorized || client.disconnected,
    'ended': client.disconnected,
    'accept': gFFI.serverModel.approveMode != 'password',
    'edit': _canEdit,
    'permissions': [
      for (final p in _permissions(client).entries)
        [p.key, p.value.label, p.value.enabled]
    ],
    'labels': {
      for (final key in [
        'Chat',
        'Write a message',
        'Send',
        'Connected',
        'Disconnected',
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

Widget _panel(Map data, ValueChanged<String> action, VoidCallback drag) =>
    MacConnectionCard(
      name: data['name'],
      peerId: data['peer'],
      platform: data['platform'],
      connected: data['connected'],
      ended: data['ended'],
      label: (key) => data['labels'][key] ?? key,
      onDrag: drag,
      onEnd: () => action('end'),
      onChat: () => action('chat'),
      onAccept: data['accept'] ? () => action('accept') : null,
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
      required this.controlBlock,
      required this.chatBlock,
      required this.chat});
  final ServerModel model;
  final RxBool controlBlock, chatBlock;
  final Widget Function() chat;
  @override
  State<_ConnectionWindows> createState() => _ConnectionWindowsState();
}

class _ConnectionWindowsState extends State<_ConnectionWindows> {
  final _windows = <int, WindowController>{};
  final _blocked = <int, RxBool>{};
  Future<void> _pending = Future.value();
  List<Client> get clients => widget.model.clients;

  @override
  void initState() {
    super.initState();
    DesktopMultiWindow.setMethodHandler(_receive);
    gFFI.chatModel.onConnectionPanelMessage = _incoming;
    _schedule();
  }

  @override
  void didUpdateWidget(_ConnectionWindows oldWidget) {
    super.didUpdateWidget(oldWidget);
    _schedule();
  }

  void _schedule() {
    _pending = _pending.then((_) => _sync()).catchError((Object error) {
      debugPrint('Connection window update failed: $error');
    });
  }

  bool _incoming(int id, String text) {
    final c = clients.firstWhereOrNull((client) => client.id == id);
    if (c == null || c == clients.first || !c.authorized || c.disconnected) {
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
    if (target == null) return;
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
      final slot = clients.indexOf(c);
      final origin = Offset(host.right - 300 * scale, host.top);
      final offset =
          Offset(-310.0 * (slot % columns), 225.0 * (slot ~/ columns));
      await win.setFrame((origin + offset * scale) & (_panelSize(c) * scale));
      if (!mounted || _windows[c.id] != win) return null;
      await win.setTitle(macConnectionDevice(c).name);
      final chat = gFFI.chatModel;
      final history = chat.messages[MessageKey(c.peerId, c.id)]?.chatMessages;
      return {
        ..._snapshot(c),
        if (history != null)
          'history': [
            for (final m in history) [m.user.id == chat.me.id, m.text]
          ]
      };
    }
    if (call.method == 'enter' && !allowRemoteCMModification()) {
      await shouldBeBlocked(
          _blocked.putIfAbsent(sender, () => false.obs), null);
    } else if (call.method == 'exit') {
      _blocked.remove(sender);
    } else if ((call.method == 'send' ||
            (call.method == 'action' && call.arguments == 'chat')) &&
        _blocked[sender]?.value != true) {
      checkClickTime(c.id, () {
        if (!mounted ||
            !clients.contains(c) ||
            !c.authorized ||
            c.disconnected ||
            _windows[c.id]?.windowId != sender ||
            _blocked[sender]?.value == true) return;
        if (call.method == 'action') {
          DesktopMultiWindow.invokeMethod(sender, 'toggleChat');
        } else if (call.arguments is String &&
            call.arguments.trim().isNotEmpty) {
          _message(c, call.arguments.trim(), sent: true);
        }
      });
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
    await DesktopMultiWindow.invokeMethod(id, 'update', _snapshot(c));
  }

  Future<void> _close(WindowController window) async {
    _blocked.remove(window.windowId);
    await window.setPreventClose(false);
    await window.close();
  }

  Future<void> _sync() async {
    if (!mounted) return;
    final extra = widget.model.hideCm ? <Client>[] : clients.skip(1).toList();
    for (final id in _windows.keys.toList()) {
      if (!extra.any((c) => c.id == id)) await _close(_windows.remove(id)!);
    }
    for (final c in extra) {
      if (!mounted || !clients.contains(c)) return;
      final existing = _windows[c.id];
      if (existing != null) {
        await _send(c, existing.windowId);
        continue;
      }
      final win =
          await DesktopMultiWindow.createWindow('{"connectionPanel":true}');
      if (!mounted || !clients.contains(c)) {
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
    final primary = clients.first;
    _setClosedSize(_panelSize(primary));
    final allow = allowRemoteCMModification();
    final card = KeyedSubtree(
        key: ValueKey(primary.id),
        child: _panel(_snapshot(primary), (action) {
          _sessionAction(primary, action, refresh: () {
            if (mounted) setState(() {});
          });
        }, windowManager.startDragging));
    return LayoutBuilder(builder: (context, box) {
      final height = _panelSize(primary).height;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
            height: min(height, box.maxHeight),
            child: allow
                ? card
                : buildRemoteBlock(
                    child: ExcludeFocus(child: SizedBox.expand(child: card)),
                    block: widget.controlBlock,
                    mask: false)),
        if (box.maxHeight > height + 100)
          Expanded(child: Consumer<ChatModel>(builder: (_, model, __) {
            final current = clients
                .firstWhereOrNull((c) => c.id == model.currentKey.connId);
            final chat = Column(children: [
              SizedBox(
                  height: 35,
                  child: Row(children: [
                    const SizedBox(width: 36),
                    Expanded(
                        child: Text(
                            current == null
                                ? translate('Disconnected')
                                : macConnectionDevice(current).name,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w600))),
                    IconButton(
                        tooltip: translate('Close'),
                        onPressed: model.toggleCMSidePage,
                        icon: const Icon(Icons.close, size: 17)),
                  ])),
              Expanded(
                  child: current == null
                      ? const SizedBox.shrink()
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
      if (sender != 0 || !mounted) return;
      if (call.method == 'update') _update(call.arguments);
      if (call.method == 'toggleChat') _chat(!_showChat);
      if (call.method == 'message') {
        final row = call.arguments as List;
        if (row.first == true && _draft.text.trim() == row.last) _draft.clear();
        setState(() => _messages.insert(0, row));
        if (!_showChat) _chat(true);
      }
    });
    DesktopMultiWindow.invokeMethod(0, 'ready').then((data) {
      if (_data == null && data != null) _update(data);
    });
  }

  void _update(Map data) async {
    if (!mounted) return;
    final previous = _data;
    setState(() => _data = data);
    if (previous == null) {
      _messages.addAll((data['history'] as List? ?? []).cast<List>());
      // AppKit hides the first orderFront while the Flutter engine starts.
      if (isMacOS) await widget.controller.show();
    } else if (data['connected'] != previous['connected'] || data['ended']) {
      _chat(false);
    }
  }

  Future<void> _chat(bool show) async {
    if (_data == null || (show && _data!['ended'])) return;
    setState(() => _showChat = show);
    final scale = isWindows ? View.of(context).devicePixelRatio : 1.0;
    final frame = await widget.controller.getFrame();
    final h = show
        ? 454.0
        : _data!['connected']
            ? MacConnectionCard.connectedHeight
            : MacConnectionCard.requestHeight;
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
          const Divider(height: 1),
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
                                    : Theme.of(context)
                                        .colorScheme
                                        .surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(12)),
                            child: SelectableText(_messages[i].last,
                                style: TextStyle(
                                    fontSize: 13,
                                    color: sent ? Colors.white : null))));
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
                    icon: const Icon(Icons.send, size: 18),
                    onPressed: _sendMessage),
              ])),
        ]),
      );

  void _act(String action) =>
      DesktopMultiWindow.invokeMethod(0, 'action', action);

  @override
  void onWindowClose() => _act('end');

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
            final height = _data!['connected']
                ? MacConnectionCard.connectedHeight
                : MacConnectionCard.requestHeight;
            return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                      height: min(bounds.maxHeight, height),
                      child: ExcludeFocus(
                          child: _panel(
                              _data!, _act, widget.controller.startDragging))),
                  if (_showChat && bounds.maxHeight > height + 100)
                    Expanded(child: _conversation()),
                ]);
          }));
}
