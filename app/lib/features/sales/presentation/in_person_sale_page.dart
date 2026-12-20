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
    required this.stockStatus, required this.type});
  final int id;
  final String name, price, currency, stockStatus, type;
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
  String _channel = 'in_store';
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
          .where((e) => e.id > 0 && e.type != 'variable' && e.type != 'grouped' && e.type != 'external' && e.stockStatus == 'instock')
          .toList();
      final payments = (m['items'] as List).whereType<Map>().map((e) =>
          _PaymentMethod((e['id'] ?? '').toString(), (e['title'] ?? '').toString()))
          .where((e) => e.id.isNotEmpty).toList();
      if (mounted) setState(() {
        _products = products; _payments = payments;
        _paymentMethod = payments.any((e) => e.id == _paymentMethod) ? _paymentMethod : (payments.isEmpty ? null : payments.first.id);
        _loading = false;
      });
    } on DioException catch (e) {
      if (mounted) setState(() { _error = ApiError.fromDio(e).userMessage; _loading = false; });
    } catch (_) {
      if (mounted) setState(() { _error = 'اطلاعات فروش از سرور معتبر نیست.'; _loading = false; });
    }
  }

  _SaleProduct? _product(int id) {
    if (_cartProducts[id] != null) return _cartProducts[id];
    for (final p in _products) { if (p.id == id) return p; }
    return null;
  }

  void _add(_SaleProduct p) {
    final next = (_cart[p.id] ?? 0) + 1;
    if (p.manageStock && p.stock != null && next > p.stock!) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعداد انتخابی از موجودی سایت بیشتر است.')));
      return;
    }
    setState(() { _cart[p.id] = next; _cartProducts[p.id] = p; });
  }

  void _quantity(int id, int next) {
    if (next < 1) { setState(() { _cart.remove(id); _cartProducts.remove(id); }); return; }
    final p = _product(id);
    if (p != null && p.manageStock && p.stock != null && next > p.stock!) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعداد انتخابی از موجودی سایت بیشتر است.')));
      return;
    }
    setState(() => _cart[id] = next);
  }


  Future<void> _submit() async {
    if (_saving || _cart.isEmpty || _paymentMethod == null) return;
    final discountText = _discount.text.trim();
    if (!RegExp(r'^\d+(?:\.\d+)?$').hasMatch(discountText)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('مبلغ تخفیف معتبر نیست.')));
      return;
    }
    setState(() => _saving = true);
    try {
      final response = await _dio.post<dynamic>('/sales/in-person', data: {
        'channel': _channel,
        'items': _cart.entries.map((e) => {'product_id': e.key, 'quantity': e.value}).toList(),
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
      if (!mounted) return;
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
        setState(() { _cart.clear(); _cartProducts.clear(); _discount.text = '0'; _coupon.clear(); _saving = false; });
        if (showInvoice == true) {
          await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => OrderDetailPage(orderId: id, number: number)));
        }
        await _load();
      }
    } on DioException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ApiError.fromDio(e).userMessage)));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ثبت فروش انجام نشد؛ وضعیت سفارش را در سایت بررسی کنید.')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final user = auth is Authenticated ? auth.session.user : null;
    if (user == null || !user.can('orders.create_in_person')) {
      return const Scaffold(body: Center(child: Text('دسترسی ثبت فروش حضوری برای این حساب فعال نیست.')));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('ثبت فروش حضوری و تلفنی'), actions: [
        IconButton(onPressed: _loading || _saving ? null : _load, icon: const Icon(Icons.refresh)),
      ]),
      body: _loading
        ? const LoadingView(message: 'در حال دریافت محصولات و روش‌های پرداخت...')
        : _error != null
          ? ErrorView(title: 'آماده‌سازی فروش ناموفق بود', message: _error!, onRetry: _load)
          : ListView(padding: const EdgeInsets.all(16), children: [
              GoldCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('نوع فروش', style: TextStyle(color: AppColors.goldLight, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'in_store', label: Text('مراجعه حضوری'), icon: Icon(Icons.storefront_outlined)),
                    ButtonSegment(value: 'phone', label: Text('تلفنی'), icon: Icon(Icons.call_outlined)),
                  ],
                  selected: {_channel},
                  onSelectionChanged: (v) => setState(() => _channel = v.first),
                ),
              ])),
              const SizedBox(height: 12),
              const Text('انتخاب کالا از سایت', style: TextStyle(color: AppColors.goldLight, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              TextField(controller: _search, textInputAction: TextInputAction.search, onSubmitted: (_) => _load(),
                decoration: InputDecoration(hintText: 'جست‌وجوی محصول', prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(onPressed: _load, icon: const Icon(Icons.search)))),
              const SizedBox(height: 8),
              if (_products.isEmpty) const GoldCard(child: EmptyHint('محصول قابل فروش پیدا نشد.')),
              for (final p in _products) Card(
                color: AppColors.surface, child: ListTile(
                  title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('قیمت: ${formatMoney(p.price, p.currency)} • موجودی: ${p.stock == null ? 'مدیریت‌نشده' : toPersianDigits(p.stock!)}'),
                  trailing: IconButton(onPressed: _saving ? null : () => _add(p), icon: const Icon(Icons.add_circle, color: AppColors.gold)),
                )),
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
                    ])),
                    IconButton(onPressed: _saving ? null : () => _quantity(p.id, entry.value - 1), icon: const Icon(Icons.remove_circle_outline)),
                    Text(toPersianDigits(entry.value), style: const TextStyle(fontWeight: FontWeight.w700)),
                    IconButton(onPressed: _saving ? null : () => _quantity(p.id, entry.value + 1), icon: const Icon(Icons.add_circle_outline)),
                  ])),
              const SizedBox(height: 12),
              GoldCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('اطلاعات مشتری (اختیاری)', style: TextStyle(color: AppColors.goldLight, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                TextField(controller: _firstName, decoration: const InputDecoration(labelText: 'نام')),
                TextField(controller: _lastName, decoration: const InputDecoration(labelText: 'نام خانوادگی')),
                TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'شماره تماس')),
                const SizedBox(height: 8),
                const Text('آدرس را فقط برای سفارش ارسالی وارد کنید.', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                TextField(controller: _address, decoration: const InputDecoration(labelText: 'نشانی')),
                TextField(controller: _city, decoration: const InputDecoration(labelText: 'شهر')),
                TextField(controller: _postcode, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'کد پستی')),
              ])),
              const SizedBox(height: 12),
              GoldCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('تخفیف و پرداخت', style: TextStyle(color: AppColors.goldLight, fontWeight: FontWeight.w700)),
                TextField(controller: _discount, keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'مبلغ تخفیف (به واحد پول فروشگاه)')),
                const SizedBox(height: 8),
                TextField(controller: _coupon, textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(labelText: 'کد تخفیف مشتری (اختیاری)', hintText: 'کد را وارد کنید')),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: _paymentMethod,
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
              FilledButton.icon(
                onPressed: _saving || _cart.isEmpty || _paymentMethod == null ? null : _submit,
                icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.point_of_sale),
                label: Text(_saving ? 'در حال ثبت فروش...' : 'ثبت فروش و به‌روزرسانی موجودی'),
              ),
              const SizedBox(height: 24),
            ]),
    );
  }
}
).hasMatch(discountText)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('مبلغ تخفیف معتبر نیست.')));
      return;
    }
    setState(() => _saving = true);
    try {
      final response = await _dio.post<dynamic>('/sales/in-person', data: {
        'channel': _channel,
        'items': _cart.entries.map((e) => {'product_id': e.key, 'quantity': e.value}).toList(),
        'discount': _discount.text.trim(),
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
      if (!mounted) return;
      final id = (data['order_id'] as num).toInt();
      final number = (data['number'] ?? id).toString();
      final total = (data['total'] ?? '').toString();
      final currency = (data['currency'] ?? '').toString();
      await showDialog<void>(context: context, barrierDismissible: false, builder: (context) => AlertDialog(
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
        actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('متوجه شدم'))],
      ));
      if (mounted) {
        setState(() { _cart.clear(); _discount.text = '0'; _coupon.clear(); _saving = false; });
        await _load();
      }
    } on DioException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ApiError.fromDio(e).userMessage)));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ثبت فروش انجام نشد؛ وضعیت سفارش را در سایت بررسی کنید.')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final user = auth is Authenticated ? auth.session.user : null;
    if (user == null || !user.can('orders.create_in_person')) {
      return const Scaffold(body: Center(child: Text('دسترسی ثبت فروش حضوری برای این حساب فعال نیست.')));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('ثبت فروش حضوری و تلفنی'), actions: [
        IconButton(onPressed: _loading || _saving ? null : _load, icon: const Icon(Icons.refresh)),
      ]),
      body: _loading
        ? const LoadingView(message: 'در حال دریافت محصولات و روش‌های پرداخت...')
        : _error != null
          ? ErrorView(title: 'آماده‌سازی فروش ناموفق بود', message: _error!, onRetry: _load)
          : ListView(padding: const EdgeInsets.all(16), children: [
              GoldCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('نوع فروش', style: TextStyle(color: AppColors.goldLight, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'in_store', label: Text('مراجعه حضوری'), icon: Icon(Icons.storefront_outlined)),
                    ButtonSegment(value: 'phone', label: Text('تلفنی'), icon: Icon(Icons.call_outlined)),
                  ],
                  selected: {_channel},
                  onSelectionChanged: (v) => setState(() => _channel = v.first),
                ),
              ])),
              const SizedBox(height: 12),
              const Text('انتخاب کالا از سایت', style: TextStyle(color: AppColors.goldLight, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              TextField(controller: _search, textInputAction: TextInputAction.search, onSubmitted: (_) => _load(),
                decoration: InputDecoration(hintText: 'جست‌وجوی محصول', prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(onPressed: _load, icon: const Icon(Icons.search)))),
              const SizedBox(height: 8),
              if (_products.isEmpty) const GoldCard(child: EmptyHint('محصول قابل فروش پیدا نشد.')),
              for (final p in _products) Card(
                color: AppColors.surface, child: ListTile(
                  title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('قیمت: ${formatMoney(p.price, p.currency)} • موجودی: ${p.stock == null ? 'مدیریت‌نشده' : toPersianDigits(p.stock!)}'),
                  trailing: IconButton(onPressed: _saving ? null : () => _add(p), icon: const Icon(Icons.add_circle, color: AppColors.gold)),
                )),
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
                    ])),
                    IconButton(onPressed: _saving ? null : () => _quantity(p.id, entry.value - 1), icon: const Icon(Icons.remove_circle_outline)),
                    Text(toPersianDigits(entry.value), style: const TextStyle(fontWeight: FontWeight.w700)),
                    IconButton(onPressed: _saving ? null : () => _quantity(p.id, entry.value + 1), icon: const Icon(Icons.add_circle_outline)),
                  ])),
              const SizedBox(height: 12),
              GoldCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('اطلاعات مشتری (اختیاری)', style: TextStyle(color: AppColors.goldLight, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                TextField(controller: _firstName, decoration: const InputDecoration(labelText: 'نام')),
                TextField(controller: _lastName, decoration: const InputDecoration(labelText: 'نام خانوادگی')),
                TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'شماره تماس')),
                const SizedBox(height: 8),
                const Text('آدرس را فقط برای سفارش ارسالی وارد کنید.', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                TextField(controller: _address, decoration: const InputDecoration(labelText: 'نشانی')),
                TextField(controller: _city, decoration: const InputDecoration(labelText: 'شهر')),
                TextField(controller: _postcode, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'کد پستی')),
              ])),
              const SizedBox(height: 12),
              GoldCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('تخفیف و پرداخت', style: TextStyle(color: AppColors.goldLight, fontWeight: FontWeight.w700)),
                TextField(controller: _discount, keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'مبلغ تخفیف (به واحد پول فروشگاه)')),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: _paymentMethod,
                  decoration: const InputDecoration(labelText: 'روش پرداخت'),
                  items: _payments.map((p) => DropdownMenuItem(value: p.id, child: Text(p.title))).toList(),
                  onChanged: _saving ? null : (v) => setState(() => _paymentMethod = v),
                ),
                CheckboxListTile(contentPadding: EdgeInsets.zero, value: _paid, onChanged: _saving ? null : (v) => setState(() => _paid = v ?? false),
                  title: const Text('مبلغ دریافت شده است'), controlAffinity: ListTileControlAffinity.leading),
                const Divider(),
                const Text('مبلغ قطعی، تخفیف و موجودی در سمت ووکامرس دوباره بررسی می‌شود.', style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
              ])),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _saving || _cart.isEmpty || _paymentMethod == null ? null : _submit,
                icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.point_of_sale),
                label: Text(_saving ? 'در حال ثبت فروش...' : 'ثبت فروش و به‌روزرسانی موجودی'),
              ),
              const SizedBox(height: 24),
            ]),
    );
  }
}
