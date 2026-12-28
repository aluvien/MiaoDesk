import '../../common/widgets/ime_enter_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../common.dart' show translate;
import 'desktop_credentials.dart' show credentialDecoration;
import 'miaodesk_dialog.dart';

// Account flows run in the existing dialog overlay, outside a DialogRoute.
class DesktopAccountDialog extends StatelessWidget {
  const DesktopAccountDialog({
    super.key,
    required this.title,
    required this.content,
    required this.onCancel,
    this.submitLabel,
    this.onSubmit,
    this.autofocusSubmit = false,
    this.autofocusCancel = false,
    this.fieldEnter,
  });

  final String title;
  final Widget content;
  final VoidCallback onCancel;
  final String? submitLabel;
  final VoidCallback? onSubmit;
  final bool autofocusSubmit;
  final bool autofocusCancel;
  final KeyEventResult Function(KeyEvent)? fieldEnter;

  @override
  Widget build(BuildContext context) {
    final field = credentialDecoration(null);
    final theme = Theme.of(context);
    const text = TextStyle(color: Color(0xff252525), fontSize: 13);
    return FocusScope(
      autofocus: true,
      onKeyEvent: (_, event) {
        final key = event.logicalKey;
        if (key == LogicalKeyboardKey.escape) {
          if (event is KeyDownEvent) onCancel();
          return KeyEventResult.handled;
        }
        if ((key == LogicalKeyboardKey.enter ||
                key == LogicalKeyboardKey.numpadEnter) &&
            FocusManager.instance.primaryFocus?.context
                    ?.findAncestorWidgetOfExactType<EditableText>() !=
                null) {
          if (ImeEnterGuard.blocksAction) return KeyEventResult.skipRemainingHandlers;
          final handle = fieldEnter;
          if (handle != null) return handle(event);
          if (event is KeyDownEvent) onSubmit?.call();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: MiaoDesktopDialog(
        title: title,
        width: fieldEnter == null ? 392 : 344,
        content: Theme(
          data: theme.copyWith(
            visualDensity: VisualDensity.compact,
            textTheme:
                theme.textTheme.copyWith(titleMedium: text, bodyLarge: text),
            inputDecorationTheme: InputDecorationTheme(
              isDense: true,
              filled: true,
              fillColor: field.fillColor,
              enabledBorder: field.enabledBorder,
              focusedBorder: field.focusedBorder,
              labelStyle: field.hintStyle,
              hintStyle: field.hintStyle,
              helperStyle: field.hintStyle,
              floatingLabelBehavior: FloatingLabelBehavior.never,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              prefixIconColor: const Color(0xff747478),
              suffixIconColor: const Color(0xff747478),
            ),
            iconButtonTheme: IconButtonThemeData(
              style:
                  IconButton.styleFrom(iconSize: 16, padding: EdgeInsets.zero),
            ),
          ),
          child: ImeEnterGuard(child: content),
        ),
        actions: [
          MiaoDesktopDialogButton(
            label: translate('Cancel'),
            autofocus: autofocusCancel,
            onPressed: onCancel,
          ),
          if (submitLabel != null)
            MiaoDesktopDialogButton(
              label: submitLabel!,
              primary: true,
              autofocus: autofocusSubmit,
              onPressed: onSubmit,
            ),
        ],
      ),
    );
  }
}
