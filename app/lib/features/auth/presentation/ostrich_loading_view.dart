import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';

/// Animated gold ostrich loader used while the app restores the saved session.
class OstrichLoadingView extends StatefulWidget {
  const OstrichLoadingView({super.key});

  @override
  State<OstrichLoadingView> createState() => _OstrichLoadingViewState();
}

class _OstrichLoadingViewState extends State<OstrichLoadingView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1050),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedBuilder(
                    animation: _controller,
                    builder: (context, _) => CustomPaint(
                      size: const Size(360, 252),
                      painter: _RunningOstrichPainter(_controller.value),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'VIP HOMEE',
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                      color: AppColors.gold,
                      fontSize: 25,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 3.2,
                    ),
                  ),
                  const SizedBox(height: 7),
                  const Text(
                    'در حال آماده‌سازی فروشگاه...',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFFD8CBA9),
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 22),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: const LinearProgressIndicator(
                      minHeight: 3,
                      backgroundColor: Color(0x553D3424),
                      valueColor: AlwaysStoppedAnimation<Color>(AppColors.gold),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RunningOstrichPainter extends CustomPainter {
  _RunningOstrichPainter(this.progress);

  final double progress;

  static const _gold = Color(0xFFFFD36A);
  static const _deepGold = Color(0xFFB87922);
  static const _paleGold = Color(0xFFFFE7A0);

  @override
  void paint(Canvas canvas, Size size) {
    final phase = progress * math.pi * 2;
    final bob = math.sin(phase * 2) * 5;
    final centerX = size.width * .56;

    // Soft floor glow and the luminous trail left by the running bird.
    final floorY = size.height * .79;
    final glow = Paint()
      ..shader = RadialGradient(
        colors: [_gold.withValues(alpha: .25), _gold.withValues(alpha: 0)],
      ).createShader(Rect.fromCircle(
        center: Offset(centerX - 12, floorY),
        radius: size.width * .43,
      ));
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(centerX - 12, floorY),
        width: size.width * .82,
        height: 38,
      ),
      glow,
    );

    final trailPaint = Paint()
      ..color = _gold.withValues(alpha: .42 + .18 * math.sin(phase).abs())
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 7; i++) {
      final x = size.width * (.08 + i * .055);
      final y = floorY - 5 + math.sin(phase + i) * 3;
      canvas.drawLine(Offset(x, y), Offset(x + 18 + (i % 3) * 7, y), trailPaint);
    }

    // Small glowing footprints recede behind the ostrich.
    for (var i = 0; i < 5; i++) {
      final x = size.width * (.12 + i * .085);
      final y = floorY - 8 + (i.isEven ? 0 : 8);
      final fade = (.68 - i * .105).clamp(.12, .68).toDouble();
      final foot = Paint()
        ..color = _gold.withValues(alpha: fade * (.65 + .35 * math.sin(phase + i).abs()));
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(i.isEven ? -.24 : .24);
      canvas.drawOval(const Rect.fromLTWH(-4, -7, 8, 14), foot);
      canvas.drawCircle(const Offset(-5, -9), 2.2, foot);
      canvas.drawCircle(const Offset(0, -11), 2.2, foot);
      canvas.drawCircle(const Offset(5, -9), 2.2, foot);
      canvas.restore();
    }

    canvas.save();
    canvas.translate(centerX, bob);

    final goldPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [_paleGold, _gold, _deepGold],
      ).createShader(const Rect.fromLTWH(-95, 20, 190, 150));
    final darkGold = Paint()..color = const Color(0xFF302316);
    final featherPaint = Paint()
      ..color = _paleGold.withValues(alpha: .9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;

    // Tail feathers streaming backwards.
    for (var i = 0; i < 6; i++) {
      final y = 91.0 + i * 7;
      final tail = Path()
        ..moveTo(-55, 82 + i * 3)
        ..quadraticBezierTo(-92 - i * 2, y - 19, -119 - i * 2, y - 7);
      canvas.drawPath(tail, Paint()
        ..color = i.isEven ? _gold : _deepGold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round);
    }

    // Rounded body and layered feather details.
    canvas.drawOval(const Rect.fromCenter(center: Offset(-5, 91), width: 112, height: 73), goldPaint);
    canvas.drawOval(const Rect.fromCenter(center: Offset(-5, 83), width: 92, height: 52), darkGold);
    for (var row = 0; row < 3; row++) {
      for (var col = 0; col < 7; col++) {
        final x = -43.0 + col * 12;
        final y = 66.0 + row * 13;
        final feather = Path()
          ..moveTo(x - 7, y)
          ..quadraticBezierTo(x, y - 8, x + 8, y + 1)
          ..quadraticBezierTo(x + 1, y + 8, x - 7, y);
        canvas.drawPath(feather, Paint()
          ..color = (row + col).isEven ? _gold : _deepGold
          ..style = PaintingStyle.fill);
        canvas.drawLine(Offset(x - 3, y), Offset(x + 3, y + 1), featherPaint);
      }
    }

    // Long curved neck and small head.
    final neck = Path()
      ..moveTo(29, 78)
      ..cubicTo(52, 55, 47, 24, 65, 12)
      ..cubicTo(76, 4, 87, 12, 84, 22);
    canvas.drawPath(neck, Paint()
      ..color = _gold
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round);
    canvas.drawPath(neck, Paint()
      ..color = _paleGold.withValues(alpha: .8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round);
    canvas.drawCircle(const Offset(78, 13), 12, goldPaint);
    canvas.drawCircle(const Offset(83, 10), 2.4, darkGold);
    final beak = Path()
      ..moveTo(88, 14)
      ..lineTo(105, 19)
      ..lineTo(88, 22)
      ..close();
    canvas.drawPath(beak, Paint()..color = _gold);

    // Two independently animated long legs with feet.
    for (var leg = 0; leg < 2; leg++) {
      final swing = math.sin(phase + leg * math.pi);
      final lift = (math.max(0.0, swing) * 17).toDouble();
      final hip = Offset(leg == 0 ? -22 : 17, 119);
      final knee = Offset(hip.dx + swing * 22, 151 - lift);
      final ankle = Offset(knee.dx + swing * 19, 183 - lift);
      final legPaint = Paint()
        ..color = leg == 0 ? _gold : _paleGold
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(hip, knee, legPaint);
      canvas.drawLine(knee, ankle, legPaint..strokeWidth = 5);
      final footPath = Path()
        ..moveTo(ankle.dx, ankle.dy)
        ..quadraticBezierTo(ankle.dx + 9, ankle.dy + 2, ankle.dx + 20, ankle.dy + 5);
      canvas.drawPath(footPath, Paint()
        ..color = _gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round);
    }

    // A few sparks under the feet.
    final sparkPaint = Paint()..color = _paleGold.withValues(alpha: .85);
    for (var i = 0; i < 10; i++) {
      final x = -48 + ((i * 29 + progress * 37) % 78);
      final y = 184 + math.sin(phase + i) * 8;
      canvas.drawCircle(Offset(x.toDouble(), y), i.isEven ? 2 : 1.2, sparkPaint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _RunningOstrichPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
