import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/jalali.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/persian_digits.dart';
import '../domain/order_models.dart';
import 'order_detail_page.dart';
import 'order_status.dart';

/// One order row (number, customer, date, amount, status). Tapping opens the read-only detail.
class OrderTile extends StatelessWidget {
  const OrderTile({super.key, required this.order});
  final OrderSummary order;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: AppColors.goldBorder));
    return Material(
      color: AppColors.surface,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => OrderDetailPage(orderId: order.id, number: order.number))),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('سفارش ${toPersianDigits('#${order.number}')}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(order.customerName.isEmpty ? 'بدون نام مشتری' : order.customerName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.textMuted)),
                const SizedBox(height: 4),
                Text(formatJalaliDateTime(order.dateCreated), style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                if (order.orderSource == 'guest_email_match') ...[
                  const SizedBox(height: 5),
                  const Text('سفارش مهمان • ایمیل یکسان',
                    style: TextStyle(color: AppColors.goldLight, fontSize: 11, fontWeight: FontWeight.w600)),
                ],
              ]),
            ),
            const SizedBox(width: 12),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              StatusPill(slug: order.status, serverLabel: order.statusLabel),
              const SizedBox(height: 10),
              Text(formatMoney(order.total, order.currency), style: const TextStyle(color: AppColors.goldLight, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text('${toPersianDigits(order.itemsCount)} قلم', style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
            ]),
          ]),
        ),
      ),
    );
  }
}
