import '../../common/widgets/ime_enter_guard.dart';
import 'package:flutter/material.dart';

import '../../common.dart' show translate;
import '../../common/widgets/custom_password.dart';
import '../../consts.dart' show kCommConfKeyLang;
import '../../models/platform_model.dart' show bind, localeName;
import '../pages/mac_workspace_style.dart';
import 'desktop_credentials.dart';
import 'miaodesk_dialog.dart';

class CustomVerificationCodeDialog extends StatefulWidget {
  const CustomVerificationCodeDialog({
    super.key,
    required this.localPasswordSet,
    required this.presetPassword,
    required this.save,
    required this.maxLength,
    this.inactiveMethod,
    this.customCodeRequired = false,
  });

  final bool localPasswordSet, presetPassword;
  final bool customCodeRequired;
  final int maxLength;
  final String? inactiveMethod;
  final Future<bool> Function(String) save;

  @override
  State<CustomVerificationCodeDialog> createState() =>
      _CustomVerificationCodeDialogState();
}

class _CustomVerificationCodeDialogState
    extends State<CustomVerificationCodeDialog> {
  final _code = TextEditingController();
  final _confirm = TextEditingController();
  final _confirmFocus = FocusNode();
  bool _saving = false, _failed = false;

  @override
  void dispose() {
    _code.dispose();
    _confirm.dispose();
    _confirmFocus.dispose();
    super.dispose();
  }

  String get _value => _code.text.trim();
  bool get _lengthOk {
    final length = _value.characters.length;
    return length >= 8 && length <= widget.maxLength;
  }

  bool get _digit => DigitValidationRule().validate(_value);
  bool get _letters =>
      UppercaseValidationRule().validate(_value) &&
      LowercaseValidationRule().validate(_value);
  bool get _valid => _lengthOk && _digit && _letters;
  bool get _matches => _confirm.text.trim() == _value;

  void _save() {
    // A keyboard action can arrive before the last edit has rebuilt the dialog.
    if (_valid && _matches) _submit(_value);
  }

  ({String hidden, String remove}) get _codeLabels {
    final lang = bind.mainGetLocalOption(key: kCommConfKeyLang);
    final language = (lang.isEmpty || lang == 'default' ? localeName : lang)
        .toLowerCase();
    if (language.startsWith('zh')) {
      return translate('Verification code') == '驗證碼'
          ? (hidden: '已設定自訂驗證碼（已隱藏）', remove: '確定要刪除自訂驗證碼嗎？')
          : (hidden: '已设置自定义验证码（已隐藏）', remove: '确定要删除自定义验证码吗？');
    }
    if (language.startsWith('en')) {
      return (
        hidden: 'Custom verification code is set (hidden).',
        remove: 'Delete the custom verification code?',
      );
    }
    return (
      hidden: translate('password-hidden-tip'),
      remove: '${translate("Confirm Delete")} · ${translate("Verification code")}',
    );
  }

  Future<void> _remove() async {
    final question = _codeLabels.remove;
    final confirmed = await confirmCredentialRemoval(
        context,
        widget.customCodeRequired ? question : translate('Verification code'),
        widget.customCodeRequired
            ? translate(
                'Removing this code restores the preset password, if available. Otherwise, new connections cannot use a password.')
            : question);
    if (mounted && confirmed) await _submit('');
  }

  Future<void> _submit(String value) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      if (await widget.save(value)) {
        if (mounted) Navigator.pop(context, value.isNotEmpty);
        return;
      }
    } catch (_) {
      // The bridge can fail before the service acknowledges the change.
    }
    if (mounted) {
      setState(() {
        _saving = false;
        _failed = true;
      });
    }
  }

  Widget _badge(String label, bool met) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(
            color: met ? const Color(0xff16855c) : const Color(0xff6b7078),
            borderRadius: BorderRadius.circular(5)),
        child: Text(translate(label),
            style: const TextStyle(
                fontSize: 11.5,
                height: 1.3,
                fontWeight: FontWeight.w600,
                color: Colors.white)),
      );

  Widget _field(TextEditingController controller, {String? hint}) {
    final first = controller == _code;
    final field = TextField(
        controller: controller,
        autofocus: first,
        focusNode: first ? null : _confirmFocus,
        readOnly: _saving,
        maxLength: widget.maxLength,
        obscureText: true,
        autocorrect: false,
        enableSuggestions: false,
        cursorColor: macBlue,
        style:
            const TextStyle(fontSize: 13, height: 1.23, color: Colors.black87),
        decoration: credentialDecoration(hint,
            suffix: first && widget.localPasswordSet && _code.text.isEmpty
                ? TextButton(
                    onPressed: _saving ? null : _remove,
                    style: TextButton.styleFrom(
                        minimumSize: const Size(0, 22),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        foregroundColor: Colors.red.shade700),
                    child: Text(translate('Remove')))
                // Keep the suffix minimum height when the remove button hides.
                : const SizedBox.shrink()),
        textInputAction: first ? TextInputAction.next : TextInputAction.done,
        onEditingComplete: first
            ? () {
                if (!ImeEnterGuard.blocksAction && _valid) _confirmFocus.requestFocus();
              }
            : () { if (!ImeEnterGuard.blocksAction) _save(); },
        onChanged: (_) => setState(() {
              if (first) _confirm.clear();
              _failed = false;
            }));
    return Semantics(
        label: first
            ? translate('Verification code')
            : controller.text.isEmpty
                ? null
                : translate('Confirmation'),
        child: ImeEnterGuard(child: field));
  }

  @override
  Widget build(BuildContext context) {
    final valid = _valid;
    final matches = _matches;
    final status = widget.localPasswordSet
        ? _codeLabels.hidden
        : widget.presetPassword
            ? translate('preset-password-in-use-tip')
            : null;
    return PopScope(
        canPop: !_saving,
        child: MiaoDesktopDialog(
          title: translate('Set custom verification code'),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _field(_code, hint: status),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 4, children: [
                _badge(
                    _value.characters.length > 16
                        ? 'length>=8'
                        : '8–16 characters recommended',
                    _lengthOk),
                _badge('digit', _digit),
                _badge('Uppercase and lowercase letters', _letters)
              ]),
              if (valid) ...[
                const SizedBox(height: 8),
                _field(_confirm, hint: translate('Confirmation')),
              ],
              if (widget.inactiveMethod != null) ...[
                const SizedBox(height: 6),
                Text(
                    '${translate('Verification method')} · ${translate(widget.inactiveMethod!)}',
                    style:
                        const TextStyle(fontSize: 11, color: Colors.black54)),
              ],
              if (_failed ||
                  (valid && !_value.startsWith(_confirm.text.trim()))) ...[
                const SizedBox(height: 6),
                macLabel(
                    _failed
                        ? 'Operation failed'
                        : 'The confirmation is not identical.',
                    size: 12,
                    color: Colors.red.shade700),
              ],
            ],
          ),
          actions: [
            MiaoDesktopDialogButton(
                label: translate('Cancel'),
                onPressed: _saving ? null : () => Navigator.pop(context)),
            MiaoDesktopDialogButton(
                label: translate('Save'),
                onPressed: valid && matches && !_saving ? _save : null,
                primary: true),
          ],
        ));
  }
}
