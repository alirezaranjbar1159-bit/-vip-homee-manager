import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_error.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/persian_digits.dart';
import '../../../core/widgets/gold_card.dart';
import '../../../core/widgets/state_views.dart';
import '../../auth/presentation/auth_controller.dart';

class _Product {
  const _Product({required this.id, required this.name, required this.sku, required this.status, required this.type,
    required this.price, required this.regularPrice, required this.salePrice, required this.stock,
    required this.stockStatus, required this.manageStock, required this.currency, this.imageUrl = '', this.officeCode = '', this.variations = const []});
  final int id;
  final String name, sku, status, type, price, regularPrice, salePrice, stockStatus, currency;
  final int? stock;
  final bool manageStock;
  final String imageUrl, officeCode;
  final List<_Variation> variations;

  factory _Product.fromJson(Map<String, dynamic> j) => _Product(
    id: (j['id'] as num?)?.toInt() ?? 0,
    name: (j['name'] ?? '').toString(), sku: (j['sku'] ?? '').toString(),
    status: (j['status'] ?? '').toString(), type: (j['type'] ?? '').toString(), price: (j['price'] ?? '').toString(),
    regularPrice: (j['regular_price'] ?? '').toString(), salePrice: (j['sale_price'] ?? '').toString(),
    stock: (j['stock_quantity'] as num?)?.toInt(), stockStatus: (j['stock_status'] ?? '').toString(),
    manageStock: j['manage_stock'] == true, currency: (j['currency'] ?? '').toString(),
    imageUrl: (j['image_url'] ?? '').toString(), officeCode: (j['office_code'] ?? '').toString(),
    variations: (j['variations'] is List ? (j['variations'] as List).whereType<Map>().map((v) => _Variation.fromJson(Map<String, dynamic>.from(v))).toList() : const []),
  );
}

class _Variation {
  const _Variation({required this.id, required this.attributes, required this.sku, required this.regularPrice, required this.salePrice, required this.price, required this.stock, required this.stockStatus, required this.manageStock});
  final int id; final List<String> attributes; final String sku, regularPrice, salePrice, price, stockStatus; final int? stock; final bool manageStock;
  factory _Variation.fromJson(Map<String, dynamic> j) => _Variation(
    id: (j['id'] as num?)?.toInt() ?? 0, attributes: (j['attributes'] as List? ?? const []).map((e) => e.toString()).toList(),
    sku: (j['sku'] ?? '').toString(), regularPrice: (j['regular_price'] ?? '').toString(), salePrice: (j['sale_price'] ?? '').toString(),
    price: (j['price'] ?? '').toString(), stock: (j['stock_quantity'] as num?)?.toInt(), stockStatus: (j['stock_status'] ?? '').toString(), manageStock: j['manage_stock'] == true);
}

class ProductsPage extends ConsumerStatefulWidget {
  const ProductsPage({super.key, this.openCreateImmediately = false});
  final bool openCreateImmediately;
  @override
  ConsumerState<ProductsPage> createState() => _ProductsPageState();
}

