import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

/// Shared VIP HOMEE loading poster. The bedroom and ostrich remain static;
/// only the gold progress indicator animates.
class LoadingView extends StatelessWidget {
  const LoadingView({super.key, this.message});
  final String? message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 390),
        child: AspectRatio(
          aspectRatio: 9 / 16,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.asset(
                  'assets/file_000000004fcc91f58333c41560724f46.png',
                  fit: BoxFit.cover,
                  alignment: Alignment.center,
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x22000000),
                        Color(0x33000000),
                        Color(0xE6000000),
                      ],
                      stops: [0, .48, 1],
                    ),
                  ),
                ),
                const Positioned(
                  top: 22,
                  left: 0,
                  right: 0,
                  child: Text(
                    'VIP HOMEE',
                    textAlign: TextAlign.center,
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                      color: AppColors.gold,
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 3,
                      shadows: [Shadow(color: Colors.black87, blurRadius: 12)],
                    ),
                  ),
                ),
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 132,
                  child: SizedBox(
                    height: 190,
                    child: CustomPaint(painter: _StaticOstrichPainter()),
                  ),
                ),
                Positioned(
                  left: 28,
                  right: 28,
                  bottom: 48,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        message ?? 'در حال بارگذاری...',
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFFFFE8B0),
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          shadows: [Shadow(color: Colors.black, blurRadius: 8)],
                        ),
                      ),
                      const SizedBox(height: 18),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: const LinearProgressIndicator(
                          minHeight: 6,
                          backgroundColor: Color(0x665C4827),
                          valueColor: AlwaysStoppedAnimation<Color>(AppColors.gold),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A still, gold illustration: no body, leg, trail, or background animation.
class _StaticOstrichPainter extends CustomPainter {
  const _StaticOstrichPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final gold = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFFFFE7A0), Color(0xFFFFC64D), Color(0xFF9B641F)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(Offset.zero & size);
    final dark = Paint()..color = const Color(0xFF302316);
    final line = Paint()
      ..color = const Color(0xFFFFD36A)
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    canvas.save();
    canvas.translate(size.width * .50, size.height * .08);
    canvas.scale(size.width / 250);

    canvas.drawOval(const Rect.fromLTWH(-63, 73, 126, 78), gold);
    canvas.drawOval(const Rect.fromLTWH(-51, 82, 101, 57), dark);

    for (var i = 0; i < 6; i++) {
      final feather = Path()
        ..moveTo(-48, 92 + i * 7)
        ..quadraticBezierTo(-91, 67 + i * 7, -111, 91 + i * 7)
        ..quadraticBezierTo(-81, 119 + i * 6, -48, 108 + i * 6)
        ..close();
      canvas.drawPath(feather, Paint()..color = i.isEven
          ? const Color(0xFFFFD36A)
          : const Color(0xFFB87922));
    }

    final neck = Path()
      ..moveTo(35, 91)
      ..cubicTo(63, 61, 50, 17, 78, 8)
      ..cubicTo(94, 2, 105, 15, 98, 29);
    canvas.drawPath(neck, line);
    canvas.drawCircle(const Offset(91, 12), 14, gold);
    canvas.drawCircle(const Offset(97, 9), 2.6, dark);
    final beak = Path()
      ..moveTo(103, 14)
      ..lineTo(125, 21)
      ..lineTo(103, 26)
      ..close();
    canvas.drawPath(beak, Paint()..color = const Color(0xFFFFC64D));

    canvas.drawLine(const Offset(-28, 143), const Offset(-42, 177), line);
    canvas.drawLine(const Offset(-42, 177), const Offset(-62, 181), line..strokeWidth = 5);
    canvas.drawLine(const Offset(24, 143), const Offset(39, 177), line..strokeWidth = 8);
    canvas.drawLine(const Offset(39, 177), const Offset(60, 181), line..strokeWidth = 5);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _StaticOstrichPainter oldDelegate) => false;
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
