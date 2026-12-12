import 'package:flutter/material.dart';

enum HomeDestination { devices, assist, favorites, manage }

/// Desktop-only framing. Data and connection handlers are supplied by the host.
class DesktopWorkspace extends StatelessWidget {
  const DesktopWorkspace({
    super.key,
    required this.destination,
    required this.onNavigate,
    required this.label,
    required this.body,
    this.status,
    this.onSettings,
    this.onManage,
    this.showFavorites = true,
  });

  final HomeDestination destination;
  final ValueChanged<HomeDestination> onNavigate;
  final String Function(String) label;
  final Widget body;
  final Widget? status;
  final VoidCallback? onSettings;
  final VoidCallback? onManage;
  final bool showFavorites;

  static const titles = {
    HomeDestination.devices: 'All devices',
    HomeDestination.assist: 'Start assistance',
    HomeDestination.favorites: 'Favorite devices',
    HomeDestination.manage: 'Manage devices',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final primary = dark ? const Color(0xFF90B9FF) : const Color(0xFF2468DF);
    return LayoutBuilder(builder: (context, constraints) {
      final narrow = constraints.maxWidth < 650;
      Widget heading(String text) => Padding(
            padding: EdgeInsets.fromLTRB(narrow ? 3 : 10, 18, 0, 6),
            child: Text(label(text), style: theme.textTheme.labelMedium),
          );
      Widget link(HomeDestination page, IconData icon) {
        final selected = page == destination ||
            (page == HomeDestination.devices &&
                destination == HomeDestination.manage);
        return Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: ListTile(
            contentPadding: EdgeInsets.symmetric(horizontal: narrow ? 4 : 10),
            dense: true,
            visualDensity: VisualDensity.compact,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
            minLeadingWidth: 17,
            horizontalTitleGap: narrow ? 6 : 10,
            leading: Icon(icon, size: 17),
            title: Text(label(titles[page]!), maxLines: 2),
            selected: selected,
            selectedColor: primary,
            selectedTileColor: primary.withOpacity(dark ? .17 : .08),
            onTap: () => onNavigate(page),
          ),
        );
      }

      return Row(children: [
        SizedBox(
          width: narrow ? 140 : 210,
          child: Material(
            color: dark ? const Color(0xFF23252A) : const Color(0xFFF5F6F8),
            child: ListView(
              padding: EdgeInsets.symmetric(
                  horizontal: narrow ? 6 : 12, vertical: 6),
              children: [
                heading('My devices'),
                link(HomeDestination.devices, Icons.devices_outlined),
                heading('Remote assistance'),
                link(HomeDestination.assist, Icons.north_east_rounded),
                if (showFavorites)
                  link(HomeDestination.favorites, Icons.star_border_rounded),
              ],
            ),
          ),
        ),
        const VerticalDivider(width: 1, thickness: 1),
        Expanded(
          child: Material(
            color: dark ? const Color(0xFF1B1D21) : Colors.white,
            child: Column(
              children: [
                SizedBox(
                  height: 52,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    child: Row(children: [
                      Expanded(
                        child: Text(
                          label(titles[destination]!),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (onManage != null)
                        IconButton(
                          tooltip: label('Manage devices'),
                          onPressed: onManage,
                          icon: const Icon(Icons.more_horiz, size: 21),
                        ),
                      if (onSettings != null)
                        IconButton(
                          tooltip: label('Settings'),
                          onPressed: onSettings,
                          icon: const Icon(Icons.settings_outlined, size: 19),
                        ),
                    ]),
                  ),
                ),
                const Divider(height: 1, thickness: 1),
                Expanded(child: body),
                if (status != null) ...[
                  const Divider(height: 1, thickness: 1),
                  status!,
                ],
              ],
            ),
          ),
        ),
      ]);
    });
  }
}

class WorkspacePanel extends StatelessWidget {
  const WorkspacePanel({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.brightness == Brightness.dark
            ? const Color(0xFF24262B)
            : const Color(0xFFFAFBFC),
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(8),
      ),
      child: child,
    );
  }
}

class WorkspaceDeviceRow extends StatelessWidget {
  const WorkspaceDeviceRow({
    super.key,
    required this.name,
    required this.detail,
    this.icon = Icons.desktop_windows_outlined,
    this.action,
  });

  final String name;
  final String detail;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(children: [
        Icon(icon,
            size: 23,
            color: theme.brightness == Brightness.dark
                ? const Color(0xFF90B9FF)
                : const Color(0xFF2468DF)),
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 3),
              Text(detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall),
            ],
          ),
        ),
        if (action != null) action!,
      ]),
    );
  }
}

class WorkspaceAssistance extends StatelessWidget {
  const WorkspaceAssistance({
    super.key,
    required this.localDevice,
    required this.remoteDevice,
  });

  final Widget localDevice;
  final Widget remoteDevice;

  @override
  Widget build(BuildContext context) => ListView(
        primary: false,
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 24),
        children: [
          WorkspacePanel(child: localDevice),
          const SizedBox(height: 14),
          WorkspacePanel(child: remoteDevice),
        ],
      );
}

class WorkspaceDeviceSection extends StatelessWidget {
  const WorkspaceDeviceSection({
    super.key,
    required this.title,
    required this.rows,
  });

  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(title, style: Theme.of(context).textTheme.labelLarge),
          ),
          WorkspacePanel(
            child: Column(
              children: [
                for (final (index, row) in rows.indexed) ...[
                  if (index > 0)
                    const Divider(height: 1, indent: 14, endIndent: 14),
                  row,
                ],
              ],
            ),
          ),
          const SizedBox(height: 19),
        ],
      );
}
