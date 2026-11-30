import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/services/biometric_service.dart';
import '../../../../core/services/hardware_key_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../../../home/presentation/pages/home_page.dart';

/// Oturum açıldıktan sonra biyometri ve donanım anahtarı isteniyorsa ana sayfadan önce durur.
Future<void> openAuthenticatedHome(BuildContext context) async {
  final hardware = await HardwareKeyService.instance.isEnabled();
  final biometric = await BiometricService.instance.isBiometricEnabled();
  if (!context.mounted) return;
  final page = (hardware || biometric)
      ? const DeviceUnlockPage()
      : const HomePage();
  Navigator.of(context).pushReplacement(
    MaterialPageRoute(builder: (_) => page),
  );
}

class DeviceUnlockPage extends StatefulWidget {
  const DeviceUnlockPage({super.key});

  @override
  State<DeviceUnlockPage> createState() => _DeviceUnlockPageState();
}

class _DeviceUnlockPageState extends State<DeviceUnlockPage> {
  final _pin = TextEditingController();
  bool _needBio = false;
  bool _needKey = false;
  bool _bioOk = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final hardware = await HardwareKeyService.instance.isEnabled();
    final biometric = await BiometricService.instance.isBiometricEnabled();
    if (!mounted) return;
    setState(() {
      _needKey = hardware;
      _needBio = biometric;
      _bioOk = !biometric;
    });
    if (biometric) {
      await _runBiometric();
    }
  }

  Future<void> _runBiometric() async {
    final ok = await BiometricService.instance.authenticateWithBiometric(
      reason: 'GHOST CHAT kilidini aç',
    );
    if (!mounted) return;
    setState(() => _bioOk = ok);
    if (ok && !_needKey) _goHome();
  }

  Future<void> _submitPin() async {
    final l10n = AppL10n.of(context);
    if (!_bioOk) {
      setState(() => _error = l10n.s('Önce biyometriyi doğrula.'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await HardwareKeyService.instance.unlock(_pin.text.trim());
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _busy = false;
        _error = l10n.s('PIN veya cihaz anahtarı doğrulanamadı.');
      });
      return;
    }
    _goHome();
  }

  void _goHome() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const HomePage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.s('Cihaz kilidi'),
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.s(
                    'Bu cihazda kayıtlı biyometri veya donanım anahtarı gerekiyor.',
                  ),
                  style: TextStyle(color: AppColors.textSecondary, height: 1.4),
                ),
                if (_needBio) ...[
                  const SizedBox(height: 16),
                  GhostButton.secondary(
                    label: _bioOk
                        ? l10n.s('Biyometri doğrulandı')
                        : l10n.s('Biyometri ile aç'),
                    icon: Icons.fingerprint_rounded,
                    onPressed: _bioOk ? null : _runBiometric,
                  ),
                ],
                if (_needKey) ...[
                  const SizedBox(height: 16),
                  TextField(
                    controller: _pin,
                    keyboardType: TextInputType.number,
                    obscureText: true,
                    maxLength: 6,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: l10n.s('6 haneli cihaz PIN’i'),
                    ),
                    onSubmitted: (_) => _busy ? null : _submitPin(),
                  ),
                  const SizedBox(height: 8),
                  GhostButton(
                    label: l10n.s('Anahtarı doğrula'),
                    loading: _busy,
                    onPressed: _busy ? null : _submitPin,
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: TextStyle(color: AppColors.errorColor)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
