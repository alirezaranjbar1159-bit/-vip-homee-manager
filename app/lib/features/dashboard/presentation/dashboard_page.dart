import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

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
import '../../notifications/presentation/notification_bell.dart';
import '../domain/dashboard_models.dart';

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    try {
      await ref.read(ordersRepositoryProvider).dashboard(force: true);
    } catch (_) {}
    try {
      ref.invalidate(dashboardProvider);
      await ref.read(dashboardProvider.future);
    } catch (_) {}
  }

  void _open(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    if (auth is! Authenticated) return const SizedBox.shrink();
    final user = auth.session.user;
    final summary = ref.watch(dashboardProvider);

    return Scaffold(
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      floatingActionButton: (user.isManager || user.can('orders.create_in_person'))
          ? FloatingActionButton(
              tooltip: 'ثبت فروش حضوری',
              backgroundColor: AppColors.turquoise,
              foregroundColor: AppColors.background,
              elevation: 5,
              onPressed: () => _open(context, const InPersonSalePage()),
              child: const Icon(Icons.add_shopping_cart_rounded, size: 27),
            )
          : null,
      bottomNavigationBar: _BottomNavigation(
        canOrders: user.isManager || user.can('orders.view'),
        canProducts: user.isManager || user.can('products.view'),
        canCustomers: user.isManager || user.can('customers.view'),
        onOrders: () => _open(context, const OrdersListPage()),
        onProducts: () => _open(context, const ProductsPage()),
        onCustomers: () => _open(context, const CustomersPage()),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          color: AppColors.gold,
          onRefresh: () => _refresh(ref),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              _Header(user: user),
              const SizedBox(height: 22),
              summary.when(
                loading: () => const Padding(
                  padding: EdgeInsets.symmetric(vertical: 90),
                  child: LoadingView(message: 'در حال دریافت اطلاعات فروشگاه...'),
                ),
                error: (e, _) => GoldCard(
                  child: ErrorView(
                    title: 'دریافت اطلاعات داشبورد ناموفق بود',
                    message: e is ApiError ? e.userMessage : 'خطای نامشخص',
                    onRetry: () => ref.invalidate(dashboardProvider),
                  ),
                ),
                data: (data) => _DashboardContent(
                  user: user,
                  data: data,
                  onOpenOrders: () => _open(context, const OrdersListPage()),
                  onOpenProducts: () => _open(context, const ProductsPage()),
                  onOpenCreateProduct: () => _open(context, const ProductsPage(openCreateImmediately: true)),
                  onOpenCustomers: () => _open(context, const CustomersPage()),
                  onOpenStaff: () => _open(context, const StaffPage()),
                  onOpenSale: () => _open(context, const InPersonSalePage()),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashboardContent extends StatelessWidget {
  const _DashboardContent({
    required this.user,
    required this.data,
    required this.onOpenOrders,
    required this.onOpenProducts,
    required this.onOpenCreateProduct,
    required this.onOpenCustomers,
    required this.onOpenStaff,
    required this.onOpenSale,
  });

  final AppUser user;
  final DashboardSummary data;
  final VoidCallback onOpenOrders;
  final VoidCallback onOpenProducts;
  final VoidCallback onOpenCreateProduct;
  final VoidCallback onOpenCustomers;
  final VoidCallback onOpenStaff;
  final VoidCallback onOpenSale;

  @override
  Widget build(BuildContext context) {
    final canOrders = user.isManager || user.can('orders.view');
    final canProducts = user.isManager || user.can('products.view');
    final canCustomers = user.isManager || user.can('customers.view');
    final canSale = user.isManager || user.can('orders.create_in_person');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionHeading(title: 'نمای کلی فروشگاه', subtitle: 'خلاصه عملکرد و دسترسی سریع'),
        const SizedBox(height: 12),
        _MetricsGrid(data: data, canOrders: canOrders),
        if (canOrders && data.statuses != null) ...[
          const SizedBox(height: 22),
          _UrgentActions(statuses: data.statuses!, onOpenOrders: onOpenOrders),
        ],
        const SizedBox(height: 22),
        const _SectionHeading(title: 'دسترسی سریع', subtitle: 'ابزارهای پرکاربرد مدیریت فروشگاه'),
        const SizedBox(height: 12),
        _ShortcutGrid(
          items: [
            if (canSale)
              _ShortcutData(Icons.point_of_sale_rounded, 'فروش حضوری', 'ثبت سفارش جدید', onOpenSale, accent: AppColors.turquoise),
            if (canProducts)
              _ShortcutData(Icons.add_box_outlined, 'افزودن محصول', 'ثبت کالای جدید', onOpenCreateProduct),
            if (canOrders)
              _ShortcutData(Icons.receipt_long_outlined, 'مدیریت سفارش‌ها', 'پیگیری و تغییر وضعیت', onOpenOrders),
            if (canProducts)
              _ShortcutData(Icons.inventory_2_outlined, 'مدیریت محصولات', 'موجودی و مشخصات کالا', onOpenProducts),
            if (canCustomers)
              _ShortcutData(Icons.groups_2_outlined, 'مدیریت مشتریان', 'مشاهده مشتریان', onOpenCustomers),
            if (user.can('users.manage'))
              _ShortcutData(Icons.manage_accounts_outlined, 'مدیریت فروشندگان', 'کاربران و دسترسی‌ها', onOpenStaff),
          ],
        ),
        if (data.statuses != null && data.statuses!.isNotEmpty) ...[
          const SizedBox(height: 22),
          _StatusCard(statuses: data.statuses!),
        ],
        if (data.sales != null) ...[
          const SizedBox(height: 22),
          _SalesCard(sales: data.sales!, currency: data.currency),
        ],
        if (data.hasOrders) ...[
          const SizedBox(height: 22),
          _RecentOrders(orders: data.recentOrders),
        ],
        if (!canOrders && !canProducts && !canCustomers && !canSale)
          const GoldCard(child: EmptyHint('دسترسی‌های حساب شما اجازه‌ی نمایش بخش‌های مدیریتی را نمی‌دهد.')),
        const SizedBox(height: 18),
        Center(
          child: Text(
            _updatedAt(data.generatedAt),
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
          ),
        ),
      ],
    );
  }

  String _updatedAt(int epochSeconds) {
    if (epochSeconds <= 0) return '';
    final t = DateTime.fromMillisecondsSinceEpoch(epochSeconds * 1000);
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    return 'آخرین به‌روزرسانی: ${toPersianDigits('$hh:$mm')}  •  برای تازه‌سازی صفحه را پایین بکشید';
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.user});
  final AppUser user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final initial = user.displayName.isEmpty ? '?' : String.fromCharCode(user.displayName.runes.first);
    return Row(
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(colors: [AppColors.goldLight, AppColors.goldDark]),
            boxShadow: [BoxShadow(color: AppColors.gold.withAlpha(35), blurRadius: 16)],
          ),
          child: Center(child: Text(initial, style: const TextStyle(color: AppColors.background, fontSize: 21, fontWeight: FontWeight.w900))),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('VIP HOMEE', style: TextStyle(color: AppColors.gold, fontSize: 11, letterSpacing: 2, fontWeight: FontWeight.w800)),
              const SizedBox(height: 3),
              Text('سلام، ${user.displayName}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              Text(user.roleLabel, style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
            ],
          ),
        ),
        const SizedBox(width: 4),
        NotificationBell(userId: user.id.toString()),
        const SizedBox(width: 4),
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_horiz_rounded, color: AppColors.gold, size: 27),
          color: AppColors.surfaceHigh,
          onSelected: (v) => _onMenu(context, ref, v),
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'logout', child: Text('خروج از حساب')),
            PopupMenuItem(value: 'logout_all', child: Text('خروج از همه‌ی دستگاه‌ها')),
          ],
        ),
      ],
    );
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

