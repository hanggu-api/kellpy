import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_appearance.dart';

enum DriverSocialGlyph {
  add,
  bell,
  bookmark,
  comment,
  globe,
  heart,
  more,
  paperPlane,
  pencil,
  search,
  share,
  verified,
}

class DriverSocialIcon extends StatelessWidget {
  const DriverSocialIcon({
    super.key,
    required this.glyph,
    required this.color,
    this.size = 24,
    this.filled = false,
  });

  final DriverSocialGlyph glyph;
  final Color color;
  final double size;
  final bool filled;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _DriverSocialIconPainter(glyph, color, filled),
  );
}

class _DriverSocialIconPainter extends CustomPainter {
  const _DriverSocialIconPainter(this.glyph, this.color, this.filled);

  final DriverSocialGlyph glyph;
  final Color color;
  final bool filled;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = color;

    switch (glyph) {
      case DriverSocialGlyph.add:
        canvas.drawLine(const Offset(12, 6), const Offset(12, 18), stroke);
        canvas.drawLine(const Offset(6, 12), const Offset(18, 12), stroke);
      case DriverSocialGlyph.bell:
        final bell = Path()
          ..moveTo(5, 17)
          ..lineTo(7, 15)
          ..lineTo(7, 10)
          ..cubicTo(7, 3, 17, 3, 17, 10)
          ..lineTo(17, 15)
          ..lineTo(19, 17)
          ..close();
        canvas.drawPath(bell, stroke);
        canvas.drawArc(
          const Rect.fromLTWH(9, 18, 6, 4),
          0,
          math.pi,
          false,
          stroke,
        );
        canvas.drawCircle(const Offset(12, 2.8), 0.8, fill);
      case DriverSocialGlyph.bookmark:
        canvas.drawPath(
          Path()
            ..moveTo(6, 3)
            ..lineTo(18, 3)
            ..lineTo(18, 21)
            ..lineTo(12, 17)
            ..lineTo(6, 21)
            ..close(),
          stroke,
        );
      case DriverSocialGlyph.comment:
        canvas.drawPath(
          Path()
            ..moveTo(5, 4)
            ..quadraticBezierTo(3, 4, 3, 6)
            ..lineTo(3, 16)
            ..quadraticBezierTo(3, 18, 5, 18)
            ..lineTo(8, 18)
            ..lineTo(7, 22)
            ..lineTo(12, 18)
            ..lineTo(19, 18)
            ..quadraticBezierTo(21, 18, 21, 16)
            ..lineTo(21, 6)
            ..quadraticBezierTo(21, 4, 19, 4)
            ..close(),
          stroke,
        );
      case DriverSocialGlyph.globe:
        canvas.drawCircle(const Offset(12, 12), 9, stroke);
        canvas.drawOval(const Rect.fromLTRB(8, 3, 16, 21), stroke);
        canvas.drawLine(const Offset(3.5, 9), const Offset(20.5, 9), stroke);
        canvas.drawLine(const Offset(3.5, 15), const Offset(20.5, 15), stroke);
      case DriverSocialGlyph.heart:
        final heart = Path()
          ..moveTo(12, 21)
          ..cubicTo(10, 19, 3, 14, 3, 9)
          ..cubicTo(3, 3, 10, 2, 12, 7)
          ..cubicTo(14, 2, 21, 3, 21, 9)
          ..cubicTo(21, 14, 14, 19, 12, 21)
          ..close();
        canvas.drawPath(heart, filled ? fill : stroke);
      case DriverSocialGlyph.more:
        for (final x in [5.0, 12.0, 19.0]) {
          canvas.drawCircle(Offset(x, 12), 1.5, fill);
        }
      case DriverSocialGlyph.paperPlane:
        canvas.drawPath(
          Path()
            ..moveTo(2, 11)
            ..lineTo(21, 2)
            ..lineTo(15, 22)
            ..lineTo(11, 14)
            ..close(),
          fill,
        );
        canvas.drawLine(const Offset(11, 14), const Offset(21, 2), stroke);
      case DriverSocialGlyph.pencil:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3, 3, 15, 15),
            const Radius.circular(AppAppearance.radiusExtraTight),
          ),
          stroke,
        );
        canvas.drawPath(
          Path()
            ..moveTo(8, 16)
            ..lineTo(9, 12)
            ..lineTo(17, 4)
            ..lineTo(20, 7)
            ..lineTo(12, 15)
            ..close(),
          fill,
        );
      case DriverSocialGlyph.search:
        canvas.drawCircle(const Offset(10.5, 10.5), 6.5, stroke);
        canvas.drawLine(const Offset(15.5, 15.5), const Offset(21, 21), stroke);
      case DriverSocialGlyph.share:
        canvas.drawPath(
          Path()
            ..moveTo(4, 12)
            ..cubicTo(9, 12, 10, 8, 10, 5)
            ..lineTo(10, 3)
            ..lineTo(21, 12)
            ..lineTo(10, 21)
            ..lineTo(10, 18)
            ..cubicTo(10, 15, 8, 14, 4, 14)
            ..close(),
          stroke,
        );
      case DriverSocialGlyph.verified:
        canvas.drawCircle(const Offset(12, 12), 10, fill);
        canvas.drawPath(
          Path()
            ..moveTo(7, 12)
            ..lineTo(10.5, 15.5)
            ..lineTo(17, 8.5),
          Paint()
            ..color = AppAppearance.paletteWhite
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_DriverSocialIconPainter oldDelegate) =>
      glyph != oldDelegate.glyph ||
      color != oldDelegate.color ||
      filled != oldDelegate.filled;
}

