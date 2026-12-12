import 'package:flutter/cupertino.dart' show CupertinoButton;
import 'package:flutter/material.dart';

import '../../common/widgets/apple_device_badge.dart';

class IosWorkspaceStyle {
  static const gutter = 18.0;
  static const radius = 16.0;

  static bool _isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color background(BuildContext context) => _isDark(context)
      ? Theme.of(context).scaffoldBackgroundColor
      : const Color(0xfff0f4f7);

  static Color surface(BuildContext context) =>
      _isDark(context) ? Theme.of(context).cardColor : Colors.white;

  static Color secondaryText(BuildContext context) => _isDark(context)
      ? Theme.of(context).colorScheme.onSurfaceVariant
      : const Color(0xff707478);

  static Color controlFill(BuildContext context) => _isDark(context)
      ? Theme.of(context).colorScheme.surfaceContainerHighest
      : const Color(0xfff0f4f7);

  static Color filterFill(BuildContext context) =>
      _isDark(context) ? controlFill(context) : const Color(0xffe5e8ed);

  static Color divider(BuildContext context) => _isDark(context)
      ? Theme.of(context).dividerColor
      : const Color(0xffe7edf2);

  static TextStyle pageTitle(BuildContext context) =>
      (Theme.of(context).textTheme.headlineSmall ?? const TextStyle()).copyWith(
        color: Theme.of(context).colorScheme.onSurface,
        fontSize: 23,
        fontWeight: FontWeight.w600,
        height: 1.2,
      );
}

class IosWorkspaceHeader extends StatelessWidget {
  const IosWorkspaceHeader(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 17),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Padding(
                padding: const EdgeInsets.only(top: 2.5),
                child: Text(title, style: IosWorkspaceStyle.pageTitle(context)),
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * 0.42),
              child: trailing,
            ),
          ],
        ]),
      ),
    );
  }
}

class IosDeviceFilterButton extends StatelessWidget {
  const IosDeviceFilterButton(
      {super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => CupertinoButton(
        padding: EdgeInsets.zero,
        alignment: Alignment.centerRight,
        onPressed: onTap,
        child: Container(
          alignment: Alignment.center,
          height: 27,
          width: 97,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            color: IosWorkspaceStyle.filterFill(context),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const PairedDevicesIcon(size: 15),
            const SizedBox(width: 4),
            Flexible(
              child: Text(label,
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontSize: 13, fontWeight: FontWeight.w400, height: 1.2),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
            ),
          ]),
        ),
      );
}
