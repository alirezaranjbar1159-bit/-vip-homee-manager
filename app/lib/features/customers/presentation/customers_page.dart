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
import '../../orders/domain/order_models.dart';
import '../../orders/presentation/order_tile.dart';

class _Customer {
  const _Customer({required this.id, required this.name, required this.email, required this.username,
    required this.registeredAt, required this.ordersCount, required this.totalSpent});
  final int id;
  final String name, email, username, totalSpent;
  final String? registeredAt;
  final int ordersCount;

  factory _Customer.fromJson(Map<String, dynamic> j) => _Customer(
    id: (j['id'] as num?)?.toInt() ?? 0,
    name: (j['name'] ?? '').toString(),
    email: (j['email'] ?? '').toString(),
    username: (j['username'] ?? '').toString(),
    registeredAt: j['date_registered']?.toString(),
    ordersCount: (j['orders_count'] as num?)?.toInt() ?? 0,
    totalSpent: (j['total_spent'] ?? '0').toString(),
  );

  String get title => name.trim().isNotEmpty ? name.trim()
      : (email.isNotEmpty ? email : (username.isNotEmpty ? username : 'مشتری بدون نام'));
}

class CustomersPage extends ConsumerStatefulWidget {
  const CustomersPage({super.key});
  @override
  ConsumerState<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends ConsumerState<CustomersPage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  List<_Customer> _items = [];
  int _page = 0, _totalPages = 0, _total = 0;
  bool _loading = true, _loadingMore = false;
  String? _error, _moreError;

  Dio get _dio => ref.read(authedDioProvider);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    Future.microtask(() => _load(reset: true));
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients || _loading || _loadingMore || _page >= _totalPages) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 260) _loadMore();
  }

  Future<void> _load({required bool reset}) async {
    if (reset) {
      setState(() { _loading = true; _error = null; _moreError = null; _page = 0; _items = []; });
    }
    try {
      final nextPage = reset ? 1 : _page + 1;
      final response = await _dio.get<dynamic>('/customers', queryParameters: {
        'page': '$nextPage', 'per_page': '20',
        if (_search.text.trim().isNotEmpty) 'search': _search.text.trim(),
      });
      final body = response.data;
      if (body is! Map || body['items'] is! List || body['pagination'] is! Map) {
        throw StateError('Invalid customers response');
      }
      final rows = (body['items'] as List).whereType<Map>()
          .map((e) => _Customer.fromJson(Map<String, dynamic>.from(e))).toList();
      final pagination = Map<String, dynamic>.from(body['pagination'] as Map);
      if (!mounted) return;
      setState(() {
        _items = reset ? rows : [..._items, ...rows];
        _page = (pagination['page'] as num?)?.toInt() ?? nextPage;
        _totalPages = (pagination['total_pages'] as num?)?.toInt() ?? _page;
        _total = (pagination['total'] as num?)?.toInt() ?? _items.length;
        _loading = false; _loadingMore = false; _error = null; _moreError = null;
      });
    } on DioException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false; _loadingMore = false;
        if (reset) { _error = ApiError.fromDio(e).userMessage; }
        else { _moreError = ApiError.fromDio(e).userMessage; }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false; _loadingMore = false;
        if (reset) { _error = 'پاسخ فهرست مشتریان از سرور معتبر نیست.'; }
        else { _moreError = 'دریافت ادامهٔ فهرست ناموفق بود.'; }
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _loading || _page >= _totalPages) return;
    setState(() { _loadingMore = true; _moreError = null; });
    await _load(reset: false);
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final canView = auth is Authenticated &&
        (auth.session.user.isManager || auth.session.user.can('customers.view'));
    if (!canView) {
      return Scaffold(
        appBar: AppBar(title: const Text('مدیریت مشتریان')),
        body: const Center(child: Padding(
          padding: EdgeInsets.all(24),
          child: EmptyHint('حساب شما مجوز مشاهدهٔ مشتریان را ندارد.'),
        )),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('مدیریت مشتریان'), actions: [
        IconButton(tooltip: 'تازه‌سازی', onPressed: _loading ? null : () => _load(reset: true),
          icon: const Icon(Icons.refresh, color: AppColors.gold)),
      ]),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            controller: _search, textInputAction: TextInputAction.search,
            onSubmitted: (_) => _load(reset: true),
            decoration: InputDecoration(
              hintText: 'جست‌وجوی نام، ایمیل یا نام کاربری',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(tooltip: 'جست‌وجو', onPressed: () => _load(reset: true),
                icon: const Icon(Icons.arrow_forward)),
            ),
          ),
        ),
        Expanded(
          child: _loading && _items.isEmpty
              ? const LoadingView(message: 'در حال دریافت مشتریان...')
              : _error != null && _items.isEmpty
                  ? ErrorView(title: 'دریافت مشتریان ناموفق بود', message: _error!,
                      onRetry: () => _load(reset: true))
                  : _items.isEmpty
                      ? RefreshIndicator(color: AppColors.gold, onRefresh: () => _load(reset: true),
                          child: ListView(physics: const AlwaysScrollableScrollPhysics(), children: const [
                            SizedBox(height: 110), EmptyHint('مشتری‌ای با این مشخصات پیدا نشد.'),
                          ]))
                      : RefreshIndicator(
                          color: AppColors.gold, onRefresh: () => _load(reset: true),
                          child: ListView.separated(
                            controller: _scroll, physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                            itemCount: _items.length + 1,
                            separatorBuilder: (_, __) => const SizedBox(height: 10),
                            itemBuilder: (context, index) {
                              if (index == _items.length) {
                                return _ListFooter(loading: _loadingMore, error: _moreError,
                                  hasMore: _page < _totalPages, onRetry: _loadMore, total: _total);
                              }
                              final customer = _items[index];
                              return _CustomerTile(customer: customer, onTap: () =>
                                Navigator.of(context).push(MaterialPageRoute<void>(
                                  builder: (_) => CustomerDetailPage(customerId: customer.id))));
                            },
                          ),
                        ),
        ),
      ]),
    );
  }
}

