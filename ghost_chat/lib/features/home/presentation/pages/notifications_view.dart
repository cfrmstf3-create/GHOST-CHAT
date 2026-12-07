import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/widgets/ghost_user_quick_sheet.dart';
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
  String _filter = 'all'; // all | unread | social | system

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppDataService.instance.markAllNotificationsAsRead();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.instance;
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final allNotifications = data.notifications;
        final unreadCount = allNotifications.where((n) => !n.isRead).length;
        final canPop = Navigator.of(context).canPop();

        final notifications = allNotifications.where((n) {
          if (_filter == 'unread') return !n.isRead;
          if (_filter == 'social') {
            return n.type == 'follow' ||
                n.type == 'like' ||
                n.type == 'comment' ||
                n.type == 'message';
          }
          if (_filter == 'system') {
            return n.type != 'follow' &&
                n.type != 'like' &&
                n.type != 'comment' &&
                n.type != 'message';
          }
          return true;
        }).toList();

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
                    if (canPop ||
                        MediaQuery.sizeOf(context).width >= 750)
                      GhostPageHeader(
                        title: l10n.tr('Bildirimler', 'Notifications'),
                        subtitle: unreadCount > 0
                            ? l10n.tr(
                                '$unreadCount okunmamış bildirim',
                                '$unreadCount unread notifications',
                              )
                            : (allNotifications.isEmpty
                                ? null
                                : l10n.tr('Hepsi okundu', 'All caught up')),
                        leading: canPop
                            ? GhostIconButton(
                                icon: Icons.arrow_back_rounded,
                                tooltip: l10n.tr('Geri', 'Back'),
                                onPressed: () =>
                                    Navigator.of(context).maybePop(),
                              )
                            : null,
                        actions: [
                          if (unreadCount > 0)
                            GhostButton.ghost(
                              label: l10n.tr(
                                  'Tümünü okundu say', 'Mark all as read'),
                              icon: Icons.done_all_rounded,
                              compact: true,
                              onPressed: () =>
                                  data.markAllNotificationsAsRead(),
                            ),
                        ],
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                unreadCount > 0
                                    ? l10n.tr(
                                        '$unreadCount okunmamış',
                                        '$unreadCount unread',
                                      )
                                    : l10n.tr('Hepsi okundu', 'All caught up'),
                                style: TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                            if (unreadCount > 0)
                              GhostIconButton(
                                icon: Icons.done_all_rounded,
                                tooltip: l10n.tr(
                                    'Tümünü okundu say', 'Mark all as read'),
                                onPressed: () =>
                                    data.markAllNotificationsAsRead(),
                              ),
                          ],
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _NotifFilterChip(
                              label: l10n.tr('Tümü', 'All'),
                              active: _filter == 'all',
                              onTap: () => setState(() => _filter = 'all'),
                            ),
                            const SizedBox(width: 8),
                            _NotifFilterChip(
                              label: l10n.tr('Etkileşimler', 'Mentions & Social'),
                              active: _filter == 'social',
                              onTap: () => setState(() => _filter = 'social'),
                            ),
                            const SizedBox(width: 8),
                            _NotifFilterChip(
                              label: l10n.tr('Sistem & Güvenlik', 'System'),
                              active: _filter == 'system',
                              onTap: () => setState(() => _filter = 'system'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Divider(height: 1, color: AppColors.border),
                    Expanded(
                      child: notifications.isEmpty
                          ? GhostEmptyState(
                              icon: Icons.notifications_none_rounded,
                              title: l10n.tr(
                                  'Henüz bildirimin yok', 'No notifications yet'),
                              message: l10n.tr(
                                'Biri seni takip ettiğinde, gönderini beğendiğinde veya yorum yaptığında burada göreceksin.',
                                'Follows, likes, and comments will appear here.',
                              ),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(
                                AppSpacing.lg,
                                AppSpacing.lg,
                                AppSpacing.lg,
                                AppSpacing.xxl,
                              ),
                              itemCount: notifications.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: AppSpacing.sm),
                              itemBuilder: (context, index) {
                                final item = notifications[index];
                                return _buildNotificationCard(
                                    context, item, data);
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

  void _handleNotificationTap(
      BuildContext context, GhostNotificationItem item, AppDataService data) {
    data.markNotificationAsRead(item.id);
    final relatedUid = item.relatedUserUid;
    final hasRelatedUser = relatedUid != null && relatedUid.isNotEmpty;
    final relatedUser = hasRelatedUser ? data.findUserByUid(relatedUid) : null;

    if (item.type == 'message' && relatedUser != null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ChatPage(otherUser: {
            'uid': relatedUser.uid,
            'fullName': relatedUser.fullName,
            'username': relatedUser.username,
            'profileImageUrl': relatedUser.profileImageUrl,
          }),
        ),
      );
      return;
    }

    if (item.type == 'follow' && relatedUser != null) {
      GhostUserQuickSheet.show(context, relatedUser);
      return;
    }

    if ((item.type == 'like' || item.type == 'comment') &&
        item.relatedEntityId != null) {
      final postIdx =
          data.posts.indexWhere((p) => p.id == item.relatedEntityId);
      if (postIdx >= 0) {
        final p = data.posts[postIdx];
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('@${p.authorUsername} gönderisi'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.content.isNotEmpty ? p.content : '(Görsel/Video gönderisi)',
                    style: TextStyle(
                        color: AppColors.textPrimary, fontSize: 14, height: 1.45),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '❤️ ${p.likesCount} beğeni · 💬 ${p.commentsCount} yorum',
                    style:
                        TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            actions: [
              GhostButton(
                label: AppL10n.instance.tr('Kapat', 'Close'),
                compact: true,
                onPressed: () => Navigator.pop(ctx),
              ),
            ],
          ),
        );
        return;
      }
    }

    if (relatedUser != null) {
      GhostUserQuickSheet.show(context, relatedUser);
    }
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
            Text('Sil',
                style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
      onDismissed: (_) => data.deleteNotification(item.id),
      child: Material(
        color: item.isRead ? AppColors.surface : AppColors.accentSoft,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(
            color: item.isRead
                ? AppColors.border
                : AppColors.accent.withOpacity(0.35),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          hoverColor: AppColors.surfaceHover.withOpacity(0.4),
          onTap: () => _handleNotificationTap(context, item, data),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg, AppSpacing.md, AppSpacing.sm, AppSpacing.md),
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
                                fontWeight: item.isRead
                                    ? FontWeight.w600
                                    : FontWeight.w700,
                                fontSize: 14,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Text(
                            _formatTimeAgo(item.timestamp),
                            style: TextStyle(
                                color: AppColors.textMuted, fontSize: 11.5),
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
                if (hasRelatedUser &&
                    (isFollowNotif || data.isFollower(relatedUid))) ...[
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

    return GhostButton(
      label: 'Geri Takip',
      compact: true,
      onPressed: () => data.toggleFollow(otherUid),
    );
  }

  Widget _buildLeading(String type, GhostUserModel? user) {
    final typeIcon = _buildTypeIcon(type);
    if (user == null) return typeIcon;
    return SizedBox(
      width: 44,
      height: 44,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ProfileAvatar(
              imageUrl: user.profileImageUrl, name: user.fullName, size: 44),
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
      child: Icon(icon,
          color: small ? Colors.white : color,
          size: size * (small ? 0.55 : 0.48)),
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

class _NotifFilterChip extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _NotifFilterChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? AppColors.accentSoft : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.pill),
        side: BorderSide(color: active ? AppColors.accent : AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          child: Text(
            label,
            style: TextStyle(
              color: active ? AppColors.accent : AppColors.textSecondary,
              fontSize: 12.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
