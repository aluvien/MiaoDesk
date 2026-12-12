part of 'page_body.dart';

extension _WorkspaceShortcuts on KeyboardShortcutsPageBodyState {
  Widget _workspaceShortcuts(bool enabled) {
    Widget shortcutRow(KeyboardShortcutActionEntry entry) {
      final shortcut =
          ShortcutDisplay.formatFor(entry.id, requireEnabled: false);
      return Container(
        constraints: const BoxConstraints(minHeight: 39),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: const BoxDecoration(
            border: Border(
                bottom: BorderSide(color: Color(0xffe9e9e9), width: .5))),
        child: Row(children: [
          Expanded(
              child: Text(translate(entry.labelKey),
                  style: const TextStyle(fontSize: 13))),
          if (shortcut != null)
            Expanded(
                child: FittedBox(
                    alignment: Alignment.centerRight,
                    fit: BoxFit.scaleDown,
                    child: Row(children: [
                      for (final key in shortcut.split('+'))
                        Container(
                            margin: const EdgeInsets.only(left: 4),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                                color: const Color(0xffe1f0ff),
                                borderRadius: BorderRadius.circular(4)),
                            child: Text(
                                defaultTargetPlatform != TargetPlatform.macOS
                                    ? key
                                    : const {
                                          'Cmd': '⌘',
                                          'Option': '⌥',
                                          'Shift': '⇧',
                                          'Ctrl': '⌃',
                                          'Right': '→',
                                          'Left': '←'
                                        }[key] ??
                                        key,
                                style: const TextStyle(
                                    fontSize: 12, color: Color(0xff0065df)))),
                    ]))),
          SizedBox(
              width: 32,
              height: 30,
              child: shortcut == null
                  ? null
                  : IconButton(
                      padding: EdgeInsets.zero,
                      tooltip: translate('Clear'),
                      onPressed: () => _onClear(entry),
                      icon: const Icon(Icons.close, size: 15))),
          TextButton(
              onPressed: () => _onEdit(entry),
              style: TextButton.styleFrom(
                  minimumSize: const Size(50, 24),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: const Color(0xffeaeaea),
                  foregroundColor: Colors.black87,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(5))),
              child: Text(translate('Edit'),
                  style: const TextStyle(fontSize: 13))),
        ]),
      );
    }

    return ListView(padding: const EdgeInsets.all(20), children: [
      widget.headerBanner!,
      if (enabled) ...[
        Text(translate('shortcut-page-description'),
            style: const TextStyle(fontSize: 11, color: Colors.black54)),
        for (final group in _groupsForCurrentPlatform()) ...[
          Padding(
              padding: const EdgeInsets.fromLTRB(6, 15, 6, 7),
              child: Text(translate(group.titleKey),
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600))),
          DecoratedBox(
              decoration: BoxDecoration(
                  color: const Color(0xfffafafa),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xffe9e9e9))),
              child: Column(children: [
                for (final entry in allActionEntries([group]))
                  shortcutRow(entry),
              ])),
        ],
        Align(
            alignment: Alignment.centerRight,
            child: TextButton(
                onPressed: resetToDefaultsWithConfirm,
                child: Text(translate('Reset to defaults'),
                    style: const TextStyle(fontSize: 13)))),
      ],
    ]);
  }
}