class _ProductsPageState extends ConsumerState<ProductsPage> {
  final _search = TextEditingController();
  List<_Product> _items = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  Dio get _dio => ref.read(authedDioProvider);

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
    if (widget.openCreateImmediately) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final created = await Navigator.of(context).push<bool>(MaterialPageRoute<bool>(builder: (_) => const _CreateProductPage()));
        if (!mounted) return;
        if (created == true) await _load();
        if (mounted) Navigator.of(context).pop();
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final res = await _dio.get<dynamic>('/products', queryParameters: {
        'page': '1', 'per_page': '50', if (_search.text.trim().isNotEmpty) 'search': _search.text.trim(),
      });
      final data = res.data;
      if (data is! Map || data['items'] is! List) throw StateError('bad product response');
      final rows = (data['items'] as List).whereType<Map>().map((e) => _Product.fromJson(Map<String, dynamic>.from(e))).toList();
      if (mounted) setState(() { _items = rows; _loading = false; });
    } on DioException catch (e) {
      final err = ApiError.fromDio(e);
      if (mounted) setState(() { _error = err.userMessage; _loading = false; });
    } catch (_) {
      if (mounted) setState(() { _error = 'پاسخ محصولات از سرور معتبر نیست.'; _loading = false; });
    }
  }

  Future<String?> _ask(String title, String label, String initial) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(controller: controller, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: label),),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('ذخیره')),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _change(_Product product, String field) async {
    if (_busy) return;
    final isPrice = field == 'price';
    final isSalePrice = field == 'sale_price';
    final value = await _ask(
      isPrice ? 'تغییر قیمت عادی' : isSalePrice ? 'تغییر قیمت فروش ویژه' : 'تغییر موجودی محصول',
      isPrice ? 'قیمت عادی' : isSalePrice ? 'قیمت فروش ویژه (خالی = حذف تخفیف)' : 'تعداد موجودی',
      isPrice ? product.regularPrice : isSalePrice ? product.salePrice : (product.stock?.toString() ?? '0'));
    if (!mounted || value == null || value.isEmpty) return;
    if (isPrice && (double.tryParse(value) == null || double.parse(value) < 0)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('قیمت معتبر وارد کنید.')));
      return;
    }
    if (!isPrice && !isSalePrice && (int.tryParse(value) == null || int.parse(value) < 0)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('موجودی باید عدد صحیح و غیرمنفی باشد.')));
      return;
    }
    if (isSalePrice && value.isNotEmpty &&
        (double.tryParse(value) == null || double.parse(value) < 0 ||
         (product.regularPrice.isNotEmpty && double.parse(value) >= (double.tryParse(product.regularPrice) ?? 0)))) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('قیمت فروش ویژه باید از قیمت عادی کمتر باشد.')));
      return;
    }
    await _mutate(product.id, isPrice ? '/price' : isSalePrice ? '/sale-price' : '/stock',
      isPrice ? {'regular_price': value} : isSalePrice ? {'sale_price': value} : {'stock_quantity': int.parse(value)});
  }

  Future<void> _deleteProduct(_Product product) async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('حذف کالا'),
      content: Text('«${product.name}» به زباله‌دان ووکامرس منتقل شود؟ این کار از انتشار و نمایش کالا جلوگیری می‌کند و حذف دائمی نیست.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('انصراف')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('انتقال به زباله‌دان')),
      ],
    ));
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _dio.delete<dynamic>('/products/${product.id}');
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('کالا به زباله‌دان منتقل شد.')));
      await _load();
    } on DioException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ApiError.fromDio(e).userMessage)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleStatus(_Product product) async {
    final next = product.status == 'publish' ? 'draft' : 'publish';
    await _mutate(product.id, '/status', {'status': next});
  }

  Future<void> _mutate(int id, String endpoint, Map<String, dynamic> body) async {
    setState(() => _busy = true);
    try {
      await _dio.post<dynamic>('/products/$id$endpoint', data: body);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تغییر محصول با موفقیت ثبت شد.')));
      await _load();
    } on DioException catch (e) {
      final err = ApiError.fromDio(e);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err.userMessage)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final user = auth is Authenticated ? auth.session.user : null;
    final canEdit = user?.can('products.edit') ?? false;
    final canStock = user?.can('products.update_stock') ?? false;
    return Scaffold(
      appBar: AppBar(title: const Text('مدیریت محصولات'), actions: [
        IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
      ]),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _load(),
            decoration: InputDecoration(
              hintText: 'جست‌وجوی نام، کد دفتر یا شناسه کالا...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(onPressed: _load, icon: const Icon(Icons.arrow_forward)),
            ),
          ),
        ),
        Expanded(
          child: _loading
            ? const LoadingView(message: 'در حال دریافت محصولات...')
            : _error != null
              ? ErrorView(title: 'دریافت محصولات ناموفق بود', message: _error!, onRetry: _load)
              : _items.isEmpty
                ? const EmptyHint('محصولی پیدا نشد.')
                : RefreshIndicator(
                    color: AppColors.gold,
                    onRefresh: _load,
                    child: ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: _items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final p = _items[index];
                        return InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _ProductDetailPage(productId: p.id))),
                          child: GoldCard(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: p.imageUrl.isEmpty
                                  ? Container(width: 64, height: 64, color: AppColors.surfaceHigh,
                                      alignment: Alignment.center,
                                      child: const Icon(Icons.image_outlined, color: AppColors.textMuted, size: 26))
                                  : Image.network(
                                      p.imageUrl,
                                      width: 64,
                                      height: 64,
                                      fit: BoxFit.cover,
                                      cacheWidth: 160,
                                      filterQuality: FilterQuality.low,
                                      errorBuilder: (_, __, ___) => Container(
                                        width: 64, height: 64, color: AppColors.surfaceHigh,
                                        alignment: Alignment.center,
                                        child: const Icon(Icons.broken_image_outlined, color: AppColors.textMuted, size: 26),
                                      ),
                                    ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.goldLight)),
                                const SizedBox(height: 5),
                                Text(p.status == 'publish' ? 'منتشرشده' : (p.status == 'draft' ? 'پیش‌نویس' : p.status),
                                  style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
                              ])),
                            ]),
                            if (p.officeCode.isNotEmpty) Text('کد دفتر: ${toPersianDigits(p.officeCode)}', style: const TextStyle(color: AppColors.gold, fontSize: 12)),
                            if (p.sku.isNotEmpty) Text('شناسه کالا: ${toPersianDigits(p.sku)}', style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                            const SizedBox(height: 8),
                            Text('قیمت: ${p.price.isEmpty ? '—' : formatMoney(p.price, p.currency)}', style: const TextStyle(fontWeight: FontWeight.w600)),
                            if (p.salePrice.isNotEmpty) Text('فروش ویژه: ${formatMoney(p.salePrice, p.currency)}',
                              style: const TextStyle(color: AppColors.gold, fontSize: 12)),
                            Text(p.type == 'variable' ? 'موجودی: در جزئیات، به تفکیک هر تنوع' : 'موجودی: ${p.stock == null ? 'مدیریت‌نشده' : toPersianDigits(p.stock!)}  •  ${p.stockStatus == 'instock' ? 'موجود' : 'ناموجود'}',
                              style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                            const SizedBox(height: 8),
                            Wrap(spacing: 8, runSpacing: 4, children: [
                              if (canEdit && p.type != 'variable') ...[
                                OutlinedButton.icon(onPressed: _busy ? null : () => _change(p, 'price'),
                                  icon: const Icon(Icons.price_change_outlined), label: const Text('قیمت عادی')),
                                OutlinedButton.icon(onPressed: _busy ? null : () => _change(p, 'sale_price'),
                                  icon: const Icon(Icons.sell_outlined), label: const Text('قیمت فروش ویژه')),
                              ],
                              if (canStock && p.type != 'variable') OutlinedButton.icon(onPressed: _busy ? null : () => _change(p, 'stock'),
                                icon: const Icon(Icons.inventory_2_outlined), label: const Text('تغییر موجودی')),
                              if (canEdit) TextButton.icon(onPressed: _busy ? null : () => _toggleStatus(p),
                                icon: const Icon(Icons.visibility_outlined), label: Text(p.status == 'publish' ? 'پیش‌نویس' : 'انتشار')),
                              if (canEdit) TextButton.icon(onPressed: _busy ? null : () => _deleteProduct(p),
                                icon: const Icon(Icons.delete_outline, color: Colors.redAccent), label: const Text('حذف کالا', style: TextStyle(color: Colors.redAccent))),
                            ]),
                          ]),
                        ));
                      },
                    ),
                  ),
        ),
      ]),
    );
  }
}


