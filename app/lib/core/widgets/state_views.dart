import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

/// Shared VIP HOMEE loader used by every feature while its data is loading.
class LoadingView extends StatefulWidget {
  const LoadingView({super.key, this.message});
  final String? message;

  @override
  State<LoadingView> createState() => _LoadingViewState();
}

class _LoadingViewState extends State<LoadingView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 820),
  )..repeat();

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        AnimatedBuilder(
          animation: _motion,
          builder: (context, _) => CustomPaint(
            size: const Size(104, 76),
            painter: _MiniOstrichPainter(_motion.value),
          ),
        ),
        if (widget.message != null) ...[
          const SizedBox(height: 8),
          Text(widget.message!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textMuted)),
        ],
      ]),
    );
  }
}

class _MiniOstrichPainter extends CustomPainter {
  const _MiniOstrichPainter(this.progress);
  final double progress;

  static const gold = Color(0xFFFFD36A);
  static const paleGold = Color(0xFFFFE7A0);
  static const darkGold = Color(0xFF9B641F);

  @override
  void paint(Canvas canvas, Size size) {
    final phase = progress * math.pi * 2;
    final bob = math.sin(phase * 2) * 2.2;
    final scale = size.width / 104;
    canvas.save();
    canvas.scale(scale);
    canvas.translate(0, bob);

    final glow = Paint()
      ..color = gold.withValues(alpha: .12)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
    canvas.drawOval(const Rect.fromLTWH(13, 59, 75, 8), glow);

    // Feathered body and tail, facing right.
    final body = Paint()
      ..shader = const LinearGradient(
        colors: [paleGold, gold, darkGold],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ).createShader(const Rect.fromLTWH(24, 22, 54, 38));
    canvas.drawOval(const Rect.fromLTWH(24, 25, 54, 34), body);
    final dark = Paint()..color = const Color(0xFF282019);
    canvas.drawOval(const Rect.fromLTWH(31, 28, 43, 27), dark);
    for (var i = 0; i < 5; i++) {
      final y = 31.0 + i * 5;
      final feather = Path()
        ..moveTo(37, y)
        ..quadraticBezierTo(17 - i * 2, y - 5, 9, y + 1)
        ..quadraticBezierTo(23, y + 9, 39, y + 5)
        ..close();
      canvas.drawPath(feather, Paint()
        ..color = i.isEven ? gold : darkGold
        ..style = PaintingStyle.fill);
      canvas.drawPath(feather, Paint()
        ..color = paleGold.withValues(alpha: .7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .7);
    }

    // Long curved neck, head and beak.
    final neck = Path()
      ..moveTo(66, 34)
      ..cubicTo(77, 25, 70, 8, 83, 7)
      ..cubicTo(88, 6, 91, 10, 88, 14);
    canvas.drawPath(neck, Paint()
      ..color = gold
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round);
    canvas.drawCircle(const Offset(86, 8), 5, Paint()..color = paleGold);
    canvas.drawCircle(const Offset(88, 7), 1.1, dark);
    final beak = Path()
      ..moveTo(90, 8)
      ..lineTo(101, 11)
      ..lineTo(90, 13)
      ..close();
    canvas.drawPath(beak, Paint()..color = gold);

    // Alternating long running legs.
    for (var i = 0; i < 2; i++) {
      final swing = math.sin(phase + i * math.pi);
      final hip = Offset(i == 0 ? 42 : 59, 53);
      final lift = math.max(0.0, swing).toDouble() * 7;
      final knee = Offset(hip.dx + swing * 9, 63 - lift);
      final ankle = Offset(knee.dx + swing * 8, 70 - lift);
      final legPaint = Paint()
        ..color = i == 0 ? paleGold : gold
        ..strokeWidth = 2.8
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(hip, knee, legPaint);
      canvas.drawLine(knee, ankle, legPaint..strokeWidth = 2.1);
      canvas.drawLine(ankle, Offset(ankle.dx + 7, ankle.dy + 1),
          legPaint..strokeWidth = 1.8);
    }

    // Short gold speed trails.
    final trail = Paint()
      ..color = gold.withValues(alpha: .5)
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) {
      final y = 25.0 + i * 7 + math.sin(phase + i) * 1.5;
      canvas.drawLine(Offset(0, y), Offset(12 + i * 3, y), trail);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MiniOstrichPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.title, this.message, this.onRetry, this.retryLabel = 'تلاش دوباره'});
  final String title;
  final String? message;
  final VoidCallback? onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.cloud_off_outlined, size: 48, color: AppColors.gold),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          if (message != null) ...[
            const SizedBox(height: 8),
            Text(message!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textMuted, height: 1.6)),
          ],
          if (onRetry != null) ...[
            const SizedBox(height: 20),
            FilledButton(onPressed: onRetry, child: Text(retryLabel)),
          ],
        ]),
      ),
    );
  }
}

/// Shown where real data does not exist (yet). Never fake numbers.
class EmptyHint extends StatelessWidget {
  const EmptyHint(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(text, style: const TextStyle(color: AppColors.textMuted, height: 1.6));
  }
}
