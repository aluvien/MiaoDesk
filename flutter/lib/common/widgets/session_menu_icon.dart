import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Shared outlines for the touch operations panel and desktop control center.
class SessionMenuIcon extends StatelessWidget {
  const SessionMenuIcon(this.icon, {super.key, required this.size, this.color});

  final IconData icon;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    const screen = '<rect x="2.5" y="4" width="19" height="16" rx="2.5"/>';
    const autoLock =
        '<path fill="currentColor" stroke="none" fill-rule="evenodd" '
        'd="M5.5 9h13a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-13a2 2 0 0 1-2-2v-9a2 2 0 0 1 2-2Z'
        'M7.6 19.8l3.3-8.5h2.2l3.3 8.5h-2.1l-.6-1.8h-3.4l-.6 1.8Z'
        'M10.9 16.3h2.2L12 13.2Z"/>';
    final shape = switch (icon) {
      Icons.crop_landscape_outlined => screen,
      Icons.switch_video_outlined =>
        '<path d="M8 19H5a2.5 2.5 0 0 1-2.5-2.5v-10A2.5 2.5 0 0 1 5 4h14a2.5 2.5 0 0 1 2.5 2.5V10M21 14H11m3-3-3 3 3 3M11 19h10m-3-3 3 3-3 3"/>',
      Icons.photo_outlined => '$screen<circle cx="8" cy="9" r="1.4"/>'
          '<path d="m3 18 5-5 2.5 2.5 4-4 7 6M16.5 2v20"/>',
      Icons.open_in_new => '$screen<path d="M6 11V7.5h4m8 5.5v3.5h-4"/>',
      Icons.drive_file_move_outline =>
        '<path d="M8 20H5a2.5 2.5 0 0 1-2.5-2.5v-12A2.5 2.5 0 0 1 5 3h4l2.5 2.5H19A2.5 2.5 0 0 1 21.5 8v2M20 13h-9l3-3m-3 8h9l-3 3"/>',
      Icons.picture_in_picture_alt =>
        '$screen<rect x="11" y="11" width="8" height="6.5" rx=".8" fill="currentColor" stroke="none"/>',
      Icons.language => '<circle cx="12" cy="12" r="10"/>'
          '<ellipse cx="12" cy="12" rx="4" ry="10"/><path d="M2 12h20"/>',
      Icons.visibility_off_outlined =>
        '<rect x="2" y="2" width="20" height="20" rx="8" stroke-dasharray="3.5 3.1"/>'
            '<path d="M7 10q5 5 10 0m-8 2-1 1.5m4-1v2m3-2.5 1 1.5"/>',
      Icons.mouse_rounded =>
        '<path d="M9 21a7 7 0 0 1-5-6V9a7 7 0 0 1 14 0v3M11 6v4m1 6h9m-9 3h9l-3 3"/>',
      Icons.view_in_ar_outlined =>
        '<path d="m12 2 9 4.5v11L12 22l-9-4.5v-11L12 2Zm-9 4.5 9 4.6 9-4.6M12 11v11"/>',
      Icons.widgets_outlined =>
        '<path d="M10 10H6.5A3.5 3.5 0 1 1 10 6.5Zm4 0V6.5A3.5 3.5 0 1 1 17.5 10Zm0 4h3.5a3.5 3.5 0 1 1-3.5 3.5Zm-4 0v3.5A3.5 3.5 0 1 1 6.5 14Z"/>',
      Icons.shield_outlined =>
        '<path d="M12 1.8c2.8 2.2 6.1 3.1 9 3.3v5.4c0 5.6-4.8 9-9 11.7-4.2-2.7-9-6.1-9-11.7V5.1c2.9-.2 6.2-1.1 9-3.3Z"/>'
            '<path stroke="#fda13a" d="m14 7-5 5h6l-5 5"/>',
      Icons.lock_open_outlined =>
        '<path d="M7.5 10V6.5a4.5 4.5 0 0 1 9 0"/>$autoLock',
      Icons.lock_person_outlined =>
        '<path d="M7.5 10V6.5a4.5 4.5 0 0 1 9 0V10"/>$autoLock',
      Icons.face =>
        '<path d="M2 7V4a2 2 0 0 1 2-2h3m10 0h3a2 2 0 0 1 2 2v3m0 10v3a2 2 0 0 1-2 2h-3M7 22H4a2 2 0 0 1-2-2v-3"/>'
            '<path stroke-width="1.5" d="M7.5 8.5v2m9-2v2M12 8.5v4q0 1-1.5 1M8 16q4 3.5 8 0"/>',
      Icons.volume_off_outlined =>
        '<rect x="2.5" y="2.5" width="19" height="19" rx="3"/>'
            '<path fill="currentColor" stroke="none" d="M5 10h3l4-3.5v11L8 14H5Z"/>'
            '<path d="m15 10.5 3 3m0-3-3 3"/>',
      Icons.screen_lock_landscape_outlined =>
        '$screen<path d="M7 10q5 5 10 0m-8 2-1 1.5m4-1v2m3-2.5 1 1.5"/>',
      Icons.copy =>
        '<path d="M8 16H5a2.5 2.5 0 0 1-2.5-2.5V5A2.5 2.5 0 0 1 5 2.5h8.5A2.5 2.5 0 0 1 16 5v3"/>'
            '<rect x="8" y="8" width="13.5" height="13.5" rx="2.5"/>',
      Icons.grid_view_outlined => '$screen<path d="M12 4v16M3 12h18"/>',
      Icons.desktop_mac_outlined =>
        '<rect x="2.5" y="2.5" width="19" height="15" rx="2.5"/>'
            '<path d="M6 21h12M6 6.5h.6m3.4 0h.6M6 10h.6m3.4 0h.6"/>',
      _ => null,
    };
    if (shape == null) return Icon(icon, size: size, color: color);
    return SvgPicture.string(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" '
      'fill="none" stroke="currentColor" stroke-width="1.8" '
      'stroke-linecap="round" stroke-linejoin="round">$shape</svg>',
      width: size,
      height: size,
      excludeFromSemantics: true,
      theme: SvgTheme(
          currentColor: color ?? IconTheme.of(context).color ?? Colors.black),
    );
  }
}
