import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_error.dart';
import '../../../core/widgets/state_views.dart';
import 'auth_controller.dart';

class OfflinePage extends ConsumerWidget {
  const OfflinePage({super.key, required this.error});
  final ApiError error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: SafeArea(
        child: ErrorView(
          title: 'اتصال برقرار نشد',
          message: '${error.userMessage}\nنشست شما روی این دستگاه حفظ شده است و پس از برقراری اتصال ادامه می‌یابد.',
          onRetry: () => ref.read(authControllerProvider.notifier).restore(),
        ),
      ),
    );
  }
}
