import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_error.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/persian_digits.dart';
import '../../../core/widgets/gold_card.dart';
import '../../../core/widgets/state_views.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../orders/presentation/order_detail_page.dart';

class _SaleProduct {
  const _SaleProduct({required this.id, required this.name, required this.price,
    required this.currency, required this.stock, required this.manageStock,
    required this.stockStatus, required this.type, required this.status});
  final int id;
  final String name, price, currency, stockStatus, type, status;
  final int? stock;
  final bool manageStock;

  factory _SaleProduct.fromJson(Map<String, dynamic> j) => _SaleProduct(
    id: (j['id'] as num?)?.toInt() ?? 0,
    name: (j['name'] ?? '').toString(),
    price: (j['price'] ?? '0').toString(),
    currency: (j['currency'] ?? '').toString(),
    stock: (j['stock_quantity'] as num?)?.toInt(),
    manageStock: j['manage_stock'] == true,
    stockStatus: (j['stock_status'] ?? '').toString(),
    type: (j['type'] ?? '').toString(),
    status: (j['status'] ?? 'publish').toString(),
  );
}

class _PaymentMethod {
  const _PaymentMethod(this.id, this.title);
  final String id, title;
}

class InPersonSalePage extends ConsumerStatefulWidget {
  const InPersonSalePage({super.key});

  @override
  ConsumerState<InPersonSalePage> createState() => _InPersonSalePageState();
}