class DriverSocialPhotoPlaceholder extends StatelessWidget {
  const DriverSocialPhotoPlaceholder({super.key, this.variant = 0});

  final int variant;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _DriverSocialPhotoPainter(variant),
    child: const SizedBox.expand(),
  );
}

class _DriverSocialPhotoPainter extends CustomPainter {
  const _DriverSocialPhotoPainter(this.variant);

  final int variant;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.save();
    canvas.scale(size.width / 320, size.height / 150);
    final warmScene = variant.isEven;
    final sky = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: warmScene
            ? const [
                AppAppearance.driverSocialFeedWarmSky,
                AppAppearance.driverSocialFeedWarmHorizon,
                AppAppearance.driverSocialFeedWarmGround,
              ]
            : const [
                AppAppearance.driverSocialFeedCoolSky,
                AppAppearance.driverSocialFeedCoolHorizon,
                AppAppearance.driverSocialFeedCoolGround,
              ],
      ).createShader(const Rect.fromLTWH(0, 0, 320, 150));
    canvas.drawRect(const Rect.fromLTWH(0, 0, 320, 150), sky);

    final sunPaint = Paint()
      ..color = warmScene
          ? AppAppearance.driverSocialFeedWarmSun
          : AppAppearance.driverSocialFeedCoolSun;
    canvas.drawCircle(Offset(warmScene ? 240 : 78, 42), 16, sunPaint);

    final distant = Paint()
      ..color = AppAppearance.driverSocialFeedDistantBuildings;
    final buildings = [
      const Rect.fromLTWH(15, 68, 20, 36),
      const Rect.fromLTWH(41, 58, 25, 46),
      const Rect.fromLTWH(72, 72, 18, 32),
      const Rect.fromLTWH(101, 51, 24, 53),
      const Rect.fromLTWH(133, 65, 20, 39),
      const Rect.fromLTWH(159, 44, 27, 60),
      const Rect.fromLTWH(194, 69, 19, 35),
      const Rect.fromLTWH(218, 55, 25, 49),
      const Rect.fromLTWH(252, 67, 20, 37),
      const Rect.fromLTWH(279, 57, 28, 47),
    ];
    for (var index = 0; index < buildings.length; index++) {
      final rect = buildings[index];
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          rect,
          const Radius.circular(AppAppearance.radiusMicro),
        ),
        distant,
      );
      final windowPaint = Paint()
        ..color = AppAppearance.driverSocialFeedBuildingWindows.withValues(
          alpha: 0.7,
        );
      for (var row = 0; row < 3; row++) {
        canvas.drawRect(
          Rect.fromLTWH(rect.left + 5, rect.top + 6 + row * 9, 3, 4),
          windowPaint,
        );
        if (rect.width > 21) {
          canvas.drawRect(
            Rect.fromLTWH(rect.left + 14, rect.top + 6 + row * 9, 3, 4),
            windowPaint,
          );
        }
      }
    }

    final ground = Path()
      ..moveTo(0, 100)
      ..lineTo(320, 100)
      ..lineTo(320, 150)
      ..lineTo(0, 150)
      ..close();
    canvas.drawPath(
      ground,
      Paint()..color = AppAppearance.driverSocialFeedGround,
    );

    final road = Path()
      ..moveTo(112, 99)
      ..lineTo(208, 99)
      ..lineTo(302, 150)
      ..lineTo(18, 150)
      ..close();
    canvas.drawPath(road, Paint()..color = AppAppearance.driverSocialFeedRoad);
    final lane = Paint()
      ..color = AppAppearance.driverSocialFeedLaneMarking
      ..strokeWidth = 2;
    canvas.drawLine(const Offset(160, 107), const Offset(160, 115), lane);
    canvas.drawLine(const Offset(160, 123), const Offset(160, 133), lane);
    canvas.drawLine(const Offset(160, 141), const Offset(160, 150), lane);

    final dashboard = Path()
      ..moveTo(0, 139)
      ..cubicTo(55, 126, 91, 128, 128, 137)
      ..lineTo(192, 137)
      ..cubicTo(230, 128, 276, 126, 320, 139)
      ..lineTo(320, 150)
      ..lineTo(0, 150)
      ..close();
    canvas.drawPath(
      dashboard,
      Paint()..color = AppAppearance.driverSocialFeedDashboard,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DriverSocialPhotoPainter oldDelegate) =>
      variant != oldDelegate.variant;
}
