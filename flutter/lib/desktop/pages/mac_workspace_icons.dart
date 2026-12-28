import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

enum MacWorkspaceGlyph { devices, assistance, start, allDevices, more, dots, close, info, deviceChevron, chevron, sectionChevron, bell, menu, phone, favorite }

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

  static const _sidebarBlue = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xff4792ff), Color(0xff2478f6)],
  );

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
      case MacWorkspaceGlyph.favorite:
        final bookmark = Path()
          ..moveTo(4, 1)
          ..lineTo(16, 1)
          ..quadraticBezierTo(18, 1, 18, 3)
          ..lineTo(18, 17.8)
          ..quadraticBezierTo(18, 19.2, 16.7, 18.5)
          ..lineTo(10, 15)
          ..lineTo(3.3, 18.5)
          ..quadraticBezierTo(2, 19.2, 2, 17.8)
          ..lineTo(2, 3)
          ..quadraticBezierTo(2, 1, 4, 1)
          ..close()
          ..moveTo(10, 4.3)
          ..lineTo(11.3, 6.9)
          ..lineTo(14.2, 7.3)
          ..lineTo(12.1, 9.4)
          ..lineTo(12.6, 12.3)
          ..lineTo(10, 10.9)
          ..lineTo(7.4, 12.3)
          ..lineTo(7.9, 9.4)
          ..lineTo(5.8, 7.3)
          ..lineTo(8.7, 6.9)
          ..close()
          ..fillType = PathFillType.evenOdd;
        canvas.drawPath(bookmark, Paint()
          ..shader = _sidebarBlue.createShader(const Rect.fromLTWH(2, 1, 16, 18)));
      case MacWorkspaceGlyph.bell:
        pen.strokeWidth = 1.27;
        canvas.drawPath(
            Path()
              ..moveTo(3.3, 14.25)
              ..cubicTo(5.17, 12.65, 5.21, 12.15, 5.34, 9.1)
              ..cubicTo(5.42, 6.55, 6.15, 5.17, 8.21, 4.4)
              ..cubicTo(8.46, 2.27, 11.54, 2.27, 11.79, 4.4)
              ..cubicTo(13.85, 5.17, 14.58, 6.55, 14.66, 9.1)
              ..cubicTo(14.79, 12.15, 14.83, 12.65, 16.7, 14.25)
              ..quadraticBezierTo(17.45, 15.25, 16.02, 15.25)
              ..lineTo(3.98, 15.25)
              ..quadraticBezierTo(2.55, 15.25, 3.3, 14.25)
              ..close()
              ..moveTo(7.59, 15.38)
              ..cubicTo(7.44, 19.18, 12.56, 19.18, 12.41, 15.38),
            pen);
      case MacWorkspaceGlyph.menu:
        pen.strokeWidth = 1.25;
        for (final y in [7.0, 10.5, 14.0]) {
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
        pen.strokeWidth = 1.2;
        canvas.drawPath(
            Path()
              ..moveTo(7, 13.5)
              ..lineTo(2.2, 13.5)
              ..quadraticBezierTo(1.2, 13.5, 1.2, 12.5)
              ..lineTo(1.2, 4.2)
              ..quadraticBezierTo(1.2, 3.2, 2.2, 3.2)
              ..lineTo(11, 3.2)
              ..quadraticBezierTo(12, 3.2, 12, 4.2)
              ..lineTo(12, 6)
              ..moveTo(1, 16)
              ..lineTo(7, 16),
            pen);
        box(7.5, 8, 11, 8.5, 1);
      case MacWorkspaceGlyph.assistance:
        pen.strokeWidth = 1.2;
        box(1.5, 11, 7, 5.5, 1.2);
        box(11.5, 3.5, 7, 5.5, 1.2);
        canvas.drawPath(
            Path()
              ..moveTo(1.5, 8.7)
              ..lineTo(1.5, 6)
              ..quadraticBezierTo(1.5, 3.5, 4, 3.5)
              ..lineTo(7.5, 3.5)
              ..moveTo(18.5, 11.3)
              ..lineTo(18.5, 14)
              ..quadraticBezierTo(18.5, 16.5, 16, 16.5)
              ..lineTo(12.5, 16.5),
            pen);
      case MacWorkspaceGlyph.start:
        final blue = Paint()
          ..shader = _sidebarBlue.createShader(const Rect.fromLTWH(0, 1.5, 20, 17));
        canvas.drawRRect(
            RRect.fromRectAndRadius(const Rect.fromLTWH(0, 10.5, 10, 8), const Radius.circular(2)),
            Paint()..shader = _sidebarBlue.createShader(const Rect.fromLTWH(0, 10.5, 10, 8)));
        canvas.drawRRect(
            RRect.fromRectAndRadius(const Rect.fromLTWH(10, 1.5, 10, 8), const Radius.circular(2)),
            Paint()..shader = _sidebarBlue.createShader(const Rect.fromLTWH(10, 1.5, 10, 8)));
        canvas.drawPath(
            Path()
              ..moveTo(1.8, 8.5)
              ..lineTo(1.8, 5.5)
              ..quadraticBezierTo(1.8, 3, 4.3, 3)
              ..lineTo(8.2, 3)
              ..moveTo(18.2, 11.5)
              ..lineTo(18.2, 14.5)
              ..quadraticBezierTo(18.2, 17, 15.7, 17)
              ..lineTo(11.8, 17),
            Paint()
              ..shader = blue.shader
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.8
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round);
      case MacWorkspaceGlyph.allDevices:
        for (final point in [const Offset(5.25, 5.25), const Offset(14.75, 14.75)]) {
          canvas.drawCircle(point, 4, Paint()
            ..shader = _sidebarBlue.createShader(Rect.fromCircle(center: point, radius: 4)));
        }
        for (final point in [const Offset(14.75, 5.25), const Offset(5.25, 14.75)]) {
          canvas.drawCircle(point, 4, Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xff85aff3), Color(0xff73a0ed)],
            ).createShader(Rect.fromCircle(center: point, radius: 4)));
        }
      case MacWorkspaceGlyph.dots:
        for (final y in [5.5, 10.0, 14.5]) {
          canvas.drawCircle(Offset(10, y), .94, pen..style = PaintingStyle.fill);
        }
      case MacWorkspaceGlyph.close:
        canvas.translate(-1.25, .625);
        pen.strokeWidth = 1.45;
        canvas.drawLine(const Offset(4.5, 4.5), const Offset(15.5, 15.5), pen);
        canvas.drawLine(const Offset(4.5, 15.5), const Offset(15.5, 4.5), pen);
      case MacWorkspaceGlyph.more:
        box(2, 2, 6.5, 6.5);
        box(2, 11.5, 6.5, 6.5);
        box(11.5, 11.5, 6.5, 6.5);
        canvas.drawCircle(const Offset(14.75, 5.25), 3.25, pen);
      case MacWorkspaceGlyph.info:
        canvas.translate(.6, -.6);
        pen.strokeWidth = 1.28;
        canvas.drawCircle(const Offset(10, 10), 8.7, pen);
        canvas.drawPath(
            Path()
              ..moveTo(8, 9)
              ..lineTo(10, 9)
              ..lineTo(10, 14)
              ..moveTo(7.8, 14.5)
              ..lineTo(12.2, 14.5),
            pen);
        canvas.drawCircle(
            const Offset(10, 6), 1, pen..style = PaintingStyle.fill);
      case MacWorkspaceGlyph.sectionChevron:
        pen.strokeWidth = 1.2;
        canvas.drawPath(
            Path()
              ..moveTo(6, 12)
              ..lineTo(10, 8)
              ..lineTo(14, 12),
            pen);
      case MacWorkspaceGlyph.deviceChevron:
      case MacWorkspaceGlyph.chevron:
        if (glyph == MacWorkspaceGlyph.deviceChevron) {
          pen.strokeWidth = 1.82;
          canvas.translate(.75, .9);
          canvas.scale(.95, .91);
        } else {
          pen.strokeWidth = 1.23;
          canvas.translate(.8, 1.1);
          canvas.scale(.89);
        }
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
