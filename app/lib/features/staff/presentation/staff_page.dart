import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_error.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/gold_card.dart';
import '../../../core/widgets/state_views.dart';
import '../../auth/presentation/auth_controller.dart';

const _sellerPermissions = <String, String>{
  'dashboard.view': 'مشاهده داشبورد',
  'orders.view': 'مشاهده سفارش‌ها',
  'orders.update_status': 'تغییر وضعیت سفارش',
  'orders.add_note': 'ثبت یادداشت سفارش',
  'orders.create_in_person': 'ثبت فروش حضوری و تلفنی',
  'products.view': 'مشاهده محصولات',
  'products.update_stock': 'تغییر موجودی محصولات',
  'customers.view': 'مشاهده مشتریان',
  'invoices.view': 'مشاهده فاکتورها',
  'notifications.view': 'مشاهده اعلان‌ها',
};

class _Seller {
  const _Seller({required this.id, required this.username, required this.name,
    required this.email, required this.active, required this.internalManager, required this.permissions});
  final int id;
  final String username, name, email;
  final bool active, internalManager;
  final List<String> permissions;
  factory _Seller.fromJson(Map<String, dynamic> j) => _Seller(
    id: (j['id'] as num?)?.toInt() ?? 0,
    username: (j['username'] ?? '').toString(),
    name: (j['display_name'] ?? '').toString(),
    email: (j['email'] ?? '').toString(),
    active: j['active'] == true,
    internalManager: j['internal_manager'] == true,
    permissions: (j['permissions'] is List ? j['permissions'] as List : const [])
      .whereType<String>().where(_sellerPermissions.containsKey).toList(),
  );
}

class StaffPage extends ConsumerStatefulWidget {
  const StaffPage({super.key});
  @override
  ConsumerState<StaffPage> createState() => _StaffPageState();
}

class _StaffPageState extends ConsumerState<StaffPage> {
  List<_Seller> _items = [];
  bool _loading = true, _busy = false;
  String? _error;
  Dio get _dio => ref.read(authedDioProvider);