class _CustomerTile extends StatelessWidget {
  const _CustomerTile({required this.customer, required this.onTap});
  final _Customer customer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18),
      side: const BorderSide(color: AppColors.goldBorder)),
    child: InkWell(
      borderRadius: BorderRadius.circular(18), onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Row(children: [
          const CircleAvatar(backgroundColor: AppColors.surfaceHigh,
            child: Icon(Icons.person_outline, color: AppColors.gold)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(customer.title, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700)),
            if (customer.email.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(customer.email, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
            ],
            const SizedBox(height: 5),
            Text('${toPersianDigits(customer.ordersCount)} سفارش',
              style: const TextStyle(color: AppColors.goldLight, fontSize: 12)),
          ])),
          const Icon(Icons.chevron_left, color: AppColors.gold),
        ]),
      ),
    ),
  );
}

class _ListFooter extends StatelessWidget {
  const _ListFooter({required this.loading, required this.error, required this.hasMore,
    required this.onRetry, required this.total});
  final bool loading, hasMore;
  final String? error;
  final VoidCallback onRetry;
  final int total;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Padding(
        padding: EdgeInsets.all(18),
        child: Center(child: CircularProgressIndicator(color: AppColors.gold)),
      );
    }
    if (error != null) {
      return TextButton(
        onPressed: onRetry,
        child: Text('خطا در دریافت ادامهٔ فهرست؛ تلاش دوباره: $error'),
      );
    }
    return Padding(padding: const EdgeInsets.all(14), child: Center(
      child: Text(hasMore ? 'برای نمایش مشتریان بیشتر پایین بروید'
        : 'مجموع ${toPersianDigits(total)} مشتری',
        style: const TextStyle(color: AppColors.textMuted, fontSize: 12))));
  }
}

class CustomerDetailPage extends ConsumerStatefulWidget {
  const CustomerDetailPage({super.key, required this.customerId});
  final int customerId;
  @override
  ConsumerState<CustomerDetailPage> createState() => _CustomerDetailPageState();
}

class _CustomerDetailPageState extends ConsumerState<CustomerDetailPage> {
  Map<String, dynamic>? _customer;
  List<OrderSummary> _orders = [];
  bool _loading = true;
  String? _error;
  Dio get _dio => ref.read(authedDioProvider);

