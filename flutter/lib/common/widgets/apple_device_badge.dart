import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../consts.dart';

class AppleDeviceBadge extends StatelessWidget {
  const AppleDeviceBadge(
      {super.key, required this.platform, this.size = 18, this.online = true});

  final String platform;
  final double size;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final asset = switch (platform) {
      kPeerPlatformMacOS || 'macOS' || 'Darwin' => 'mac',
      kPeerPlatformWindows => 'win',
      kPeerPlatformAndroid => 'android',
      kPeerPlatformLinux => 'linux',
      _ => null,
    };
    final mobile = platform == 'iOS' || platform == 'iPadOS';
    return Semantics(
      label: platform,
      image: true,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: online ? const Color(0xff3282ff) : const Color(0xffb0afb5),
          borderRadius: BorderRadius.circular(size * .15),
        ),
        child: asset != null
            ? SvgPicture.asset('assets/$asset.svg',
                width: size * .68, height: size * .68)
            : mobile
                ? SizedBox.square(
                    dimension: size * .78,
                    child: Stack(children: [
                      Icon(
                          platform == 'iPadOS'
                              ? Icons.tablet_mac
                              : Icons.phone_iphone,
                          color: Colors.white,
                          size: size * .64),
                      Align(
                        alignment: Alignment.bottomRight,
                        child: SvgPicture.asset('assets/mac.svg',
                            height: size * .38),
                      )
                    ]))
                : Icon(Icons.devices_other_outlined,
                    color: Colors.white, size: size * .66),
      ),
    );
  }
}

class PairedDevicesIcon extends StatelessWidget {
  const PairedDevicesIcon({super.key, this.size = 16});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
      dimension: size,
      child: CustomPaint(
          painter: _DevicesPainter(Theme.of(context).colorScheme.onSurface)));
}

class _DevicesPainter extends CustomPainter {
  const _DevicesPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 18);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
        Path()
          ..moveTo(8.5, 12)
          ..lineTo(2, 12)
          ..quadraticBezierTo(1, 12, 1, 11)
          ..lineTo(1, 4)
          ..quadraticBezierTo(1, 3, 2, 3)
          ..lineTo(13, 3)
          ..quadraticBezierTo(14, 3, 14, 4)
          ..lineTo(14, 5)
          ..moveTo(4, 14.5)
          ..lineTo(8.5, 14.5),
        line);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(11, 7, 6, 9), const Radius.circular(1)),
        line);
  }

  @override
  bool shouldRepaint(_DevicesPainter oldDelegate) => color != oldDelegate.color;
}

IconData mobileDeviceIcon(String platform) {
  switch (platform) {
    case 'iPadOS':
      return Icons.tablet_mac;
    case 'iOS':
      return Icons.phone_iphone;
    case kPeerPlatformAndroid:
      return Icons.phone_android_rounded;
    case kPeerPlatformMacOS:
    case 'macOS':
    case 'Darwin':
      return Icons.laptop_mac_rounded;
    case kPeerPlatformLinux:
      return Icons.terminal_rounded;
    case kPeerPlatformWindows:
      return Icons.desktop_windows_rounded;
    default:
      return Icons.devices_other_rounded;
  }
}