class _ProductDetailPage extends ConsumerStatefulWidget {
  const _ProductDetailPage({required this.productId});
  final int productId;

  @override
  ConsumerState<_ProductDetailPage> createState() => _ProductDetailPageState();
}

class _ProductDetailPageState extends ConsumerState<_ProductDetailPage> {
  late Future<_Product> _future;

  @override
  void initState() {
    super.initState();
    _future = _fetch();
  }

  Future<_Product> _fetch() async {
    final response = await ref.read(authedDioProvider).get<dynamic>('/products/${widget.productId}');
    final data = response.data;
    if (data is! Map || data['product'] is! Map) throw StateError('bad product detail response');
    return _Product.fromJson(Map<String, dynamic>.from(data['product'] as Map));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('جزئیات محصول')),
      body: FutureBuilder<_Product>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const LoadingView(message: 'در حال دریافت جزئیات محصول...');
          }
          if (snapshot.hasError) {
            final error = snapshot.error;
            return ErrorView(
              title: 'دریافت جزئیات محصول ناموفق بود',
              message: error is DioException ? ApiError.fromDio(error).userMessage : 'پاسخ سرور معتبر نیست.',
              onRetry: () => setState(() => _future = _fetch()),
            );
          }
          final p = snapshot.data!;
          final auth = ref.watch(authControllerProvider);
          final canEdit = auth is Authenticated && auth.session.user.can('products.edit');
          final canStock = auth is Authenticated && auth.session.user.can('products.update_stock');
          return ListView(padding: const EdgeInsets.all(16), children: [
            GoldCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.goldLight)),
              const SizedBox(height: 12),
              _detailRow('شناسه محصول', toPersianDigits(p.id)),
              _detailRow('کد دفتر', p.officeCode.isEmpty ? 'ثبت نشده' : toPersianDigits(p.officeCode)),
              if (canEdit) Align(alignment: Alignment.centerLeft, child: OutlinedButton.icon(
                onPressed: () => _editOfficeCode(p), icon: const Icon(Icons.qr_code_2), label: const Text('ثبت / تغییر کد دفتر'),
              )),
              if (p.sku.isNotEmpty) _detailRow('کد محصول', toPersianDigits(p.sku)),
              _detailRow('نوع', p.type == 'variable' ? 'متغیر' : p.type == 'simple' ? 'ساده' : p.type),
              _detailRow('وضعیت', p.status == 'publish' ? 'منتشرشده' : p.status == 'draft' ? 'پیش‌نویس' : p.status),
              if (p.type != 'variable') ...[
                _detailRow('قیمت فعلی', p.price.isEmpty ? '—' : formatMoney(p.price, p.currency)),
                _detailRow('موجودی', p.stock == null ? 'مدیریت‌نشده' : toPersianDigits(p.stock!)),
              ],
            ])),
            if (p.type == 'variable') ...[
              const SizedBox(height: 16),
              Text('تنوع‌های محصول (${toPersianDigits(p.variations.length)})', style: const TextStyle(color: AppColors.goldLight, fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 8),
              if (p.variations.isEmpty) const GoldCard(child: Text('برای این محصول تنوعی از سرور دریافت نشد.')),
              ...p.variations.map((v) => Padding(padding: const EdgeInsets.only(bottom: 9), child: GoldCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(v.attributes.isEmpty ? 'تنوع #${toPersianDigits(v.id)}' : v.attributes.join(' • '), style: const TextStyle(color: AppColors.goldLight, fontWeight: FontWeight.w700)),
                if (v.sku.isNotEmpty) Text('شناسه: ${toPersianDigits(v.sku)}', style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
                const SizedBox(height: 7),
                _detailRow('قیمت عادی', v.regularPrice.isEmpty ? '—' : formatMoney(v.regularPrice, p.currency)),
                if (v.salePrice.isNotEmpty) _detailRow('قیمت ویژه', formatMoney(v.salePrice, p.currency)),
                _detailRow('موجودی همین مدل', !v.manageStock ? 'از محصول مادر: ${v.stock == null ? 'نامشخص' : toPersianDigits(v.stock!)}' : (v.stock == null ? 'نامشخص' : toPersianDigits(v.stock!))),
                _detailRow('وضعیت', v.stockStatus == 'instock' ? 'موجود' : 'ناموجود'),
                if (canEdit || canStock) Wrap(spacing: 8, runSpacing: 6, children: [
                  if (canEdit) OutlinedButton.icon(
                    onPressed: () => _editVariationPrice(p.id, v),
                    icon: const Icon(Icons.price_change_outlined),
                    label: const Text('تغییر قیمت'),
                  ),
                  if (canStock) OutlinedButton.icon(
                    onPressed: () => _editVariationStock(p.id, v),
                    icon: const Icon(Icons.inventory_2_outlined),
                    label: const Text('تغییر موجودی'),
                  ),
                ]),
              ])))),
            ],
          ]);
        },
      ),
    );
  }


  Future<void> _editOfficeCode(_Product product) async {
    final controller = TextEditingController(text: product.officeCode);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('کد دفتر کالا'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'کد نوشته‌شده در دفتر'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('ذخیره')),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || value == null) return;
    try {
      await ref.read(authedDioProvider).post<dynamic>(
        '/products/${product.id}/office-code',
        data: {'office_code': value},
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('کد دفتر ذخیره شد.')));
      setState(() => _future = _fetch());
    } on DioException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ApiError.fromDio(e).userMessage)));
    }
  }

  Future<String?> _askVariationValue(String title, String label, String initial) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(context: context, builder: (context) => AlertDialog(
      title: Text(title), content: TextField(controller: controller, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: label)),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('انصراف')), FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('ذخیره'))]));
    controller.dispose(); return result;
  }

  Future<void> _editVariationPrice(int productId, _Variation v) async {
    final regular = await _askVariationValue('قیمت عادی مدل', 'قیمت عادی', v.regularPrice);
    if (!mounted || regular == null) return;
    final sale = await _askVariationValue('قیمت ویژه مدل', 'خالی = حذف تخفیف', v.salePrice);
    if (!mounted || sale == null) return;

    final rp = double.tryParse(regular);
    final sp = sale.isEmpty ? null : double.tryParse(sale);
    if (rp == null || rp < 0 || (sale.isNotEmpty && (sp == null || sp < 0 || sp >= rp))) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('قیمت معتبر نیست. قیمت ویژه باید از قیمت عادی کمتر باشد.')));
      return;
    }
    try {
      await ref.read(authedDioProvider).post<dynamic>(
        '/products/$productId/variations/${v.id}/price',
        data: {'regular_price': regular, 'sale_price': sale},
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('قیمت این تنوع ذخیره شد.')));
      setState(() => _future = _fetch());
    } on DioException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ApiError.fromDio(e).userMessage)));
    }
  }

  Future<void> _editVariationStock(int productId, _Variation v) async {
    final stock = await _askVariationValue('موجودی مدل', 'تعداد موجودی', v.stock?.toString() ?? '0');
    if (!mounted || stock == null) return;
    final quantity = int.tryParse(stock);
    if (quantity == null || quantity < 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('موجودی باید عدد صحیح و غیرمنفی باشد.')));
      return;
    }
    try {
      await ref.read(authedDioProvider).post<dynamic>(
        '/products/$productId/variations/${v.id}/stock',
        data: {'stock_quantity': quantity},
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('موجودی این تنوع ذخیره شد.')));
      setState(() => _future = _fetch());
    } on DioException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ApiError.fromDio(e).userMessage)));
    }
  }

  Widget _detailRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(children: [
      Expanded(child: Text(label, style: const TextStyle(color: AppColors.textMuted))),
      const SizedBox(width: 12),
      Flexible(child: Text(value, textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w600))),
    ]),
  );
}


