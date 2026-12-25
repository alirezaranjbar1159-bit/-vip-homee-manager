import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_error.dart';
import '../../../core/theme/app_colors.dart';
import 'auth_controller.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key, this.notice});
  final String? notice;

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _form = GlobalKey<FormState>();
  final _user = TextEditingController();
  final _pass = TextEditingController();
  bool _hide = true;
  bool _busy = false;
  bool _remember = true;
  String? _error;

  @override
  void dispose() {
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authControllerProvider.notifier).login(_user.text.trim(), _pass.text);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final notice = _error ?? widget.notice;
    return Scaffold(
      backgroundColor: const Color(0xFF080A0B),
      body: Stack(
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
                  Color(0x9905090B),
                  Color(0x6605090B),
                  Color(0xE6080A0B),
                ],
                stops: [0.0, 0.42, 1.0],
              ),
            ),
          ),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 26),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 430),
                  child: Form(
                    key: _form,
                    child: AutofillGroup(
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(22, 28, 22, 24),
                        decoration: BoxDecoration(
                          color: const Color(0xD90A0D0F),
                          borderRadius: BorderRadius.circular(26),
                          border: Border.all(color: AppColors.gold.withValues(alpha: 0.48), width: 1.1),
                          boxShadow: const [
                            BoxShadow(color: Colors.black54, blurRadius: 30, offset: Offset(0, 14)),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Icon(Icons.king_bed_outlined, size: 62, color: AppColors.gold),
                            const SizedBox(height: 10),
                            const Text(
                              'VIP HOMEE',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.w800,
                                color: AppColors.gold,
                                letterSpacing: 2,
                              ),
                            ),
                            const Text(
                              'MANAGER',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.turquoise,
                                letterSpacing: 4,
                              ),
                            ),
                            const SizedBox(height: 9),
                            const Text(
                              'مدیریت حرفه‌ای فروشگاه کالای خواب',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white70, fontSize: 13),
                            ),
                            const SizedBox(height: 28),
                            TextFormField(
                              controller: _user,
                              enabled: !_busy,
                              textDirection: TextDirection.ltr,
                              keyboardType: TextInputType.emailAddress,
                              autofillHints: const [AutofillHints.username],
                              textInputAction: TextInputAction.next,
                              style: const TextStyle(color: Colors.white),
                              decoration: const InputDecoration(
                                labelText: 'نام کاربری یا ایمیل',
                                prefixIcon: Icon(Icons.person_outline),
                              ),
                              validator: (v) => (v == null || v.trim().isEmpty) ? 'نام کاربری را وارد کنید' : null,
                            ),
                            const SizedBox(height: 15),
                            TextFormField(
                              controller: _pass,
                              enabled: !_busy,
                              obscureText: _hide,
                              textDirection: TextDirection.ltr,
                              autofillHints: const [AutofillHints.password],
                              onFieldSubmitted: (_) => _submit(),
                              style: const TextStyle(color: Colors.white),
                              decoration: InputDecoration(
                                labelText: 'رمز عبور',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                                  onPressed: () => setState(() => _hide = !_hide),
                                ),
                              ),
                              validator: (v) => (v == null || v.isEmpty) ? 'رمز عبور را وارد کنید' : null,
                            ),
                            Row(
                              children: [
                                Checkbox(
                                  value: _remember,
                                  activeColor: AppColors.turquoise,
                                  onChanged: _busy ? null : (v) => setState(() => _remember = v ?? false),
                                ),
                                const Expanded(
                                  child: Text('مرا به خاطر بسپار', style: TextStyle(color: Colors.white70)),
                                ),
                              ],
                            ),
                            if (notice != null) ...[
                              const SizedBox(height: 10),
                              Text(
                                notice,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: _error != null ? AppColors.danger : AppColors.warning,
                                  height: 1.6,
                                ),
                              ),
                            ],
                            const SizedBox(height: 20),
                            SizedBox(
                              height: 52,
                              child: FilledButton(
                                onPressed: _busy ? null : _submit,
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.turquoise,
                                  foregroundColor: const Color(0xFF061012),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                ),
                                child: _busy
                                    ? const SizedBox(
                                        height: 22,
                                        width: 22,
                                        child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.black),
                                      )
                                    : const Text('ورود به پنل', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
