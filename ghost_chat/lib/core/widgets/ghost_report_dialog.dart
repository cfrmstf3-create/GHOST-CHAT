import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../services/firestore_service.dart';
import 'ui/ghost_ui.dart';

/// İçerik veya kullanıcı şikayet penceresi (Google Play / App Store UGC uyumu).
class GhostReportDialog {
  GhostReportDialog._();

  static const List<String> _reasons = [
    'Spam veya yanıltıcı içerik',
    'Taciz, zorbalık veya nefret söylemi',
    'Oltalama (Phishing) / zararlı bağlantı',
    'Müstehcen veya uygunsuz içerik',
    'Taklit hesap veya dolandırıcılık',
    'Diğer',
  ];

  static Future<void> show(
    BuildContext context, {
    required String targetId,
    required String targetType,
    String? targetLabel,
  }) async {
    String selectedReason = _reasons.first;
    final detailsCtrl = TextEditingController();
    bool submitting = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDs) => AlertDialog(
          title: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.warningColor.withOpacity(0.14),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: const Icon(
                  Icons.flag_outlined,
                  color: AppColors.warningColor,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  targetType == 'user' ? 'Kullanıcıyı Bildir' : 'İçeriği Bildir',
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (targetLabel != null && targetLabel.isNotEmpty) ...[
                    Text(
                      'Hedef: $targetLabel',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                  Text(
                    'Bildirim nedenini seçin. Güvenlik ekibimiz inceleyip gerekli işlemi uygulayacaktır.',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  for (final r in _reasons)
                    RadioListTile<String>(
                      value: r,
                      groupValue: selectedReason,
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      activeColor: AppColors.accent,
                      title: Text(
                        r,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 13.5,
                        ),
                      ),
                      onChanged: submitting
                          ? null
                          : (val) {
                              if (val != null) {
                                setDs(() => selectedReason = val);
                              }
                            },
                    ),
                  const SizedBox(height: AppSpacing.sm),
                  GhostTextField(
                    controller: detailsCtrl,
                    label: 'Ek açıklama (isteğe bağlı)',
                    hint: 'Detay ekleyin...',
                    maxLines: 2,
                    enabled: !submitting,
                  ),
                ],
              ),
            ),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          actions: [
            GhostButton.ghost(
              label: 'Vazgeç',
              compact: true,
              onPressed: submitting ? null : () => Navigator.pop(ctx),
            ),
            GhostButton.danger(
              label: 'Bildir',
              icon: Icons.flag_rounded,
              compact: true,
              loading: submitting,
              onPressed: submitting
                  ? null
                  : () async {
                      setDs(() => submitting = true);
                      final ok = await FirestoreService.submitReport(
                        targetId: targetId,
                        targetType: targetType,
                        reason: selectedReason,
                        details: detailsCtrl.text.trim(),
                        targetLabel: targetLabel,
                      );
                      if (!ctx.mounted) return;
                      Navigator.pop(ctx);
                      if (!context.mounted) return;
                      showGhostToast(
                        context,
                        ok
                            ? 'Bildiriminiz moderasyon ekibine iletildi.'
                            : 'Bildirim gönderilemedi. Lütfen tekrar deneyin.',
                        type:
                            ok ? GhostToastType.success : GhostToastType.error,
                      );
                    },
            ),
          ],
        ),
      ),
    ).whenComplete(() {
      Future.delayed(const Duration(milliseconds: 300), detailsCtrl.dispose);
    });
  }
}