class _CreateProductPage extends StatefulWidget {
  const _CreateProductPage();
  @override
  State<_CreateProductPage> createState() => _CreateProductPageState();
}

class _CreateProductPageState extends State<_CreateProductPage> {
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _seoTitle = TextEditingController();
  final _seoDescription = TextEditingController();
  final _seoFocus = TextEditingController();
  final _slug = TextEditingController();
  final _office = TextEditingController();
  final _sku = TextEditingController();
  final _price = TextEditingController();
  final _sale = TextEditingController();
  final _stock = TextEditingController(text: '0');
  final _attribute = TextEditingController(text: 'سایز');
  final _options = TextEditingController();
  String _type = 'simple';
  bool _busy = false;
  bool _loadingCategories = true;
  List<Map<String, dynamic>> _categories = [];
  int? _categoryId;
  int? _imageId;
  String _imageUrl = '';

  @override
  void initState() {
    super.initState();
    _loadCategories();
  }

  Future<void> _loadCategories() async {
    final dio = ProviderScope.containerOf(context).read(authedDioProvider);
    try {
      final response = await dio.get<dynamic>('/product-categories');
      if (!mounted) return;
      final data = response.data;
      if (data is Map && data['items'] is List) {
        setState(() {
          _categories = (data['items'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          _loadingCategories = false;
        });
      } else {
        setState(() => _loadingCategories = false);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingCategories = false);
    }
  }

  Future<void> _pickImage() async {
    final dio = ProviderScope.containerOf(context).read(authedDioProvider);
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1600,
      );
      if (picked == null || !mounted) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      if (bytes.length > 5 * 1024 * 1024) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('حجم عکس باید حداکثر ۵ مگابایت باشد.')),
        );
        return;
      }
      setState(() => _busy = true);
      final response = await dio.post<dynamic>('/products/media', data: {
        'filename': picked.name,
        'image_base64': base64Encode(bytes),
      });
      if (!mounted) return;
      final data = response.data;
      if (data is Map && data['image_id'] != null) {
        setState(() {
          _imageId = (data['image_id'] as num).toInt();
          _imageUrl = (data['url'] ?? '').toString();
        });
      }
    } on DioException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ApiError.fromDio(e).userMessage)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('انتخاب یا بارگذاری عکس انجام نشد.')),
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _description, _seoTitle, _seoDescription, _seoFocus, _slug, _office, _sku, _price, _sale, _stock, _attribute, _options]) { c.dispose(); }
    for (final fields in _variationFields.values) { fields.dispose(); }
    super.dispose();
  }

  final Map<String, _VariationCreateFields> _variationFields = {};

  List<String> get _parsedOptions => _options.text
      .split(RegExp(r'[,،\\n]'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toSet()
      .toList();

  void _syncVariationFields(List<String> options) {
    for (final option in options) {
      _variationFields.putIfAbsent(option, () => _VariationCreateFields());
    }
    final removed = _variationFields.keys.where((key) => !options.contains(key)).toList();
    for (final key in removed) {
      _variationFields.remove(key)?.dispose();
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    final name = _name.text.trim();
    final options = _parsedOptions;
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('نام کالا را وارد کنید.')));
      return;
    }
    if (_type == 'simple') {
      final price = double.tryParse(_price.text.trim());
      final stock = int.tryParse(_stock.text.trim());
      final saleText = _sale.text.trim();
      final sale = saleText.isEmpty ? null : double.tryParse(saleText);
      if (price == null || price < 0 || stock == null || stock < 0 ||
          (saleText.isNotEmpty && (sale == null || sale < 0 || sale >= price))) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('قیمت و موجودی را درست وارد کنید؛ قیمت ویژه باید کمتر از قیمت عادی باشد.')));
        return;
      }
    } else {
      if (_attribute.text.trim().isEmpty || options.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('نام ویژگی و حداقل یک سایز/مدل را وارد کنید.')));
        return;
      }
      for (final option in options) {
        final fields = _variationFields[option]!;
        final price = double.tryParse(fields.price.text.trim());
        final stock = int.tryParse(fields.stock.text.trim());
        final saleText = fields.sale.text.trim();
        final sale = saleText.isEmpty ? null : double.tryParse(saleText);
        if (price == null || price < 0 || stock == null || stock < 0 ||
            (saleText.isNotEmpty && (sale == null || sale < 0 || sale >= price))) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('قیمت و موجودی مدل «$option» را بررسی کنید.')));
          return;
        }
      }
    }
    setState(() => _busy = true);
    try {
      final dio = ProviderScope.containerOf(context).read(authedDioProvider);
      final body = <String, dynamic>{
        'name': name, 'type': _type, 'status': 'draft',
        'office_code': _office.text.trim(), 'sku': _sku.text.trim(),
        'description': _description.text.trim(), 'category_ids': _categoryId == null ? <int>[] : <int>[_categoryId!],
        'image_id': _imageId, 'seo_title': _seoTitle.text.trim(),
        'seo_description': _seoDescription.text.trim(), 'seo_focus_keyphrase': _seoFocus.text.trim(),
        'slug': _slug.text.trim(),
      };
      if (_type == 'simple') {
        body.addAll({
          'regular_price': _price.text.trim(),
          'sale_price': _sale.text.trim(),
          'stock_quantity': int.parse(_stock.text.trim()),
        });
      } else {
        final attr = _attribute.text.trim();
        body['attributes'] = [{'name': attr, 'options': options}];
        body['variations'] = options.map((option) {
          final fields = _variationFields[option]!;
          return {
            'attributes': {attr: option},
            'regular_price': fields.price.text.trim(),
            'sale_price': fields.sale.text.trim(),
            'stock_quantity': int.parse(fields.stock.text.trim()),
          };
        }).toList();
      }
      await dio.post<dynamic>('/products', data: body);
      if (mounted) Navigator.pop(context, true);
    } on DioException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ApiError.fromDio(e).userMessage)));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ثبت کالا ناموفق بود.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _fieldTitle(String title, {String? subtitle}) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.goldLight)),
      if (subtitle != null) ...[const SizedBox(height: 4), Text(subtitle, style: const TextStyle(fontSize: 11, color: AppColors.textMuted))],
    ]),
  );
  Widget _spaced(Widget child) => Padding(padding: const EdgeInsets.only(bottom: 14), child: child);
  Widget _seoRow(String label, String detail, bool good, {bool warning = false}) {
    final color = good ? Colors.green : warning ? Colors.orange : Colors.redAccent;
    final icon = good ? Icons.check_circle_outline : warning ? Icons.info_outline : Icons.error_outline;
    return Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, size: 18, color: color), const SizedBox(width: 8),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(fontWeight: FontWeight.w600, color: color)),
        Text(detail, style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
      ])),
    ]));
  }
  Widget _seoAnalysis() {
    final keyphrase = _seoFocus.text.trim().toLowerCase();
    final title = _seoTitle.text.trim().isEmpty ? _name.text.trim() : _seoTitle.text.trim();
    final meta = _seoDescription.text.trim();
    final description = _description.text.trim();
    final slug = _slug.text.trim().toLowerCase();
    final titleHasKey = keyphrase.isNotEmpty && title.toLowerCase().contains(keyphrase);
    final metaHasKey = keyphrase.isNotEmpty && meta.toLowerCase().contains(keyphrase);
    final contentHasKey = keyphrase.isNotEmpty && description.toLowerCase().contains(keyphrase);
    final slugKey = keyphrase.replaceAll(RegExp(r'\s+'), '-');
    final slugHasKey = keyphrase.isNotEmpty && slug.contains(slugKey);
    final words = description.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    final titleLengthGood = title.length >= 30 && title.length <= 60;
    final metaLengthGood = meta.length >= 120 && meta.length <= 160;
    final checks = <Widget>[
      _seoRow('عبارت کلیدی کانونی', keyphrase.isNotEmpty ? 'عبارت کلیدی ثبت شده است.' : 'عبارت کلیدی را وارد کن تا بررسی شروع شود.', keyphrase.isNotEmpty, warning: keyphrase.isEmpty),
      _seoRow('عبارت کلیدی در عنوان', titleHasKey ? 'عنوان شامل عبارت کلیدی است.' : 'عبارت کلیدی را در عنوان سئو قرار بده.', titleHasKey, warning: keyphrase.isEmpty),
      _seoRow('طول عنوان سئو', titleLengthGood ? 'طول عنوان مناسب است (' + title.length.toString() + ' نویسه).' : 'عنوان ' + title.length.toString() + ' نویسه است؛ حدود ۳۰ تا ۶۰ نویسه پیشنهاد می‌شود.', titleLengthGood),
      _seoRow('طول توضیحات متا', metaLengthGood ? 'طول توضیحات مناسب است.' : 'توضیحات ' + meta.length.toString() + ' نویسه است؛ حدود ۱۲۰ تا ۱۶۰ نویسه پیشنهاد می‌شود.', metaLengthGood),
      _seoRow('عبارت کلیدی در توضیحات متا', metaHasKey ? 'عبارت کلیدی در توضیحات متا وجود دارد.' : 'عبارت کلیدی را طبیعی در توضیحات متا بیاور.', metaHasKey, warning: keyphrase.isEmpty),
      _seoRow('عبارت کلیدی در متن محصول', contentHasKey ? 'عبارت کلیدی در توضیحات دیده می‌شود.' : 'عبارت کلیدی را در توضیحات محصول استفاده کن.', contentHasKey, warning: keyphrase.isEmpty),
      _seoRow('کامل بودن توضیحات', words >= 300 ? 'متن حدود $words واژه دارد.' : 'متن حدود $words واژه دارد؛ توضیحات مفیدتر و کامل‌تر بنویس (۳۰۰ واژه معیار راهنماست).', words >= 300),
      _seoRow('عبارت کلیدی در نامک', slugHasKey ? 'نامک شامل عبارت کلیدی است.' : 'نامک کوتاه و مرتبط باشد و عبارت کلیدی را دربر بگیرد.', slugHasKey, warning: keyphrase.isEmpty),
      _seoRow('تصویر محصول', _imageId != null ? 'تصویر محصول بارگذاری شده است.' : 'برای محصول تصویر شاخص انتخاب کن.', _imageId != null),
    ];
    final goodCount = [keyphrase.isNotEmpty, titleHasKey, titleLengthGood, metaLengthGood, metaHasKey, contentHasKey, words >= 300, slugHasKey, _imageId != null].where((v) => v).length;
    return GoldCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [const Icon(Icons.analytics_outlined, color: AppColors.gold), const SizedBox(width: 8), const Expanded(child: Text('تحلیل سئو (راهنمای سازگار با Yoast)', style: TextStyle(fontWeight: FontWeight.w700))), Text('$goodCount/9', style: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.bold))]),
      const SizedBox(height: 8),
      const Text('این بررسی داخل اپ انجام می‌شود و امتیاز رسمی افزونه Yoast نیست.', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
      const SizedBox(height: 8), ...checks,
    ]));
  }
  @override
  Widget build(BuildContext context) {
    final options = _parsedOptions;
    _syncVariationFields(options);
    return Scaffold(
      appBar: AppBar(title: const Text('افزودن محصول'), leading: IconButton(tooltip: 'بازگشت', onPressed: _busy ? null : () => Navigator.pop(context, false), icon: const Icon(Icons.arrow_back))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
        GoldCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _fieldTitle('۱. اطلاعات اصلی', subtitle: 'نام، توضیحات و دسته‌بندی محصول'),
          _spaced(DropdownButtonFormField<String>(initialValue: _type, decoration: const InputDecoration(labelText: 'نوع محصول'), items: const [DropdownMenuItem(value: 'simple', child: Text('ساده')), DropdownMenuItem(value: 'variable', child: Text('متغیر'))], onChanged: _busy ? null : (v) => setState(() => _type = v ?? 'simple'))),
          _spaced(TextField(controller: _name, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'نام محصول'))),
          _spaced(TextField(controller: _description, onChanged: (_) => setState(() {}), minLines: 4, maxLines: 7, decoration: const InputDecoration(labelText: 'توضیحات کامل محصول', alignLabelWithHint: true))),
          if (_loadingCategories) const LinearProgressIndicator(),
          DropdownButtonFormField<int?>(initialValue: _categoryId, decoration: const InputDecoration(labelText: 'دسته‌بندی محصول'), items: [const DropdownMenuItem<int?>(value: null, child: Text('بدون دسته‌بندی')), ..._categories.map((category) => DropdownMenuItem<int?>(value: (category['id'] as num).toInt(), child: Text((category['name'] ?? '').toString())))], onChanged: _busy ? null : (value) => setState(() => _categoryId = value)),
        ])),
        const SizedBox(height: 14),
        GoldCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _fieldTitle('۲. تصویر محصول', subtitle: 'تصویر شاخص را از گالری انتخاب کن'),
          Row(children: [if (_imageUrl.isNotEmpty) ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.network(_imageUrl, width: 76, height: 76, fit: BoxFit.cover)), if (_imageUrl.isNotEmpty) const SizedBox(width: 12), Expanded(child: OutlinedButton.icon(onPressed: _busy ? null : _pickImage, icon: const Icon(Icons.photo_library_outlined), label: Text(_imageId == null ? 'انتخاب تصویر' : 'تغییر تصویر')))]),
        ])),
        const SizedBox(height: 14),
        GoldCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _fieldTitle('۳. شناسه‌های محصول', subtitle: 'برای جست‌وجوی سریع در دفتر و برنامه'),
          _spaced(TextField(controller: _office, decoration: const InputDecoration(labelText: 'کد دفتر'))),
          TextField(controller: _sku, decoration: const InputDecoration(labelText: 'شناسه کالا (اختیاری)')),
        ])),
        const SizedBox(height: 14),
        GoldCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _fieldTitle('۴. قیمت و موجودی'),
          if (_type == 'variable') ...[
            _spaced(TextField(controller: _attribute, decoration: const InputDecoration(labelText: 'نام ویژگی (مثلاً سایز)'))),
            _spaced(TextField(controller: _options, onChanged: (_) => setState(() {}), maxLines: 2, decoration: const InputDecoration(labelText: 'سایزها / مدل‌ها با ویرگول جدا شوند', hintText: '۹۰، ۱۲۰، ۱۴۰، ۱۶۰، ۱۸۰'))),
            for (final option in options) ...[
              const Divider(color: AppColors.goldBorder),
              Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text('مدل / سایز: $option', style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.goldLight))),
              _spaced(TextField(controller: _variationFields[option]!.price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'قیمت عادی'))),
              _spaced(TextField(controller: _variationFields[option]!.sale, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'قیمت ویژه (اختیاری)'))),
              TextField(controller: _variationFields[option]!.stock, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'موجودی این مدل')),
            ],
          ] else ...[
            _spaced(TextField(controller: _price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'قیمت عادی'))),
            _spaced(TextField(controller: _sale, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'قیمت ویژه (اختیاری)'))),
            TextField(controller: _stock, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'موجودی')),
          ],
        ])),
        const SizedBox(height: 14),
        GoldCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _fieldTitle('۵. تنظیمات سئو', subtitle: 'عنوان گوگل، توضیحات متا، عبارت کلیدی و نامک'),
          _spaced(TextField(controller: _seoTitle, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'عنوان سئو'))),
          _spaced(TextField(controller: _seoDescription, onChanged: (_) => setState(() {}), minLines: 3, maxLines: 5, decoration: const InputDecoration(labelText: 'توضیحات متا', alignLabelWithHint: true))),
          _spaced(TextField(controller: _seoFocus, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'عبارت کلیدی کانونی'))),
          TextField(controller: _slug, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'نامک / آدرس محصول')),
        ])),
        const SizedBox(height: 14), _seoAnalysis(), const SizedBox(height: 20),
      ]),
      bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 12), child: Row(children: [
        Expanded(child: OutlinedButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('انصراف'))),
        const SizedBox(width: 12),
        Expanded(flex: 2, child: FilledButton.icon(onPressed: _busy ? null : _save, icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save_outlined), label: Text(_busy ? 'در حال ثبت...' : 'ثبت محصول'))),
      ]))),
    );
  }
}

class _VariationCreateFields {
  final price = TextEditingController();
  final sale = TextEditingController();
  final stock = TextEditingController(text: '0');
  void dispose() { price.dispose(); sale.dispose(); stock.dispose(); }
}
