import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/mfa_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../widgets/backup_codes_widget.dart';

/// MFA setup page for enabling/disabling two-factor authentication.
///
/// Displays QR code for TOTP setup, shows backup codes, and handles enable/disable.
class MfaSetupPage extends StatefulWidget {
  const MfaSetupPage({super.key});

  @override
  State<MfaSetupPage> createState() => _MfaSetupPageState();
}

class _MfaSetupPageState extends State<MfaSetupPage> {
  final _codeController = TextEditingController();
  bool _loading = true;
  bool _mfaEnabled = false;
  String? _totpSecret;
  List<String> _backupCodes = [];
  bool _verifying = false;
  bool _disabling = false;
  bool _showingBackupCodes = false;

  @override
  void initState() {
    super.initState();
    _loadMfaStatus();
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _loadMfaStatus() async {
    setState(() => _loading = true);
    try {
      final uid = AppDataService.instance.currentUser.uid;
      final enabled = await MfaService.instance.isMfaEnabled(uid);

      setState(() {
        _mfaEnabled = enabled;
        _loading = false;
      });

      if (!enabled) {
        // Generate new secret for setup
        _totpSecret = MfaService.instance.generateTotpSecret();
      }
    } catch (e) {
      if (mounted) {
        showGhostToast(context, 'Hata: $e', type: GhostToastType.error);
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _enableMfa() async {
    final code = _codeController.text.trim();
    if (code.isEmpty || code.length != 6) {
      showGhostToast(context, '6 haneli kodu girin',
          type: GhostToastType.warning);
      return;
    }

    if (_totpSecret == null) {
      showGhostToast(context, 'Hata: TOTP secret bulunamadı',
          type: GhostToastType.error);
      return;
    }

    setState(() => _verifying = true);
    try {
      // Verify TOTP code
      final valid = MfaService.instance.verifyTotpCode(_totpSecret!, code);
      if (!valid) {
        showGhostToast(context, 'Geçersiz kod. Lütfen tekrar deneyin.',
            type: GhostToastType.error);
        setState(() => _verifying = false);
        return;
      }

      // Generate backup codes
      _backupCodes = MfaService.instance.generateBackupCodes();

      // Enable MFA
      final uid = AppDataService.instance.currentUser.uid;
      await MfaService.instance.enableMfa(uid, _totpSecret!, _backupCodes);

      setState(() {
        _mfaEnabled = true;
        _verifying = false;
        _showingBackupCodes = true;
      });

      if (mounted) {
        showGhostToast(context, 'İki faktörlü doğrulama etkinleştirildi!',
            type: GhostToastType.success);
      }
    } catch (e) {
      if (mounted) {
        showGhostToast(context, 'Hata: $e', type: GhostToastType.error);
        setState(() => _verifying = false);
      }
    }
  }

  Future<void> _disableMfa() async {
    final confirmed = await showGhostConfirm(
      context,
      title: 'İki faktörlü doğrulamayı kapat?',
      message:
          'Hesabınızın güvenliği azalacak. Devam etmek istediğinize emin misiniz?',
      confirmLabel: 'Kapat',
      variant: GhostButtonVariant.danger,
    );

    if (!confirmed) return;

    setState(() => _disabling = true);
    try {
      final uid = AppDataService.instance.currentUser.uid;
      await MfaService.instance.disableMfa(uid);

      setState(() {
        _mfaEnabled = false;
        _disabling = false;
        _totpSecret = MfaService.instance.generateTotpSecret();
        _backupCodes = [];
        _showingBackupCodes = false;
      });

      if (mounted) {
        showGhostToast(context, 'İki faktörlü doğrulama kapatıldı',
            type: GhostToastType.success);
      }
    } catch (e) {
      if (mounted) {
        showGhostToast(context, 'Hata: $e', type: GhostToastType.error);
        setState(() => _disabling = false);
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
      body: _loading
          ? Center(child: CircularProgressIndicator(color: AppColors.accent))
          : SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: _mfaEnabled ? _buildEnabledView() : _buildSetupView(),
                ),
              ),
            ),
    );
  }

  Widget _buildSetupView() {
    if (_showingBackupCodes) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const GhostPageHeader(
            title: 'Yedek Kodlarınız',
            subtitle:
                'Bu kodları güvenli bir yerde saklayın. Kimlik doğrulama uygulamanıza erişemediğinizde bu kodları kullanabilirsiniz.',
          ),
          const SizedBox(height: AppSpacing.xl),
          BackupCodesWidget(backupCodes: _backupCodes),
          const SizedBox(height: AppSpacing.xl),
          GhostButton(
            label: 'Tamamla',
            icon: Icons.check_rounded,
            expand: true,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      );
    }

    final user = AppDataService.instance.currentUser;
    final qrUri = _totpSecret != null
        ? MfaService.instance.generateQrCodeUri(_totpSecret!, user.email)
        : '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const GhostPageHeader(
          title: 'İki Faktörlü Doğrulama Kur',
          subtitle:
              'Hesabınızın güvenliğini artırmak için kimlik doğrulama uygulaması kullanın.',
        ),
        const SizedBox(height: AppSpacing.xl),
        GhostCard(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            children: [
              Text(
                '1. QR Kodu Okutun',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Google Authenticator, Authy veya 1Password gibi bir kimlik doğrulama uygulaması kullanarak bu QR kodu okutun.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              if (qrUri.isNotEmpty)
                Container(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: QrImageView(
                    data: qrUri,
                    version: QrVersions.auto,
                    size: 200,
                  ),
                ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                'Veya bu kodu manuel olarak girin:',
                style: TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(color: AppColors.border),
                ),
                child: SelectableText(
                  _totpSecret ?? '',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 2,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        GhostCard(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '2. Kodu Doğrulayın',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Uygulamanızda görünen 6 haneli kodu girerek devam edin.',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              GhostTextField(
                controller: _codeController,
                label: 'Doğrulama kodu',
                hint: '000000',
                prefixIcon: Icons.security_rounded,
                keyboardType: TextInputType.number,
                maxLength: 6,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 8,
                ),
                onSubmitted: (_) => _enableMfa(),
              ),
              const SizedBox(height: AppSpacing.lg),
              GhostButton(
                label: 'İki Faktörlü Doğrulamayı Etkinleştir',
                icon: Icons.verified_user_rounded,
                expand: true,
                loading: _verifying,
                onPressed: _verifying ? null : _enableMfa,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEnabledView() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GhostCard(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: AppColors.successColor.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: Icon(Icons.verified_user_rounded,
                    color: AppColors.successColor, size: 32),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                'İki Faktörlü Doğrulama Aktif',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Hesabınız ek bir güvenlik katmanı ile korunuyor.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        GhostCard(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GhostListTile(
                icon: Icons.shield_outlined,
                title: 'İki faktörlü doğrulama',
                subtitle: 'Giriş yaparken TOTP kodu gerekli',
                trailing: GhostChip(
                  label: 'Aktif',
                  icon: Icons.check_circle_rounded,
                  color: AppColors.successColor,
                ),
              ),
              const Divider(height: 1),
              GhostListTile(
                icon: Icons.backup_rounded,
                title: 'Yedek kodlar',
                subtitle:
                    'Kimlik doğrulama uygulamasına erişemediğinizde kullanın',
                trailing: Icon(Icons.info_outline_rounded,
                    color: AppColors.textMuted, size: 20),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        GhostButton.danger(
          label: 'İki Faktörlü Doğrulamayı Kapat',
          icon: Icons.warning_rounded,
          expand: true,
          loading: _disabling,
          onPressed: _disabling ? null : _disableMfa,
        ),
      ],
    );
  }
}
