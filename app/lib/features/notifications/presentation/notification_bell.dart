import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_error.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/persian_digits.dart';
import '../../../core/widgets/gold_card.dart';
import '../../../core/widgets/state_views.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../orders/presentation/order_detail_page.dart';

class NotificationBell extends ConsumerStatefulWidget {
  const NotificationBell({super.key, required this.userId});
  final String userId;

  @override
  ConsumerState<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends ConsumerState<NotificationBell> {
  static const _storage = FlutterSecureStorage();
  List<Map<String, dynamic>> _items = [];
  Set<int> _read = {};
  bool _loading = true;
  Timer? _timer;
  String get _key => 'vipb_notifications_read_${widget.userId}';

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 45), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final dio = ref.read(authedDioProvider);
      final response = await dio.get<dynamic>('/notifications');
      final data = response.data;
      if (data is! Map || data['items'] is! List) throw StateError('bad notifications response');
      final raw = await _storage.read(key: _key);
      final decoded = raw == null ? <dynamic>[] : (jsonDecode(raw) as List);
      final read = decoded.map((e) => int.tryParse(e.toString()) ?? 0).where((e) => e > 0).toSet();
      final items = (data['items'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (mounted) setState(() { _items = items; _read = read; _loading = false; });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _markRead(int id) async {
    _read.add(id);
    final retained = _read.toList()..sort();
    if (retained.length > 500) retained.removeRange(0, retained.length - 500);
    await _storage.write(key: _key, value: jsonEncode(retained));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final unread = _items.where((e) => !_read.contains((e['id'] as num?)?.toInt() ?? 0)).length;
    return IconButton(
      tooltip: 'اعلان‌ها',
      onPressed: () async {
        await _load();
        if (!mounted) return;
        await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => _NotificationInbox(
            items: List<Map<String, dynamic>>.from(_items),
            readIds: Set<int>.from(_read),
            onRead: _markRead,
          ),
        ));
        if (mounted) _load();
      },
      icon: Stack(clipBehavior: Clip.none, children: [
        const Icon(Icons.notifications_none_rounded, color: AppColors.gold, size: 27),
        if (unread > 0)
          Positioned(
            top: -5, right: -7,
            child: Container(
              constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: const BoxDecoration(color: AppColors.danger, shape: BoxShape.circle),
              child: Center(child: Text(toPersianDigits(unread > 99 ? '99+' : '$unread'),
                style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900))),
            ),
          ),
        if (_loading && _items.isEmpty)
          const Positioned(bottom: -2, left: -2, child: SizedBox(width: 8, height: 8,
            child: CircularProgressIndicator(strokeWidth: 1.5, color: AppColors.gold))),
      ]),
    );
  }
}

class _NotificationInbox extends StatefulWidget {
  const _NotificationInbox({required this.items, required this.readIds, required this.onRead});
  final List<Map<String, dynamic>> items;
  final Set<int> readIds;
  final Future<void> Function(int) onRead;

  @override
  State<_NotificationInbox> createState() => _NotificationInboxState();
}

class _NotificationInboxState extends State<_NotificationInbox> {
  late Set<int> _read;

  @override
  void initState() {
    super.initState();
    _read = Set<int>.from(widget.readIds);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('اعلان‌های مهم')),
      body: widget.items.isEmpty
          ? const Center(child: EmptyHint('اعلان جدیدی ثبت نشده است.'))
          : ListView.separated(
              padding: const EdgeInsets.all(14),
              itemCount: widget.items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final item = widget.items[index];
                final id = (item['id'] as num?)?.toInt() ?? 0;
                final orderId = (item['order_id'] as num?)?.toInt() ?? 0;
                final type = item['type']?.toString() ?? '';
                final number = item['order_number']?.toString() ?? '$orderId';
                final unread = !_read.contains(id);
                final created = DateTime.fromMillisecondsSinceEpoch(
                  ((item['created_at'] as num?)?.toInt() ?? 0) * 1000,
                );
                final time = '${toPersianDigits(created.year)}/${toPersianDigits(created.month.toString().padLeft(2, '0'))}/${toPersianDigits(created.day.toString().padLeft(2, '0'))}  ${toPersianDigits(created.hour.toString().padLeft(2, '0'))}:${toPersianDigits(created.minute.toString().padLeft(2, '0'))}';
                return InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: orderId < 1 ? null : () async {
                    await widget.onRead(id);
                    if (!mounted) return;
                    setState(() => _read.add(id));
                    Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => OrderDetailPage(orderId: orderId, number: number),
                    ));
                  },
                  child: GoldCard(
                    child: Row(children: [
                      Icon(type == 'cancelled' ? Icons.cancel_outlined : Icons.shopping_bag_outlined,
                        color: type == 'cancelled' ? AppColors.danger : AppColors.turquoise, size: 25),
                      const SizedBox(width: 10),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${item['title'] ?? 'اعلان سفارش'}',
                          style: TextStyle(fontWeight: unread ? FontWeight.w900 : FontWeight.w600)),
                        const SizedBox(height: 3),
                        Text('سفارش #${toPersianDigits(number)}',
                          style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                        Text(time, style: const TextStyle(color: AppColors.textMuted, fontSize: 10)),
                      ])),
                      if (unread) const Icon(Icons.circle, size: 9, color: AppColors.gold),
                      const Icon(Icons.chevron_left_rounded, color: AppColors.gold),
                    ]),
                  ),
                );
              },
            ),
    );
  }
}
