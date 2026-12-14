import 'dart:ui' show ClipOp;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart' show Obx;
import '../../common.dart';
import '../widgets/ios_workspace_style.dart';
import '../widgets/ios_workspace_tab_bar.dart';
import 'account_page.dart';
import 'connection_page.dart';
import 'devices_page.dart';

enum _Destination { devices, assistance, account }

class MobileWorkspace extends StatefulWidget {
  const MobileWorkspace({super.key, this.onChat, this.onShareScreen});

  final VoidCallback? onChat;
  final VoidCallback? onShareScreen;

  @override
  State<MobileWorkspace> createState() => _MobileWorkspaceState();
}

class _MobileWorkspaceState extends State<MobileWorkspace> {
  _Destination _selected = _Destination.devices;

  void _select(_Destination destination) {
    if (destination == _selected) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _selected = destination);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final nativeIos = isIOS && !isWeb;
    final sharedLayout = nativeIos || (isAndroid && !isWeb);
    final background = sharedLayout
        ? IosWorkspaceStyle.background(context)
        : dark
            ? theme.scaffoldBackgroundColor
            : const Color(0xfff3f6f9);
    final foreground = theme.colorScheme.onSurface;
    final labels = [
      translate('My devices'),
      translate('Remote assistance'),
      translate(sharedLayout ? 'My profile' : 'Account'),
    ];
    return PopScope(
      canPop: _selected == _Destination.devices,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _select(_Destination.devices);
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: Scaffold(
          backgroundColor: background,
          appBar: sharedLayout || _selected == _Destination.devices
              ? null
              : AppBar(
                  backgroundColor: background,
                  foregroundColor: foreground,
                  elevation: 0,
                  centerTitle: false,
                  titleSpacing: 20,
                  title: Text(labels[_selected.index],
                      style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w700, color: foreground)),
                ),
          body: SafeArea(
            bottom: false,
            child: IndexedStack(
              index: _selected.index,
              children: [
                MobileDevicesPage(
                    onAssist: () => _select(_Destination.assistance)),
                sharedLayout
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: IosWorkspaceStyle.gutter),
                            child: IosWorkspaceHeader(
                                translate('Start assistance')),
                          ),
                          Expanded(
                            child: ConnectionPage(
                                appBarActions: const [], assistanceOnly: true),
                          ),
                        ],
                      )
                    : ConnectionPage(
                        appBarActions: const [], assistanceOnly: true),
                MobileAccountPage(
                    onChat: widget.onChat, onShareScreen: widget.onShareScreen),
              ],
            ),
          ),
          bottomNavigationBar: MediaQuery.of(context).viewInsets.bottom > 0
              ? null
              : nativeIos
                  ? IosWorkspaceTabBar(
                      labels: labels,
                      selected: _selected.index,
                      dark: dark,
                      onSelected: (index) =>
                          _select(_Destination.values[index]),
                    )
                  : SafeArea(
                      minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Align(
                        heightFactor: 1,
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 276),
                          decoration: BoxDecoration(
                            color: dark ? theme.cardColor : Colors.white,
                            borderRadius: BorderRadius.circular(34),
                            boxShadow: [
                              BoxShadow(
                                color:
                                    Colors.black.withOpacity(dark ? 0.2 : 0.06),
                                blurRadius: 20,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            children: List.generate(_Destination.values.length,
                                (index) {
                              final selected = index == _selected.index;
                              final color = selected
                                  ? (dark
                                      ? const Color(0xffadcafe)
                                      : const Color(0xff317afe))
                                  : theme.colorScheme.onSurface
                                      .withOpacity(0.65);
                              final icons = [
                                Icons.devices_outlined,
                                Icons.dashboard_outlined,
                                Icons.person_outline_rounded
                              ];
                              return Expanded(
                                child: Semantics(
                                  selected: selected,
                                  button: true,
                                  label: labels[index],
                                  child: InkWell(
                                    onTap: () =>
                                        _select(_Destination.values[index]),
                                    borderRadius: BorderRadius.circular(34),
                                    child: Container(
                                      margin: const EdgeInsets.all(3),
                                      decoration: BoxDecoration(
                                        color: selected ? foreground.withOpacity(.065) : null,
                                        borderRadius: BorderRadius.circular(29),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 7, horizontal: 2),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (isAndroid && !isWeb)
                                            _workspaceIcon(
                                                _Destination.values[index],
                                                selected, color)
                                          else
                                            Icon(icons[index], color: color),
                                          const SizedBox(height: 3),
                                          ExcludeSemantics(
                                              child: Text(labels[index],
                                                  textAlign: TextAlign.center,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: theme
                                                      .textTheme.labelSmall
                                                      ?.copyWith(
                                                          color: color,
                                                          fontSize: 11,
                                                          letterSpacing: 0))),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }),
                          ),
                        ),
                      ),
                    ),
        ),
      ),
    );
  }

  Widget _workspaceIcon(_Destination tab, bool selected, Color color) {
    final icon = CustomPaint(
      size: const Size.square(22),
      painter: _WorkspaceIconPainter(tab, selected, color),
    );
    if (tab != _Destination.account || widget.onChat == null) return icon;
    return Obx(() {
      final unread = gFFI.chatModel.mobileUnreadSum.value;
      return Badge(
        isLabelVisible: unread > 0,
        smallSize: 8,
        backgroundColor: const Color(0xffff375f),
        child: Semantics(
            label: unread > 0 ? '${translate("Message center")} $unread' : null,
            child: icon),
      );
    });
  }
}

// Match the three glyphs drawn by the native iOS tab bar.
class _WorkspaceIconPainter extends CustomPainter {
  const _WorkspaceIconPainter(this.tab, this.selected, this.color);
  final _Destination tab;
  final bool selected;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.85
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    void shape(Path path) {
      if (selected) canvas.drawPath(path, Paint()..color = color);
      canvas.drawPath(path, line);
    }

    void box(double x, double y, double w, double h) => shape(Path()
      ..addRRect(RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, w, h), const Radius.circular(1.6))));
    switch (tab) {
      case _Destination.devices:
        canvas.save();
        canvas.clipRect(const Rect.fromLTRB(12, 7, 21, 17),
            clipOp: ClipOp.difference);
        box(2, 3, 15, 12);
        canvas.restore();
        canvas.drawLine(const Offset(1, 18), const Offset(11, 18), line);
        box(14, 9, 8, 12);
      case _Destination.assistance:
        box(12, 2, 10, 8);
        box(2, 14, 10, 8);
        canvas.drawPath(Path()
          ..moveTo(3, 10)
          ..quadraticBezierTo(3, 3, 8.5, 3)
          ..moveTo(21, 14)
          ..quadraticBezierTo(21, 21, 15.5, 21), line);
      case _Destination.account:
        shape(Path()..addOval(const Rect.fromLTWH(7.5, 2.5, 9, 11)));
        shape(Path()
          ..moveTo(2, 21)
          ..quadraticBezierTo(12, 13, 22, 21));
    }
  }

  @override
  bool shouldRepaint(_WorkspaceIconPainter oldDelegate) =>
      tab != oldDelegate.tab || color != oldDelegate.color ||
      selected != oldDelegate.selected;
}
