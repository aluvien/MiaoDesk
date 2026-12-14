import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

class SessionConfirmation extends StatelessWidget {
  const SessionConfirmation({
    super.key,
    required this.title,
    this.message,
    required this.cancelLabel,
    required this.confirmLabel,
    required this.onCancel,
    required this.onConfirm,
  });

  final String title;
  final String? message;
  final String cancelLabel;
  final String confirmLabel;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    return BlockSemantics(
      // The session overlay shares a navigator with an already focused route.
      child: FocusScope(
        child: Focus(
          autofocus: true,
          onKeyEvent: (_, event) {
            if (event.logicalKey != LogicalKeyboardKey.escape) {
              return KeyEventResult.ignored;
            }
            if (event is KeyDownEvent) onCancel();
            return KeyEventResult.handled;
          },
          child: CupertinoAlertDialog(
            title: Text(title),
            content: message == null ? null : Text(message!),
            actions: [
              CupertinoDialogAction(
                isDefaultAction: true,
                onPressed: onCancel,
                child: Text(cancelLabel),
              ),
              CupertinoDialogAction(
                isDestructiveAction: true,
                onPressed: onConfirm,
                child: Text(confirmLabel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
