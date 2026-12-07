import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/mfa_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';

/// MFA verification page shown during login flow.
///
/// User enters 6-digit TOTP code or can use backup code fallback.
class MfaVerifyPage extends StatefulWidget {
  final String uid;
  final VoidCallback onSuccess;

  const MfaVerifyPage({
    super.key,
    required this.uid,
    required this.onSuccess,
  });

  @override
  State<MfaVerifyPage> createState() => _MfaVerifyPageState();
}

class _MfaVerifyPageState extends State<MfaVerifyPage> {
  final _totpController = TextEditingController();
  final _backupCodeController = TextEditingController();
  bool _verifying = false;
  bool _useBackupCode = false;
  int _attempts = 0;
  static const int _maxAttempts = 5;

  @override
  void dispose() {
    _totpController.dispose();
    _backupCodeController.dispose();
    super.dispose();
  }

  Future<void> _verifyTotp() async {
    final code = _totpController.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      showGhostToast(context, '6 haneli kodu girin',
          type: GhostToastType.warning);
      return;
    }

    if (_attempts >= _maxAttempts) {
      showGhostToast(
        context,
        'Çok fazla başarısız deneme. Lütfen daha sonra tekrar deneyin.',
        type: GhostToastType.error,
      );
      return;
    }

    setState(() => _verifying = true);
    try {
      final secret = await MfaService.instance.getTotpSecret(widget.uid);
      if (secret == null) {
        throw Exception('TOTP secret bulunamadı');
      }

      final valid = MfaService.instance.verifyTotpCode(secret, code);
      if (!mounted) return;
      if (!valid) {
        _attempts++;
        final remaining = _maxAttempts - _attempts;
        showGhostToast(
          context,
          remaining > 0
              ? 'Geçersiz kod. $remaining deneme hakkınız kaldı.'
              : 'Çok fazla başarısız deneme. Lütfen daha sonra tekrar deneyin.',
          type: GhostToastType.error,
        );
        setState(() => _verifying = false);
        return;
      }

      // Success
      widget.onSuccess();
    } catch (e) {
      if (mounted) {
        showGhostToast(context, 'Hata: $e', type: GhostToastType.error);
        setState(() => _verifying = false);
      }
    }
  }

  Future<void> _verifyBackupCode() async {
    final code = _backupCodeController.text.trim();
    if (code.isEmpty || code.length != 8) {
      showGhostToast(context, '8 karakterli yedek kodu girin',
          type: GhostToastType.warning);
      return;
    }

    if (_attempts >= _maxAttempts) {
      showGhostToast(
        context,
        'Çok fazla başarısız deneme. Lütfen daha sonra tekrar deneyin.',
        type: GhostToastType.error,
      );
      return;
    }

    setState(() => _verifying = true);
    try {
      final valid =
          await MfaService.instance.verifyBackupCode(widget.uid, code);
      if (!mounted) return;

      if (!valid) {
        _attempts++;
        final remaining = _maxAttempts - _attempts;
        showGhostToast(
          context,
          remaining > 0
              ? 'Geçersiz yedek kod veya kod zaten kullanılmış. $remaining deneme hakkınız kaldı.'
              : 'Çok fazla başarısız deneme. Lütfen daha sonra tekrar deneyin.',
          type: GhostToastType.error,
        );
        setState(() => _verifying = false);
        return;
      }

      // Success
      widget.onSuccess();
    } catch (e) {
      if (mounted) {
        showGhostToast(context, 'Hata: $e', type: GhostToastType.error);
        setState(() => _verifying = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.pop(context)),
        title: Text(
          'İki Faktörlü Doğrulama',
          style: TextStyle(color: AppColors.textPrimary),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      color: AppColors.accentSoft,
                      borderRadius: BorderRadius.circular(AppRadius.xl),
                    ),
                    alignment: Alignment.center,
                    child: Icon(Icons.security_rounded,
                        color: AppColors.accent, size: 40),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  Text(
                    _useBackupCode ? 'Yedek Kod Girin' : 'Doğrulama Kodu Girin',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    _useBackupCode
                        ? '8 karakterli yedek kodunuzu girin.'
                        : 'Kimlik doğrulama uygulamanızda görünen 6 haneli kodu girin.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 14,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xxl),
                  if (!_useBackupCode)
                    GhostTextField(
                      controller: _totpController,
                      label: 'TOTP Kodu',
                      hint: '000000',
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 12,
                      ),
                      autofocus: true,
                      onSubmitted: (_) => _verifyTotp(),
                    )
                  else
                    GhostTextField(
                      controller: _backupCodeController,
                      label: 'Yedek Kod',
                      hint: 'XXXXXXXX',
                      keyboardType: TextInputType.text,
                      maxLength: 8,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 4,
                      ),
                      autofocus: true,
                      onSubmitted: (_) => _verifyBackupCode(),
                    ),
                  const SizedBox(height: AppSpacing.xl),
                  GhostButton(
                    label: 'Doğrula',
                    icon: Icons.check_rounded,
                    expand: true,
                    loading: _verifying,
                    onPressed: _verifying
                        ? null
                        : (_useBackupCode ? _verifyBackupCode : _verifyTotp),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  GhostButton.ghost(
                    label: _useBackupCode
                        ? 'TOTP kodu kullan'
                        : 'Yedek kod kullan',
                    icon: _useBackupCode
                        ? Icons.security_rounded
                        : Icons.backup_rounded,
                    expand: true,
                    onPressed: () {
                      setState(() {
                        _useBackupCode = !_useBackupCode;
                        _totpController.clear();
                        _backupCodeController.clear();
                      });
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
