import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/persian_digits.dart';
import '../../../core/widgets/state_views.dart';
import 'order_status.dart';
import 'order_tile.dart';
import 'orders_providers.dart';

/// Read-only order list: number, date, amount and status, filter by status, infinite scroll.
class OrdersListPage extends ConsumerStatefulWidget {
  const OrdersListPage({super.key, this.initialStatus, this.todayOnly = false});

  /// Status slug to open with (from a dashboard chip); null = all.
  final String? initialStatus;
  final bool todayOnly;

  @override
  ConsumerState<OrdersListPage> createState() => _OrdersListPageState();
}

class _OrdersListPageState extends ConsumerState<OrdersListPage> {
  final ScrollController _scroll = ScrollController();

  String get _key => widget.todayOnly ? (widget.initialStatus == null ? 'today' : 'today:${widget.initialStatus}') : (widget.initialStatus ?? '');

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 300) {
      ref.read(ordersListProvider(_key).notifier).loadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(ordersListProvider(_key));
    final controller = ref.read(ordersListProvider(_key).notifier);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.todayOnly ? 'سفارش‌های امروز' : 'سفارش‌ها'),
        actions: [
          IconButton(
            tooltip: 'تازه‌سازی',
            icon: const Icon(Icons.refresh, color: AppColors.gold),
            onPressed: state.loading ? null : controller.refresh,
          ),
        ],
      ),
      body: Column(children: [
        _StatusFilter(state: state, onSelected: controller.setStatus),
        Expanded(child: _Body(state: state, scroll: _scroll, controller: controller)),
      ]),
    );
  }
}

class _StatusFilter extends StatelessWidget {
  const _StatusFilter({required this.state, required this.onSelected});
  final OrdersListState state;
  final void Function(String?) onSelected;

  @override
  Widget build(BuildContext context) {
    final total = state.statuses.fold<int>(0, (sum, s) => sum + s.count);
    final chips = <Widget>[
      _chip('همه', state.statuses.isEmpty ? null : total, null),
      for (final s in state.statuses) _chip(orderStatusLabel(s.slug, s.label), s.count, s.slug),
    ];
    return SizedBox(
      height: 56,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        itemCount: chips.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) => chips[i],
      ),
    );
  }

  Widget _chip(String label, int? count, String? slug) {
    final selected = state.status == slug;
    final text = count == null ? label : '$label (${toPersianDigits(count)})';
    return ChoiceChip(
      label: Text(text),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => onSelected(slug),
      selectedColor: AppColors.gold,
      backgroundColor: AppColors.surfaceHigh,
      side: const BorderSide(color: AppColors.goldBorder),
      labelStyle: TextStyle(color: selected ? Colors.black : AppColors.text, fontWeight: FontWeight.w700, fontSize: 13),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.state, required this.scroll, required this.controller});
  final OrdersListState state;
  final ScrollController scroll;
  final OrdersListController controller;

  @override
  Widget build(BuildContext context) {
    if (state.loading && state.items.isEmpty) return const LoadingView(message: 'در حال دریافت سفارش‌ها...');
    if (state.error != null && state.items.isEmpty) {
      return ErrorView(title: 'دریافت سفارش‌ها ناموفق بود', message: state.error!.userMessage, onRetry: controller.refresh);
    }
    if (state.items.isEmpty) {
      return RefreshIndicator(
        color: AppColors.gold,
        onRefresh: controller.refresh,
        child: ListView(physics: const AlwaysScrollableScrollPhysics(), children: const [
          SizedBox(height: 120),
          Center(child: EmptyHint('سفارشی با این وضعیت وجود ندارد.')),
        ]),
      );
    }

    return RefreshIndicator(
      color: AppColors.gold,
      onRefresh: controller.refresh,
      child: ListView.separated(
        controller: scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        itemCount: state.items.length + 1,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (_, i) {
          if (i < state.items.length) return OrderTile(order: state.items[i]);
          return _Footer(state: state, onRetry: controller.loadMore);
        },
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({required this.state, required this.onRetry});
  final OrdersListState state;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (state.loadingMore) {
      return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator(color: AppColors.gold)));
    }
    if (state.loadMoreError != null) {
      return Padding(
        padding: const EdgeInsets.all(8),
        child: Column(children: [
          Text(state.loadMoreError!.userMessage, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textMuted)),
          TextButton(onPressed: onRetry, child: const Text('تلاش دوباره')),
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Center(
        child: Text(
          state.hasMore ? '' : 'همه‌ی ${toPersianDigits(state.total)} سفارش نمایش داده شد',
          style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
      ),
    );
  }
}
