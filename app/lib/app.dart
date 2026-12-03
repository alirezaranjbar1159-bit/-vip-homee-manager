import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/config/app_config.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/state_views.dart';
import 'features/auth/presentation/auth_controller.dart';
import 'features/auth/presentation/login_page.dart';
import 'features/auth/presentation/offline_page.dart';
import 'features/dashboard/presentation/dashboard_page.dart';

class VipHomeeApp extends StatelessWidget {
  const VipHomeeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'VIP HOMEE Manager',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      locale: const Locale('fa', 'IR'),
      supportedLocales: const [Locale('fa', 'IR')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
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
      AuthLoading() => const Scaffold(body: LoadingView(message: 'در حال بررسی نشست...')),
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