  @override
  void initState() { super.initState(); Future.microtask(_load); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final responses = await Future.wait([
        _dio.get<dynamic>('/customers/${widget.customerId}'),
        _dio.get<dynamic>('/customers/${widget.customerId}/orders',
          queryParameters: const {'page': '1', 'per_page': '20'}),
      ]);
      final profileBody = responses[0].data;
      final ordersBody = responses[1].data;
      if (profileBody is! Map || profileBody['customer'] is! Map ||
          ordersBody is! Map || ordersBody['items'] is! List) {
        throw StateError('Invalid customer detail response');
      }
      final profile = Map<String, dynamic>.from(profileBody['customer'] as Map);
      final orders = (ordersBody['items'] as List).whereType<Map>()
          .map((e) => OrderSummary.fromJson(Map<String, dynamic>.from(e))).toList();
      if (!mounted) return;
      setState(() { _customer = profile; _orders = orders; _loading = false; });
    } on DioException catch (e) {
      if (!mounted) return;
      setState(() { _error = ApiError.fromDio(e).userMessage; _loading = false; });
    } catch (_) {
      if (!mounted) return;
      setState(() { _error = 'اطلاعات مشتری از سرور معتبر نیست.'; _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final customer = _customer;
    return Scaffold(
      appBar: AppBar(title: const Text('جزئیات مشتری'), actions: [
        IconButton(tooltip: 'تازه‌سازی', onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh, color: AppColors.gold)),
      ]),
      body: _loading && customer == null
          ? const LoadingView(message: 'در حال دریافت اطلاعات مشتری...')
          : _error != null && customer == null
              ? ErrorView(title: 'دریافت اطلاعات مشتری ناموفق بود', message: _error!, onRetry: _load)
              : customer == null ? const EmptyHint('اطلاعات مشتری پیدا نشد.')
                  : RefreshIndicator(
                      color: AppColors.gold, onRefresh: _load,
                      child: ListView(physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(16), children: [
                          _ProfileCard(customer: customer),
                          const SizedBox(height: 18),
                          Row(children: [
                            const Expanded(child: Text('سوابق سفارش',
                              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
                            Text('${toPersianDigits(_orders.length)} مورد اخیر',
                              style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                          ]),
                          const SizedBox(height: 10),
                          if (_orders.isEmpty)
                            const GoldCard(child: EmptyHint('سفارشی برای این مشتری ثبت نشده است.'))
                          else
                            for (final order in _orders) ...[
                              OrderTile(order: order), const SizedBox(height: 10),
                            ],
                        ],
                      ),
                    ),
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.customer});
  final Map<String, dynamic> customer;

  @override
  Widget build(BuildContext context) {
    final billing = customer['billing'] is Map
        ? Map<String, dynamic>.from(customer['billing'] as Map) : <String, dynamic>{};
    final name = (customer['name'] ?? '').toString().trim();
    final email = (customer['email'] ?? '').toString();
    final username = (customer['username'] ?? '').toString();
    final registered = customer['date_registered']?.toString();
    final phone = (billing['phone'] ?? '').toString();
    final company = (billing['company'] ?? '').toString();
    final city = (billing['city'] ?? '').toString();
    final postcode = (billing['postcode'] ?? '').toString();
    final country = (billing['country'] ?? '').toString();
    final guestOrdersCount = (customer['guest_email_orders_count'] as num?)?.toInt() ?? 0;

    return GoldCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const CircleAvatar(radius: 25, backgroundColor: AppColors.surfaceHigh,
          child: Icon(Icons.person, color: AppColors.gold, size: 27)),
        const SizedBox(width: 12),
        Expanded(child: Text(name.isEmpty ? (email.isEmpty ? 'مشتری بدون نام' : email) : name,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.goldLight))),
      ]),
      const Divider(height: 24, color: AppColors.goldBorder),
      if (email.isNotEmpty) _InfoRow(icon: Icons.email_outlined, label: 'ایمیل', value: email),
      if (phone.isNotEmpty) _InfoRow(icon: Icons.phone_outlined, label: 'تلفن', value: toPersianDigits(phone)),
      if (username.isNotEmpty) _InfoRow(icon: Icons.alternate_email, label: 'نام کاربری', value: username),
      if (company.isNotEmpty) _InfoRow(icon: Icons.business_outlined, label: 'شرکت', value: company),
      if (city.isNotEmpty) _InfoRow(icon: Icons.location_city_outlined, label: 'شهر', value: city),
      if (postcode.isNotEmpty) _InfoRow(icon: Icons.markunread_mailbox_outlined, label: 'کدپستی', value: toPersianDigits(postcode)),
      if (country.isNotEmpty) _InfoRow(icon: Icons.public, label: 'کشور', value: country),
      if (registered != null && registered.isNotEmpty)
        _InfoRow(icon: Icons.calendar_today_outlined, label: 'تاریخ ثبت‌نام', value: formatJalaliDateTime(registered)),
      const Divider(height: 24, color: AppColors.goldBorder),
      _InfoRow(icon: Icons.shopping_bag_outlined, label: 'تعداد سفارش‌ها',
        value: toPersianDigits(customer['orders_count'] ?? 0)),
      if (guestOrdersCount > 0)
        _InfoRow(icon: Icons.person_outline, label: 'سفارش مهمان با ایمیل یکسان',
          value: toPersianDigits(guestOrdersCount)),
      _InfoRow(icon: Icons.payments_outlined, label: 'مجموع خرید حساب کاربری',
        value: formatAmount((customer['total_spent'] ?? '0').toString())),
    ]));
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.label, required this.value});
  final IconData icon;
  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, size: 18, color: AppColors.gold),
      const SizedBox(width: 9),
      SizedBox(width: 104, child: Text(label,
        style: const TextStyle(color: AppColors.textMuted, fontSize: 12))),
      Expanded(child: Text(value, style: const TextStyle(fontSize: 13))),
    ]),
  );
}
