import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../constants/app_colors.dart';
import '../l10n/app_l10n.dart';
import '../services/app_data_service.dart';
import '../../features/chat/presentation/pages/chat_page.dart';
import '../../features/home/presentation/pages/profile_view.dart'
    show ProfileAvatar;
import 'ghost_report_dialog.dart';
import 'ui/ghost_ui.dart';

/// Herhangi bir kullanıcının profil kartını alt çekmece (bottom sheet) olarak
/// gösterir: takip etme, doğrudan mesaj gönderme ve bildirme işlemlerini sunar.
class GhostUserQuickSheet extends StatelessWidget {
  final GhostUserModel user;

  const GhostUserQuickSheet({super.key, required this.user});

  static Future<void> show(BuildContext context, GhostUserModel user) {
    return showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 480),
      builder: (_) => GhostUserQuickSheet(user: user),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.instance;
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final liveUser = data.findUserByUid(user.uid) ?? user;
        final isMe = liveUser.uid == data.currentUser.uid;
        final iFollow = data.isFollowing(liveUser.uid);
        final isMutual = data.isMutualFollow(liveUser.uid);
        final postCount =
            data.posts.where((p) => p.authorUid == liveUser.uid).length;

        return Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
            border: Border.all(color: AppColors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Üst kapak + tutamaç
              SizedBox(
                height: 112,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              AppColors.accent.withOpacity(0.38),
                              AppColors.secondaryNeonPurple.withOpacity(0.18),
                              AppColors.surface,
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.topCenter,
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(top: 10),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.35),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 12,
                      right: 12,
                      child: GhostIconButton(
                        icon: Icons.close_rounded,
                        size: 32,
                        color: AppColors.textPrimary,
                        background: AppColors.background.withOpacity(0.55),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ),
                    Positioned(
                      left: 22,
                      bottom: -34,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.border),
                        ),
                        child: ProfileAvatar(
                          imageUrl: liveUser.profileImageUrl,
                          name: liveUser.fullName,
                          size: 72,
                          isOnline: liveUser.isOnline,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 42),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          liveUser.fullName.isNotEmpty
                              ? liveUser.fullName
                              : liveUser.username,
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                        if (liveUser.isVerified)
                          Icon(Icons.verified_rounded,
                              color: AppColors.accent, size: 19),
                        if (liveUser.badge.isNotEmpty)
                          GhostChip(label: liveUser.badge),
                        if (isMutual)
                          GhostChip(
                            label: l10n.tr('Karşılıklı', 'Mutual'),
                            icon: Icons.sync_alt_rounded,
                            color: AppColors.successColor,
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () {
                        Clipboard.setData(
                            ClipboardData(text: '@${liveUser.username}'));
                        showGhostToast(
                          context,
                          l10n.tr('Kullanıcı adı kopyalandı.',
                              'Username copied.'),
                          type: GhostToastType.info,
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '@${liveUser.username}',
                              style: TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 13.5,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(Icons.copy_rounded,
                                size: 13, color: AppColors.textMuted),
                          ],
                        ),
                      ),
                    ),
                    if (liveUser.bio.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        liveUser.bio,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 13.5,
                          height: 1.45,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          vertical: 12, horizontal: 8),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceAlt,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _MiniStat(
                              value: '$postCount',
                              label: l10n.tr('Gönderi', 'Posts'),
                            ),
                          ),
                          Container(
                              width: 1, height: 26, color: AppColors.border),
                          Expanded(
                            child: _MiniStat(
                              value: '${liveUser.followersCount}',
                              label: l10n.tr('Takipçi', 'Followers'),
                            ),
                          ),
                          Container(
                              width: 1, height: 26, color: AppColors.border),
                          Expanded(
                            child: _MiniStat(
                              value: '${liveUser.followingCount}',
                              label: l10n.tr('Takip', 'Following'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!isMe) ...[
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: iFollow
                                ? GhostButton.secondary(
                                    label: l10n.tr('Takiptesin', 'Following'),
                                    icon: Icons.check_rounded,
                                    onPressed: () =>
                                        data.toggleFollow(liveUser.uid),
                                  )
                                : GhostButton(
                                    label: l10n.tr('Takip Et', 'Follow'),
                                    icon: Icons.person_add_alt_1_rounded,
                                    onPressed: () =>
                                        data.toggleFollow(liveUser.uid),
                                  ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: GhostButton.secondary(
                              label: l10n.tr('Mesaj Gönder', 'Message'),
                              icon: Icons.chat_bubble_outline_rounded,
                              onPressed: () {
                                data.addContact(liveUser);
                                Navigator.pop(context);
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => ChatPage(
                                      otherUser: {
                                        'uid': liveUser.uid,
                                        'fullName': liveUser.fullName,
                                        'username': liveUser.username,
                                        'profileImageUrl':
                                            liveUser.profileImageUrl,
                                      },
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          GhostIconButton(
                            icon: Icons.flag_outlined,
                            tooltip: l10n.tr('Bildir', 'Report'),
                            color: AppColors.warningColor,
                            background: AppColors.surfaceAlt,
                            onPressed: () {
                              Navigator.pop(context);
                              GhostReportDialog.show(
                                context,
                                targetId: liveUser.uid,
                                targetType: 'user',
                                targetLabel: '@${liveUser.username}',
                              );
                            },
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MiniStat extends StatelessWidget {
  final String value;
  final String label;
  const _MiniStat({required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(color: AppColors.textMuted, fontSize: 11.5),
        ),
      ],
    );
  }
}
