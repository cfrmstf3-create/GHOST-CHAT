import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:country_flags/country_flags.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/media_service.dart';
import '../../../../core/services/media_security_service.dart';
import '../../../../core/services/custom_status_service.dart';
import '../../../../core/services/market_service.dart';
import '../../../../core/services/payment_service.dart';
import '../../../../core/models/market_item_model.dart';
import '../../../../core/widgets/custom_status_dialog.dart';
import '../../../../core/widgets/ghost_donation_dialog.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../../../../core/widgets/ui/ghost_store_dialog.dart';
import '../../../auth/presentation/pages/login_page.dart';

/// Profil görseli: URL / Base64 / dosya görsellerini [GhostAvatar] ile,
/// emoji avatarları ise yuvarlak bir rozet içinde gösterir.
class ProfileAvatar extends StatelessWidget {
  final String? imageUrl;
  final String name;
  final double size;
  final bool? isOnline;
  final VoidCallback? onTap;

  const ProfileAvatar({
    super.key,
    this.imageUrl,
    required this.name,
    this.size = 40,
    this.isOnline,
    this.onTap,
  });

  /// Görsel kaynağı değil de kısa bir emoji ise `true`.
  static bool isEmojiAvatar(String? source) {
    if (source == null) return false;
    final s = source.trim();
    if (s.isEmpty) return false;
    if (s.startsWith('http') ||
        s.startsWith('data:') ||
        s.contains('/') ||
        s.contains('\\')) {
      return false;
    }
    return s.characters.length <= 3;
  }

  @override
  Widget build(BuildContext context) {
    if (!isEmojiAvatar(imageUrl)) {
      return GhostAvatar(
        imageUrl: imageUrl,
        name: name,
        size: size,
        isOnline: isOnline,
        onTap: onTap,
      );
    }

    Widget avatar = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.surfaceAlt,
        border: Border.all(color: AppColors.border),
      ),
      child: Text(
        imageUrl!.trim(),
        style: TextStyle(fontSize: size * 0.5, height: 1),
      ),
    );

    if (isOnline != null) {
      final dot = (size * 0.28).clamp(8.0, 16.0);
      avatar = Stack(
        clipBehavior: Clip.none,
        children: [
          avatar,
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: dot,
              height: dot,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isOnline!
                    ? AppColors.onlineIndicator
                    : AppColors.offlineIndicator,
                border: Border.all(color: AppColors.background, width: 2),
              ),
            ),
          ),
        ],
      );
    }

    if (onTap != null) {
      avatar = MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(onTap: onTap, child: avatar),
      );
    }
    return avatar;
  }
}

class ProfileView extends StatelessWidget {
  const ProfileView({super.key});

  static const List<String> availableAvatars = [
    '👻',
    '👾',
    '⚡',
    '👑',
    '🕶️',
    '💎',
    '🚀',
    '🛡️',
    '🔥',
    '🤖',
  ];

  static const double _maxContentWidth = 760;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final user = data.currentUser;
        final myPosts =
            data.posts.where((p) => p.authorUid == user.uid).toList();
        final isSupporter = user.badge.contains('SUPPORTER');

