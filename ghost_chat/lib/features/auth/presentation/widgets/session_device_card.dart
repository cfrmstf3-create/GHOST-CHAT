import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/models/session_model.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';

/// Session card widget for displaying SessionModel data.
///
/// Shows device type icon, device name, last active timestamp, and logout button.
class SessionDeviceCard extends StatelessWidget {
  final SessionModel session;
  final bool isCurrent;
  final VoidCallback? onLogout;

  const SessionDeviceCard({
    super.key,
    required this.session,
    this.isCurrent = false,
    this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    return GhostCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Row(
        children: [
          _buildDeviceIcon(),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        session.deviceName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (isCurrent) ...[
                      const SizedBox(width: AppSpacing.sm),
                      GhostChip(
                        label: 'Bu cihaz',
                        icon: Icons.check_circle_rounded,
                        color: AppColors.successColor,
                        compact: true,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  _formatLastActive(session.lastActive),
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                  ),
                ),
                if (session.ipAddress != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    'IP: ${session.ipAddress}',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (!isCurrent && onLogout != null) ...[
            const SizedBox(width: AppSpacing.sm),
            GhostButton.ghost(
              label: 'Çıkış Yap',
              icon: Icons.logout_rounded,
              compact: true,
              destructive: true,
              onPressed: onLogout,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDeviceIcon() {
    IconData icon;
    Color color;

    switch (session.deviceType.toLowerCase()) {
      case 'android':
        icon = Icons.phone_android_rounded;
        color = AppColors.successColor;
        break;
      case 'ios':
        icon = Icons.phone_iphone_rounded;
        color = AppColors.textSecondary;
        break;
      case 'linux':
        icon = Icons.computer_rounded;
        color = AppColors.warningColor;
        break;
      case 'windows':
        icon = Icons.desktop_windows_rounded;
        color = AppColors.accentBlue;
        break;
      case 'macos':
        icon = Icons.laptop_mac_rounded;
        color = AppColors.textSecondary;
        break;
      case 'web':
        icon = Icons.language_rounded;
        color = AppColors.accent;
        break;
      default:
        icon = Icons.devices_rounded;
        color = AppColors.textMuted;
    }

    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Icon(icon, color: color, size: 24),
    );
  }

  String _formatLastActive(DateTime lastActive) {
    final now = DateTime.now();
    final difference = now.difference(lastActive);

    if (difference.inMinutes < 1) {
      return 'Şu anda aktif';
    } else if (difference.inMinutes < 60) {
      return '${difference.inMinutes} dakika önce aktif';
    } else if (difference.inHours < 24) {
      return '${difference.inHours} saat önce aktif';
    } else if (difference.inDays < 7) {
      return '${difference.inDays} gün önce aktif';
    } else {
      return 'Son aktif: ${DateFormat('dd MMM yyyy', 'tr').format(lastActive)}';
    }
  }
}
