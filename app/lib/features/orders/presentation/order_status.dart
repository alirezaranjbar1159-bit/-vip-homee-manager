import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';

const Map<String, String> _labels = {
  'pending': 'در انتظار پرداخت',
  'processing': 'در حال پردازش',
  'on-hold': 'در انتظار بررسی',
  'completed': 'تکمیل‌شده',
  'cancelled': 'لغوشده',
  'refunded': 'مسترد‌شده',
  'failed': 'ناموفق',
};

/// Persian label for a WooCommerce status slug. Unknown/custom statuses keep the server's own label.
String orderStatusLabel(String slug, [String serverLabel = '']) {
  return _labels[slug] ?? (serverLabel.isNotEmpty ? serverLabel : slug);
}

Color orderStatusColor(String slug) {
  switch (slug) {
    case 'processing':
      return AppColors.turquoise;
    case 'completed':
      return AppColors.success;
    case 'pending':
    case 'on-hold':
      return AppColors.warning;
    case 'cancelled':
    case 'failed':
      return AppColors.danger;
    default:
      return AppColors.textMuted;
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.slug, this.serverLabel = ''});
  final String slug;
  final String serverLabel;

  @override
  Widget build(BuildContext context) {
    final color = orderStatusColor(slug);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: color.withAlpha(36), borderRadius: BorderRadius.circular(20), border: Border.all(color: color.withAlpha(90))),
      child: Text(orderStatusLabel(slug, serverLabel), style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }
}
