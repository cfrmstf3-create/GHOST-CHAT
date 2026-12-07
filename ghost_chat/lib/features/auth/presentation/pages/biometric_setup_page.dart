import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/biometric_service.dart';
import '../widgets/hardware_key_card.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';

/// Biometric setup page for enabling/disabling biometric login.
///
/// Checks device support, shows appropriate UI, and handles enable/disable.
class BiometricSetupPage extends StatefulWidget {
  const BiometricSetupPage({super.key});

  @override
  State<BiometricSetupPage> createState() => _BiometricSetupPageState();
}

class _BiometricSetupPageState extends State<BiometricSetupPage> {
  bool _loading = true;
  bool _available = false;
  bool _enabled = false;
  List<BiometricType> _availableTypes = [];
  String _biometricName = 'Biyometrik';
  bool _toggling = false;

  @override
  void initState() {
    super.initState();
    _checkBiometricSupport();
  }

  Future<void> _checkBiometricSupport() async {
    setState(() => _loading = true);
    try {
      final available = await BiometricService.instance.isBiometricAvailable();
      final enabled = await BiometricService.instance.isBiometricEnabled();
      final types = await BiometricService.instance.getAvailableBiometrics();
      final name = BiometricService.instance.getBiometricTypeName(types);

      setState(() {
        _available = available;
        _enabled = enabled;
        _availableTypes = types;
        _biometricName = name;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        showGhostToast(context, 'Hata: $e', type: GhostToastType.error);
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _toggleBiometric(bool enable) async {
    if (enable) {
      // Test biometric authentication first
      setState(() => _toggling = true);
      final authenticated =
          await BiometricService.instance.authenticateWithBiometric(
        reason: 'Biyometrik girişi etkinleştirmek için kimliğini doğrula',
      );

      if (!authenticated) {
        if (mounted) {
          showGhostToast(
            context,
            'Kimlik doğrulama başarısız',
            type: GhostToastType.error,
          );
          setState(() => _toggling = false);
        }
        return;
      }

      await BiometricService.instance.enableBiometric();
      setState(() {
        _enabled = true;
        _toggling = false;
      });

      if (mounted) {
        showGhostToast(
          context,
          'Biyometrik giriş etkinleştirildi',
          type: GhostToastType.success,
        );
      }
    } else {
      setState(() => _toggling = true);
      await BiometricService.instance.disableBiometric();
      setState(() {
        _enabled = false;
        _toggling = false;
      });

      if (mounted) {
        showGhostToast(
          context,
          'Biyometrik giriş kapatıldı',
          type: GhostToastType.success,
        );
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
          'Biyometrik Giriş',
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _available
                          ? _buildAvailableView()
                          : _buildUnavailableView(),
                      const SizedBox(height: AppSpacing.lg),
                      const HardwareKeyCard(),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildAvailableView() {
    final icon = _availableTypes.contains(BiometricType.face)
        ? Icons.face_rounded
        : Icons.fingerprint_rounded;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GhostCard(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            children: [
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  color: _enabled
                      ? AppColors.successColor.withOpacity(0.1)
                      : AppColors.accentSoft,
                  borderRadius: BorderRadius.circular(AppRadius.xl),
                ),
                child: Icon(
                  icon,
                  color: _enabled ? AppColors.successColor : AppColors.accent,
                  size: 40,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                _biometricName,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                _enabled
                    ? 'Biyometrik giriş etkin. Giriş yaparken $_biometricName kullanabilirsiniz.'
                    : 'Hızlı ve güvenli giriş için $_biometricName özelliğini etkinleştirin.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 14,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'Biyometrik Giriş',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Switch(
                    value: _enabled,
                    activeColor: AppColors.successColor,
                    onChanged: _toggling ? null : _toggleBiometric,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        GhostCard(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.info_outline_rounded,
                      color: AppColors.accent, size: 20),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    'Biyometrik Giriş Hakkında',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              _InfoItem(
                icon: Icons.security_rounded,
                text: 'Biyometrik verileriniz yalnızca cihazınızda saklanır.',
              ),
              _InfoItem(
                icon: Icons.devices_rounded,
                text: 'Her cihaz için ayrı ayrı etkinleştirilmelidir.',
              ),
              _InfoItem(
                icon: Icons.lock_outline_rounded,
                text:
                    'İstediğiniz zaman kapatabilir veya şifre ile giriş yapabilirsiniz.',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildUnavailableView() {
    return GhostCard(
      padding: const EdgeInsets.all(AppSpacing.xxl),
      child: Column(
        children: [
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              color: AppColors.textMuted.withOpacity(0.1),
              borderRadius: BorderRadius.circular(AppRadius.xl),
            ),
            child: Icon(
              Icons.fingerprint_rounded,
              color: AppColors.textMuted,
              size: 40,
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          Text(
            'Biyometrik Kimlik Doğrulama Kullanılamıyor',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Bu cihazda biyometrik kimlik doğrulama özelliği desteklenmiyor veya ayarlanmamış.\n\n'
            'Biyometrik giriş özelliği şu anda Android ve iOS cihazlarda kullanılabilir.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 14,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoItem extends StatelessWidget {
  final IconData icon;
  final String text;

  const _InfoItem({
    required this.icon,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: AppColors.textSecondary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
