part of 'page_body.dart';

extension _WorkspaceShortcuts on KeyboardShortcutsPageBodyState {
  static const _functions = <String, String?>{
    'Use or release the remote mouse': kShortcutActionToggleRelativeMouseMode,
    // Restore when the shortcut has a registered action.
    // 'Disable privacy mode while being controlled': null,
    'Switch to the previous screen': kShortcutActionSwitchDisplayPrev,
    'Switch to next screen': kShortcutActionSwitchDisplayNext,
    // Restore when the shortcut has a registered action.
    // 'Show or hide the floating button': null,
    'Mute or unmute': kShortcutActionToggleMute,
    // Restore when the shortcut has a registered action.
    // 'Hide or show all client windows': null,
    'Send Ctrl+Alt+Delete': kShortcutActionSendCtrlAltDel,
    'Open file transfer': kShortcutActionOpenFileTransfer,
    // Restore when the shortcut has a registered action.
    // 'Turn the privacy screen on or off': null,
    'End remote control immediately': kShortcutActionCloseTab,
    'Switch remote sessions': kShortcutActionSwitchTabNext,
    'Show or hide network status': kShortcutActionToggleQualityMonitor,
    'Enter or exit mini window mode': kShortcutActionToggleMiniWindow,
    'Switch between viewing and controlling': kShortcutActionToggleViewOnly,
    'Show or hide the toolbar in view mode': kShortcutActionToggleToolbar,
    // Restore when the shortcut has a registered action.
    // 'Toggle annotations in view mode': null,
  };

  // ignore: unused_field
  static const _windowsKeys = {
    'Command (⌘) key': 'Win',
    'Option (⌥) key': 'Alt',
    'Control (⌃) key': 'Ctrl',
    'Delete key': 'Backspace',
    'Fn + Delete key': 'Delete',
  };

  bool _hasCustomShortcuts() {
    final current = shortcutBindingMapsFrom(_readJson()['bindings']);
    if (widget.macSettings) {
      current.removeWhere((item) =>
          (item['action'] as String).startsWith(macLocalShortcutPrefix));
    }
    final defaults = _defaultBindings();
    if (current.length != defaults.length) return true;
    return !defaults.every((item) => current.any((binding) =>
        item['action'] == binding['action'] &&
        item['key'] == binding['key'] &&
        setEquals(shortcutModSetFrom(item['mods']),
            shortcutModSetFrom(binding['mods']))));
  }

