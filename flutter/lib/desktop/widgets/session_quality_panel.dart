import 'package:flutter/material.dart';

import '../../common.dart' show translate;
import '../../models/model.dart' show QualityMonitorModel;

class SessionQualityPanel extends StatelessWidget {
  const SessionQualityPanel(this.monitor, {super.key});

  final QualityMonitorModel monitor;

  String _measure(String? raw, String unit) {
    final value = int.tryParse(raw ?? '');
    return value == null || value < 0 ? '—' : '$value $unit';
  }

  Widget _metric(String label, String? value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(
            flex: 2,
            child: Text(translate(label),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xffc6c6cb))),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: Text(value == null || value.isEmpty ? '—' : value,
                textAlign: TextAlign.end, overflow: TextOverflow.ellipsis),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: monitor,
        builder: (_, __) {
          if (!monitor.show) return const SizedBox.shrink();
          final data = monitor.data;
          final codec = [data.codecFormat, data.chroma]
              .whereType<String>()
              .where((v) => v.isNotEmpty)
              .join(' · ');
          return Container(
            width: 184,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0xd1202024),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white24, width: 0.5),
            ),
            child: DefaultTextStyle(
              style: const TextStyle(
                  fontSize: 12,
                  color: Colors.white,
                  fontFeatures: [FontFeature.tabularFigures()]),
              maxLines: 1,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                _metric('Delay', _measure(data.delay, 'ms')),
                _metric('Speed', data.speed),
                _metric('FPS', data.fps),
                _metric('Bitrate', _measure(data.targetBitrate, 'kbps')),
                _metric('Codec', codec),
              ]),
            ),
          );
        },
      );
}