class _InPersonSalePageState extends ConsumerState<InPersonSalePage> {
  final _search = TextEditingController();
  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _city = TextEditingController();
  final _postcode = TextEditingController();
  final _discount = TextEditingController(text: '0');
  final _coupon = TextEditingController();
  List<_SaleProduct> _products = [];
  List<_PaymentMethod> _payments = [];
  final Map<int, int> _cart = {};
  final Map<int, _SaleProduct> _cartProducts = {};
  int _step = 0;
  int _page = 1;
  int _totalPages = 1;
  bool _loadingMore = false;
  String? _paymentMethod;
  bool _paid = true;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  Dio get _dio => ref.read(authedDioProvider);

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  @override
  void dispose() {
    _search.dispose(); _firstName.dispose(); _lastName.dispose(); _phone.dispose();
    _address.dispose(); _city.dispose(); _postcode.dispose(); _discount.dispose(); _coupon.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final responses = await Future.wait([
        _dio.get<dynamic>('/products', queryParameters: {'page': '1', 'per_page': '50', if (_search.text.trim().isNotEmpty) 'search': _search.text.trim()}),
        _dio.get<dynamic>('/sales/payment-methods'),
      ]);
      final p = responses[0].data;
      final m = responses[1].data;
      if (p is! Map || p['items'] is! List || m is! Map || m['items'] is! List) {
        throw StateError('Invalid response');
      }
      final products = (p['items'] as List).whereType<Map>()
          .map((e) => _SaleProduct.fromJson(Map<String, dynamic>.from(e)))
          .where((e) => e.id > 0)
          .toList();
      final payments = (m['items'] as List).whereType<Map>().map((e) =>
          _PaymentMethod((e['id'] ?? '').toString(), (e['title'] ?? '').toString()))
          .where((e) => e.id.isNotEmpty).toList();
      if (mounted) {
        setState(() {
          _products = products; _payments = payments;
          _page = 1;
          _totalPages = p['pagination'] is Map ? ((p['pagination']['total_pages'] as num?)?.toInt() ?? 1) : 1;
          _paymentMethod = payments.any((e) => e.id == _paymentMethod) ? _paymentMethod : (payments.isEmpty ? null : payments.first.id);
          _loading = false;
        });
      }
    } on DioException catch (e) {
      if (mounted) {
        setState(() { _error = ApiError.fromDio(e).userMessage; _loading = false; });
      }
    } catch (_) {
      if (mounted) {
        setState(() { _error = 'اطلاعات فروش از سرور معتبر نیست.'; _loading = false; });
      }
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _page >= _totalPages) {
      return;
    }
    setState(() => _loadingMore = true);
    try {
      final nextPage = _page + 1;
      final response = await _dio.get<dynamic>('/products', queryParameters: {
        'page': '$nextPage', 'per_page': '50',
        if (_search.text.trim().isNotEmpty) 'search': _search.text.trim(),
      });
      final data = response.data;
      if (data is! Map || data['items'] is! List) throw StateError('Invalid product page');
      final rows = (data['items'] as List).whereType<Map>()
          .map((e) => _SaleProduct.fromJson(Map<String, dynamic>.from(e)))
          .where((e) => e.id > 0)
          .toList();
      if (mounted) {
        setState(() {
          _products = [..._products, ...rows];
          _page = nextPage;
          _totalPages = data['pagination'] is Map ? ((data['pagination']['total_pages'] as num?)?.toInt() ?? _totalPages) : _totalPages;
        });
      }
    } on DioException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ApiError.fromDio(e).userMessage)));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('دریافت ادامه فهرست محصولات انجام نشد.')));
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  _SaleProduct? _product(int id) {
    if (_cartProducts[id] != null) {
      return _cartProducts[id];
    }
    for (final p in _products) {
      if (p.id == id) {
        return p;
      }
    }
    return null;
  }

  Future<void> _selectProduct(_SaleProduct product) async {
    if (product.status != 'publish') {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('این محصول منتشر نشده و قابل فروش نیست.')));
      return;
    }
    if (product.type == 'variable') {
      try {
        final response = await _dio.get<dynamic>('/products/${product.id}/variations');
        final data = response.data;
        if (data is! Map || data['items'] is! List) throw StateError('Invalid variations response');
        final variations = (data['items'] as List).whereType<Map>()
            .map((e) => _SaleProduct.fromJson(Map<String, dynamic>.from(e)))
            .where((e) => e.id > 0 && e.status == 'publish')
            .toList();
        if (!mounted) return;
        if (variations.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('برای این محصول تنوع فعال و قابل انتخابی ثبت نشده است.')));
          return;
        }
        final selected = await showDialog<_SaleProduct>(context: context, builder: (context) => AlertDialog(
          title: Text('انتخاب تنوع: ${product.name}'),
          content: SizedBox(width: 440, child: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min,
            children: variations.map((v) => ListTile(
              title: Text(v.name),
              subtitle: Text('قیمت: ${formatMoney(v.price, v.currency)} • موجودی: ${v.stockStatus != 'instock' ? 'ناموجود' : v.stock == null ? 'مدیریت‌نشده' : toPersianDigits(v.stock!)}'),
              trailing: const Icon(Icons.chevron_left),
              onTap: () => Navigator.pop(context, v),
            )).toList(),
          ))),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('انصراف'))],
        ));
        if (selected != null) await _add(selected);
        return;
      } on DioException catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ApiError.fromDio(e).userMessage)));
        return;
      } catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('دریافت تنوع‌های محصول انجام نشد.')));
        return;
      }
    }
    if (['grouped', 'external'].contains(product.type)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('این نوع محصول فعلاً در فروش حضوری پشتیبانی نمی‌شود.')));
      return;
    }
    await _add(product);
  }

  Future<void> _add(_SaleProduct p) async {
    if (p.status != 'publish') return;
    final auth = ref.read(authControllerProvider);
    final user = auth is Authenticated ? auth.session.user : null;
    if (p.stockStatus != 'instock' && user != null && !user.isManager && !user.can('products.update_stock')) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('برای فروش کالای ناموجود، مجوز مدیریت موجودی لازم است.')));
      return;
    }
    if (p.stockStatus != 'instock') {
      final approved = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('هشدار: کالای ناموجود'),
        content: Text('«${p.name}» در سایت ناموجود است. آیا با تأیید شما فروش حضوری آن ثبت شود؟ مقدار موجودی پس از ثبت طبق تنظیمات ووکامرس به‌روزرسانی می‌شود.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('تأیید فروش')),
        ],
      ));
      if (approved != true || !mounted) return;
    }
    final next = (_cart[p.id] ?? 0) + 1;
    if (p.stockStatus == 'instock' && p.manageStock && p.stock != null && next > p.stock!) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعداد انتخابی از موجودی سایت بیشتر است.')));
      return;
    }
    setState(() { _cart[p.id] = next; _cartProducts[p.id] = p; });
  }

  void _quantity(int id, int next) {
    if (next < 1) {
      setState(() { _cart.remove(id); _cartProducts.remove(id); });
      return;
    }
    final p = _product(id);
    if (p != null && p.stockStatus == 'instock' && p.manageStock && p.stock != null && next > p.stock!) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعداد انتخابی از موجودی سایت بیشتر است.')));
      return;
    }
    setState(() => _cart[id] = next);
  }

  Future<void> _submit() async {
    if (_saving || _cart.isEmpty || _paymentMethod == null) {
      return;
    }
    final discountText = _discount.text.trim();
    if (!RegExp(r'^\d+(?:\.\d+)?$').hasMatch(discountText)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('مبلغ تخفیف معتبر نیست.')));
      return;
    }
    setState(() => _saving = true);
    try {
      final response = await _dio.post<dynamic>('/sales/in-person', data: {
        'items': _cart.entries.map((e) => {
          'product_id': e.key,
          'quantity': e.value,
          'allow_out_of_stock': _cartProducts[e.key]?.stockStatus != 'instock',
        }).toList(),
        'discount': _discount.text.trim(),
        'coupon_code': _coupon.text.trim(),
        'payment_method': _paymentMethod,
        'paid': _paid,
        'first_name': _firstName.text.trim(),
        'last_name': _lastName.text.trim(),
        'phone': _phone.text.trim(),
        'address_1': _address.text.trim(),
        'city': _city.text.trim(),
        'postcode': _postcode.text.trim(),
        'country': 'IR',
      });
      final data = response.data;
      if (data is! Map || (data['order_id'] as num?) == null) throw StateError('Invalid sale result');
      if (!mounted) {
        return;
      }
      final id = (data['order_id'] as num).toInt();
      final number = (data['number'] ?? id).toString();
      final total = (data['total'] ?? '').toString();
      final currency = (data['currency'] ?? '').toString();
      final showInvoice = await showDialog<bool>(context: context, barrierDismissible: false, builder: (context) => AlertDialog(
        title: const Text('فروش با موفقیت ثبت شد'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('شماره سفارش: ${toPersianDigits(number)}'),
          const SizedBox(height: 8),
          Text('مبلغ نهایی: ${formatMoney(total, currency)}'),
          const SizedBox(height: 8),
          Text(_paid ? 'وضعیت پرداخت: پرداخت‌شده' : 'وضعیت پرداخت: در انتظار پرداخت'),
          const SizedBox(height: 8),
          const Text('موجودی از طریق ووکامرس به‌روزرسانی شد.'),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('بستن')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('مشاهده فاکتور')),
        ],
      ));
      if (mounted) {
        setState(() { _cart.clear(); _cartProducts.clear(); _discount.text = '0'; _coupon.clear(); _search.clear(); _firstName.clear(); _lastName.clear(); _phone.clear(); _address.clear(); _city.clear(); _postcode.clear(); _step = 0; _saving = false; });
        if (showInvoice == true) {
          await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => OrderDetailPage(orderId: id, number: number)));
        }
        await _load();
      }
    } on DioException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ApiError.fromDio(e).userMessage)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ثبت فروش انجام نشد؛ وضعیت سفارش را در سایت بررسی کنید.')));
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final user = auth is Authenticated ? auth.session.user : null;
    if (user == null || (!user.isManager && !user.can('orders.create_in_person'))) {
      return const Scaffold(body: Center(child: Text('دسترسی ثبت فروش حضوری برای این حساب فعال نیست.')));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('ثبت فروش حضوری'), actions: [
        IconButton(onPressed: _loading || _saving ? null : _load, icon: const Icon(Icons.refresh)),
      ]),
      body: _loading
        ? const LoadingView(message: 'در حال دریافت محصولات و روش‌های پرداخت...')
        : _error != null
          ? ErrorView(title: 'آماده‌سازی فروش ناموفق بود', message: _error!, onRetry: _load)
          : ListView(padding: const EdgeInsets.all(16), children: [
              Row(children: [
                for (var i = 0; i < 3; i++) ...[
                  Expanded(child: Column(children: [
                    CircleAvatar(
                      radius: 17,
                      backgroundColor: _step >= i ? AppColors.gold : AppColors.surfaceHigh,
                      child: Text(toPersianDigits('${i + 1}'), style: TextStyle(color: _step >= i ? AppColors.background : AppColors.textMuted, fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 5),
                    Text(['انتخاب کالا', 'اطلاعات مشتری', 'تخفیف و پرداخت'][i], textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: _step == i ? AppColors.goldLight : AppColors.textMuted)),
                  ])),
                ],
              ]),
              const SizedBox(height: 16),
              if (_step == 0) ...[
                const Text('انتخاب کالا از محصولات سایت', style: TextStyle(color: AppColors.goldLight, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                TextField(controller: _search, textInputAction: TextInputAction.search, onSubmitted: (_) => _load(),
                  decoration: InputDecoration(hintText: 'جست‌وجوی محصول', prefixIcon: const Icon(Icons.search),
                    suffixIcon: IconButton(onPressed: _load, icon: const Icon(Icons.search)))),
                const SizedBox(height: 8),
                if (_products.isEmpty) const GoldCard(child: EmptyHint('محصولی پیدا نشد.')),
                for (final p in _products) Card(
                  color: AppColors.surface, child: ListTile(
                    title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('قیمت: ${formatMoney(p.price, p.currency)} • موجودی: ${p.stockStatus != 'instock' ? 'ناموجود' : p.stock == null ? 'مدیریت‌نشده' : toPersianDigits(p.stock!)}'),
                    trailing: IconButton(
                      onPressed: _saving || p.status != 'publish' || ['grouped', 'external'].contains(p.type) ? null : () => _selectProduct(p),
                      icon: Icon(p.type == 'variable' ? Icons.tune : Icons.add_circle,
                        color: p.status == 'publish' && !['grouped', 'external'].contains(p.type) ? AppColors.gold : AppColors.textMuted),
                    ),
                  )),
                if (_page < _totalPages) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _loadingMore ? null : _loadMore,
                    icon: _loadingMore ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.expand_more),
                    label: Text(_loadingMore ? 'در حال دریافت محصولات...' : 'نمایش محصولات بیشتر (صفحه ${toPersianDigits('${_page + 1}')} از ${toPersianDigits('$_totalPages')})'),
                  ),
                ],
                const SizedBox(height: 12),
                const Text('سبد فروش', style: TextStyle(color: AppColors.goldLight, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                if (_cart.isEmpty) const GoldCard(child: EmptyHint('هنوز کالایی انتخاب نشده است.')),
                for (final entry in _cart.entries)
                  if (_product(entry.key) case final p?)
                    GoldCard(child: Row(children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text(formatMoney(p.price, p.currency), style: const TextStyle(color: AppColors.textMuted)),
                        if (p.stockStatus != 'instock') const Text('فروش با تأیید کالای ناموجود', style: TextStyle(color: AppColors.warning, fontSize: 11)),
                      ])),
                      IconButton(onPressed: _saving ? null : () => _quantity(p.id, entry.value - 1), icon: const Icon(Icons.remove_circle_outline)),
                      Text(toPersianDigits(entry.value), style: const TextStyle(fontWeight: FontWeight.w700)),
                      IconButton(onPressed: _saving ? null : () => _quantity(p.id, entry.value + 1), icon: const Icon(Icons.add_circle_outline)),
                    ])),
                const SizedBox(height: 16),
                FilledButton(onPressed: _cart.isEmpty ? null : () => setState(() => _step = 1), child: const Text('ادامه: اطلاعات مشتری')),
              ],
              if (_step == 1) ...[
                GoldCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('اطلاعات مشتری', style: TextStyle(color: AppColors.goldLight, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  TextField(controller: _firstName, decoration: const InputDecoration(labelText: 'نام')),
                  TextField(controller: _lastName, decoration: const InputDecoration(labelText: 'نام خانوادگی')),
                  TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'شماره تماس')),
                  const SizedBox(height: 8),
                  const Text('در صورت نیاز به ارسال، نشانی را هم وارد کنید.', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                  TextField(controller: _address, decoration: const InputDecoration(labelText: 'نشانی')),
                  TextField(controller: _city, decoration: const InputDecoration(labelText: 'شهر')),
                  TextField(controller: _postcode, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'کد پستی')),
                ])),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(child: OutlinedButton(onPressed: () => setState(() => _step = 0), child: const Text('بازگشت به کالاها'))),
                  const SizedBox(width: 8),
                  Expanded(child: FilledButton(onPressed: () => setState(() => _step = 2), child: const Text('ادامه: تخفیف و پرداخت'))),
                ]),
              ],
              if (_step == 2) ...[
                GoldCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('تخفیف و پرداخت', style: TextStyle(color: AppColors.goldLight, fontWeight: FontWeight.w700)),
                  TextField(controller: _discount, keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'مبلغ تخفیف (به واحد پول فروشگاه)')),
                  const SizedBox(height: 8),
                  TextField(controller: _coupon, textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(labelText: 'کد تخفیف مشتری (اختیاری)', hintText: 'کد را وارد کنید')),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    key: ValueKey(_paymentMethod),
                    initialValue: _paymentMethod,
                    decoration: const InputDecoration(labelText: 'روش پرداخت'),
                    items: _payments.map((p) => DropdownMenuItem(value: p.id, child: Text(p.title))).toList(),
                    onChanged: _saving ? null : (v) => setState(() => _paymentMethod = v),
                  ),
                  CheckboxListTile(contentPadding: EdgeInsets.zero, value: _paid, onChanged: _saving ? null : (v) => setState(() => _paid = v ?? false),
                    title: const Text('مبلغ دریافت شده است'), controlAffinity: ListTileControlAffinity.leading),
                  const Divider(),
                  const Text('مبلغ تخفیف و موجودی پیش از ثبت نهایی در ووکامرس دوباره بررسی می‌شود.', style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
                ])),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(child: OutlinedButton(onPressed: () => setState(() => _step = 1), child: const Text('بازگشت به اطلاعات مشتری'))),
                  const SizedBox(width: 8),
                  Expanded(child: FilledButton.icon(
                    onPressed: _saving || _cart.isEmpty || _paymentMethod == null ? null : _submit,
                    icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.point_of_sale),
                    label: Text(_saving ? 'در حال ثبت...' : 'ثبت فروش حضوری'),
                  )),
                ]),
              ],
              const SizedBox(height: 24),
            ]),
    );
  }
}
