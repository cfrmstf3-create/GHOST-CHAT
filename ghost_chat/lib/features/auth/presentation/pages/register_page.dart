import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/firebase_auth_rest_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../../../home/presentation/pages/home_page.dart';
import 'login_page.dart' show GhostAuthLayout, GhostAuthFooterLink, GhostPasswordToggle;

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();
  final _confirmFocus = FocusNode();
  bool _isLoading = false;
  bool _isPasswordVisible = false;

  @override
  void dispose() {
    _usernameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    _confirmFocus.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    if (_isLoading) return;
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    final email = _emailController.text.trim();
    final username = _usernameController.text.trim();
    final password = _passwordController.text;

    try {
      final user = await FirebaseAuthRestService.registerWithEmail(
        email: email,
        password: password,
        username: username,
      );

      AppDataService.instance.setCurrentUser(user);
      _showEmailVerificationNotice(email);
    } catch (e) {
      _showError(e.toString().replaceAll('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showEmailVerificationNotice(String email) {
    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Column(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: AppColors.accentSoft,
                borderRadius: BorderRadius.circular(AppRadius.lg),
              ),
              child: Icon(Icons.mark_email_read_outlined, size: 28, color: AppColors.accent),
            ),
            const SizedBox(height: AppSpacing.lg),
            const Text('E-postanı doğrula', textAlign: TextAlign.center),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: email,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const TextSpan(
                  text: ' adresine bir doğrulama bağlantısı gönderildi.\n\n'
                      'Giriş yapmadan önce e-postanı doğrulamanı öneririz.',
                ),
              ],
            ),
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 14, height: 1.5),
          ),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          GhostButton.ghost(
            label: 'Sonra doğrularım',
            compact: true,
            onPressed: () {
              Navigator.pop(ctx);
              _navigateToHome();
            },
          ),
          GhostButton(
            label: 'Giriş yap',
            compact: true,
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.of(context).pop(); // login sayfasına geri dön
            },
          ),
        ],
      ),
    );
  }

  void _navigateToHome() {
    Future.delayed(const Duration(milliseconds: 600), () {
      if (mounted) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (context) => const HomePage()),
          (route) => false,
        );
      }
    });
  }

  void _showError(String msg) {
    if (!mounted) return;
    showGhostToast(context, msg,
        type: GhostToastType.error, duration: const Duration(seconds: 5));
  }

  @override
  Widget build(BuildContext context) {
    return GhostAuthLayout(
      title: 'Hesap oluştur',
      subtitle: 'Birkaç bilgiyle hemen aramıza katıl.',
      onBack: _isLoading ? null : () => Navigator.maybePop(context),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GhostTextField(
              controller: _usernameController,
              label: 'Kullanıcı adı',
              hint: 'Örn: hayalet_99',
              prefixIcon: Icons.alternate_email_rounded,
              textInputAction: TextInputAction.next,
              enabled: !_isLoading,
              onSubmitted: (_) => _emailFocus.requestFocus(),
              validator: (val) {
                if (val == null || val.trim().isEmpty) {
                  return 'Lütfen bir kullanıcı adı belirleyin';
                }
                if (val.trim().length < 3) {
                  return 'Kullanıcı adı en az 3 karakter olmalı';
                }
                return null;
              },
            ),
            const SizedBox(height: AppSpacing.lg),
            GhostTextField(
              controller: _emailController,
              focusNode: _emailFocus,
              label: 'E-posta adresi',
              hint: 'ornek@mail.com',
              prefixIcon: Icons.mail_outline_rounded,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              enabled: !_isLoading,
              onSubmitted: (_) => _passwordFocus.requestFocus(),
              validator: (val) {
                if (val == null || val.trim().isEmpty) {
                  return 'Lütfen geçerli bir e-posta girin';
                }
                if (!val.contains('@')) {
                  return 'Geçerli bir e-posta formatı girin';
                }
                return null;
              },
            ),
            const SizedBox(height: AppSpacing.lg),
            GhostTextField(
              controller: _passwordController,
              focusNode: _passwordFocus,
              label: 'Şifre',
              hint: 'En az 6 karakter',
              prefixIcon: Icons.lock_outline_rounded,
              obscure: !_isPasswordVisible,
              textInputAction: TextInputAction.next,
              enabled: !_isLoading,
              onSubmitted: (_) => _confirmFocus.requestFocus(),
              suffix: GhostPasswordToggle(
                visible: _isPasswordVisible,
                onPressed: () => setState(() => _isPasswordVisible = !_isPasswordVisible),
              ),
              validator: (val) {
                if (val == null || val.length < 6) {
                  return 'Şifre en az 6 karakter olmalıdır';
                }
                return null;
              },
            ),
            const SizedBox(height: AppSpacing.lg),
            GhostTextField(
              controller: _confirmPasswordController,
              focusNode: _confirmFocus,
              label: 'Şifreyi onayla',
              hint: 'Şifreni tekrar gir',
              prefixIcon: Icons.lock_reset_rounded,
              obscure: !_isPasswordVisible,
              textInputAction: TextInputAction.done,
              enabled: !_isLoading,
              onSubmitted: (_) => _register(),
              validator: (val) {
                if (val != _passwordController.text) {
                  return 'Şifreler birbiriyle eşleşmiyor';
                }
                return null;
              },
            ),
            const SizedBox(height: AppSpacing.xl),
            GhostButton(
              label: 'Hesabı oluştur',
              icon: Icons.arrow_forward_rounded,
              expand: true,
              loading: _isLoading,
              onPressed: _isLoading ? null : _register,
            ),
            const SizedBox(height: AppSpacing.xl),
            GhostAuthFooterLink(
              prompt: 'Zaten hesabın var mı?',
              action: 'Giriş yap',
              onTap: _isLoading ? null : () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
  }
}
