part of 'remote_tab_page.dart';

Future<bool> confirmRemoteWindowClose(DesktopTabController controller) async {
  const tag = 'disconnect-remote-window';
  final dialogs = gFFI.dialogManager;
  if (dialogs.existing(tag)) return false;
  final state = controller.state.value;
  final sessions = Set<TabInfo>.identity()..addAll(state.tabs);
  if (state.selected >= 0 && state.selected < state.tabs.length) {
    final id = state.selectedTabInfo.key;
    if (Get.isRegistered<FFI>(tag: id)) {
      Get.find<FFI>(tag: id).dialogManager.dismissSessionMenu?.call();
    }
  }
  final names = sessions.map((tab) {
    final page = tab.page;
    return page is RemotePage ? page.sessionLabel : tab.label;
  }).toList();
  var askAgain = true;
  final confirmed = await dialogs.show<bool>((setState, close, context) {
    return FocusScope(
      autofocus: true,
      onKeyEvent: (_, event) {
        if (event.logicalKey != LogicalKeyboardKey.escape) {
          return KeyEventResult.ignored;
        }
        if (event is KeyDownEvent) close();
        return KeyEventResult.handled;
      },
      child: MiaoDesktopDialog(
        title: translate('Disconnect all devices?'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final name in names)
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              dense: true,
              visualDensity: VisualDensity.compact,
              title: Text(translate('Confirm before closing multiple tabs'),
                  style: const TextStyle(fontSize: 12.5)),
              value: askAgain,
              onChanged: (value) => setState(() => askAgain = value ?? true),
            ),
          ],
        ),
        actions: [
          MiaoDesktopDialogButton(
              label: translate('Cancel'), autofocus: true, onPressed: close),
          MiaoDesktopDialogButton(
              label: translate('Disconnect'),
              primary: true,
              onPressed: () => close(true)),
        ],
      ),
    );
  }, tag: tag, forceGlobal: true);
  // The same device can reconnect under its old key during confirmation.
  final current = controller.state.value.tabs;
  if (confirmed != true ||
      current.length != sessions.length ||
      !sessions.containsAll(current)) return false;
  if (!askAgain) {
    bind.mainSetLocalOption(
        key: kOptionEnableConfirmClosingTabs,
        value: bool2option(kOptionEnableConfirmClosingTabs, false));
  }
  return true;
}