  Future<void> _confirmWorkspaceReset() async {
    final confirmed = await showMiaoDesktopDialog<bool>(
      context,
      builder: (ctx) => MiaoDesktopDialog(
        title: translate('Restore default shortcuts'),
        content: Text(translate('shortcut-reset-confirm-tip')),
        actions: [
          MiaoDesktopDialogButton(
            label: translate('Cancel'),
            autofocus: true,
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          MiaoDesktopDialogButton(
            label: translate('OK'),
            primary: true,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) await _resetToDefaults();
  }

  Widget _workspaceShortcuts(bool enabled) {
    final groups = _groupsForCurrentPlatform();
    final available = {for (final e in allActionEntries(groups)) e.id: e};
    if (widget.macSettings) {
      available[macBossShortcut] = const KeyboardShortcutActionEntry(
          macBossShortcut, 'Hide or show all client windows');
      available[macExitPrivacyShortcut] = const KeyboardShortcutActionEntry(
          macExitPrivacyShortcut, 'Disable privacy mode while being controlled');
      available[macPrivacyShortcut] = const KeyboardShortcutActionEntry(
          macPrivacyShortcut, 'Turn the privacy screen on or off');
    }
    final dim = translate('Not available in this version');
    const grey = TextStyle(fontSize: 11, color: Colors.black54);

    Widget section(String title, String description, {Widget? controls}) =>
        Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                    child: Text(translate(title),
                        style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            height: 1.4))),
                if (controls != null) controls,
              ]),
              SizedBox(height: widget.macSettings && controls == null ? 2.5 : 2),
              Text(translate(description), style: grey),
            ]));

    Widget card(List<Widget> rows) => Container(
        margin: const EdgeInsets.only(bottom: 20),
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
            color: const Color(0xfffafafa),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xffe9e9e9))),
        child: Column(children: [
          for (int i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, color: widget.macSettings ? const Color(0xffededed) : null),
            ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 39),
                child: rows[i]),
          ],
        ]));

    Widget button(String label, VoidCallback? action) => TextButton(
        onPressed: action,
        style: TextButton.styleFrom(
            minimumSize: const Size(50, 24),
            visualDensity: VisualDensity.standard,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            backgroundColor: const Color(0xffeaeaea),
            foregroundColor: Colors.black87,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(5))),
        child: Text(translate(label), style: const TextStyle(fontSize: 13)));

    Widget footer(String label, VoidCallback? action) =>
        Align(alignment: Alignment.centerRight, child: button(label, action));

    List<String> keycaps(String shortcut) {
      final keys = shortcut.split('+');
      if (widget.macSettings && keys.length == 3 &&
          keys[0] == 'Cmd' && keys[1] == 'Option') {
        return ['Option', 'Cmd', keys.last];
      }
      return keys;
    }

    Widget keycap(String key) => Container(
        constraints: BoxConstraints(minWidth: widget.macSettings ? 24 : 27, minHeight: 20),
        margin: const EdgeInsets.only(left: 6),
        padding: EdgeInsets.symmetric(horizontal: widget.macSettings ? 8 : 6, vertical: 2),
        alignment: Alignment.center,
        decoration: BoxDecoration(
            color: enabled ? const Color(0xffe1f0ff) : const Color(0xffeaeaea),
            borderRadius: BorderRadius.circular(4)),
        child: Text(ShortcutDisplay.nativeKeyLabel(key),
            style: TextStyle(
                fontSize: 12,
                color: enabled ? const Color(0xff0065df) : Colors.black38)));

    Widget shortcutRow(String label, KeyboardShortcutActionEntry? entry) {
      final exitPrivacy = entry?.id == macExitPrivacyShortcut;
      final shortcut = entry == null
          ? null
          : ShortcutDisplay.formatFor(entry.id, requireEnabled: false);
      final active = enabled && entry != null &&
          (!exitPrivacy || _canExitPrivacy || shortcut != null);
      return Tooltip(
          message: exitPrivacy
              ? (Localizations.localeOf(context).languageCode == 'zh'
                  ? '仅在本机被控时生效，需已授权输入监控并使用可识别的内建或 USB 键盘。'
                  : 'Requires Input Monitoring and a recognized built-in or USB keyboard on the controlled Mac.')
              : entry == null
              ? dim
              : entry.id == macBossShortcut
                  ? (Localizations.localeOf(context).languageCode == 'zh'
                      ? '在本机隐藏或显示妙连的所有窗口。'
                      : 'Hide or show all MiaoDesk windows on this Mac.')
                  : entry.id == macPrivacyShortcut
                      ? (Localizations.localeOf(context).languageCode == 'zh'
                          ? '仅适用于支持共享防窥屏保的 Mac，并受远端授权限制。'
                          : 'Requires a Mac with shared privacy screen support and remote permission.')
                      : enabled
                  ? ''
                  : translate('Enable keyboard shortcuts in remote session'),
          child: Row(children: [
            Expanded(
                child: Text(label,
                    style: TextStyle(
                        fontSize: 13,
                        color: active ? Colors.black87 : Colors.black38))),
            if (shortcut != null)
              Expanded(
                  child: FittedBox(
                      alignment: Alignment.centerRight,
                      fit: BoxFit.scaleDown,
                      child: Row(children: [
                        for (final key in keycaps(shortcut)) keycap(key)
                      ]))),
            if (widget.macSettings)
              const SizedBox(width: 16)
            else
              SizedBox(
                width: 32,
                height: 30,
                child: shortcut == null
                    ? null
                    : IconButton(
                        padding: EdgeInsets.zero,
                        tooltip: translate('Clear'),
                        onPressed: active ? () => _onClear(entry) : null,
                        icon: const Icon(Icons.close, size: 15))),
            button('Edit', active ? () => _onEdit(entry) : null),
          ]));
    }

    final functions = <String, String?>{
      for (final item in _functions.entries) ...{
        if (widget.macSettings && item.value == kShortcutActionSwitchDisplayPrev)
          'Disable privacy mode while being controlled': macExitPrivacyShortcut,
        if (widget.macSettings && item.value == kShortcutActionToggleMute)
          'Show or hide the floating button': null,
        if (widget.macSettings && item.value == kShortcutActionSendCtrlAltDel)
          'Hide or show all client windows': macBossShortcut,
        if (widget.macSettings && item.value == kShortcutActionCloseTab)
          'Turn the privacy screen on or off': macPrivacyShortcut,
        item.key: item.value,
      },
    };
    final local = widget.macSettings
        ? ShortcutModel.readBindings().where((b) =>
            (b['action'] as String).startsWith(macLocalShortcutPrefix)).toList()
        : <Map<String, dynamic>>[];
    final extra = {
      for (final group in groups)
        group.titleKey: allActionEntries([group])
            .where((entry) => !_functions.containsValue(entry.id))
            .toList(),
    };
    return ListView(padding: const EdgeInsets.all(20), children: [
      if (widget.macSettings) ...[
        if (!enabled) widget.headerBanner!,
        section('Local-only shortcuts', Localizations.localeOf(context).languageCode == 'zh'
            ? '远控时组合键仅在本机响应。没有对应菜单操作的按键会被拦截。'
            : 'Only local menu commands run during remote sessions. Other assigned keys are blocked.'),
        card([
          if (local.isEmpty)
            Align(alignment: Alignment.centerLeft,
                child: Text(translate('No shortcuts configured'),
                    style: const TextStyle(fontSize: 13, color: Colors.black54))),
          for (final binding in local)
            shortcutRow(translate('Local-only shortcuts'),
                KeyboardShortcutActionEntry(binding['action'] as String, 'Local-only shortcuts')),
          footer('Add local shortcut', enabled ? () => _onEdit(
              const KeyboardShortcutActionEntry(macLocalShortcutPrefix, 'Local-only shortcuts')) : null),
        ]),
      ],
      section(
          'Function shortcuts',
          !enabled
              ? 'Enable keyboard shortcuts in remote session'
              : ShortcutModel.isPassThrough()
                  ? 'shortcut-passthrough-tip'
                  : 'These shortcuts trigger local actions without being sent to the remote device.',
          controls: widget.macSettings ? null : widget.headerBanner),
      card([
        for (final item in functions.entries)
          shortcutRow(translate(item.key), available[item.value]),
        footer('Restore default shortcuts',
            enabled && _hasCustomShortcuts() ? _confirmWorkspaceReset : null),
      ]),
      if (widget.macSettings && enabled) widget.headerBanner!,
      // Restore when Windows mappings can be edited and reset.
      // section('Remote Windows key mapping',
      //     'Map local keys to the corresponding keys on a remote Windows device.'),
      // card([
      //   for (final item in _windowsKeys.entries)
      //     Tooltip(
      //         message: dim,
      //         child: Row(children: [
      //           Expanded(
      //               child: Text(translate(item.key),
      //                   style: const TextStyle(
      //                       color: Colors.black38, fontSize: 13))),
      //           Text(item.value,
      //               style:
      //                   const TextStyle(color: Colors.black38, fontSize: 13)),
      //           const SizedBox(width: 8),
      //           const Icon(Icons.unfold_more, size: 16, color: Colors.black38),
      //         ])),
      //   Row(children: [
      //     Expanded(child: Text(dim, style: grey)),
      //     button('Restore default key mappings', null)
      //   ]),
      // ]),
      if (enabled) ...[
        section('Advanced settings', 'shortcut-page-description'),
        for (final group in extra.entries)
          if (group.value.isNotEmpty) ...[
            Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 7),
                child: Text(translate(group.key),
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600))),
            card([
              for (final entry in group.value)
                shortcutRow(_labelFor(entry.id), entry)
            ]),
          ],
      ],
    ]);
  }
}
