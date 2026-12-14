import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/widgets/apple_device_badge.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Apple badges distinguish iPads from iPhones', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Row(children: [
        AppleDeviceBadge(platform: 'iPadOS', online: false),
        AppleDeviceBadge(platform: 'iOS'),
      ]),
    ));

    for (final (platform, icon) in [
      ('iPadOS', Icons.tablet_mac),
      ('iOS', Icons.phone_iphone),
    ]) {
      final badge = find.bySemanticsLabel(platform);
      expect(find.descendant(of: badge, matching: find.byIcon(icon)),
          findsOneWidget);
      expect(find.descendant(of: badge, matching: find.byType(SvgPicture)),
          findsOneWidget);
    }
  });

  test('Mobile previews distinguish peer platforms without a wallpaper', () {
    for (final mac in ['Mac OS', 'macOS', 'Darwin']) {
      expect(mobileDeviceIcon(mac), Icons.laptop_mac_rounded);
    }
    expect(mobileDeviceIcon('Linux'), Icons.terminal_rounded);
    expect(mobileDeviceIcon('Windows'), Icons.desktop_windows_rounded);
    expect(mobileDeviceIcon('Android'), Icons.phone_android_rounded);
    expect(mobileDeviceIcon('iPadOS'), Icons.tablet_mac);
    expect(mobileDeviceIcon('iOS'), Icons.phone_iphone);
    expect(mobileDeviceIcon(''), Icons.devices_other_rounded);
  });
}
