import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/state_views.dart';

/// Full-screen session restoration using the same shared loading poster.
class OstrichLoadingView extends StatelessWidget {
  const OstrichLoadingView({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Color(0xFF080A0B),
      body: SafeArea(
        child: LoadingView(message: 'در حال بررسی نشست...'),
      ),
    );
  }
}