class _BottomNavigation extends StatelessWidget {
  const _BottomNavigation({
    required this.canOrders,
    required this.canProducts,
    required this.canCustomers,
    required this.onOrders,
    required this.onProducts,
    required this.onCustomers,
  });

  final bool canOrders;
  final bool canProducts;
  final bool canCustomers;
  final VoidCallback onOrders;
  final VoidCallback onProducts;
  final VoidCallback onCustomers;

  @override
  Widget build(BuildContext context) {
    return BottomAppBar(
      color: AppColors.surface,
      elevation: 12,
      notchMargin: 8,
      shape: const CircularNotchedRectangle(),
      child: SizedBox(
        height: 62,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _NavItem(icon: Icons.dashboard_rounded, label: 'خانه', selected: true, onTap: () {}),
            if (canOrders) _NavItem(icon: Icons.receipt_long_outlined, label: 'سفارش‌ها', onTap: onOrders),
            const SizedBox(width: 48),
            if (canProducts) _NavItem(icon: Icons.inventory_2_outlined, label: 'محصولات', onTap: onProducts),
            if (canCustomers) _NavItem(icon: Icons.people_outline_rounded, label: 'مشتریان', onTap: onCustomers),
          ],
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({required this.icon, required this.label, required this.onTap, this.selected = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.gold : AppColors.textMuted;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: 66,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 21),
            const SizedBox(height: 3),
            Text(label, style: TextStyle(color: color, fontSize: 10, fontWeight: selected ? FontWeight.w800 : FontWeight.w500)),
          ],
        ),
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, required this.subtitle});
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(width: 3, height: 30, decoration: BoxDecoration(color: AppColors.gold, borderRadius: BorderRadius.circular(4))),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.goldLight)),
              const SizedBox(height: 2),
              Text(subtitle, style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
            ],
          ),
        ),
      ],
    );
  }
}

