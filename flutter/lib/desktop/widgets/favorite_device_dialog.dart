import 'package:flutter/material.dart';

import '../../common.dart' show translate;
import '../../common/formatter/id_formatter.dart';
import '../pages/mac_workspace_style.dart';
import 'miaodesk_dialog.dart';

class FavoriteDeviceDialog extends StatefulWidget {
  const FavoriteDeviceDialog({
    super.key,
    required this.localId,
    required this.favorites,
    required this.save,
    this.account = false,
    this.deviceId,
    this.alias = '',
  });

  static bool validAccountId(String id) => RegExp(r'^[a-zA-Z0-9_-]{1,32}$').hasMatch(id);

  final bool account;
  final String localId;
  final List<String> favorites;
  final String? deviceId;
  final String alias;
  final Future<String?> Function(String id, String alias) save;

  @override
  State<FavoriteDeviceDialog> createState() => _FavoriteDeviceDialogState();
}

class _FavoriteDeviceDialogState extends State<FavoriteDeviceDialog> {
  late final _id = TextEditingController(text: widget.deviceId);
  late final _alias = TextEditingController(text: widget.alias);
  bool _saving = false;
  String? _error;
  bool get _editing => widget.deviceId != null;
  String get _deviceId => widget.deviceId ?? trimID(_id.text);

  @override
  void dispose() {
    _id.dispose();
    _alias.dispose();
    super.dispose();
  }

  String? get _validation {
    if (_editing || _deviceId.isEmpty) return null;
    if (_deviceId == trimID(widget.localId)) return 'Local device ID';
    if (widget.favorites.contains(_deviceId)) return 'Already exists';
    // Desktop IDs may have fewer than nine digits and mobile IDs may have ten.
    if (widget.account
        ? !FavoriteDeviceDialog.validAccountId(_deviceId)
        : !RegExp(r'^[a-zA-Z0-9_.-]{1,64}$').hasMatch(_deviceId)) {
      return 'Invalid ID';
    }
    return null;
  }

  bool get _canSave => !_saving && _deviceId.isNotEmpty && _validation == null;

  Future<void> _submit() async {
    if (!_canSave) return;
    setState(() => _saving = true);
    String? error;
    try {
      error = await widget.save(_deviceId, _alias.text.trim());
    } catch (_) {
      error = 'Failed';
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context);
    } else {
      setState(() {
        _saving = false;
        _error = error;
      });
    }
  }

  Widget _row(String label, String hint, [TextEditingController? controller]) {
    final enabled = controller != null && !(_editing && controller == _id);
    final border = OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: const BorderSide(color: Color(0xffe4e4e4)));
    return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 57),
        child: Row(children: [
          Expanded(
              flex: 45,
              child: macLabel(label,
                  size: 13,
                  color: controller == null
                      ? Colors.black45
                      : const Color(0xff222222))),
          Expanded(
              flex: 55,
              child: TextField(
                  controller: controller,
                  autofocus: enabled && controller == (_editing ? _alias : _id),
                  enabled: enabled && !_saving,
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (_) => setState(() => _error = null),
                  onSubmitted: (_) => _submit(),
                  style: const TextStyle(fontSize: 13, height: 1.2),
                  decoration: InputDecoration(
                      hintText: translate(hint),
                      hintStyle: const TextStyle(
                          color: Color(0xffa0a0a0), fontSize: 12.5),
                      isDense: true,
                      filled: true,
                      fillColor:
                          enabled ? Colors.white : const Color(0xfff3f3f3),
                      contentPadding: const EdgeInsets.all(7),
                      enabledBorder: border,
                      disabledBorder: border,
                      focusedBorder: border.copyWith(
                          borderSide: const BorderSide(
                              color: Color(0xff85aff5),
                              width: 2.5,
                              strokeAlign: BorderSide.strokeAlignOutside)),
                      suffixIconConstraints:
                          const BoxConstraints.tightFor(width: 30, height: 28),
                      suffixIcon: enabled && controller.text.isNotEmpty
                          ? ExcludeFocus(
                              child: IconButton(
                                  padding: EdgeInsets.zero,
                                  tooltip: translate('Clear'),
                                  icon: const Icon(Icons.cancel,
                                      size: 15, color: Colors.black45),
                                  onPressed: _saving
                                      ? null
                                      : () => setState(() {
                                            controller.clear();
                                            _error = null;
                                          })))
                          : null))),
        ]));
  }

  @override
  Widget build(BuildContext context) {
    final error = _validation ?? _error;
    final form =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(
          header: true,
          namesRoute: true,
          child: macLabel(_editing ? 'Edit' : 'Add favorite device',
              size: 17, weight: FontWeight.w600)),
      ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Align(
              alignment: Alignment.centerLeft,
              child: error == null
                  ? null
                  : Semantics(
                      liveRegion: true,
                      child: macLabel(error,
                          size: 12, color: Colors.red.shade700)))),
      macPanel(
          Column(children: [
            _row('Partner device ID', 'Enter device ID', _id),
            const Divider(height: 1, color: macLine),
            _row('Device verification code (optional)',
                'Verification code is not saved'),
            const Divider(height: 1, color: macLine),
            _row('Note name (optional)', 'Enter a name', _alias),
          ]),
          padding: const EdgeInsets.symmetric(horizontal: 9)),
    ]);
    final actions = Wrap(
        alignment: WrapAlignment.end,
        spacing: 8,
        runSpacing: 8,
        children: [
          MiaoDesktopDialogButton(
              label: translate('Cancel'),
              onPressed: _saving ? null : () => Navigator.pop(context)),
          MiaoDesktopDialogButton(
              label: translate(_editing ? 'Save' : 'Add'),
              primary: true,
              onPressed: _canSave ? _submit : null),
        ]);
    return PopScope(
        canPop: !_saving,
        child: Dialog(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
            insetPadding: const EdgeInsets.all(16),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: SizedBox(
                width: 496,
                child: SingleChildScrollView(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                      Padding(
                          padding: const EdgeInsets.fromLTRB(20, 20, 20, 19),
                          child: Theme(
                              data: Theme.of(context).copyWith(
                                  visualDensity: VisualDensity.standard),
                              child: form)),
                      const Divider(height: 1, color: macLine),
                      Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 18),
                          child: actions),
                    ])))));
  }
}
