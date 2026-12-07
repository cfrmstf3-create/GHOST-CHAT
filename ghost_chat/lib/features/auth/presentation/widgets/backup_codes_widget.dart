import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';

/// Backup codes display widget.
///
/// Shows 10 backup codes in a grid with copy and download functionality.
class BackupCodesWidget extends StatelessWidget {
  final List<String> backupCodes;

  const BackupCodesWidget({
    super.key,
    required this.backupCodes,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            color: AppColors.warningColor.withOpacity(0.1),
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: AppColors.warningColor.withOpacity(0.3)),
          ),
          child: Row(
            children: [
              Icon(Icons.warning_rounded, color: AppColors.warningColor, size: 20),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Bu kodları güvenli bir yerde saklayın. Her kod yalnızca bir kez kullanılabilir.',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            childAspectRatio: 3,
            crossAxisSpacing: AppSpacing.sm,
            mainAxisSpacing: AppSpacing.sm,
          ),
          itemCount: backupCodes.length,
          itemBuilder: (context, index) => _BackupCodeItem(
            code: backupCodes[index],
            index: index + 1,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: [
            Expanded(
              child: GhostButton.secondary(
                label: 'Tümünü Kopyala',
                icon: Icons.copy_all_rounded,
                onPressed: () => _copyAllCodes(context),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: GhostButton.secondary(
                label: 'Metni Kopyala',
                icon: Icons.content_copy_rounded,
                onPressed: () => _downloadCodes(context),
              ),
            ),
          ],
        ),
      ],
    );
  }

  void _copyAllCodes(BuildContext context) {
    final codesText = backupCodes.asMap().entries.map((e) => '${e.key + 1}. ${e.value}').join('\n');
    Clipboard.setData(ClipboardData(text: codesText));
    showGhostToast(context, 'Tüm kodlar kopyalandı', type: GhostToastType.success);
  }

  void _downloadCodes(BuildContext context) {
    // In a full implementation, this would use file_picker to save a .txt file
    // For now, just copy to clipboard as fallback
    final codesText = 'Ghost Chat Yedek Kodları\n\n${backupCodes.asMap().entries.map((e) => '${e.key + 1}. ${e.value}').join('\n')}\n\nDikkat: Her kod yalnızca bir kez kullanılabilir.';
    Clipboard.setData(ClipboardData(text: codesText));
    showGhostToast(
      context,
      'Kodlar panoya kopyalandı. Güvenli bir yere yapıştırın.',
      type: GhostToastType.success,
    );
  }
}

class _BackupCodeItem extends StatelessWidget {
  final String code;
  final int index;

  const _BackupCodeItem({
    required this.code,
    required this.index,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Text(
            '$index.',
            style: TextStyle(
              color: AppColors.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              code,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.2,
                fontFamily: 'monospace',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
