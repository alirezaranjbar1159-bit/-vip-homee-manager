import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_error.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/gold_card.dart';
import '../../../core/widgets/state_views.dart';
import '../../auth/domain/session.dart';
import '../../auth/presentation/auth_controller.dart';

class ServerCheck {
  const ServerCheck({required this.deviceName, required this.permissionCount});
  final String deviceName;
  final int permissionCount;
}

/// Calls the real GET /me with the real token: proves server + token + role are working.
final serverCheckProvider = FutureProvider.autoDispose<ServerCheck>((ref) async {
  final dio = ref.watch(authedDioProvider);
  try {
    final res = await dio.get<dynamic>('/me');
    final d = res.data as Map;
    final user = d['user'] as Map;
    return ServerCheck(
      deviceName: ((d['session'] as Map)['device_name'] ?? '').toString(),
      permissionCount: (user['permissions'] as List).length,
    );
  } on DioException catch (e) {
    throw ApiError.fromDio(e);
  }
});

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(authControllerProvider);
    if (state is! Authenticated) return const SizedBox.shrink();
    final user = state.session.user;

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _Header(user: user),
            if (AppConfig.isStaging) ...[
              const SizedBox(height: 12),
              const _StagingStrip(),
            ],
            const SizedBox(height: 16),
            _Tiles(user: user),
            const SizedBox(height: 16),
            const _ConnectionCard(),
            const SizedBox(height: 16),
            const GoldCard(
              child: EmptyHint('نمودار فروش، سفارش‌ها، محصولات و سایر بخش‌ها در مراحل بعدی به داده‌ی واقعی فروشگاه وصل می‌شوند. تا آن زمان هیچ عدد نمونه‌ای نمایش داده نمی‌شود.'),
            ),
          ],
        ),
      ),
    );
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

class _Tiles extends StatelessWidget {
  const _Tiles({required this.user});
  final AppUser user;

  @override
  Widget build(BuildContext context) {
    final tiles = <Widget>[
      const _Tile(icon: Icons.people_alt_outlined, label: 'مشتریان'),
      const _Tile(icon: Icons.shopping_cart_outlined, label: 'سفارش‌های جدید'),
      if (user.can('dashboard.financials')) const _Tile(icon: Icons.payments_outlined, label: 'فروش امروز'),
    ];
    return Row(children: [
      for (var i = 0; i < tiles.length; i++) ...[
        if (i > 0) const SizedBox(width: 10),
        Expanded(child: tiles[i]),
      ],
    ]);
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return GoldCard(
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
      child: Column(children: [
        Icon(icon, color: AppColors.gold, size: 30),
        const SizedBox(height: 10),
        const Text('—', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(label, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
      ]),
    );
  }
}

class _ConnectionCard extends ConsumerWidget {
  const _ConnectionCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final check = ref.watch(serverCheckProvider);
    return GoldCard(
      child: check.when(
        loading: () => const Padding(padding: EdgeInsets.all(12), child: LoadingView(message: 'بررسی اتصال به سرور...')),
        error: (e, _) => ErrorView(
          title: 'بررسی اتصال ناموفق بود',
          message: e is ApiError ? e.userMessage : 'خطای نامشخص',
          onRetry: () => ref.invalidate(serverCheckProvider),
        ),
        data: (d) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.verified_user_outlined, color: AppColors.success),
            SizedBox(width: 8),
            Text('اتصال امن به سرور برقرار است', style: TextStyle(fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 8),
          Text('دستگاه: ${d.deviceName.isEmpty ? '-' : d.deviceName}  |  دسترسی‌ها: ${d.permissionCount}', style: const TextStyle(color: AppColors.textMuted)),
        ]),
      ),
    );
  }
}
