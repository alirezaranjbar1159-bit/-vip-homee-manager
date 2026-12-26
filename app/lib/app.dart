import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/config/app_config.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/state_views.dart';
import 'features/auth/presentation/auth_controller.dart';
import 'features/auth/presentation/login_page.dart';
import 'features/auth/presentation/offline_page.dart';
import 'features/auth/presentation/ostrich_loading_view.dart';
import 'features/dashboard/presentation/dashboard_page.dart';

class VipHomeeApp extends StatelessWidget {
  const VipHomeeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'VIP HOMEE Manager',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      builder: (context, child) => Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/file_000000004fcc91f58333c41560724f46.png',
            fit: BoxFit.cover,
            alignment: Alignment.center,
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xB305090B),
                  Color(0xC905090B),
                  Color(0xE6080A0B),
                ],
              ),
            ),
          ),
          child ?? const SizedBox.shrink(),
        ],
      ),
      locale: const Locale('fa', 'IR'),
      supportedLocales: const [Locale('fa', 'IR')],
      // material_ui ships its own delegates; `.delegates` already contains the Material,
      // Cupertino and Widgets localizations (replaces the delegates deprecated in Flutter 3.50).
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const _AppGate(),
    );
  }
}

class _AppGate extends ConsumerWidget {
  const _AppGate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!AppConfig.isConfigured) return const _ConfigErrorPage();
    final auth = ref.watch(authControllerProvider);
    return switch (auth) {
      AuthLoading() => const OstrichLoadingView(),
      Unauthenticated(:final message) => LoginPage(notice: message),
      Offline(:final error) => OfflinePage(error: error),
      Authenticated() => const DashboardPage(),
    };
  }
}

class _ConfigErrorPage extends StatelessWidget {
  const _ConfigErrorPage();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: ErrorView(
        title: 'آدرس سرور تنظیم نشده است',
        message: 'این نسخه بدون آدرس HTTPS فروشگاه ساخته شده است. '
            'هنگام ساخت از --dart-define=VIPB_BASE_URL=https://... استفاده کنید.',
      ),
    );
  }
}