extension _SessionHeader on _ConnectionTabPageState {
  Widget _sessionHeader(
      RemotePage page, Widget controls, ValueChanged<bool> onMenuChanged) {
    final model = page.ffi.ffiModel;
    final id = page.id;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? const Color(0xffe5e6e8) : const Color(0xff47494e);
    final full = stateGlobal.fullscreen.value;
    final relative = page.ffi.inputModel.relativeMouseMode.value;
    final ready = model.pi.isSet.value && !model.waitForFirstImage.value;

    return Container(
      height: stateGlobal.windowedTabBarHeight,
      color: dark ? const Color(0xff303236) : const Color(0xffdce0e4),
      padding: EdgeInsets.only(left: isMacOS && !full ? 84 : 10, right: 6),
      child: DefaultTextStyle(
        style:
            TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: ink),
        child: Row(children: [
          Expanded(
              child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: full ? null : (_) => startDragging(false),
            onPanEnd: (_) {
              if (isMacOS) setMovable(false, false);
            },
            onPanCancel: () {
              if (isMacOS) setMovable(false, false);
            },
            onDoubleTap: full
                ? null
                : () async {
                    if (SessionMiniWindow.active) {
                      await SessionMiniWindow.restore();
                    } else {
                      stateGlobal.setMaximized(await toggleMaximize(false));
                    }
                  },
            onSecondaryTapDown: !ready
                ? null
                : (event) => showRightMenu(
                    (cancel) => _tabMenuBuilder(id, cancel),
                    sessionDialogs: page.ffi.dialogManager,
                    onMenuChanged: onMenuChanged,
                    target: event.globalPosition),
            child: LayoutBuilder(builder: (context, constraints) {
              final width = constraints.maxWidth;
              if (width < 32) return const SizedBox.expand();
              final showClock = ready && width >= 336;
              final showScreen = ready && width >= 195;
              return Row(children: [
                Flexible(
                    flex: 4,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 162),
                      child: RemoteSessionSwitcher(
                          controller: tabController,
                          name: page.sessionLabel,
                          sessionDialogs: page.ffi.dialogManager,
                          onMenuChanged: onMenuChanged),
                    )),
                if (showScreen) ...[
                  const SizedBox(width: 12),
                  Flexible(
                      flex: 7,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 232),
                        height: 33,
                        alignment: Alignment.centerLeft,
                        margin: const EdgeInsets.only(top: 5),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: dark ? const Color(0xff46484b) : Colors.white,
                          borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(10)),
                        ),
                        child: Row(children: [
                          Icon(Icons.crop_landscape_rounded,
                              size: 17, color: ink),
                          const SizedBox(width: 7),
                          Flexible(
                              child: Obx(() => RemoteDisplayText(
                                  remoteDisplayLabel(model.pi,
                                      CurrentDisplayState.find(id).value)))),
                        ]),
                      )),
                ],
                if (showClock) ...[
                  const SizedBox(width: 10),
                  _SessionClock(page: page),
                ],
              ]);
            }),
          )),
          if (relative)
            Flexible(
                child: _RelativeMouseModeHint(tabController: tabController)),
          if (!full && !relative && SessionMiniWindow.active)
            IconButton(
              tooltip: translate('Restore'),
              icon: const Icon(Icons.open_in_full, size: 16),
              constraints: const BoxConstraints.tightFor(width: 30, height: 30),
              padding: EdgeInsets.zero,
              onPressed: SessionMiniWindow.restore,
            ),
          controls,
          if (!full && !isMacOS)
            WindowActionPanel(
              isMainWindow: false,
              state: tabController.state,
              tabController: tabController,
              invisibleTabKeys: <String>[].obs,
              onClose: handleWindowCloseButton,
            ),
        ]),
      ),
    );
  }
}

class RemoteSessionSwitcher extends StatelessWidget {
  const RemoteSessionSwitcher({
    super.key,
    required this.controller,
    required this.name,
    required this.onMenuChanged,
    this.sessionDialogs,
  });

  final DesktopTabController controller;
  final String name;
  final ValueChanged<bool> onMenuChanged;
  final OverlayDialogManager? sessionDialogs;

