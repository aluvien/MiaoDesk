import 'package:flutter_hbb/mobile/session_metrics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only a session-owned screen follows phone rotation', () {
    for (final owner in [null, '', 'other', 'virtual']) {
      expect(
          sessionRotationTarget(
              display: 'virtual',
              virtualDisplay: owner,
              current: (1920, 1080),
              portrait: true,
              available: [(1080, 1920)]),
          owner == 'virtual' ? (1080, 1920) : null);
    }
  });

  test('preserves the chosen size and requires an advertised counterpart', () {
    for (final size in [(2560, 1440), (3840, 2160)]) {
      for (final supported in [true, false]) {
        expect(
            sessionRotationTarget(
                display: 'virtual',
                virtualDisplay: 'virtual',
                current: (size.$2, size.$1),
                portrait: false,
                available: [if (supported) size, (1920, 1080)]),
            supported ? size : null);
      }
    }
  });
}
