import 'package:flutter/cupertino.dart' show CupertinoButton;
import 'package:flutter/material.dart';

import '../../common/widgets/apple_device_badge.dart';

class IosWorkspaceStyle {
  static const accent = Color(0xff317afe);
  static const gutter = 18.0;

  static ThemeData theme(ThemeData base) {
    final dark = base.brightness == Brightness.dark;
    final canvas = dark ? base.scaffoldBackgroundColor : const Color(0xfff0f4f7);
    final card = dark ? base.cardColor : Colors.white;
    final ink = base.colorScheme.onSurface;
    final blue = dark ? const Color(0xff89b4ff) : accent;
    final shape = RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius));
    return base.copyWith(
      scaffoldBackgroundColor: canvas,
      colorScheme: base.colorScheme.copyWith(primary: blue, surface: card),
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: canvas,
        foregroundColor: ink,
        elevation: 0,
        centerTitle: false,
        titleSpacing: 4,
        toolbarHeight: 62,
        titleTextStyle: base.textTheme.titleLarge?.copyWith(
            color: ink, fontSize: 22, fontWeight: FontWeight.w600),
      ),
      cardTheme: base.cardTheme.copyWith(
          color: card, elevation: 0, shape: shape, clipBehavior: Clip.antiAlias),
      bottomSheetTheme: base.bottomSheetTheme.copyWith(
        backgroundColor: card,
        modalBackgroundColor: card,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
        clipBehavior: Clip.antiAlias,
      ),
      dialogTheme: base.dialogTheme.copyWith(
        backgroundColor: card,
        shape: shape,
        titleTextStyle: base.textTheme.titleLarge?.copyWith(
            color: ink, fontSize: 19, fontWeight: FontWeight.w600),
      ),
    );
  }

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
              container: true,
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
              child: Semantics(container: true, child: trailing),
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
