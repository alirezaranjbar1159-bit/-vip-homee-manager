import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_error.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/jalali.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/persian_digits.dart';
import '../../../core/widgets/gold_card.dart';
import '../../../core/widgets/state_views.dart';
import '../../auth/presentation/auth_controller.dart';

Map<String, dynamic> _obj(Object? value) => value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
List<Map<String, dynamic>> _list(Object? value) => value is List ? value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];
String _str(Object? value) => value == null ? '' : value.toString();
int _int(Object? value) => value is num ? value.toInt() : int.tryParse(_str(value)) ?? 0;

final customersDioProvider = Provider<Dio>((ref) {
  ref.watch(authControllerProvider.select((state) => state is Authenticated ? state.session.user.id : null));
  return ref.watch(authedDioProvider);
});

class CustomersPage extends ConsumerStatefulWidget {
  const CustomersPage({super.key});
  @override
  ConsumerState<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends ConsumerState<CustomersPage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  Timer? _debounce;
  List<Map<String, dynamic>> _items = [];
  int _page = 0, _total = 0, _totalPages = 0, _request = 0;
  bool _loading = true, _more = false, _selectMode = false, _deleting = false;
  final Set<String> _selected = <String>{};
  ApiError? _error;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
    _scroll.addListener(() {
      if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 220) _loadMore();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _searchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () => _load(reset: true));
    setState(() {});
  }

  Future<void> _load({required bool reset}) async {
    final request = ++_request;
    if (mounted) setState(() { if (reset) { _loading = true; _error = null; } else { _more = true; } });
    try {
      final response = await ref.read(customersDioProvider).get<dynamic>('/customers', queryParameters: {
        'page': reset ? '1' : '${_page + 1}',
        'per_page': '20',
        if (_search.text.trim().isNotEmpty) 'search': _search.text.trim(),
      });
      final data = _obj(response.data);
      final pagination = _obj(data['pagination']);
      if (!mounted || request != _request) return;
      setState(() {
        final rows = _list(data['items']);
        _items = reset ? rows : [..._items, ...rows];
        _page = _int(pagination['page']);
        _total = _int(pagination['total']);
        _totalPages = _int(pagination['total_pages']);
        _loading = false;
        _more = false;
        _error = null;
      });
    } on DioException catch (error) {
      if (!mounted || request != _request) return;
      setState(() { _loading = false; _more = false; _error = ApiError.fromDio(error); });
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _more || _page >= _totalPages) return;
    await _load(reset: false);
  }

  bool _isDeletable(Map<String, dynamic> item) =>
      _int(item['user_id']) > 0 && _str(item['customer_type']) == 'registered';

  void _toggleCustomer(String id, bool selected) {
    if (selected && _selected.length >= 50) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('در هر نوبت حداکثر ۵۰ حساب را می‌توانید حذف کنید.')));
      return;
    }
    setState(() {
      if (selected) { _selected.add(id); } else { _selected.remove(id); }
      if (_selected.isEmpty) _selectMode = false;
    });
  }

  void _selectVisibleCustomers() {
    setState(() {
      final visible = _items.where(_isDeletable).map((item) => _str(item['id']));
      final allSelected = visible.isNotEmpty && visible.every(_selected.contains);
      if (allSelected) { _selected.removeAll(visible); }
      else {
        final remaining = 50 - _selected.length;
        _selected.addAll(visible.where((id) => !_selected.contains(id)).take(remaining));
        _selectMode = true;
        if (visible.where((id) => !_selected.contains(id)).isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('حداکثر ۵۰ حساب انتخاب شد.')));
        }
      }
      if (_selected.isEmpty) _selectMode = false;
    });
  }

  Future<void> _deleteSelected() async {
    if (_selected.isEmpty || _deleting) return;
    final ids = _selected.toList(growable: false);
    final selectedCustomers = _items.where((item) => ids.contains(_str(item['id']))).toList(growable: false);
    final completedOrderCount = selectedCustomers.fold<int>(0, (sum, item) => sum + _int(item['completed_orders_count']));
    final customersWithCompletedOrders = selectedCustomers.where((item) => _int(item['completed_orders_count']) > 0).toList(growable: false);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف حساب مشتریان'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (completedOrderCount > 0) ...[
            Container(width: double.infinity, padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.red.withValues(alpha: 0.12), border: Border.all(color: Colors.red, width: 2), borderRadius: BorderRadius.circular(14)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Row(children: [Icon(Icons.warning_amber_rounded, color: Colors.red, size: 30), SizedBox(width: 8), Expanded(child: Text('هشدار مهم: سابقه خرید تکمیل‌شده', style: TextStyle(color: Colors.red, fontWeight: FontWeight.w900, fontSize: 16)))]),
                const SizedBox(height: 8),
                Text('برای ${toPersianDigits(customersWithCompletedOrders.length)} مشتری، مجموعاً ${toPersianDigits(completedOrderCount)} سفارش تکمیل‌شده ثبت شده است.', style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                ...customersWithCompletedOrders.take(5).map((item) => Text('• ${_str(item['name']).isEmpty ? 'بدون نام' : _str(item['name'])}: ${toPersianDigits(_int(item['completed_orders_count']))} سفارش')),
                if (customersWithCompletedOrders.length > 5) Text('و ${toPersianDigits(customersWithCompletedOrders.length - 5)} مشتری دیگر'),
                const SizedBox(height: 8),
                const Text('حساب کاربری حذف می‌شود؛ سفارش‌ها و مبالغ آن‌ها باقی می‌مانند، اما پیوند سفارش با حساب حذف‌شده ممکن است به حالت مهمان تبدیل شود.', style: TextStyle(color: Colors.red, fontWeight: FontWeight.w700)),
              ]),
            ),
            const SizedBox(height: 12),
          ],
          Text('حساب ${toPersianDigits(ids.length)} مشتری انتخاب‌شده از وردپرس حذف می‌شود. سوابق سفارش‌ها و اطلاعات مالی سفارش‌ها باقی می‌مانند. مشتریان مهمان که حساب کاربری ندارند حذف نمی‌شوند.'),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('انصراف')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.warning),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حذف حساب‌ها'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    try {
      final response = await ref.read(customersDioProvider).delete<dynamic>(
        '/customers', data: {'customer_ids': ids, 'confirm_completed_orders': completedOrderCount > 0},
      );
      final data = _obj(response.data);
      final deleted = _int(data['deleted_count']);
      final skipped = _int(data['skipped_count']);
      if (!mounted) return;
      setState(() {
        _items.removeWhere((item) => ids.contains(_str(item['id'])) && _isDeletable(item));
        _total = (_total - deleted).clamp(0, 1 << 31).toInt();
        _selected.clear(); _selectMode = false; _deleting = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
        '${toPersianDigits(deleted)} حساب حذف شد؛ ${toPersianDigits(skipped)} مورد به دلیل نداشتن حساب یا عدم امکان حذف، باقی ماند.',
      )));
      await _load(reset: true);
    } on DioException catch (error) {
      if (!mounted) return;
      setState(() => _deleting = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ApiError.fromDio(error).userMessage)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final user = auth is Authenticated ? auth.session.user : null;
    if (user == null || (!user.isManager && !user.can('customers.view'))) {
      return Scaffold(appBar: AppBar(title: const Text('مدیریت مشتریان')),
        body: const Center(child: Text('دسترسی به این بخش برای حساب شما فعال نیست.')));
    }
    final canDeleteCustomers = user.can('customers.delete');
    return Scaffold(
      appBar: AppBar(title: Text(_selectMode ? 'انتخاب مشتریان (${toPersianDigits(_selected.length)})' : 'مدیریت مشتریان'), actions: [
        if (_selectMode) ...[
          IconButton(tooltip: 'انتخاب یا لغو انتخاب مشتریان قابل حذف در فهرست فعلی', onPressed: _deleting ? null : _selectVisibleCustomers, icon: const Icon(Icons.select_all)),
          IconButton(tooltip: 'لغو انتخاب', onPressed: _deleting ? null : () => setState(() { _selected.clear(); _selectMode = false; }), icon: const Icon(Icons.close)),
        ] else
          IconButton(tooltip: 'انتخاب برای حذف', onPressed: canDeleteCustomers && _items.any(_isDeletable) ? () => setState(() => _selectMode = true) : null, icon: const Icon(Icons.checklist)),
        IconButton(onPressed: _loading || _deleting ? null : () => _load(reset: true), icon: const Icon(Icons.refresh)),
      ]),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          child: TextField(
            controller: _search,
            onChanged: _searchChanged,
            decoration: InputDecoration(
              hintText: 'جست‌وجوی نام، ایمیل یا شماره موبایل',
              prefixIcon: const Icon(Icons.search, color: AppColors.gold),
              suffixIcon: _search.text.isEmpty ? null : IconButton(
                onPressed: () { _search.clear(); _load(reset: true); setState(() {}); },
                icon: const Icon(Icons.close),
              ),
            ),
          ),
        ),
        if (!_loading && _error == null)
          Padding(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
            child: Align(alignment: Alignment.centerRight,
              child: Text('${toPersianDigits(_total)} مشتری', style: const TextStyle(color: AppColors.textMuted)))),
        Expanded(
          child: _loading && _items.isEmpty
            ? const LoadingView(message: 'در حال دریافت مشتریان...')
            : _error != null && _items.isEmpty
              ? ErrorView(title: 'دریافت مشتریان ناموفق بود', message: _error!.userMessage, onRetry: () => _load(reset: true))
              : _items.isEmpty
                ? const Center(child: EmptyHint('مشتری‌ای با این مشخصات پیدا نشد.'))
                : RefreshIndicator(
                    color: AppColors.gold,
                    onRefresh: () => _load(reset: true),
                    child: ListView.separated(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      itemCount: _items.length + (_more || _page < _totalPages ? 1 : 0),
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        if (index == _items.length) {
                          return Center(child: _more
                            ? const Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator(color: AppColors.gold))
                            : TextButton(onPressed: _loadMore, child: const Text('نمایش مشتریان بیشتر')));
                        }
                        final item = _items[index];
                        final name = _str(item['name']);
                        return Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: _selectMode
                                ? (_isDeletable(item) ? () => _toggleCustomer(_str(item['id']), !_selected.contains(_str(item['id']))) : null)
                                : () => Navigator.of(context).push(MaterialPageRoute<void>(
                                    builder: (_) => CustomerProfilePage(customerId: _str(item['id'])))),
                            onLongPress: !_selectMode && _isDeletable(item) ? () {
                              setState(() { _selectMode = true; _selected.add(_str(item['id'])); });
                            } : null,
                            child: GoldCard(child: Row(children: [
                              if (_selectMode)
                                Checkbox(value: _selected.contains(_str(item['id'])), onChanged: _isDeletable(item) ? (value) => _toggleCustomer(_str(item['id']), value == true) : null, activeColor: AppColors.gold)
                              else
                                CircleAvatar(backgroundColor: AppColors.surfaceHigh,
                                child: Text(name.isEmpty ? '?' : name.characters.first,
                                  style: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.w700))),
                              const SizedBox(width: 12),
                              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(name.isEmpty ? 'بدون نام' : name, style: const TextStyle(fontWeight: FontWeight.w700)),
                                if (_str(item['phone']).isNotEmpty) Text(_str(item['phone']), style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                                if (_str(item['email']).isNotEmpty) Text(_str(item['email']), style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                                if (_str(item['city']).isNotEmpty) Text(_str(item['city']), style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
                              ])),
                              if (!_selectMode) const Icon(Icons.chevron_left, color: AppColors.gold)
                              else if (!_isDeletable(item)) const Tooltip(message: 'خریدار مهمان حساب کاربری ندارد؛ سوابق سفارش او حفظ می‌شود.', child: Icon(Icons.lock_outline, color: AppColors.textMuted, size: 18)),
                            ])),
                          ),
                        );
                      },
                    ),
                  ),
        ),
        if (_selectMode)
          SafeArea(top: false, child: Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            decoration: BoxDecoration(color: AppColors.surface, border: Border(top: BorderSide(color: AppColors.gold.withValues(alpha: 0.35)))),
            child: Row(children: [
              Expanded(child: Text('${toPersianDigits(_selected.length)} حساب انتخاب شده', style: const TextStyle(fontWeight: FontWeight.w700))),
              FilledButton.icon(
                onPressed: _selected.isEmpty || _deleting ? null : _deleteSelected,
                icon: _deleting ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.delete_outline),
                label: Text(_deleting ? 'در حال حذف...' : 'حذف انتخاب‌شده‌ها'),
              ),
            ]),
          )),
      ]),
    );
  }
}

