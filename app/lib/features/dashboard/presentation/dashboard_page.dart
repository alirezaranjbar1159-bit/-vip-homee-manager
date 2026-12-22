import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_error.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/jalali.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/persian_digits.dart';
import '../../../core/widgets/gold_card.dart';
import '../../../core/widgets/state_views.dart';
import '../../auth/domain/session.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../customers/presentation/customers_page.dart';
import '../../orders/domain/order_models.dart';
import '../../orders/presentation/order_status.dart';
import '../../orders/presentation/order_tile.dart';
import '../../orders/presentation/orders_page.dart';
import '../../orders/presentation/orders_providers.dart';
import '../../products/presentation/products_page.dart';
import '../../sales/presentation/in_person_sale_page.dart';
import '../../staff/presentation/staff_page.dart';
import '../domain/dashboard_models.dart';

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    try {
      await ref.read(ordersRepositoryProvider).dashboard(force: true);
    } catch (_) {
      // Shown by the provider below (it asks again and reports the error).
    }
    try {
      ref.invalidate(dashboardProvider);
      await ref.read(dashboardProvider.future);
    } catch (_) {
      // The error state is rendered by the page.
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(authControllerProvider);
    if (state is! Authenticated) return const SizedBox.shrink();
    final user = state.session.user;
    final summary = ref.watch(dashboardProvider);

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          color: AppColors.gold,
          onRefresh: () => _refresh(ref),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              _Header(user: user),
              if (AppConfig.isStaging) ...[
                const SizedBox(height: 12),
                const _StagingStrip(),
              ],
              const SizedBox(height: 16),
              ...summary.when(
                loading: () => const [Padding(padding: EdgeInsets.symmetric(vertical: 80), child: LoadingView(message: 'در حال دریافت اطلاعات فروشگاه...'))],
                error: (e, _) => [
                  GoldCard(
                    child: ErrorView(
                      title: 'دریافت اطلاعات داشبورد ناموفق بود',
                      message: e is ApiError ? e.userMessage : 'خطای نامشخص',
                      onRetry: () => ref.invalidate(dashboardProvider),
                    ),
                  ),
                ],
                data: (data) => _content(context, user, data),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _content(BuildContext context, AppUser user, DashboardSummary d) {
    final tiles = <Widget>[
      if (user.isManager || user.can('orders.create_in_person'))
        _Tile(
          icon: Icons.point_of_sale_outlined,
          label: 'فروش حضوری',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const InPersonSalePage()),
          ),
        ),
      if (d.newToday != null)
        _Tile(
          icon: Icons.shopping_cart_outlined,
          value: toPersianDigits(d.newToday!),
          label: 'سفارش‌های جدید امروز',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const OrdersListPage(todayOnly: true)),
          ),
        ),
      if (d.sales != null)
        _Tile(
          icon: Icons.payments_outlined,
          value: formatAmount(d.sales!.today.net),
          label: 'فروش امروز (${currencyLabel(d.currency)})',
          onTap: () => ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('گزارش تفصیلی فروش در مرحله ۶ اضافه می‌شود.')),
          ),
        ),
      // Product management is a first-class dashboard tile for managers.
      if (user.isManager || user.can('products.view'))
        _Tile(
          icon: Icons.inventory_2_outlined,
          label: 'مدیریت محصولات',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const ProductsPage()),
          ),
        ),
      if (user.isManager || user.can('customers.view'))
        _Tile(
          icon: Icons.people_alt_outlined,
          label: 'مدیریت مشتریان',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const CustomersPage()),
          ),
        ),
      if (user.can('users.manage'))
        _Tile(
          icon: Icons.manage_accounts_outlined,
          label: 'مدیریت فروشندگان',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const StaffPage()),
          ),
        ),
    ];

    return [
      if (tiles.isNotEmpty)
        LayoutBuilder(
          builder: (context, constraints) {
            final tileWidth = (constraints.maxWidth - 20) / 3;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final tile in tiles)
                  SizedBox(
                    width: tileWidth,
                    child: Align(alignment: Alignment.topCenter, child: tile),
                  ),
              ],
            );
          },
        ),
      if (d.statuses != null && d.statuses!.isNotEmpty) ...[
        const SizedBox(height: 16),
        _StatusCard(statuses: d.statuses!),
      ],
      if (d.sales != null) ...[
        const SizedBox(height: 16),
        _SalesCard(sales: d.sales!, currency: d.currency),
      ],
      if (d.hasOrders) ...[
        const SizedBox(height: 16),
        _RecentOrders(orders: d.recentOrders),
      ],
      if (tiles.isEmpty && !d.hasOrders)
        const GoldCard(child: EmptyHint('دسترسی‌های حساب شما اجازه‌ی نمایش آمار فروشگاه را نمی‌دهد.')),
      const SizedBox(height: 16),
      Center(child: Text(_updatedAt(d.generatedAt), style: const TextStyle(color: AppColors.textMuted, fontSize: 12))),
      const SizedBox(height: 8),
    ];
  }

  String _updatedAt(int epochSeconds) {
    if (epochSeconds <= 0) return '';
    final t = DateTime.fromMillisecondsSinceEpoch(epochSeconds * 1000);
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    return 'آخرین به‌روزرسانی: ${toPersianDigits('$hh:$mm')}  (برای تازه‌سازی صفحه را به پایین بکشید)';
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.user});
  final AppUser user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final initial = user.displayName.isEmpty ? '?' : String.fromCharCode(user.displayName.runes.first);
    return Row(children: [
      CircleAvatar(radius: 26, backgroundColor: AppColors.surfaceHigh, child: Text(initial, style: const TextStyle(color: AppColors.gold, fontSize: 22, fontWeight: FontWeight.w700))),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(user.displayName, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          Text(user.roleLabel, style: const TextStyle(color: AppColors.textMuted)),
        ]),
      ),
      PopupMenuButton<String>(
        icon: const Icon(Icons.more_vert, color: AppColors.gold),
        color: AppColors.surfaceHigh,
        onSelected: (v) => _onMenu(context, ref, v),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'logout', child: Text('خروج')),
          PopupMenuItem(value: 'logout_all', child: Text('خروج از همه‌ی دستگاه‌ها')),
        ],
      ),
    ]);
  }

  Future<void> _onMenu(BuildContext context, WidgetRef ref, String action) async {
    final controller = ref.read(authControllerProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    if (action == 'logout') {
      await controller.logout();
      return;
    }
    try {
      await controller.logoutAll();
    } on ApiError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('انجام نشد: ${e.userMessage}')));
    }
  }
}