class _MetricsGrid extends StatelessWidget {
  const _MetricsGrid({required this.data, required this.canOrders});
  final DashboardSummary data;
  final bool canOrders;

  @override
  Widget build(BuildContext context) {
    final items = <_MetricData>[
      if (canOrders && data.newToday != null)
        _MetricData(Icons.shopping_bag_outlined, 'سفارش جدید امروز', toPersianDigits(data.newToday!), AppColors.turquoise),
      if (data.sales != null)
        _MetricData(Icons.account_balance_wallet_outlined, 'فروش خالص امروز', formatAmount(data.sales!.today.net), AppColors.gold),
      if (data.customersRegistered != null)
        _MetricData(Icons.person_add_alt_1_outlined, 'مشتریان ثبت‌نام‌شده', toPersianDigits(data.customersRegistered!), AppColors.success),
      if (data.statuses != null)
        _MetricData(Icons.pending_actions_rounded, 'در انتظار رسیدگی', toPersianDigits(data.countFor('pending') + data.countFor('on-hold')), AppColors.warning),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final item in items)
              SizedBox(
                width: width,
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: item.color.withAlpha(55)),
                    boxShadow: [BoxShadow(color: Colors.black.withAlpha(18), blurRadius: 12, offset: const Offset(0, 5))],
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 39,
                        height: 39,
                        decoration: BoxDecoration(color: item.color.withAlpha(24), borderRadius: BorderRadius.circular(13)),
                        child: Icon(item.icon, color: item.color, size: 21),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                            const SizedBox(height: 3),
                            Text(item.label, maxLines: 2, style: const TextStyle(fontSize: 10, color: AppColors.textMuted, height: 1.3)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _MetricData {
  const _MetricData(this.icon, this.label, this.value, this.color);
  final IconData icon;
  final String label;
  final String value;
  final Color color;
}

class _UrgentActions extends StatelessWidget {
  const _UrgentActions({required this.statuses, required this.onOpenOrders});
  final List<StatusCount> statuses;
  final VoidCallback onOpenOrders;

  @override
  Widget build(BuildContext context) {
    final urgent = statuses.where((s) => s.slug == 'pending' || s.slug == 'on-hold').toList();
    final total = urgent.fold<int>(0, (sum, s) => sum + s.count);
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF2A2114), Color(0xFF171B1B)]),
        border: Border.all(color: AppColors.warning.withAlpha(95)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: AppColors.warning.withAlpha(25), borderRadius: BorderRadius.circular(11)),
                child: const Icon(Icons.notifications_active_outlined, color: AppColors.warning, size: 19),
              ),
              const SizedBox(width: 9),
              const Expanded(child: Text('نیازمند اقدام فوری', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: AppColors.warning.withAlpha(28), borderRadius: BorderRadius.circular(20)),
                child: Text(toPersianDigits(total), style: const TextStyle(color: AppColors.warning, fontWeight: FontWeight.w900)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (total == 0)
            const Text('سفارش در انتظار پرداخت یا بررسی ندارید.', style: TextStyle(color: AppColors.textMuted, fontSize: 12))
          else ...[
            Text('$total سفارش برای بررسی وجود دارد.', style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in urgent.where((s) => s.count > 0))
                  ActionChip(
                    avatar: Icon(Icons.circle, size: 8, color: orderStatusColor(s.slug)),
                    label: Text('${orderStatusLabel(s.slug, s.label)}: ${toPersianDigits(s.count)}'),
                    onPressed: onOpenOrders,
                    backgroundColor: AppColors.surfaceHigh,
                    side: BorderSide(color: orderStatusColor(s.slug).withAlpha(80)),
                    labelStyle: const TextStyle(fontSize: 11, color: AppColors.text),
                  ),
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: onOpenOrders,
                icon: const Icon(Icons.arrow_back_rounded, size: 16),
                label: const Text('بررسی سفارش‌ها'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ShortcutData {
  const _ShortcutData(this.icon, this.title, this.subtitle, this.onTap, {this.accent = AppColors.gold});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Color accent;
}

class _ShortcutGrid extends StatelessWidget {
  const _ShortcutGrid({required this.items});
  final List<_ShortcutData> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final item in items)
              SizedBox(
                width: width,
                child: Material(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    onTap: item.onTap,
                    borderRadius: BorderRadius.circular(18),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 105),
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: AppColors.goldBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(color: item.accent.withAlpha(24), borderRadius: BorderRadius.circular(12)),
                            child: Icon(item.icon, color: item.accent, size: 21),
                          ),
                          const SizedBox(height: 10),
                          Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                          const SizedBox(height: 3),
                          Text(item.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.textMuted, fontSize: 10)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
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
              labelStyle: TextStyle(color: orderStatusColor(s.slug), fontWeight: FontWeight.w700, fontSize: 12),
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
        const Text('گزارش فروش', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.goldLight)),
        const SizedBox(height: 3),
        const Text('مبالغ خالص پس از کسر بازگشت وجه', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
        const SizedBox(height: 12),
        _line('امروز', sales.today),
        _line('۷ روز اخیر', sales.last7Days),
        _line('۳۰ روز اخیر', sales.last30Days),
        const SizedBox(height: 16),
        _SalesBars(daily: sales.daily),
        if (sales.truncated) ...[
          const SizedBox(height: 8),
          const Text('تعداد سفارش‌ها از سقف محاسبه بیشتر بود؛ مبالغ بالا حداقل مقدار واقعی‌اند.', style: TextStyle(color: AppColors.warning, fontSize: 12)),
        ],
      ]),
    );
  }

  Widget _line(String label, SalesWindow w) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        Expanded(child: Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 12))),
        Text(formatMoney(w.net, currency), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
        const SizedBox(width: 8),
        Text('(${toPersianDigits(w.orders)} سفارش)', style: const TextStyle(color: AppColors.textMuted, fontSize: 10)),
      ]),
    );
  }
}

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
    final values = [for (final d in daily) _finiteAmount(d.net)];
    final maxValue = values.fold<double>(0, (m, v) => v > m ? v : m);
    const maxHeight = 82.0;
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
          Expanded(child: Text(formatJalaliMonthDay(d.date), textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textMuted, fontSize: 9))),
      ]),
      if (maxValue <= 0) ...const [
        SizedBox(height: 8),
        Text('در ۷ روز اخیر فروشی ثبت نشده است.', style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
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
          child: const Text('مشاهده همه'),
        ),
      ]),
      const SizedBox(height: 8),
      if (orders.isEmpty)
        const GoldCard(child: EmptyHint('هنوز سفارشی ثبت نشده است.'))
      else
        for (final order in orders) ...[
          OrderTile(order: order),
          const SizedBox(height: 10),
        ],
    ]);
  }
}