  @override
  Widget build(BuildContext context) {
    final label = Text(name, maxLines: 1, overflow: TextOverflow.ellipsis);
    return Obx(() {
      if (controller.length <= 1) return Tooltip(message: name, child: label);

      final unread = controller.state.value.tabs.fold<int>(
          0, (sum, tab) => sum + UnreadChatCountState.find(tab.key).value);
      return Tooltip(
        message: translate('Switch remote sessions'),
        child: TextButton(
          onPressed: () => _choose(context),
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 28),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            textStyle: DefaultTextStyle.of(context).style,
            foregroundColor: DefaultTextStyle.of(context).style.color,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          ),
          child: LayoutBuilder(builder: (_, bounds) {
            return Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(child: label),
              if (unread > 0)
                ConstrainedBox(
                    constraints: BoxConstraints(
                        maxWidth: (bounds.maxWidth - 15).clamp(0.0, 40.0)),
                    child: _unreadBadge(unread)),
              const Icon(Icons.expand_more, size: 15),
            ]);
          }),
        ),
      );
    });
  }

  Widget _unreadBadge(int count) => count == 0
      ? const SizedBox.shrink()
      : FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Badge(label: Text('$count')),
          ),
        );

  Widget _deviceLabel(TabInfo tab) {
    final page = tab.page;
    final title = page is RemotePage ? page.sessionLabel : tab.label;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13)),
        if (title != tab.key)
          Text(tab.key,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: Colors.grey)),
      ],
    );
  }

  Future<void> _choose(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox;
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
    final anchor =
        box.localToGlobal(box.size.bottomLeft(Offset.zero), ancestor: overlay);
    final state = controller.state.value;
    String? activeKey() {
      final current = controller.state.value;
      return current.selected >= 0 && current.selected < current.tabs.length
          ? current.selectedTabInfo.key
          : null;
    }

    final navigator = Navigator.of(context);
    final menu = RouteSettings();
    final listener = SessionMenuWindowListener(() {
      // A dialog opened above the chooser must keep its own route.
      if (navigator.mounted) {
        navigator.popUntil((route) => !identical(route.settings, menu));
      }
    });
    onMenuChanged(true);
    sessionDialogs?.dismissSessionMenu = listener.dismiss;
    DesktopMultiWindow.addListener(listener);
    try {
      final selected = await showMenu<String>(
        context: context,
        routeSettings: menu,
        position: RelativeRect.fromSize(anchor & Size.zero, overlay.size),
        constraints: const BoxConstraints.tightFor(width: 252),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        items: [
          for (final tab in state.tabs)
            PopupMenuItem<String>(
              value: tab.key,
              height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(children: [
                SizedBox.square(
                    dimension: 16,
                    child: Obx(() => tab.key == activeKey()
                        ? const Icon(Icons.check_rounded, size: 16)
                        : const SizedBox.shrink())),
                const SizedBox(width: 6),
                Expanded(child: _deviceLabel(tab)),
                Obx(() =>
                    _unreadBadge(UnreadChatCountState.find(tab.key).value)),
                if (tab.onTabCloseButton != null)
                  Builder(
                      builder: (menuContext) => IconButton(
                            tooltip: translate('Disconnect'),
                            icon: const Icon(Icons.close, size: 15),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                                width: 26, height: 26),
                            onPressed: () {
                              Navigator.pop(menuContext);
                              if (state.tabs.contains(tab)) {
                                tab.onTabCloseButton!();
                              }
                            },
                          )),
              ]),
            ),
        ],
      );
      if (selected != null && context.mounted && selected != activeKey()) {
        controller.jumpToByKey(selected);
      }
    } finally {
      DesktopMultiWindow.removeListener(listener);
      if (sessionDialogs?.dismissSessionMenu == listener.dismiss) {
        sessionDialogs?.dismissSessionMenu = null;
      }
      onMenuChanged(false);
    }
  }
}

IconData remoteSignalIcon(int? delay) => switch (delay) {
      null || < 0 => Icons.signal_cellular_null_rounded,
      < 150 => Icons.signal_cellular_alt_rounded,
      < 300 => Icons.signal_cellular_alt_2_bar_rounded,
      _ => Icons.signal_cellular_alt_1_bar_rounded,
    };

class _SessionClock extends StatefulWidget {
  const _SessionClock({required this.page});
  final RemotePage page;

  @override
  State<_SessionClock> createState() => _SessionClockState();
}

class _SessionClockState extends State<_SessionClock> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.page.id;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Obx(() {
        final connection = ConnectionTypeState.find(id);
        final fingerprint = FingerprintState.find(id).value;
        final delay =
            int.tryParse(widget.page.ffi.qualityMonitorModel.data.delay ?? '');
        final message = connection.isValid()
            ? getConnectionText(
                connection.secure.value == ConnectionType.strSecure,
                connection.direct.value == ConnectionType.strDirect,
                connection.stream_type.value)
            : translate('Connecting...');
        return Tooltip(
          message: [
            message,
            if (connection.isValid() && delay != null && delay >= 0)
              '${translate("Delay")} $delay ms',
            if (fingerprint.isNotEmpty)
              '${translate("Fingerprint")}:\n$fingerprint',
          ].join('\n'),
          child: Icon(remoteSignalIcon(connection.isValid() ? delay : null),
              size: 16,
              color: !connection.isValid()
                  ? Colors.grey
                  : connection.secure.value == ConnectionType.strSecure
                      ? const Color(0xff00b678)
                      : Colors.orange),
        );
      }),
      const SizedBox(width: 7),
      Text(formatDurationToTime(widget.page.elapsed),
          style: const TextStyle(
              fontSize: 11.5,
              letterSpacing: 1.0,
              fontFeatures: [ui.FontFeature.tabularFigures()])),
    ]);
  }
}
