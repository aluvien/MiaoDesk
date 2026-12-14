import 'package:flutter_hbb/mobile/session_metrics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Network delay includes the unit and distinguishes zero from no data',
      () {
    expect(sessionDelay('9'), '9 ms');
    expect(sessionDelay('0'), '0 ms');
    expect(sessionDelay(null), '—');
  });

  test('The mobile data estimate uses the measured stream rate', () {
    expect(sessionMegabytesPerMinute('1024.00kB/s'), '62.9');
    expect(sessionMegabytesPerMinute('13.23kB/s'), '0.8');
    expect(sessionMegabytesPerMinute('0.12kB/s'), '< 0.1');
    expect(sessionMegabytesPerMinute('0.00kB/s'), '0.0');
    expect(sessionMegabytesPerMinute(null), '—');
    expect(sessionMegabytesPerMinute('8Mbps'), '—');
  });
}
