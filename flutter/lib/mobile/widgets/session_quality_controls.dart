import 'package:flutter/cupertino.dart';
import 'package:flutter_hbb/common.dart' show translate;
import 'package:flutter_hbb/consts.dart';

class SessionQualityControls extends StatefulWidget {
  const SessionQualityControls({
    super.key,
    required this.initialQuality,
    required this.initialFps,
    required this.allowMoreQuality,
    required this.allowFps,
    required this.onQualityChanged,
    required this.onFpsChanged,
    this.textStyle = const TextStyle(fontSize: 14, color: CupertinoColors.white),
  });

  final double initialQuality;
  final double initialFps;
  final bool allowMoreQuality;
  final bool allowFps;
  final ValueChanged<int> onQualityChanged;
  final ValueChanged<int> onFpsChanged;
  final TextStyle textStyle;

  @override
  State<SessionQualityControls> createState() => _SessionQualityControlsState();
}

class _SessionQualityControlsState extends State<SessionQualityControls> {
  static const _blue = Color(0xff3a7bfd);
  late double quality;
  late double fps;
  bool more = false;

  void _readQuality() {
    final value = widget.initialQuality;
    final max = widget.allowMoreQuality ? kMaxMoreQuality : kMaxQuality;
    quality = value >= kMinQuality && value <= max ? value : kDefaultQuality;
    more = widget.allowMoreQuality && (more || quality > kMaxQuality);
  }

  void _readFps() {
    final value = widget.initialFps;
    fps = value >= kMinFps && value <= kMaxFps ? value : kDefaultFps;
  }

  @override
  void initState() {
    super.initState();
    _readQuality();
    _readFps();
  }

  @override
  void didUpdateWidget(SessionQualityControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialQuality != oldWidget.initialQuality ||
        widget.allowMoreQuality != oldWidget.allowMoreQuality) {
      _readQuality();
    }
    if (widget.initialFps != oldWidget.initialFps) _readFps();
  }

  void _toggleMore(bool enabled) {
    final clip = !enabled && quality > kMaxQuality;
    setState(() {
      more = enabled;
      if (clip) quality = kMaxQuality;
    });
    if (clip) widget.onQualityChanged(quality.round());
  }

  // CupertinoSlider otherwise announces the thumb position, and an
  // accessibility adjustment never triggers its drag-end callback.
  Widget _slider(String label, String suffix, CupertinoSlider slider) {
    final step = (slider.max - slider.min) / slider.divisions!;
    final up = (slider.value + step).clamp(slider.min, slider.max).toDouble();
    final down = (slider.value - step).clamp(slider.min, slider.max).toDouble();
    String format(double value) => '${value.round()}$suffix';
    void commit(double value) {
      if (value == slider.value) return;
      slider.onChanged!(value);
      slider.onChangeEnd!(value);
    }

    return Semantics(
      container: true,
      excludeSemantics: true,
      slider: true,
      label: translate(label),
      value: format(slider.value),
      increasedValue: format(up),
      decreasedValue: format(down),
      onIncrease: () => commit(up),
      onDecrease: () => commit(down),
      child: slider,
    );
  }

  @override
  Widget build(BuildContext context) {
    final max = more ? kMaxMoreQuality : kMaxQuality;
    return DefaultTextStyle(
      style: widget.textStyle,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(
              child: Text('${translate("Image Quality")}  ${quality.round()}%')),
          if (widget.allowMoreQuality) ...[
            Text(translate('More')),
            const SizedBox(width: 6),
            CupertinoSwitch(
              value: more,
              activeColor: _blue,
              onChanged: _toggleMore,
            ),
          ],
        ]),
        SizedBox(
          width: double.infinity,
          child: _slider(
            'Image Quality',
            '%',
            CupertinoSlider(
              activeColor: _blue,
              min: kMinQuality,
              max: max,
              divisions: ((max - kMinQuality) / (more ? 10 : 5)).round(),
              value: quality,
              onChanged: (v) => setState(() => quality = v),
              onChangeEnd: (v) => widget.onQualityChanged(v.round()),
            ),
          ),
        ),
        if (widget.allowFps)
          Row(children: [
            Text('${translate("FPS")}  ${fps.round()}'),
            Expanded(
              child: _slider(
                'FPS',
                '',
                CupertinoSlider(
                  activeColor: _blue,
                  min: kMinFps,
                  max: kMaxFps,
                  divisions: ((kMaxFps - kMinFps) / 5).round(),
                  value: fps,
                  onChanged: (v) => setState(() => fps = v),
                  onChangeEnd: (v) => widget.onFpsChanged(v.round()),
                ),
              ),
            ),
          ]),
      ]),
    );
  }
}
