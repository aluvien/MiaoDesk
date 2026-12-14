import 'package:flutter/material.dart';

import '../../common.dart' show globalKey, translate;
import 'miaodesk_dialog.dart';

Future<void> showSettingsPinDialog({
  required String Function(String) submit,
  required VoidCallback onSuccess,
  int? maxLength,
  bool canRemove = false,
}) async {
  final context = globalKey.currentState?.overlay?.context;
  if (context == null) return;
  final accepted = await showMiaoDesktopDialog<bool>(context,
      builder: (_) => _SettingsPinDialog(
          submit: submit, maxLength: maxLength, canRemove: canRemove));
  if (accepted == true && context.mounted) onSuccess();
}

class _SettingsPinDialog extends StatefulWidget {
  const _SettingsPinDialog({
    required this.submit,
    required this.maxLength,
    required this.canRemove,
  });

  final String Function(String) submit;
  final int? maxLength;
  final bool canRemove;

  @override
  State<_SettingsPinDialog> createState() => _SettingsPinDialogState();
}

class _SettingsPinDialogState extends State<_SettingsPinDialog> {
  final _pin = TextEditingController();
  final _confirmation = TextEditingController();
  bool _visible = false;
  String? _error;

  bool get _editing => widget.maxLength != null;
  bool get _ready =>
      _pin.text.trim().isNotEmpty &&
      (!_editing || _confirmation.text.trim().isNotEmpty);

  @override
  void dispose() {
    _pin.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_ready) return;
    final pin = _pin.text.trim();
    if (_editing && pin != _confirmation.text.trim()) {
      setState(() => _error = 'The confirmation is not identical.');
      return;
    }
    _apply(pin);
  }

  void _apply(String pin) {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    final error = widget.submit(pin);
    if (error.isEmpty) {
      Navigator.pop(context, true);
    } else {
      setState(() => _error = error);
    }
  }

  Future<void> _remove() async {
    final confirmed = await confirmCredentialRemoval(
        context, 'PIN', translate('Unlock with PIN'));
    if (mounted && confirmed) _apply('');
  }

  Widget _input(TextEditingController controller, {bool first = false}) {
    final next = first && _editing;
    return TextField(
      controller: controller,
      autofocus: first,
      obscureText: !_visible,
      enableSuggestions: false,
      autocorrect: false,
      maxLength: widget.maxLength,
      textInputAction: next ? TextInputAction.next : TextInputAction.done,
      onEditingComplete: next ? null : _submit,
      onChanged: (_) => setState(() {
        _error = null;
        if (first) _confirmation.clear();
      }),
      style: const TextStyle(fontSize: 13, color: Colors.black87),
      decoration: credentialDecoration(
          first ? 'PIN' : translate('Confirmation'),
          suffix: _editing
              ? null
              : SizedBox(
                  width: 28,
                  height: 22,
                  child: IconButton(
                      padding: EdgeInsets.zero,
                      iconSize: 16,
                      color: Colors.black54,
                      icon: Icon(
                          _visible ? Icons.visibility_off : Icons.visibility),
                      onPressed: () => setState(() => _visible = !_visible)))),
    );
  }

  @override
  Widget build(BuildContext context) => MiaoDesktopDialog(
        title: translate(_editing ? 'Set PIN' : 'Unlock with PIN'),
        content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _input(_pin, first: true),
              if (_editing) ...[
                const SizedBox(height: 8),
                _input(_confirmation),
              ],
              if (_error != null) ...[
                const SizedBox(height: 6),
                Text(translate(_error!),
                    style: TextStyle(color: Colors.red.shade700, fontSize: 12)),
              ],
            ]),
        actions: [
          if (widget.canRemove)
            MiaoDesktopDialogButton(
                label: translate('Remove'), onPressed: _remove),
          MiaoDesktopDialogButton(
              label: translate('Cancel'),
              onPressed: () => Navigator.pop(context)),
          MiaoDesktopDialogButton(
              label: translate(_editing ? 'Save' : 'OK'),
              onPressed: _ready ? _submit : null,
              primary: true),
        ],
      );
}

InputDecoration credentialDecoration(String? hint, {Widget? suffix}) =>
    InputDecoration(
      isDense: true,
      constraints: const BoxConstraints(minHeight: 23),
      counterText: '',
      filled: true,
      fillColor: Colors.white,
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(5),
          borderSide: const BorderSide(color: Color(0xffdedede))),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(5),
          borderSide: const BorderSide(color: Color(0xff307fff))),
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      hintText: hint,
      hintStyle: const TextStyle(color: Colors.black45, fontSize: 12),
      suffixIconConstraints: const BoxConstraints(minHeight: 22),
      suffixIcon: suffix,
    );

Future<bool> confirmCredentialRemoval(
    BuildContext context, String name, String detail) async {
  final confirmed = await showMiaoDesktopDialog<bool>(context,
      builder: (dialog) => MiaoDesktopDialog(
            title: name,
            content: Text(detail),
            actions: [
              MiaoDesktopDialogButton(
                  label: translate('Cancel'),
                  autofocus: true,
                  onPressed: () => Navigator.pop(dialog, false)),
              MiaoDesktopDialogButton(
                  label: translate('Confirm Delete'),
                  onPressed: () => Navigator.pop(dialog, true)),
            ],
          ));
  return confirmed == true;
}
