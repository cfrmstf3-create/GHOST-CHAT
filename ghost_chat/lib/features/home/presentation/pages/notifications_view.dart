import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';

class NotificationsView extends StatelessWidget {
  const NotificationsView({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final notifications = data.notifications;

        return Scaffold(
          backgroundColor: AppColors.backgroundColor,
          body: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Bildirimler',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.bold,
                            color: AppColors.primaryText,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${notifications.where((n) => !n.isRead).length} okunmamış bildirim',
                          style: const TextStyle(
                              color: AppColors.secondaryText, fontSize: 13),
                        ),
                      ],
                    ),
                    TextButton.icon(
                      onPressed: () => data.markAllNotificationsAsRead(),
                      icon: const Icon(Icons.done_all,
                          color: AppColors.lightNeonPurple, size: 18),
                      label: const Text(
                        'Tümünü Okundu İşaretle',
                        style: TextStyle(color: AppColors.lightNeonPurple),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Expanded(
                  child: notifications.isEmpty
                      ? const Center(
                          child: Text(
                            'Henüz hiç bildirimin yok! 👻',
                            style: TextStyle(color: AppColors.hintText),
                          ),
                        )
                      : ListView.builder(
                          itemCount: notifications.length,
                          itemBuilder: (context, index) {
                            final item = notifications[index];
                            return Container(
                              margin: const EdgeInsets.only(bottom: 12),
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: item.isRead
                                    ? AppColors.surfaceColor
                                    : AppColors.primaryNeonPurple
                                        .withOpacity(0.15),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: item.isRead
                                      ? AppColors.lightGray
                                      : AppColors.primaryNeonPurple,
                                  width: item.isRead ? 1 : 1.5,
                                ),
                              ),
                              child: Row(
                                children: [
                                  _buildIconForType(item.type),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text(
                                              item.title,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.bold,
                                                fontSize: 15,
                                              ),
                                            ),
                                            Text(
                                              _formatTimeAgo(item.timestamp),
                                              style: const TextStyle(
                                                  color: AppColors.hintText,
                                                  fontSize: 11),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          item.body,
                                          style: const TextStyle(
                                            color: AppColors.secondaryText,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildIconForType(String type) {
    IconData icon;
    Color color;

    switch (type) {
      case 'like':
        icon = Icons.favorite_rounded;
        color = Colors.redAccent;
        break;
      case 'message':
        icon = Icons.chat_bubble_rounded;
        color = AppColors.lightNeonPurple;
        break;
      case 'comment':
        icon = Icons.comment_rounded;
        color = Colors.amber;
        break;
      default:
        icon = Icons.notifications_active_rounded;
        color = Colors.cyanAccent;
    }

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withOpacity(0.2),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, color: color, size: 20),
    );
  }

  String _formatTimeAgo(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 60) return '${diff.inMinutes} dk önce';
    if (diff.inHours < 24) return '${diff.inHours} sa önce';
    return '${diff.inDays} gün önce';
  }
}
