import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

enum MacWorkspaceGlyph { devices, assistance, start, more, info, deviceChevron, chevron, bell, menu, phone }

class MacPhoneBadge extends StatelessWidget {
  const MacPhoneBadge({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
        image: true,
        label: 'iOS',
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: const Color(0xff3282ff),
            borderRadius: BorderRadius.circular(4.8),
          ),
          child: Stack(alignment: Alignment.center, children: [
            const MacWorkspaceIcon(MacWorkspaceGlyph.phone, size: 20, color: Colors.white),
            Positioned(right: 7, bottom: 6,
                child: SvgPicture.asset('assets/mac.svg', height: 11)),
          ]),
        ),
      );
}

class MacWorkspaceIcon extends StatelessWidget {
  const MacWorkspaceIcon(this.glyph,
      {super.key, this.size = 18, this.color = const Color(0xff242426)});

  final MacWorkspaceGlyph glyph;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _WorkspacePainter(glyph, color)),
      );
}

class _WorkspacePainter extends CustomPainter {
  const _WorkspacePainter(this.glyph, this.color);

  final MacWorkspaceGlyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 20);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    void box(double x, double y, double w, double h, [double r = 1.2]) =>
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
            pen);
    switch (glyph) {
      case MacWorkspaceGlyph.bell:
        pen.strokeWidth = .85;
        canvas.drawPath(
            Path()
              ..moveTo(10, 1.5)
              ..lineTo(10, 3)
              ..moveTo(3, 14.5)
              ..quadraticBezierTo(5, 12, 5, 8)
              ..cubicTo(5, 1.5, 15, 1.5, 15, 8)
              ..quadraticBezierTo(15, 12, 17, 14.5)
              ..close()
              ..moveTo(8, 16.5)
              ..quadraticBezierTo(10, 20, 12, 16.5),
            pen);
      case MacWorkspaceGlyph.menu:
        pen.strokeWidth = .85;
        for (final y in [6.0, 10.0, 14.0]) {
          canvas.drawLine(Offset(2.5, y), Offset(17.5, y), pen);
        }
      case MacWorkspaceGlyph.phone:
        canvas.drawPath(
            Path()
              ..moveTo(8, 19)
              ..lineTo(5, 19)
              ..quadraticBezierTo(3, 19, 3, 17)
              ..lineTo(3, 2.5)
              ..quadraticBezierTo(3, .5, 5, .5)
              ..lineTo(12, .5)
              ..quadraticBezierTo(14, .5, 14, 2.5)
              ..lineTo(14, 7.5)
              ..moveTo(7, 2)
              ..lineTo(10, 2),
            pen);
      case MacWorkspaceGlyph.devices:
        canvas.drawPath(
            Path()
              ..moveTo(6, 12)
              ..lineTo(1, 12)
              ..lineTo(1, 3)
              ..lineTo(13, 3)
              ..lineTo(13, 6)
              ..moveTo(4, 14.5)
              ..lineTo(6, 14.5),
            pen);
        box(8, 8, 11, 9);
      case MacWorkspaceGlyph.assistance:
        for (var i = 0; i < 2; i++) {
          box(1.5, 11.5, 7, 5, 1.4);
          canvas.drawPath(
              Path()
                ..moveTo(1.5, 8.5)
                ..lineTo(1.5, 5.5)
                ..quadraticBezierTo(1.5, 3.5, 3.5, 3.5)
                ..lineTo(8, 3.5),
              pen);
          canvas.translate(20, 20);
          canvas.rotate(3.141592653589793);
        }
      case MacWorkspaceGlyph.start:
        pen.strokeWidth = 1.8;
        canvas.drawPath(
            Path()
              ..moveTo(2, 8.5)
              ..lineTo(2, 5)
              ..quadraticBezierTo(2, 3, 4, 3)
              ..lineTo(8, 3)
              ..moveTo(12, 16.5)
              ..lineTo(16, 16.5)
              ..quadraticBezierTo(18, 16.5, 18, 14.5)
              ..lineTo(18, 11),
            pen);
        pen.style = PaintingStyle.fill;
        box(0, 10.5, 10, 8, 1.8);
        box(10, 1.5, 10, 8, 1.8);
      case MacWorkspaceGlyph.more:
        box(2, 2, 6.5, 6.5);
        box(2, 11.5, 6.5, 6.5);
        box(11.5, 11.5, 6.5, 6.5);
        canvas.drawCircle(const Offset(14.75, 5.25), 3.25, pen);
      case MacWorkspaceGlyph.info:
        canvas.drawCircle(const Offset(10, 10), 8.7, pen);
        canvas.drawPath(
            Path()
              ..moveTo(8.5, 9)
              ..lineTo(10, 9)
              ..lineTo(10, 14)
              ..moveTo(8.5, 14)
              ..lineTo(11.5, 14),
            pen);
        canvas.drawCircle(
            const Offset(10, 6), 1, pen..style = PaintingStyle.fill);
      case MacWorkspaceGlyph.deviceChevron:
      case MacWorkspaceGlyph.chevron:
        if (glyph == MacWorkspaceGlyph.deviceChevron) pen.strokeWidth = 1.7;
        canvas.drawPath(
            Path()
              ..moveTo(6, 3)
              ..lineTo(13, 10)
              ..lineTo(6, 17),
            pen);
    }
  }

  @override
  bool shouldRepaint(_WorkspacePainter oldDelegate) =>
      glyph != oldDelegate.glyph || color != oldDelegate.color;
}
