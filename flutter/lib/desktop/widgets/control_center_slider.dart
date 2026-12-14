part of 'remote_toolbar.dart';

class _SessionSlider extends StatefulWidget {
  const _SessionSlider({
    required super.key,
    required this.label,
    required this.read,
    required this.write,
    this.minimum = 0,
  });

  final String label;
  final Future<int?> Function() read;
  final Future<int?> Function(int) write;
  final int minimum;

  @override
  State<_SessionSlider> createState() => _SessionSliderState();
}

class _SessionSliderState extends State<_SessionSlider> {
  late final _initial = widget.read();
  int? _value;
  bool _writing = false;

  Future<void> _change(double value) async {
    final percent = value.round();
    if (_value == percent) return;
    setState(() => _value = percent);
    // Don't let an older native write overtake the final position of a drag.
    if (_writing) return;
    _writing = true;
    try {
      while (mounted) {
        final requested = _value!;
        final applied = await widget.write(requested);
        if (!mounted) return;
        if (applied == null) {
          final actual = await widget.read();
          if (mounted) setState(() => _value = actual);
          return;
        }
        if (requested == _value) {
          if (applied != requested) setState(() => _value = applied);
          return;
        }
      }
    } finally {
      _writing = false;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<int?>(
        future: _initial,
        builder: (context, snapshot) {
          final percent = _value ?? snapshot.data;
          if (percent == null || percent < widget.minimum || percent > 100) {
            return Tooltip(
                message: translate(
                    snapshot.connectionState == ConnectionState.done
                        ? 'Not available in this version'
                        : 'Waiting'),
                child:
                    MenuItemButton(onPressed: null, child: Text(widget.label)));
          }
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            child: SizedBox(
              width: 204,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  Expanded(
                      child: Text(widget.label,
                          style: const TextStyle(fontSize: 13))),
                  Tooltip(
                    message: translate('Reset'),
                    child: TextButton(
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(40, 22),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: const TextStyle(
                            fontSize: 12,
                            fontFeatures: [FontFeature.tabularFigures()]),
                      ),
                      onPressed: percent == 100 ? null : () => _change(100),
                      child: Text('$percent%'),
                    ),
                  ),
                ]),
                Semantics(
                  label: widget.label,
                  child: SizedBox(
                    height: 26,
                    width: double.infinity,
                    child: Slider.adaptive(
                      min: widget.minimum.toDouble(),
                      max: 100,
                      value: percent.toDouble(),
                      activeColor: const Color(0xff007aff),
                      onChanged: _change,
                    ),
                  ),
                ),
              ]),
            ),
          );
        },
      );
}
