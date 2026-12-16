String sessionDelay(String? milliseconds) {
  final delay = int.tryParse(milliseconds ?? '');
  return delay == null || delay < 0 ? '—' : '$delay ms';
}

String sessionMegabytesPerMinute(String? speed) {
  // io_loop measures bytes / 1024 per second, despite the kB/s suffix.
  const suffix = 'kB/s';
  if (speed == null || !speed.endsWith(suffix)) return '—';
  final rate =
      double.tryParse(speed.substring(0, speed.length - suffix.length));
  if (rate == null || !rate.isFinite || rate < 0) return '—';
  final megabytes = rate * 1024 * 60 / 1000000;
  if (megabytes > 0 && megabytes < 0.1) return '< 0.1';
  return megabytes.toStringAsFixed(1);
}

(int, int)? sessionRotationTarget({
  required String display,
  required Object? virtualDisplay,
  required (int, int) current,
  required bool portrait,
  required Iterable<(int, int)> available,
}) {
  if (display.isEmpty || display != virtualDisplay) return null;
  final (width, height) = current;
  if (width <= 0 || height <= 0 || width == height ||
      (height > width) == portrait) return null;
  final rotated = (height, width);
  return available.contains(rotated) ? rotated : null;
}
