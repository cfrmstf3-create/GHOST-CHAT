import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../../../chat/presentation/pages/chat_page.dart';
import 'profile_view.dart' show ProfileAvatar;

class NotificationsView extends StatefulWidget {
  const NotificationsView({super.key});

  @override
  State<NotificationsView> createState() => _NotificationsViewState();
}

class _NotificationsViewState extends State<NotificationsView> {
  static const double _maxContentWidth = 720;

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
        final canPop = Navigator.of(context).canPop();

        return Scaffold(
          backgroundColor: AppColors.background,
          body: SafeArea(
            bottom: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: _maxContentWidth),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    GhostPageHeader(
                      title: 'Bildirimler',
                      subtitle: unreadCount > 0
                          ? '$unreadCount okunmamış bildirim'
                          : (notifications.isEmpty ? null : 'Hepsi okundu'),
                      leading: canPop
                          ? GhostIconButton(
                              icon: Icons.arrow_back_rounded,
                              tooltip: 'Geri',
                              onPressed: () => Navigator.of(context).maybePop(),
                            )
                          : null,
                      actions: [
                        if (unreadCount > 0)
                          GhostButton.ghost(
                            label: 'Tümünü okundu say',
                            icon: Icons.done_all_rounded,
                            compact: true,
                            onPressed: () => data.markAllNotificationsAsRead(),
                          ),
                      ],
                    ),
                    Divider(height: 1, color: AppColors.border),
                    Expanded(
                      child: notifications.isEmpty
                          ? const GhostEmptyState(
                              icon: Icons.notifications_none_rounded,
                              title: 'Henüz bildirimin yok',
                              message:
                                  'Biri seni takip ettiğinde, gönderini beğendiğinde veya yorum yaptığında burada göreceksin.',
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(
                                AppSpacing.lg,
                                AppSpacing.lg,
                                AppSpacing.lg,
                                AppSpacing.xxl,
                              ),
                              itemCount: notifications.length,
                              separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.sm),
                              itemBuilder: (context, index) {
                                final item = notifications[index];
                                return _buildNotificationCard(context, item, data);
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ),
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
    final relatedUser = hasRelatedUser ? data.findUserByUid(relatedUid) : null;

    return Dismissible(
      key: Key(item.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: AppSpacing.xl),
        decoration: BoxDecoration(
          color: AppColors.errorColor.withOpacity(0.9),
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.delete_outline_rounded, color: Colors.white, size: 20),
            SizedBox(width: 6),
            Text('Sil', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
      onDismissed: (_) {
        data.deleteNotification(item.id);
      },
      child: Material(
        color: item.isRead ? AppColors.surface : AppColors.accentSoft,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(
            color: item.isRead ? AppColors.border : AppColors.accent.withOpacity(0.35),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          hoverColor: AppColors.surfaceHover.withOpacity(0.4),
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
          child: Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.sm, AppSpacing.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _buildLeading(item.type, relatedUser),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.title,
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontWeight: item.isRead ? FontWeight.w500 : FontWeight.w700,
                                fontSize: 14,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Text(
                            _formatTimeAgo(item.timestamp),
                            style: TextStyle(color: AppColors.textMuted, fontSize: 11.5),
                          ),
                          if (!item.isRead) ...[
                            const SizedBox(width: 6),
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: AppColors.accent,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (item.body.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          item.body,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (hasRelatedUser && (isFollowNotif || data.isFollower(relatedUid))) ...[
                  const SizedBox(width: AppSpacing.md),
                  _buildFollowActionButton(data, relatedUid),
                ],
                const SizedBox(width: AppSpacing.xs),
                GhostIconButton(
                  icon: Icons.close_rounded,
                  size: 30,
                  tooltip: 'Bildirimi sil',
                  onPressed: () => data.deleteNotification(item.id),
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
      return const GhostChip(
        label: 'Karşılıklı',
        icon: Icons.sync_alt_rounded,
        color: AppColors.successColor,
      );
    }

    if (iFollow) {
      return GhostButton.secondary(
        label: 'Takipte',
        compact: true,
        onPressed: () => data.toggleFollow(otherUid),
      );
    }

    // Karşı taraf takip ediyor, biz etmiyoruz -> "Geri takip et"
    return GhostButton(
      label: 'Geri Takip',
      compact: true,
      onPressed: () => data.toggleFollow(otherUid),
    );
  }

  Widget _buildLeading(String type, GhostUserModel? user) {
    final typeIcon = _buildTypeIcon(type);
    if (user == null) return typeIcon;
    // Kullanıcı avatarı + sağ altta küçük tür rozeti
    return SizedBox(
      width: 44,
      height: 44,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ProfileAvatar(imageUrl: user.profileImageUrl, name: user.fullName, size: 44),
          Positioned(
            right: -4,
            bottom: -4,
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.surface, width: 2),
              ),
              child: _buildTypeIcon(type, size: 20),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTypeIcon(String type, {double size = 44}) {
    IconData icon;
    Color color;

    switch (type) {
      case 'like':
        icon = Icons.favorite_rounded;
        color = const Color(0xFFEF4444);
        break;
      case 'comment':
        icon = Icons.chat_bubble_rounded;
        color = AppColors.infoColor;
        break;
      case 'follow':
        icon = Icons.person_add_alt_1_rounded;
        color = AppColors.accent;
        break;
      case 'message':
        icon = Icons.send_rounded;
        color = const Color(0xFF06B6D4);
        break;
      default:
        icon = Icons.notifications_rounded;
        color = AppColors.warningColor;
    }

    final small = size < 30;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: small ? color : color.withOpacity(0.14),
        shape: small ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: small ? null : BorderRadius.circular(AppRadius.md),
      ),
      child: Icon(icon, color: small ? Colors.white : color, size: size * (small ? 0.55 : 0.48)),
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
