import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../chat/presentation/pages/chat_page.dart';

class NotificationsView extends StatefulWidget {
  const NotificationsView({super.key});

  @override
  State<NotificationsView> createState() => _NotificationsViewState();
}

class _NotificationsViewState extends State<NotificationsView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppDataService.instance.markAllNotificationsAsRead();
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final notifications = data.notifications;
        final unreadCount = notifications.where((n) => !n.isRead).length;

        return Scaffold(
          backgroundColor: AppColors.backgroundColor,
          appBar: AppBar(
            backgroundColor: AppColors.surfaceColor,
            elevation: 0,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            title: Row(
              children: [
                ShaderMask(
                  shaderCallback: (bounds) => AppColors.neonGradient.createShader(bounds),
                  child: const Text(
                    'Bildirimler',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.5,
                      color: Colors.white,
                    ),
                  ),
                ),
                if (unreadCount > 0) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.primaryNeonPurple,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$unreadCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              if (unreadCount > 0)
                TextButton.icon(
                  onPressed: () => data.markAllNotificationsAsRead(),
                  icon: Icon(Icons.done_all_rounded, color: AppColors.lightNeonPurple, size: 16),
                  label: Text(
                    'Tümünü Oku',
                    style: TextStyle(color: AppColors.lightNeonPurple, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              const SizedBox(width: 8),
            ],
          ),
          body: notifications.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 84,
                        height: 84,
                        decoration: BoxDecoration(
                          color: AppColors.surfaceColor,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.primaryNeonPurple.withOpacity(0.3), width: 1.5),
                        ),
                        child: Icon(Icons.notifications_none_rounded, size: 44, color: AppColors.hintText),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Henüz hiç bildirimin yok! 👻',
                        style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Biri seni takip ettiğinde veya gönderini beğendiğinde burada görünecek.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.secondaryText, fontSize: 13),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                  itemCount: notifications.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final item = notifications[index];
                    return _buildNotificationCard(context, item, data);
                  },
                ),
        );
      },
    );
  }

  Widget _buildNotificationCard(
    BuildContext context,
    GhostNotificationItem item,
    AppDataService data,
  ) {
    final relatedUid = item.relatedUserUid;
    final isFollowNotif = item.type == 'follow';
    final hasRelatedUser = relatedUid != null && relatedUid.isNotEmpty;

    return Dismissible(
      key: Key(item.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          color: Colors.redAccent.withOpacity(0.8),
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Icon(Icons.delete_outline_rounded, color: Colors.white, size: 24),
      ),
      onDismissed: (_) {
        data.deleteNotification(item.id);
      },
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            data.markNotificationAsRead(item.id);
            if (hasRelatedUser) {
              final otherUser = data.findUserByUid(relatedUid);
              if (otherUser != null) {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => ChatPage(otherUser: {
                      'uid': otherUser.uid,
                      'name': otherUser.fullName,
                      'username': otherUser.username,
                      'avatar': otherUser.profileImageUrl,
                    }),
                  ),
                );
              }
            }
          },
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: item.isRead ? AppColors.surfaceColor : AppColors.surfaceColor.withOpacity(0.85),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: item.isRead
                    ? AppColors.lightGray.withOpacity(0.3)
                    : AppColors.primaryNeonPurple.withOpacity(0.8),
                width: item.isRead ? 0.8 : 1.4,
              ),
              boxShadow: item.isRead
                  ? []
                  : [
                      BoxShadow(
                        color: AppColors.primaryNeonPurple.withOpacity(0.18),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Sol İkon Rozeti
                _buildTypeAvatar(item.type),
                const SizedBox(width: 14),

                // İçerik (Başlık + Metin + Zaman)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              item.title,
                              style: TextStyle(
                                color: item.isRead ? AppColors.primaryText : AppColors.primaryNeonPurple,
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _formatTimeAgo(item.timestamp),
                            style: TextStyle(color: AppColors.hintText, fontSize: 11),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.body,
                        style: TextStyle(
                          color: AppColors.secondaryText,
                          fontSize: 13,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),

                // Sağ Taraf Eylemi (Instagram Usulü GT / Geri Takip Butonu)
                if (hasRelatedUser && (isFollowNotif || data.isFollower(relatedUid))) ...[
                  const SizedBox(width: 10),
                  _buildFollowActionButton(data, relatedUid),
                ],

                // Sil / Kapat butonu
                IconButton(
                  icon: Icon(Icons.close_rounded, size: 16, color: AppColors.hintText),
                  onPressed: () => data.deleteNotification(item.id),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  tooltip: 'Bildirimi Sil',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFollowActionButton(AppDataService data, String otherUid) {
    final isMutual = data.isMutualFollow(otherUid);
    final iFollow = data.isFollowing(otherUid);

    if (isMutual) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFF10B981).withOpacity(0.15),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFF10B981), width: 1),
        ),
        child: const Text(
          'GT 🤝',
          style: TextStyle(
            color: Color(0xFF10B981),
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
      );
    }

    if (iFollow) {
      return OutlinedButton(
        onPressed: () => data.toggleFollow(otherUid),
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: AppColors.lightGray, width: 0.8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          minimumSize: const Size(0, 32),
        ),
        child: Text(
          'Takipte',
          style: TextStyle(color: AppColors.hintText, fontSize: 11),
        ),
      );
    }

    // Karşı taraf takip ediyor, biz etmiyoruz -> Instagram "Geri Takip Et" butonu
    return ElevatedButton(
      onPressed: () => data.toggleFollow(otherUid),
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.primaryNeonPurple,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        minimumSize: const Size(0, 32),
        elevation: 2,
      ),
      child: const Text(
        'Geri Takip',
        style: TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildTypeAvatar(String type) {
    IconData icon;
    Color color;
    Color bgColor;

    switch (type) {
      case 'like':
        icon = Icons.favorite_rounded;
        color = const Color(0xFFFF2A6D);
        bgColor = const Color(0xFFFF2A6D).withOpacity(0.18);
        break;
      case 'comment':
        icon = Icons.chat_bubble_rounded;
        color = const Color(0xFF00F0FF);
        bgColor = const Color(0xFF00F0FF).withOpacity(0.18);
        break;
      case 'follow':
        icon = Icons.person_add_alt_1_rounded;
        color = const Color(0xFF9D4EDD);
        bgColor = const Color(0xFF9D4EDD).withOpacity(0.2);
        break;
      case 'message':
        icon = Icons.send_rounded;
        color = const Color(0xFF05D9E8);
        bgColor = const Color(0xFF05D9E8).withOpacity(0.18);
        break;
      default:
        icon = Icons.notifications_active_rounded;
        color = Colors.amberAccent;
        bgColor = Colors.amberAccent.withOpacity(0.18);
    }

    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: bgColor,
        shape: BoxShape.circle,
        border: Border.all(color: color.withOpacity(0.4), width: 1),
      ),
      child: Icon(icon, color: color, size: 22),
    );
  }

  String _formatTimeAgo(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 60) return 'Az önce';
    if (diff.inMinutes < 60) return '${diff.inMinutes} dk';
    if (diff.inHours < 24) return '${diff.inHours} sa';
    if (diff.inDays == 1) return 'Dün';
    return '${diff.inDays} g';
  }
}
