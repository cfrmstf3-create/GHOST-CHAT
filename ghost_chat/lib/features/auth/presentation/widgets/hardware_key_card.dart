import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/services/hardware_key_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';

/// Ayarlardaki donanım anahtarı kaydı. Anahtar işletim sistemi kasasında durur.
class HardwareKeyCard extends StatefulWidget {
  const HardwareKeyCard({super.key});

  @override
  State<HardwareKeyCard> createState() => _HardwareKeyCardState();
}

class _HardwareKeyCardState extends State<HardwareKeyCard> {
  final _pin = TextEditingController();
  final _confirm = TextEditingController();
  bool _loading = true;
  bool _enabled = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _pin.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final enabled = await HardwareKeyService.instance.isEnabled();
    if (mounted) {
      setState(() {
        _enabled = enabled;
        _loading = false;
      });
    }
  }

  Future<void> _enroll() async {
    final l10n = AppL10n.of(context);
    if (_pin.text != _confirm.text) {
      showGhostToast(context, l10n.s('PIN eşleşmiyor.'),
          type: GhostToastType.warning);
      return;
    }
    setState(() => _busy = true);
    try {
      await HardwareKeyService.instance.enroll(_pin.text);
      _pin.clear();
      _confirm.clear();
      if (mounted) {
        showGhostToast(context, l10n.s('Donanım anahtarı kaydedildi.'),
            type: GhostToastType.success);
      }
      await _reload();
    } on HardwareKeyException catch (e) {
      if (mounted) {
        showGhostToast(context, e.message, type: GhostToastType.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disable() async {
    setState(() => _busy = true);
    await HardwareKeyService.instance.disable();
    await _reload();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    if (_loading) return const SizedBox.shrink();
    return GhostCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.s('Donanım anahtarı'),
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.s(
              'Özel anahtar bu cihazın işletim sistemi kasasında tutulur. Açılışta 6 haneli PIN ve anahtar imzası birlikte doğrulanır.',
            ),
            style: TextStyle(color: AppColors.textSecondary, height: 1.4),
          ),
          const SizedBox(height: 16),
          if (_enabled)
            GhostButton.danger(
              label: l10n.s('Donanım anahtarını kaldır'),
              onPressed: _busy ? null : _disable,
            )
          else ...[
            TextField(
              controller: _pin,
              obscureText: true,
              maxLength: 6,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(labelText: l10n.s('6 haneli PIN')),
            ),
            TextField(
              controller: _confirm,
              obscureText: true,
              maxLength: 6,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(labelText: l10n.s('PIN tekrar')),
            ),
            const SizedBox(height: 8),
            GhostButton(
              label: l10n.s('Donanım anahtarını kaydet'),
              loading: _busy,
              onPressed: _busy ? null : _enroll,
            ),
          ],
        ],
      ),
    );
  }
}
