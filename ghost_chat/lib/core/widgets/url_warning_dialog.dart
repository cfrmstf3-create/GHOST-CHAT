import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import '../constants/app_radius.dart';
import '../security/url_security_service.dart';
import 'ui/ghost_ui.dart';

/// Güvenli olmayan URL'ler için uyarı dialog'u
class UrlWarningDialog extends StatelessWidget {
  final String url;
  final UrlSafetyResult safetyResult;

  const UrlWarningDialog({
    super.key,
    required this.url,
    required this.safetyResult,
  });

  /// Dialog'u göster ve kullanıcının kararını döndür (true = aç, false/null = iptal)
  static Future<bool?> show(
    BuildContext context, {
    required String url,
    required UrlSafetyResult safetyResult,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (context) => UrlWarningDialog(
        url: url,
        safetyResult: safetyResult,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Risk seviyesine göre renk ve ikon
    final isBlacklisted = safetyResult.status == UrlSafetyStatus.blacklisted;
    final iconColor = isBlacklisted ? Colors.red : Colors.orange;
    final icon = isBlacklisted ? Icons.dangerous_rounded : Icons.warning_rounded;

    // Tehdit türlerine göre açıklama
    String warningMessage = safetyResult.message ?? 'Bu bağlantı güvenli olmayabilir.';
    
    if (safetyResult.threatTypes.isNotEmpty) {
      final threats = safetyResult.threatTypes;
      if (threats.contains('MALWARE')) {
        warningMessage += '\n\n⚠️ Zararlı yazılım tespit edildi.';
      }
      if (threats.contains('SOCIAL_ENGINEERING')) {
        warningMessage += '\n\n⚠️ Kimlik avı (phishing) riski.';
      }
      if (threats.contains('UNWANTED_SOFTWARE')) {
        warningMessage += '\n\n⚠️ İstenmeyen yazılım riski.';
      }
    }

    return Dialog(
      backgroundColor: AppColors.cardBackground,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 480),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // İkon ve başlık
            Row(
              children: [
                Icon(
                  icon,
                  color: iconColor,
                  size: 32,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Güvenli Olmayan Bağlantı',
                    style: TextStyle(
                      color: AppColors.primaryText,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // URL
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surfaceColor,
                borderRadius: BorderRadius.circular(AppRadius.small),
                border: Border.all(color: AppColors.borderColor),
              ),
              child: SelectableText(
                url,
                style: TextStyle(
                  color: AppColors.secondaryText,
                  fontSize: 13,
                  fontFamily: 'monospace',
                ),
                maxLines: 3,
              ),
            ),
            const SizedBox(height: 16),

            // Uyarı mesajı
            Text(
              warningMessage,
              style: TextStyle(
                color: AppColors.primaryText,
                fontSize: 14,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 8),

            // Bilgilendirme
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: iconColor.withOpacity(0.1),
                borderRadius: BorderRadius.circular(AppRadius.small),
                border: Border.all(color: iconColor.withOpacity(0.3)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    color: iconColor,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Bu bağlantıya devam etmek cihazınıza zarar verebilir veya kişisel bilgilerinizi riske atabilir.',
                      style: TextStyle(
                        color: AppColors.secondaryText,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Butonlar
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                // Geri dön butonu
                Expanded(
                  child: GhostButton(
                    label: 'Geri Dön',
                    onPressed: () => Navigator.of(context).pop(false),
                    variant: GhostButtonVariant.secondary,
                  ),
                ),
                const SizedBox(width: 12),

                // Yine de aç butonu
                Expanded(
                  child: GhostButton(
                    label: 'Yine de Aç',
                    onPressed: () => Navigator.of(context).pop(true),
                    variant: GhostButtonVariant.danger,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
