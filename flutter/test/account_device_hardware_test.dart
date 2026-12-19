import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/models/account_device_hardware.dart';

void main() {
  test('network fixtures select known types, normalize and reject invalid MACs',
      () {
    const output = '''Hardware Port: Wi-Fi
Device: en0
Ethernet Address: 02:AB:CD:EF:00:01

Hardware Port: Ethernet
Device: en1
Ethernet Address: 02-ab-cd-ef-00-02

Hardware Port: Thunderbolt Bridge
Device: bridge0
Ethernet Address: 02:ab:cd:ef:00:03
''';
    expect(accountMacInterfaces(output), [
      {'type': 'wifi', 'mac': '02:ab:cd:ef:00:01'},
      {'type': 'ethernet', 'mac': '02:ab:cd:ef:00:02'},
    ]);
    expect(
        accountHardwareInterfaces([
          {'type': 'wifi', 'mac': 'bad'},
          {'type': 'wifi', 'mac': '02-AB-CD-EF-00-01'},
          {'type': 'ethernet', 'mac': '02:ab:cd:ef:00:01'},
        ]),
        [
          {'type': 'wifi', 'mac': '02:ab:cd:ef:00:01'},
        ]);
  });
}
