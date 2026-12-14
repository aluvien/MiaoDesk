import 'package:flutter/material.dart';
import 'package:get/get.dart' show Obx;

import '../device_cover.dart';

class IosPeerWallpaper extends StatelessWidget {
  const IosPeerWallpaper({super.key, required this.peerId, required this.fallback});

  final String peerId;
  final Widget fallback;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: mobileDeviceCovers,
        builder: (_, __) => Obx(() {
          final cover = mobileDeviceCovers.coverFor(peerId);
          if (cover == null) return Center(child: fallback);
          return Image.file(
            cover.file,
            key: ValueKey(cover.capturedAt),
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Center(child: fallback),
          );
        }),
      );
}
