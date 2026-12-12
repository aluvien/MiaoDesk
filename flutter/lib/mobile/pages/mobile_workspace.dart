import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    return WillPopScope(
      onWillPop: () async {
        if (_selected == _Destination.devices) return true;
        _select(_Destination.devices);
        return false;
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
}
