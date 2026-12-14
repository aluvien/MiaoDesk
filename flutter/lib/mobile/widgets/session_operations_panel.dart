import 'dart:math' as math;

import 'package:flutter/material.dart';

class SessionOperationsPanel extends StatelessWidget {
  const SessionOperationsPanel({
    super.key,
    required this.sheet,
    required this.toolbar,
    required this.onDismiss,
  });

  final Widget sheet;
  final Widget toolbar;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    return Stack(fit: StackFit.expand, children: [
      // The gesture that closes the menu must never reach the remote desktop.
      ModalBarrier(
        onDismiss: onDismiss,
        semanticsLabel:
            MaterialLocalizations.of(context).modalBarrierDismissLabel,
      ),
      SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Flexible(
                child: LayoutBuilder(builder: (context, bounds) {
                  final width = landscape
                      ? (bounds.maxWidth / 2).clamp(320.0, 392.0)
                      : bounds.maxWidth;
                  return SizedBox(
                    width: width,
                    height: math.min(332, bounds.maxHeight),
                    child: landscape
                        ? ClipRRect(
                            borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(14)),
                            child: sheet)
                        : sheet,
                  );
                }),
              ),
              toolbar,
            ],
          ),
        ),
      ),
    ]);
  }
}
