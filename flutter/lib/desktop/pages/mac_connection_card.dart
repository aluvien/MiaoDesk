import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

import '../../common.dart' show formatDurationToTime;
import '../../common/formatter/id_formatter.dart';

typedef MacAccessPermission = ({
  String id,
  String label,
  bool enabled,
  ValueChanged<bool>? change,
});

class MacConnectionCard extends StatefulWidget {
  const MacConnectionCard({
    super.key,
    required this.name,
    required this.peerId,
    required this.platform,
    required this.connected,
    this.ended = false,
    required this.permissions,
    required this.label,
    required this.onAccept,
    required this.onEnd,
    required this.onChat,
    required this.onDrag,
  });

  static const requestHeight = 215.0;
  static const connectedHeight = 158.0;

  final String name, peerId, platform;
  final bool connected, ended;
  final List<MacAccessPermission> permissions;
  final String Function(String) label;
  final VoidCallback? onAccept;
  final VoidCallback onEnd, onChat, onDrag;

  @override
  State<MacConnectionCard> createState() => _MacConnectionCardState();
}

class _MacConnectionCardState extends State<MacConnectionCard> {
  final _elapsed = ValueNotifier(Duration.zero);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.connected && !widget.ended) _startClock();
  }

  @override
  void didUpdateWidget(MacConnectionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.ended) {
      _timer?.cancel();
    } else if (widget.connected && !oldWidget.connected) {
      _startClock();
    }
  }

  void _startClock() {
    final clock = Stopwatch()..start();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      _elapsed.value = clock.elapsed;
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _elapsed.dispose();
    super.dispose();
  }

  static const blue = Color(0xff087afa);
  bool get _dark => Theme.of(context).brightness == Brightness.dark;
  Color get _ink => _dark ? Colors.white : const Color(0xff1d1d1f);
  Color get _grey => _dark ? Colors.white70 : const Color(0xff707076);
  Color get _tint => _dark ? Colors.white10 : const Color(0xfff4f4f6);

  IconData get _icon {
    final name = widget.platform.toLowerCase();
    if (name.startsWith('ipad')) return Icons.tablet_mac_rounded;
    if (name.startsWith('iphone') || name == 'ios') {
      return Icons.phone_iphone_rounded;
    }
    if (name.startsWith('android')) return Icons.phone_android_rounded;
    if (name.startsWith('mac') || name == 'darwin') {
      return Icons.desktop_mac_outlined;
    }
    if (name == 'windows' || name == 'linux') {
      return Icons.desktop_windows_outlined;
    }
    return Icons.devices_outlined;
  }

  Widget _title() {
    final connected = widget.connected && !widget.ended;
    return Container(
      height: 35,
      decoration: BoxDecoration(
        color: _tint,
        border:
            Border(bottom: BorderSide(color: _ink.withOpacity(.08), width: .5)),
      ),
      child: Stack(alignment: Alignment.center, children: [
        Positioned.fill(
            child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (_) => widget.onDrag(),
          child: Padding(
            // Keep the native traffic lights and the chat hit area clear.
            padding: EdgeInsets.only(
                left: defaultTargetPlatform == TargetPlatform.macOS ? 78 : 46,
                right: 46),
            child: Center(
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (connected) ...[
                          const DecoratedBox(
                              decoration: BoxDecoration(
                                  color: Color(0xff29c65a),
                                  shape: BoxShape.circle),
                              child: SizedBox.square(dimension: 9)),
                          const SizedBox(width: 6),
                        ],
                        Text(
                            widget.label(widget.ended
                                ? 'Disconnected'
                                : connected
                                    ? 'Connected'
                                    : 'Request access to your device'),
                            style: TextStyle(
                                color: _ink,
                                fontSize: 13,
                                fontWeight: FontWeight.w600)),
                        if (connected) ...[
                          const SizedBox(width: 8),
                          ValueListenableBuilder<Duration>(
                              valueListenable: _elapsed,
                              builder: (_, time, __) => Text(
                                  formatDurationToTime(time),
                                  style: TextStyle(
                                      color: _ink,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures()
                                      ]))),
                        ],
                      ],
                    ))),
          ),
        )),
        if (connected)
          Positioned(
              right: 7,
              child: IconButton(
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints.tightFor(width: 34, height: 34),
                  splashRadius: 15,
                  tooltip: widget.label('Chat'),
                  onPressed: widget.onChat,
                  icon: Icon(Icons.sms_outlined,
                      semanticLabel: widget.label('Chat'),
                      color: blue,
                      size: 20))),
      ]),
    );
  }

  Widget _identity() => SizedBox(
      height: widget.connected ? 70 : 75,
      child: Row(children: [
        Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
                color: blue.withOpacity(_dark ? .19 : .10),
                borderRadius: BorderRadius.circular(14)),
            child: Icon(_icon, color: blue, size: 33)),
        const SizedBox(width: 12),
        Expanded(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              Tooltip(
                  message: widget.name,
                  child: Text(widget.name,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: _ink))),
              const SizedBox(height: 3),
              FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('ID ${formatID(widget.peerId)}',
                      maxLines: 1,
                      style: TextStyle(fontSize: 13, color: _grey))),
            ])),
        if (widget.connected) ...[
          const SizedBox(width: 6),
          ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 85),
              child: widget.ended
                  ? _button('Close', widget.onEnd, _tint, _ink)
                  : _button(
                      'Disconnect',
                      widget.onEnd,
                      const Color(0xffff3b30).withOpacity(.12),
                      _dark
                          ? const Color(0xffff8480)
                          : const Color(0xffce312d))),
        ],
      ]));

  static const _icons = {
    'keyboard': Icons.keyboard_outlined,
    'clipboard': Icons.content_paste_rounded,
    'audio': Icons.volume_up_outlined,
    'file': Icons.drive_file_move_outline,
    'restart': Icons.restart_alt_rounded,
    'recording': Icons.videocam_outlined,
    'privacy_mode': Icons.visibility_off_outlined,
    'block_input': Icons.block,
  };

  Widget _permission(int i) {
    final item = widget.permissions[i];
    final active = item.enabled;
    final action = item.change;
    return Semantics(
        toggled: active,
        label: item.label,
        child: Tooltip(
          message: item.label,
          excludeFromSemantics: true,
          waitDuration: const Duration(milliseconds: 240),
          child: SizedBox.square(
              dimension: widget.permissions.length > 7 ? 30 : 33,
              child: Material(
                  color: active
                      ? (action == null ? blue.withOpacity(.48) : blue)
                      : _tint,
                  borderRadius: BorderRadius.circular(8),
                  clipBehavior: Clip.antiAlias,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    onPressed: action == null ? null : () => action(!active),
                    hoverColor: active ? Colors.white24 : blue.withOpacity(.1),
                    splashRadius: 17,
                    icon: Icon(_icons[item.id] ?? Icons.security_outlined,
                        color: active ? Colors.white : _grey, size: 19),
                  ))),
        ));
  }

  Widget _button(String key, VoidCallback action, Color fill, Color ink) =>
      TextButton(
          onPressed: action,
          style: TextButton.styleFrom(
            foregroundColor: ink,
            backgroundColor: fill,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            visualDensity: VisualDensity.standard,
            minimumSize: Size(80, widget.connected ? 27 : 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
          ),
          child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(widget.label(key),
                  style: TextStyle(
                      fontSize: widget.connected ? 13 : 14,
                      fontWeight: FontWeight.w500))));

  @override
  Widget build(BuildContext context) {
    return Material(
      color: _dark ? const Color(0xff242426) : Colors.white,
      child: SingleChildScrollView(
          primary: false,
          child: Column(children: [
            _title(),
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Column(children: [
                  _identity(),
                  if (!widget.ended) ...[
                    const SizedBox(height: 5),
                    Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: List.generate(
                            widget.permissions.length, _permission)),
                  ],
                  if (!widget.connected) ...[
                    const SizedBox(height: 18),
                    Row(children: [
                      Expanded(
                          child: _button(
                              'Dismiss',
                              widget.onEnd,
                              _dark ? Colors.white12 : const Color(0xffe9e9ec),
                              _ink)),
                      if (widget.onAccept != null) ...[
                        const SizedBox(width: 12),
                        Expanded(
                            child: _button('Accept', widget.onAccept!, blue,
                                Colors.white)),
                      ],
                    ]),
                  ],
                ])),
          ])),
    );
  }
}
