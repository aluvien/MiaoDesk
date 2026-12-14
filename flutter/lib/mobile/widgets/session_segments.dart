import 'package:flutter/material.dart';

/// Segments in the remote overlay share a fixed dark palette with the keyboard.
class SessionSegments extends StatelessWidget {
  const SessionSegments({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.disabled = const {},
    this.captions,
    this.unavailable = '',
  }) : assert(captions == null || captions.length == labels.length);

  final List<String> labels;
  final List<String>? captions;
  final int selected;
  final ValueChanged<int> onSelected;
  final Set<int> disabled;
  final String unavailable;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xff5a5b5f),
      borderRadius: BorderRadius.circular(9),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Material(
          color: const Color(0xff33383e),
          borderRadius: BorderRadius.circular(4),
          clipBehavior: Clip.antiAlias,
          child: Row(children: [
            for (var index = 0; index < labels.length; index++)
              Expanded(child: _segment(index)),
          ]),
        ),
      ),
    );
  }

  Widget _segment(int index) {
    final enabled = !disabled.contains(index);
    final active = index == selected;
    final color = !enabled
        ? Colors.white38
        : active
            ? Colors.white
            : Colors.white70;
    return Semantics(
      button: true,
      selected: active,
      enabled: enabled,
      inMutuallyExclusiveGroup: true,
      child: Tooltip(
        triggerMode: TooltipTriggerMode.tap,
        message: enabled ? '' : unavailable,
        excludeFromSemantics: captions?[index] == unavailable,
        child: Material(
          color:
              active && enabled ? const Color(0xff3a7bfd) : Colors.transparent,
          borderRadius: BorderRadius.circular(4),
          child: InkWell(
            onTap: enabled ? () => onSelected(index) : null,
            child: SizedBox(
              height: 44,
              child: Stack(alignment: Alignment.center, children: [
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 3, vertical: 5),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(labels[index],
                          style: TextStyle(fontSize: 14, color: color)),
                      if (captions != null && captions![index].isNotEmpty)
                        Text(captions![index],
                            style: TextStyle(fontSize: 10, color: color)),
                    ]),
                  ),
                ),
                if (active)
                  Positioned(
                    bottom: 5,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                          color: color, borderRadius: BorderRadius.circular(1)),
                      child: const SizedBox(width: 7, height: 2),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