        return Scaffold(
          backgroundColor: AppColors.background,
          body: LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 560;
              final hPad = compact ? AppSpacing.lg : AppSpacing.xl;

              return CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Center(
                      child: ConstrainedBox(
                        constraints:
                            const BoxConstraints(maxWidth: _maxContentWidth),
                        child: Padding(
                          padding:
                              EdgeInsets.fromLTRB(hPad, AppSpacing.lg, hPad, 0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildHeaderCard(context, data, user, compact),
                              const SizedBox(height: AppSpacing.lg),
                              _buildStatsCard(user, myPosts.length),
                              const SizedBox(height: AppSpacing.lg),
                              _buildBioCard(context, data, user),
                              const SizedBox(height: AppSpacing.lg),
                              _buildSupporterCard(context, isSupporter),
                              GhostSectionHeader(
                                title: 'Gönderilerim',
                                padding: const EdgeInsets.fromLTRB(
                                    4, AppSpacing.xl, 4, AppSpacing.sm),
                                trailing: Text(
                                  '${myPosts.length} gönderi',
                                  style: TextStyle(
                                      color: AppColors.textMuted, fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (myPosts.isEmpty)
                    SliverToBoxAdapter(
                      child: Center(
                        child: ConstrainedBox(
                          constraints:
                              const BoxConstraints(maxWidth: _maxContentWidth),
                          child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: hPad),
                            child: const GhostCard(
                              child: GhostEmptyState(
                                icon: Icons.edit_note_rounded,
                                title: 'Henüz gönderi paylaşmadın',
                                message:
                                    'Ana Akış sekmesinden düşüncelerini toplulukla paylaşabilirsin.',
                              ),
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final post = myPosts[index];
                          return Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                  maxWidth: _maxContentWidth),
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                    hPad, 0, hPad, AppSpacing.md),
                                child: _buildMyPostCard(context, data, post),
                              ),
                            ),
                          );
                        },
                        childCount: myPosts.length,
                      ),
                    ),
                  const SliverToBoxAdapter(child: SizedBox(height: 48)),
                ],
              );
            },
          ),
        );
      },
    );
  }

  // ------------------------------------------------------------------
  // BÖLÜMLER
  // ------------------------------------------------------------------

  Widget _buildHeaderCard(
    BuildContext context,
    AppDataService data,
    GhostUserModel user,
    bool compact,
  ) {
    const coverHeight = 136.0;
    const avatarSize = 96.0;

    final actions = Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        GhostButton.secondary(
          label: 'Mağaza (Yakında)',
          icon: Icons.lock_outline_rounded,
          compact: true,
          onPressed: () => showGhostStoreComingSoonDialog(context),
        ),
        ListenableBuilder(
          listenable: CustomStatusService.instance,
          builder: (context, _) => GhostButton.secondary(
            label: CustomStatusService.instance.current?.formatted ??
                'Durum Ayarla',
            icon: Icons.mood_rounded,
            compact: true,
            onPressed: () => showCustomStatusDialog(context),
          ),
        ),
        GhostButton.secondary(
          label: 'Hesap Değiştir',
          icon: Icons.switch_account_outlined,
          compact: true,
          onPressed: () => _showAccountSwitchDialog(context, data),
        ),
        GhostButton(
          label: 'Profili Düzenle',
          icon: Icons.edit_outlined,
          compact: true,
          onPressed: () => _showEditProfileDialog(context, data),
        ),
      ],
    );

    // Market'ten kuşanılmış öğeleri al
    final equippedBackground = MarketService.instance.getEquippedItem(
      user.uid,
      MarketItemType.profileBackground,
    );
    final equippedEffect = MarketService.instance.getEquippedItem(
      user.uid,
      MarketItemType.profileEffect,
    );
    final equippedFlag = MarketService.instance.getEquippedItem(
      user.uid,
      MarketItemType.countryFlag,
    );

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Kapak + avatar + eylemler
          SizedBox(
            height: coverHeight + avatarSize / 2 + 4,
            child: Stack(
              children: [
                // Kuşanılmış arka plan veya varsayılan gradient
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: coverHeight,
                  child: equippedBackground != null &&
                          equippedBackground.assetPath.isNotEmpty
                      ? Container(
                          decoration: BoxDecoration(
                            image: DecorationImage(
                              image: AssetImage(equippedBackground.assetPath),
                              fit: BoxFit.cover,
                              onError: (error, stackTrace) {
                                debugPrint('Arka plan yükleme hatası: $error');
                              },
                            ),
                          ),
                        )
                      : Container(
                          decoration: BoxDecoration(
                            color: AppColors.surfaceAlt,
                            gradient: LinearGradient(
                              colors: [
                                AppColors.accent.withOpacity(0.38),
                                AppColors.secondaryNeonPurple.withOpacity(0.18),
                                AppColors.surfaceAlt,
                              ],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                          ),
                          child: Stack(
                            children: [
                              Positioned(
                                right: -30,
                                top: -30,
                                child: Container(
                                  width: 140,
                                  height: 140,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: AppColors.accent.withOpacity(0.14),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
                // Avatar
                Positioned(
                  left: AppSpacing.xl - 4,
                  top: coverHeight - avatarSize / 2,
                  child: _buildEditableAvatar(
                      context, data, user, avatarSize, equippedEffect),
                ),
                if (!compact)
                  Positioned(
                    right: AppSpacing.xl,
                    top: coverHeight + AppSpacing.md,
                    child: actions,
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.xl, AppSpacing.md, AppSpacing.xl, AppSpacing.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      user.fullName.isNotEmpty
                          ? user.fullName
                          : 'İsimsiz Kullanıcı',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 22,
                        letterSpacing: -0.3,
                      ),
                    ),
                    if (user.isVerified)
                      Icon(Icons.verified_rounded,
                          color: AppColors.accent, size: 20),
                    if (user.badge.isNotEmpty) GhostChip(label: user.badge),
                    // Kuşanılmış bayrak
                    if (equippedFlag != null &&
                        equippedFlag.assetPath.isNotEmpty)
                      SizedBox(
                        width: 28,
                        height: 20,
                        child: CountryFlag.fromCountryCode(
                          equippedFlag.assetPath,
                          width: 28,
                          height: 20,
                          shape: const RoundedRectangle(4),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '@${user.username}',
                  style:
                      TextStyle(color: AppColors.textSecondary, fontSize: 14),
                ),
                ListenableBuilder(
                  listenable: CustomStatusService.instance,
                  builder: (context, _) {
                    final mine = user.uid == data.currentUser.uid;
                    final live = CustomStatusService.instance.current;
                    final label = mine
                        ? (live?.formatted ?? user.customStatus)
                        : (user.customStatus.isNotEmpty
                            ? user.customStatus
                            : user.activity);
                    if (label.isEmpty) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              const Color(0xFF7C3AED).withValues(alpha: 0.22),
                              const Color(0xFF22D3EE).withValues(alpha: 0.16),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color:
                                const Color(0xFF22D3EE).withValues(alpha: 0.45),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: Color(0xFF22C55E),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                if (user.email.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    user.email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(color: AppColors.textMuted, fontSize: 12.5),
                  ),
                ],
                if (compact) ...[
                  const SizedBox(height: AppSpacing.lg),
                  actions,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEditableAvatar(
    BuildContext context,
    AppDataService data,
    GhostUserModel user,
    double size,
    MarketItemModel? equippedEffect,
  ) {
    return Tooltip(
      message: 'Profil fotoğrafını değiştir',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => _showAvatarPicker(context, data),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  shape: BoxShape.circle,
                ),
                child: ProfileAvatar(
                  imageUrl: user.profileImageUrl,
                  name: user.fullName,
                  size: size - 8,
                ),
              ),
              // Kuşanılmış efekt
              if (equippedEffect != null && equippedEffect.isAnimated)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Lottie.asset(
                      equippedEffect.assetPath,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) {
                        debugPrint('Efekt yükleme hatası: $error');
                        return const SizedBox.shrink();
                      },
                    ),
                  ),
                ),
              Positioned(
                right: 2,
                bottom: 2,
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.surface, width: 2),
                  ),
                  child: const Icon(Icons.photo_camera_rounded,
                      size: 14, color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatsCard(GhostUserModel user, int postCount) {
    return GhostCard(
      padding: const EdgeInsets.symmetric(
          vertical: AppSpacing.lg, horizontal: AppSpacing.sm),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Expanded(child: _buildStatItem('Gönderi', '$postCount')),
            _buildDivider(),
            Expanded(
                child: _buildStatItem('Takipçi', '${user.followersCount}')),
            _buildDivider(),
            Expanded(child: _buildStatItem('Takip', '${user.followingCount}')),
            _buildDivider(),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: user.isRecentlyActive
                              ? AppColors.onlineIndicator
                              : AppColors.offlineIndicator,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          user.onlineStatusText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text('Durum',
                      style:
                          TextStyle(color: AppColors.textMuted, fontSize: 12)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBioCard(
      BuildContext context, AppDataService data, GhostUserModel user) {
    final hasBio = user.bio.isNotEmpty;
    return GhostCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Hakkımda',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              GhostButton.ghost(
                label: 'Düzenle',
                compact: true,
                onPressed: () => _showEditProfileDialog(context, data),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            hasBio
                ? user.bio
                : 'Henüz bir biyografi eklemedin. "Profili Düzenle" ile kendini kısaca tanıtabilirsin.',
            style: TextStyle(
              color: hasBio ? AppColors.textPrimary : AppColors.textMuted,
              fontSize: 14,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSupporterCard(BuildContext context, bool isSupporter) {
    const gold = Color(0xFFF5B83D);
    final tint = isSupporter ? gold : AppColors.accent;
    return GhostCard(
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: tint.withOpacity(0.14),
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Icon(
              isSupporter
                  ? Icons.workspace_premium_rounded
                  : Icons.favorite_outline_rounded,
              color: tint,
              size: 22,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isSupporter
                      ? 'Ghost Supporter üyesisin'
                      : 'GHOST CHAT\'e destek ol',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isSupporter
                      ? 'Desteğin sayesinde GHOST CHAT bağımsız kalıyor. Teşekkürler!'
                      : 'Kripto veya IBAN ile bağış yap, profiline özel rozet kazan.',
                  style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12.5,
                      height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          isSupporter
              ? GhostButton.secondary(
                  label: 'Detaylar',
                  compact: true,
                  onPressed: () => GhostDonationDialog.show(context),
                )
              : GhostButton(
                  label: PaymentService.isEnabled ? 'Bağış Yap' : 'Yakında',
                  compact: true,
                  icon:
                      PaymentService.isEnabled ? null : Icons.schedule_rounded,
                  onPressed: PaymentService.isEnabled
                      ? () => GhostDonationDialog.show(context)
                      : null,
                ),
        ],
      ),
    );
  }

  Widget _buildMyPostCard(
      BuildContext context, AppDataService data, GhostPostModel post) {
    return GhostCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (post.tag != null && post.tag!.isNotEmpty)
                GhostChip(label: post.tag!)
              else
                Text(
                  _formatDate(post.createdAt),
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
              const Spacer(),
              GhostIconButton(
                icon: Icons.delete_outline_rounded,
                tooltip: 'Gönderiyi sil',
                size: 32,
                onPressed: () async {
                  final ok = await showGhostConfirm(
                    context,
                    title: 'Gönderi silinsin mi?',
                    message: 'Bu işlem geri alınamaz.',
                    confirmLabel: 'Sil',
                    variant: GhostButtonVariant.danger,
                  );
                  if (!ok) return;
                  data.deletePost(post.id);
                  if (context.mounted) {
                    showGhostToast(context, 'Gönderi silindi.',
                        type: GhostToastType.success);
                  }
                },
              ),
            ],
          ),
          if (post.content.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              post.content,
              style: TextStyle(
                  color: AppColors.textPrimary, fontSize: 14.5, height: 1.5),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Icon(Icons.favorite_border_rounded,
                  color: AppColors.textMuted, size: 16),
              const SizedBox(width: 4),
              Text(
                '${post.likesCount} beğeni',
                style:
                    TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
              ),
              const SizedBox(width: AppSpacing.lg),
              Icon(Icons.chat_bubble_outline_rounded,
                  color: AppColors.textMuted, size: 16),
              const SizedBox(width: 4),
              Text(
                '${post.commentsCount} yorum',
                style:
                    TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatItem(String label, String value) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(label, style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
      ],
    );
  }

  Widget _buildDivider() {
    return Container(
        width: 1,
        margin: const EdgeInsets.symmetric(vertical: 4),
        color: AppColors.border);
  }

  String _formatDate(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'Şimdi';
    if (diff.inMinutes < 60) return '${diff.inMinutes} dk önce';
    if (diff.inHours < 24) return '${diff.inHours} sa önce';
    if (diff.inDays < 7) return '${diff.inDays} gün önce';
    return '${dt.day}.${dt.month}.${dt.year}';
  }

  // ------------------------------------------------------------------
  // DİYALOGLAR: PROFİL DÜZENLE, AVATAR SEÇ, HESAP DEĞİŞTİR
  // ------------------------------------------------------------------

  void _showAvatarPicker(BuildContext context, AppDataService data) {
    final customUrlCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) {
        bool uploading = false;
        return StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: const Text('Profil fotoğrafı'),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GhostButton(
                      label: 'Cihazdan fotoğraf seç',
                      icon: Icons.file_upload_outlined,
                      expand: true,
                      loading: uploading,
                      onPressed: () async {
                        final file = await MediaService.pickImage();
                        if (file == null) return;
                        setDialogState(() => uploading = true);

                        // Önce güvenli yükleme dene (backend ClamAV + EXIF temizleme)
                        String? url;
                        try {
                          url = await MediaSecurityService.uploadSecure(file);
                        } on BackendUnavailableException catch (e) {
                          if (ctx.mounted) {
                            showGhostToast(
                              ctx,
                              '❌ Yükleme hatası: $e',
                              type: GhostToastType.error,
                            );
                          }
                          url = null;
                        } catch (e) {
                          // Virüs, rate limit, auth hataları - fallback yapma
                          if (ctx.mounted) {
                            setDialogState(() => uploading = false);
                            showGhostToast(
                              ctx,
                              '❌ Yükleme hatası: $e',
                              type: GhostToastType.error,
                            );
                          }
                          return; // Profil güncellemesini yapma
                        }

                        if (ctx.mounted) {
                          setDialogState(() => uploading = false);
                        }
                        if (url != null) {
                          data.updateProfile(profileImageUrl: url);
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (context.mounted) {
                            showGhostToast(
                                context, 'Profil fotoğrafı güncellendi.',
                                type: GhostToastType.success);
                          }
                        } else if (context.mounted) {
                          showGhostToast(context, 'Fotoğraf yüklenemedi.',
                              type: GhostToastType.error);
                        }
                      },
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    Text(
                      'Hazır avatarlar',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: availableAvatars.map((avatar) {
                        return Material(
                          color: AppColors.surfaceAlt,
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () {
                              data.updateProfile(profileImageUrl: avatar);
                              Navigator.pop(ctx);
                              showGhostToast(context, 'Avatar güncellendi.',
                                  type: GhostToastType.success);
                            },
                            child: SizedBox(
                              width: 52,
                              height: 52,
                              child: Center(
                                child: Text(avatar,
                                    style: const TextStyle(fontSize: 26)),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    GhostTextField(
                      controller: customUrlCtrl,
                      label: 'Veya görsel bağlantısı (URL)',
                      hint: 'https://ornek.com/foto.jpg',
                      prefixIcon: Icons.link_rounded,
                      keyboardType: TextInputType.url,
                    ),
                  ],
                ),
              ),
            ),
            actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            actions: [
              GhostButton.ghost(
                label: 'İptal',
                compact: true,
                onPressed: () => Navigator.pop(ctx),
              ),
              GhostButton(
                label: 'Kaydet',
                compact: true,
                onPressed: () {
                  if (customUrlCtrl.text.trim().isNotEmpty) {
                    data.updateProfile(
                        profileImageUrl: customUrlCtrl.text.trim());
                    Navigator.pop(ctx);
                    showGhostToast(context, 'Profil fotoğrafı güncellendi.',
                        type: GhostToastType.success);
                  }
                },
              ),
            ],
          ),
        );
      },
    );
  }

  void _showEditProfileDialog(BuildContext context, AppDataService data) {
    final nameCtrl = TextEditingController(text: data.currentUser.fullName);
    final bioCtrl = TextEditingController(text: data.currentUser.bio);
    final usernameCtrl = TextEditingController(text: data.currentUser.username);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Profili düzenle'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GhostTextField(
                  controller: nameCtrl,
                  label: 'Ad soyad',
                  prefixIcon: Icons.badge_outlined,
                ),
                const SizedBox(height: AppSpacing.lg),
                GhostTextField(
                  controller: usernameCtrl,
                  label: 'Kullanıcı adı',
                  prefixIcon: Icons.alternate_email_rounded,
                ),
                const SizedBox(height: AppSpacing.lg),
                GhostTextField(
                  controller: bioCtrl,
                  label: 'Biyografi',
                  hint: 'Kendini kısaca tanıt...',
                  maxLines: 4,
                  minLines: 3,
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
            onPressed: () => Navigator.pop(ctx),
          ),
          GhostButton(
            label: 'Kaydet',
            compact: true,
            onPressed: () {
              data.updateProfile(
                fullName: nameCtrl.text.trim(),
                username: usernameCtrl.text.trim(),
                bio: bioCtrl.text.trim(),
              );
              Navigator.pop(ctx);
              showGhostToast(context, 'Profil kaydedildi.',
                  type: GhostToastType.success);
            },
          ),
        ],
      ),
    );
  }

  void _showAccountSwitchDialog(BuildContext context, AppDataService data) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hesap değiştir'),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Kayıtlı hesapların arasında geçiş yapabilir veya başka bir hesapla giriş yapabilirsin.',
                  style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13.5,
                      height: 1.45),
                ),
                const SizedBox(height: AppSpacing.lg),
                if (data.savedAccounts.isEmpty)
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: AppSpacing.md),
                    child: Text(
                      'Başka kayıtlı hesap bulunmuyor.',
                      style:
                          TextStyle(color: AppColors.textMuted, fontSize: 13),
                    ),
                  )
                else
                  ...data.savedAccounts.map((account) {
                    final isCurrent = account.uid == data.currentUser.uid;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                      child: GhostListTile(
                        leading: ProfileAvatar(
                          imageUrl: account.profileImageUrl,
                          name: account.fullName,
                          size: 36,
                        ),
                        title: account.fullName,
                        subtitle: '@${account.username}',
                        selected: isCurrent,
                        trailing: isCurrent
                            ? Icon(Icons.check_circle_rounded,
                                color: AppColors.accent, size: 20)
                            : null,
                        onTap: () {
                          if (!isCurrent) {
                            data.switchAccount(account);
                            Navigator.pop(ctx);
                            showGhostToast(context,
                                '${account.fullName} hesabına geçildi.',
                                type: GhostToastType.success);
                          }
                        },
                      ),
                    );
                  }),
                Divider(color: AppColors.border, height: AppSpacing.xl),
                GhostListTile(
                  icon: Icons.person_add_alt_1_outlined,
                  title: 'Başka bir hesapla giriş yap',
                  subtitle: 'Giriş yap veya yeni hesap oluştur',
                  onTap: () {
                    Navigator.pop(ctx);
                    Navigator.of(context).pushAndRemoveUntil(
                      MaterialPageRoute(
                          builder: (context) => const LoginPage()),
                      (route) => false,
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          GhostButton.ghost(
            label: 'Kapat',
            compact: true,
            onPressed: () => Navigator.pop(ctx),
          ),
        ],
      ),
    );
  }
}