class _StagingStrip extends StatelessWidget {
  const _StagingStrip();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
      decoration: BoxDecoration(color: AppColors.warning.withAlpha(36), borderRadius: BorderRadius.circular(12)),
      child: const Text('نسخه‌ی آزمایشی (Staging)', textAlign: TextAlign.center, style: TextStyle(color: AppColors.warning, fontSize: 13)),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, this.value, required this.label, required this.onTap});
  final IconData icon;
  final String? value;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: GoldCard(
          padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
          child: Column(children: [
            SizedBox(width: 52, height: 52, child: Center(child: Icon(icon, color: AppColors.gold, size: 30))),
            const SizedBox(height: 10),
            if (value != null) ...[
              FittedBox(fit: BoxFit.scaleDown, child: Text(value!, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700))),
              const SizedBox(height: 4),
            ],
            Text(label, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
          ]),
        ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.statuses});
  final List<StatusCount> statuses;

  @override
  Widget build(BuildContext context) {
    return GoldCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('وضعیت سفارش‌ها', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.goldLight)),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final s in statuses)
            ActionChip(
              label: Text('${orderStatusLabel(s.slug, s.label)}: ${toPersianDigits(s.count)}'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => OrdersListPage(initialStatus: s.slug))),
              backgroundColor: AppColors.surfaceHigh,
              side: BorderSide(color: orderStatusColor(s.slug).withAlpha(110)),
              labelStyle: TextStyle(color: orderStatusColor(s.slug), fontWeight: FontWeight.w700, fontSize: 13),
            ),
        ]),
      ]),
    );
  }
}

class _SalesCard extends StatelessWidget {
  const _SalesCard({required this.sales, required this.currency});
  final SalesSummary sales;
  final String currency;

  @override
  Widget build(BuildContext context) {
    return GoldCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('فروش (پس از کسر بازگشت وجه)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.goldLight)),
        const SizedBox(height: 12),
        _line('امروز', sales.today),
        _line('۷ روز اخیر', sales.last7Days),
        _line('۳۰ روز اخیر', sales.last30Days),
        const SizedBox(height: 16),
        _SalesBars(daily: sales.daily),
        if (sales.truncated) ...[
          const SizedBox(height: 8),
          const Text('تعداد سفارش‌ها از سقف محاسبه بیشتر بود؛ مبالغ بالا حداقل مقدار واقعی‌اند.', style: TextStyle(color: AppColors.warning, fontSize: 12, height: 1.6)),
        ],
      ]),
    );
  }

  Widget _line(String label, SalesWindow w) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Expanded(child: Text(label, style: const TextStyle(color: AppColors.textMuted))),
        Text(formatMoney(w.net, currency), style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(width: 8),
        Text('(${toPersianDigits(w.orders)} سفارش)', style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
      ]),
    );
  }
}

/// Daily net sales of the last 7 days, drawn with plain boxes (no chart package). The bar height is a
/// visual ratio only; every figure shown as text comes from the server's decimal strings.

double _finiteAmount(String value) {
  final parsed = double.tryParse(value);
  return parsed != null && parsed.isFinite && parsed > 0 ? parsed : 0.0;
}

class _SalesBars extends StatelessWidget {
  const _SalesBars({required this.daily});
  final List<DailySales> daily;

  @override
  Widget build(BuildContext context) {
    if (daily.isEmpty) return const SizedBox.shrink();
    final values = [
      for (final d in daily)
        _finiteAmount(d.net),
    ];
    final maxValue = values.fold<double>(0, (m, v) => v > m ? v : m);
    const maxHeight = 90.0;

    return Column(children: [
      SizedBox(
        height: maxHeight + 4,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (var i = 0; i < daily.length; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    height: maxValue <= 0 ? 3 : (values[i] / maxValue * maxHeight).clamp(3.0, maxHeight),
                    decoration: BoxDecoration(
                      color: i == daily.length - 1 ? AppColors.gold : AppColors.turquoise.withAlpha(170),
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 6),
      Row(children: [
        for (final d in daily)
          Expanded(child: Text(formatJalaliMonthDay(d.date), textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textMuted, fontSize: 10))),
      ]),
      if (maxValue <= 0) ...const [
        SizedBox(height: 8),
        Text('در ۷ روز اخیر فروشی ثبت نشده است.', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
      ],
    ]);
  }
}

class _RecentOrders extends StatelessWidget {
  const _RecentOrders({required this.orders});
  final List<OrderSummary> orders;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Expanded(child: Text('آخرین سفارش‌ها', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.goldLight))),
        TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const OrdersListPage())),
          child: const Text('همه‌ی سفارش‌ها'),
        ),
      ]),
      const SizedBox(height: 8),
      if (orders.isEmpty)
        const GoldCard(child: EmptyHint('هنوز سفارشی ثبت نشده است.'))
      else
        for (final o in orders) ...[
          OrderTile(order: o),
          const SizedBox(height: 10),
        ],
    ]);
  }
}