class CustomerProfilePage extends ConsumerStatefulWidget {
  const CustomerProfilePage({super.key, required this.customerId});
  final String customerId;
  @override
  ConsumerState<CustomerProfilePage> createState() => _CustomerProfilePageState();
}

class _CustomerProfilePageState extends ConsumerState<CustomerProfilePage> {
  Map<String, dynamic>? _customer;
  List<Map<String, dynamic>> _orders = [];
  int _page = 0, _totalPages = 0;
  bool _loading = true, _more = false;
  ApiError? _error;

  @override
  void initState() { super.initState(); Future.microtask(_load); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final dio = ref.read(customersDioProvider);
      final results = await Future.wait([
        dio.get<dynamic>('/customers/${widget.customerId}'),
        dio.get<dynamic>('/customers/${widget.customerId}/orders', queryParameters: {'page': '1', 'per_page': '20'}),
      ]);
      final customer = _obj(_obj(results[0].data)['customer']);
      final history = _obj(results[1].data);
      final pagination = _obj(history['pagination']);
      if (!mounted) return;
      setState(() {
        _customer = customer; _orders = _list(history['items']);
        _page = _int(pagination['page']); _totalPages = _int(pagination['total_pages']);
        _loading = false;
      });
    } on DioException catch (error) {
      if (mounted) setState(() { _loading = false; _error = ApiError.fromDio(error); });
    }
  }

  Future<void> _loadMore() async {
    if (_more || _page >= _totalPages) return;
    setState(() => _more = true);
    try {
      final response = await ref.read(customersDioProvider).get<dynamic>(
        '/customers/${widget.customerId}/orders',
        queryParameters: {'page': '${_page + 1}', 'per_page': '20'},
      );
      final data = _obj(response.data);
      final pagination = _obj(data['pagination']);
      if (!mounted) return;
      setState(() { _orders = [..._orders, ..._list(data['items'])]; _page = _int(pagination['page']); _totalPages = _int(pagination['total_pages']); _more = false; });
    } on DioException catch (error) {
      if (mounted) setState(() { _more = false; _error = ApiError.fromDio(error); });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _customer == null) return Scaffold(appBar: AppBar(title: const Text('پرونده مشتری')), body: const LoadingView(message: 'در حال دریافت پرونده مشتری...'));
    if (_error != null && _customer == null) return Scaffold(appBar: AppBar(title: const Text('پرونده مشتری')), body: ErrorView(title: 'دریافت پرونده مشتری ناموفق بود', message: _error!.userMessage, onRetry: _load));
    final c = _customer;
    if (c == null) return const SizedBox.shrink();
    final currency = _str(c['currency']);
    return Scaffold(
      appBar: AppBar(title: const Text('پرونده مشتری')),
      body: RefreshIndicator(
        color: AppColors.gold,
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          GoldCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_str(c['name']).isEmpty ? 'بدون نام' : _str(c['name']),
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: AppColors.goldLight)),
            if (_str(c['phone']).isNotEmpty) _info(Icons.phone_outlined, _str(c['phone'])),
            if (_str(c['email']).isNotEmpty) _info(Icons.email_outlined, _str(c['email'])),
            if (_str(c['city']).isNotEmpty) _info(Icons.location_city_outlined, _str(c['city'])),
            if (_str(c['date_registered']).isNotEmpty) _info(Icons.calendar_today_outlined, 'عضویت: ${formatJalaliDate(_str(c['date_registered']))}'),
            _info(Icons.person_outline, _str(c['customer_type']) == 'registered' ? 'دارای حساب کاربری' : 'خریدار مهمان / سفارش حضوری'),
            const Divider(height: 24),
            Row(children: [
              Expanded(child: _metric('تعداد سفارش', toPersianDigits(_int(c['orders_count'])))),
              Expanded(child: _metric('مجموع خرید', formatMoney(_str(c['total_spent']), currency))),
            ]),
          ])),
          const SizedBox(height: 18),
          const Text('تاریخچه سفارش‌ها', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.goldLight)),
          const SizedBox(height: 10),
          if (_orders.isEmpty) const GoldCard(child: EmptyHint('برای این مشتری سفارشی ثبت نشده است.')),
          for (final order in _orders) ...[
            GoldCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('سفارش #${toPersianDigits(_str(order['number']))}', style: const TextStyle(fontWeight: FontWeight.w700))),
                Text(_str(order['status_label']), style: const TextStyle(color: AppColors.gold)),
              ]),
              const SizedBox(height: 6),
              Text(formatJalaliDateTime(_str(order['date_created'])), style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(child: Text('${toPersianDigits(_int(order["items_count"]))} قلم', style: const TextStyle(color: AppColors.textMuted, fontSize: 12))),
                Text(formatMoney(_str(order['total']), _str(order['currency'])), style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
            ])),
            const SizedBox(height: 8),
          ],
          if (_error != null) Text(_error!.userMessage, style: const TextStyle(color: AppColors.warning)),
          if (_more) const Center(child: CircularProgressIndicator(color: AppColors.gold)),
          if (!_more && _page < _totalPages) Center(child: TextButton(onPressed: _loadMore, child: const Text('سفارش‌های قدیمی‌تر'))),
        ]),
      ),
    );
  }

  Widget _info(IconData icon, String value) => Padding(
    padding: const EdgeInsets.only(top: 7),
    child: Row(children: [Icon(icon, size: 17, color: AppColors.textMuted), const SizedBox(width: 8), Expanded(child: Text(value))]),
  );

  Widget _metric(String label, String value) => Column(children: [
    Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
    const SizedBox(height: 5),
    Text(value, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
  ]);
}
