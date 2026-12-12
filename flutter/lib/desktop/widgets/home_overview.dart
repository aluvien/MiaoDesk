import 'package:flutter/material.dart';

/// Local-device ID with a visible copy button.
class DesktopHomeDeviceCard extends StatelessWidget {
  const DesktopHomeDeviceCard({
    super.key,
    required this.label,
    required this.copyLabel,
    required this.onCopy,
    required this.idField,
  });

  final String label;
  final String copyLabel;
  final VoidCallback onCopy;
  final Widget idField;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 12),
      padding: const EdgeInsets.fromLTRB(10, 8, 6, 6),
      decoration: BoxDecoration(
          color: theme.scaffoldBackgroundColor,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: theme.dividerColor)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelMedium),
          Row(
            children: [
              Expanded(child: idField),
              IconButton(
                tooltip: copyLabel,
                onPressed: onCopy,
                icon: const Icon(Icons.content_copy_outlined, size: 16),
                iconSize: 16,
                constraints:
                    const BoxConstraints.tightFor(width: 30, height: 30),
                padding: EdgeInsets.zero,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Compact notice with actions accessible at narrow window sizes.
class DesktopHomeNotice extends StatelessWidget {
  const DesktopHomeNotice({
    super.key,
    required this.title,
    required this.content,
    required this.actions,
    this.onClose,
    this.closeLabel,
    this.topSpacing = 12,
  });

  final String title;
  final String content;
  final List<Widget> actions;
  final VoidCallback? onClose;
  final String? closeLabel;
  final double topSpacing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      margin: EdgeInsets.fromLTRB(12, topSpacing, 12, 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.info_outline, size: 15, color: colors.primary),
            const SizedBox(width: 6),
            Expanded(
              child: Text(title, style: theme.textTheme.labelLarge),
            ),
            if (onClose != null)
              IconButton(
                onPressed: onClose,
                tooltip: closeLabel,
                icon: const Icon(Icons.close, size: 14),
                padding: EdgeInsets.zero,
                constraints:
                    const BoxConstraints.tightFor(width: 22, height: 22),
              ),
          ]),
          if (content.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(content, style: theme.textTheme.bodySmall),
            ),
          if (actions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(spacing: 6, children: actions),
            ),
        ],
      ),
    );
  }
}