  @override
  void initState() { super.initState(); Future.microtask(_load); }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final response = await _dio.get<dynamic>('/staff');
      final data = response.data;
      if (data is! Map || data['items'] is! List) throw StateError('invalid response');
      final rows = (data['items'] as List).whereType<Map>()
        .map((e) => _Seller.fromJson(Map<String, dynamic>.from(e))).toList();
      if (mounted) setState(() { _items = rows; _loading = false; });
    } on DioException catch (e) {
      if (mounted) setState(() { _error = ApiError.fromDio(e).userMessage; _loading = false; });
    } catch (_) {
      if (mounted) setState(() { _error = 'پاسخ فهرست فروشندگان معتبر نیست.'; _loading = false; });
    }
  }

  Future<void> _create() async {
    final username = TextEditingController(), name = TextEditingController();
    final email = TextEditingController(), password = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('افزودن فروشنده'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'نام نمایشی')),
        TextField(controller: username, decoration: const InputDecoration(labelText: 'نام کاربری انگلیسی')),
        TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'ایمیل (اختیاری)')),
        TextField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: 'رمز اولیه (حداقل ۸ نویسه)')),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('انصراف')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('ساخت حساب')),
      ],
    ));
    if (ok != true || !mounted) { username.dispose(); name.dispose(); email.dispose(); password.dispose(); return; }
    final body = {'username': username.text.trim(), 'display_name': name.text.trim(),
      'email': email.text.trim(), 'password': password.text};
    username.dispose(); name.dispose(); email.dispose(); password.dispose();
    await _mutate(() => _dio.post<dynamic>('/staff', data: body), 'حساب فروشنده ساخته شد.');
  }

  Future<void> _editPermissions(_Seller seller) async {
    final selected = seller.permissions.toSet();
    var internalManager = seller.internalManager;
    final result = await showDialog<Map<String, dynamic>>(context: context, builder: (context) => StatefulBuilder(
      builder: (context, setDialog) => AlertDialog(
        title: Text('دسترسی‌های ${seller.name}'),
        content: SizedBox(width: 420, child: SingleChildScrollView(child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: internalManager,
              title: const Text('مدیر داخلی'),
              subtitle: const Text('تمام امکانات مدیر به‌جز مدیریت فروشندگان'),
              onChanged: (value) => setDialog(() => internalManager = value == true),
            ),
            if (internalManager)
              const Padding(padding: EdgeInsets.only(bottom: 8), child: Text(
                'با فعال بودن این گزینه، همه دسترسی‌های مدیریتی فعال می‌شوند؛ فقط مدیریت فروشندگان در دسترس نیست.',
                style: TextStyle(color: AppColors.goldLight, fontSize: 12),
              )),
            for (final entry in _sellerPermissions.entries)
              CheckboxListTile(
                dense: true, contentPadding: EdgeInsets.zero,
                title: Text(entry.value, style: const TextStyle(fontSize: 13)),
                value: selected.contains(entry.key),
                onChanged: internalManager ? null : (value) => setDialog(() {
                  if (value == true) { selected.add(entry.key); } else { selected.remove(entry.key); }
                }),
              ),
          ],
        ))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(context, {
            'permissions': selected.toList(), 'internal_manager': internalManager,
          }), child: const Text('ذخیره دسترسی‌ها')),
        ],
      ),
    ));
    if (result == null) return;
    await _mutate(() => _dio.post<dynamic>('/staff/${seller.id}/permissions', data: result),
      'دسترسی‌ها ذخیره شد؛ نشست‌های قبلی فروشنده لغو شدند.');
  }

  Future<void> _delete(_Seller seller) async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('حذف فروشنده'),
      content: Text('حساب «${seller.name}» برای همیشه حذف شود؟ این کار قابل بازگشت نیست.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('انصراف')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('حذف فروشنده'),
        ),
      ],
    ));
    if (confirmed != true) return;
    await _mutate(() => _dio.delete<dynamic>('/staff/${seller.id}'), 'حساب فروشنده حذف شد.');
  }

  Future<void> _toggle(_Seller seller) async {
    final next = !seller.active;
    await _mutate(() => _dio.post<dynamic>('/staff/${seller.id}/status', data: {'active': next}),
      next ? 'حساب فروشنده فعال شد.' : 'حساب فروشنده غیرفعال شد.');
  }

  Future<void> _mutate(Future<Response<dynamic>> Function() action, String success) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(success)));
      await _load();
    } on DioException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ApiError.fromDio(e).userMessage)),
        );
      }
    } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final user = auth is Authenticated ? auth.session.user : null;
    if (user == null || !user.can('users.manage')) {
      return Scaffold(appBar: AppBar(title: const Text('مدیریت فروشندگان')),
        body: const Center(child: Text('دسترسی به این بخش برای حساب شما فعال نیست.')));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('مدیریت فروشندگان'), actions: [
        IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
        IconButton(onPressed: _busy ? null : _create, icon: const Icon(Icons.person_add_alt_1)),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : _create,
        icon: const Icon(Icons.person_add_alt_1), label: const Text('افزودن فروشنده')),
      body: _loading ? const LoadingView(message: 'در حال دریافت فروشندگان...')
        : _error != null ? ErrorView(title: 'دریافت فروشندگان ناموفق بود', message: _error!, onRetry: _load)
        : _items.isEmpty ? const EmptyHint('هنوز فروشنده‌ای ثبت نشده است.')
        : RefreshIndicator(color: AppColors.gold, onRefresh: _load, child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 90), itemCount: _items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final seller = _items[index];
            return GoldCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.badge_outlined, color: AppColors.gold),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(seller.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text('@${seller.username}', style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                ])),
                Chip(label: Text(seller.active ? 'فعال' : 'غیرفعال'),
                  backgroundColor: seller.active ? AppColors.success.withAlpha(24) : AppColors.warning.withAlpha(24)),
              ]),
              if (seller.email.isNotEmpty) Text(seller.email, style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
              const SizedBox(height: 8),
              if (seller.internalManager)
                const Text('مدیر داخلی • همه امکانات مدیر به‌جز مدیریت فروشندگان', style: TextStyle(color: AppColors.goldLight, fontSize: 12))
              else
                Text('${seller.permissions.length} دسترسی فعال', style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
              const Divider(),
              Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
                TextButton.icon(onPressed: _busy ? null : () => _editPermissions(seller),
                  icon: const Icon(Icons.tune), label: const Text('تنظیم دسترسی‌ها')),
                TextButton.icon(onPressed: _busy ? null : () => _toggle(seller),
                  icon: Icon(seller.active ? Icons.pause_circle_outline : Icons.play_circle_outline),
                  label: Text(seller.active ? 'غیرفعال‌سازی' : 'فعال‌سازی')),
                TextButton.icon(onPressed: _busy ? null : () => _delete(seller),
                  style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                  icon: const Icon(Icons.delete_outline), label: const Text('حذف')),
              ]),
            ]));
          },
        )),
    );
  }
}
