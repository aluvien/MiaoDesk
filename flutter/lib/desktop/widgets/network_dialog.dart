import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../common.dart' show translate;
import 'miaodesk_dialog.dart';

class DesktopNetworkDialog extends StatelessWidget {
  const DesktopNetworkDialog({
    super.key,
    required this.title,
    required this.content,
    required this.onCancel,
    required this.onSave,
    this.tools = const [],
    this.saveLabel,
    this.saving = false,
  });

  final String title;
  final Widget content;
  final List<Widget> tools;
  final VoidCallback onCancel;
  final VoidCallback? onSave;
  final String? saveLabel;
  final bool saving;

  @override
  Widget build(BuildContext context) {
    final theme = ThemeData.light();
    final fieldBorder = OutlineInputBorder(
        borderRadius: BorderRadius.circular(5),
        borderSide: const BorderSide(color: Color(0xffd3d3d7)));
    return FocusScope(
      autofocus: true,
      onKeyEvent: (_, event) {
        if (event.logicalKey != LogicalKeyboardKey.escape) {
          return KeyEventResult.ignored;
        }
        if (!saving && event is KeyDownEvent) onCancel();
        return KeyEventResult.handled;
      },
      child: Theme(
        data: theme.copyWith(
          textTheme: theme.textTheme.copyWith(
              titleMedium:
                  const TextStyle(fontSize: 13, color: Colors.black87)),
          inputDecorationTheme: InputDecorationTheme(
            isDense: true,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            border: fieldBorder,
            enabledBorder: fieldBorder,
            focusedBorder: fieldBorder.copyWith(
                borderSide:
                    const BorderSide(color: Color(0xff007aff), width: 1.5)),
          ),
          iconButtonTheme: IconButtonThemeData(
            style: IconButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size.square(24),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              iconSize: 16,
            ),
          ),
        ),
        child: MiaoDesktopDialog(
          title: title,
          width: 460,
          content: content,
          actions: [
            ...tools,
            MiaoDesktopDialogButton(
                label: translate('Cancel'),
                onPressed: saving ? null : onCancel),
            if (onSave != null)
              MiaoDesktopDialogButton(
                  label: saveLabel ?? translate('Save'),
                  primary: true,
                  onPressed: saving ? null : onSave),
          ],
        ),
      ),
    );
  }
}
