import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/firebase_auth_rest_service.dart';
import '../../../../core/services/kvkk_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../../../home/presentation/pages/kvkk_compliance_page.dart';
import 'device_unlock_page.dart';
import 'login_page.dart'
    show GhostAuthLayout, GhostAuthFooterLink, GhostPasswordToggle;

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
  // 6698 KVKK: Tüm onay kutucukları varsayılan olarak İŞARETSİZ başlar.
  bool _acceptedLegal = false;
  bool _marketingConsent = false;
  bool _analyticsConsent = false;
  bool _crossBorderConsent = false;

  Future<void> _openLegalUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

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
    if (!_acceptedLegal) {
      _showError(AppL10n.instance.tr(
        'Devam etmek için Kullanım Koşulları, Gizlilik Politikası ve KVKK metnini onaylayın.',
        'Please accept the Terms of Service, Privacy Policy, and KVKK notice to continue.',
      ));
      return;
    }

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
      await KvkkService.instance.saveConsents(
        disclosureAcknowledged: _acceptedLegal,
        marketingConsent: _marketingConsent,
        analyticsConsent: _analyticsConsent,
        crossBorderConsent: _crossBorderConsent,
      );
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
              child: Icon(Icons.mark_email_read_outlined,
                  size: 28, color: AppColors.accent),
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
            style: TextStyle(
                color: AppColors.textSecondary, fontSize: 14, height: 1.5),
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
        openAuthenticatedHome(context);
      }
    });
  }

  Widget _kvkkOptionalCheckbox({
    required bool value,
    required String label,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 24,
            height: 24,
            child: Checkbox(
              value: value,
              activeColor: AppColors.accent,
              onChanged: _isLoading ? null : (v) => onChanged(v ?? false),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: AppColors.textMuted,
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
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
                if (!RegExp(
                        r'^[a-zA-Z0-9._%+\-]+@[a-zA-Z0-9.\-]+\.[a-zA-Z]{2,}$')
                    .hasMatch(val)) {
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
                onPressed: () =>
                    setState(() => _isPasswordVisible = !_isPasswordVisible),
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
            const SizedBox(height: AppSpacing.md),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 24,
                  height: 24,
                  child: Checkbox(
                    value: _acceptedLegal,
                    activeColor: AppColors.accent,
                    onChanged: _isLoading
                        ? null
                        : (v) => setState(() => _acceptedLegal = v ?? false),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12.5,
                        height: 1.45,
                      ),
                      children: [
                        TextSpan(
                          text: AppL10n.instance.tr(
                              'Gizlilik Politikası', 'Privacy Policy'),
                          style: TextStyle(
                            color: AppColors.accent,
                            fontWeight: FontWeight.w600,
                            decoration: TextDecoration.underline,
                          ),
                          recognizer: TapGestureRecognizer()
                            ..onTap = () => _openLegalUrl(AppL10n.privacyUrl),
                        ),
                        const TextSpan(text: ', '),
                        TextSpan(
                          text: AppL10n.instance.tr(
                              'Kullanım Koşulları', 'Terms of Service'),
                          style: TextStyle(
                            color: AppColors.accent,
                            fontWeight: FontWeight.w600,
                            decoration: TextDecoration.underline,
                          ),
                          recognizer: TapGestureRecognizer()
                            ..onTap = () => _openLegalUrl(AppL10n.termsUrl),
                        ),
                        TextSpan(
                          text: AppL10n.instance.tr(' ve ', ' and '),
                        ),
                        TextSpan(
                          text: AppL10n.instance.tr(
                              'KVKK Aydınlatma Metni', 'KVKK Data Notice'),
                          style: TextStyle(
                            color: AppColors.accent,
                            fontWeight: FontWeight.w600,
                            decoration: TextDecoration.underline,
                          ),
                          recognizer: TapGestureRecognizer()
                            ..onTap = () =>
                                KvkkCompliancePage.showDisclosureModal(context),
                        ),
                        TextSpan(
                          text: AppL10n.instance.tr(
                            '\'ni okudum ve kabul ediyorum. (Zorunlu)',
                            ' — I have read and agree. (Required)',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // 6698 KVKK: Ayrı ve varsayılan olarak işaretsiz isteğe bağlı açık rızalar
            _kvkkOptionalCheckbox(
              value: _marketingConsent,
              label:
                  'Ürün duyuru ve bilgilendirme bildirimleri için açık rıza veriyorum. (İsteğe bağlı)',
              onChanged: (v) => setState(() => _marketingConsent = v),
            ),
            _kvkkOptionalCheckbox(
              value: _analyticsConsent,
              label:
                  'Hata ve performans analitiği için açık rıza veriyorum. (İsteğe bağlı)',
              onChanged: (v) => setState(() => _analyticsConsent = v),
            ),
            _kvkkOptionalCheckbox(
              value: _crossBorderConsent,
              label:
                  'Anlık mesajlaşma ve arama rölesi (Firebase / LiveKit) yurt dışı aktarımı için açık rıza veriyorum. (İsteğe bağlı)',
              onChanged: (v) => setState(() => _crossBorderConsent = v),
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
