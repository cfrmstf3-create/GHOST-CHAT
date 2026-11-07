import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/ghost_guard_service.dart';
import '../../../../core/services/media_service.dart';
import '../../../../core/services/media_security_service.dart';
import '../../../../core/widgets/ghost_media_view.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../../../../core/algorithms/trending_algorithm_service.dart';
import '../../../../core/algorithms/spam_detection_service.dart';
import 'profile_view.dart' show ProfileAvatar;
import 'search_view.dart';

class FeedView extends StatefulWidget {
  final VoidCallback onOpenChat;
  const FeedView({super.key, required this.onOpenChat});

  @override
  State<FeedView> createState() => _FeedViewState();
}

class _FeedViewState extends State<FeedView> {
  static const double _maxContentWidth = 640;

  final _postController = TextEditingController();
  File? _selectedImage;
  File? _selectedVideo;
  bool _isUploadingImage = false;
  int _feedFilterIndex = 0; // 0: En yeniler, 1: Popüler

  @override
  void initState() {
    super.initState();
    // "Paylaş" butonunun etkinliği metne bağlı olduğundan yeniden çiz.
    _postController.addListener(_onComposerChanged);
  }

  void _onComposerChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _postController.removeListener(_onComposerChanged);
    _postController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final file = await MediaService.pickImage();
    if (file != null && mounted) {
      setState(() {
        _selectedImage = file;
        _selectedVideo = null;
      });
    }
  }

  void _removeSelectedImage() {
    setState(() => _selectedImage = null);
  }

  Future<void> _pickVideo() async {
    final file = await MediaService.pickVideo();
    if (file != null && mounted) {
      setState(() {
        _selectedVideo = file;
        _selectedImage = null;
      });
    }
  }

  void _removeSelectedVideo() {
    setState(() => _selectedVideo = null);
  }

  Future<void> _submitPost() async {
    final text = _postController.text.trim();
    if (text.isEmpty && _selectedImage == null && _selectedVideo == null)
      return;

    String? uploadedUrl;
    if (_selectedImage != null) {
      setState(() => _isUploadingImage = true);

      // Önce güvenli yükleme dene (backend ClamAV + EXIF temizleme)
      try {
        uploadedUrl = await MediaSecurityService.uploadSecure(_selectedImage!);
      } on BackendUnavailableException catch (e) {
        // Backend kullanılamıyor, doğrudan yükleme yap (fallback)
        debugPrint('⚠️  Güvenli yükleme başarısız, fallback kullanılıyor: $e');
        if (mounted) {
          showGhostToast(
            context,
            '⚠️  Güvenli yükleme kullanılamıyor, doğrudan yükleme yapılıyor',
            type: GhostToastType.warning,
          );
        }
        uploadedUrl = await MediaService.processAndUploadImage(_selectedImage!);
      } catch (e) {
        // Virüs, rate limit, auth hataları - fallback yapma
        if (mounted) {
          setState(() => _isUploadingImage = false);
          showGhostToast(
            context,
            '❌ Yükleme hatası: $e',
            type: GhostToastType.error,
          );
        }
        return; // Post'u gönderme
      }

      if (mounted) setState(() => _isUploadingImage = false);
    }

    String? videoUrl;
    if (_selectedVideo != null) {
      // H-11: Video yerel path'i Firestore'a kaydedilemez, yükleme özelliği yakında
      if (mounted) {
        showGhostToast(context, 'Video yükleme özelliği yakında geliyor 🎬');
      }
      videoUrl = null; // Yerel path'i asla kaydetme
    }

    AppDataService.instance.addPost(
      text,
      mediaUrl: uploadedUrl,
      videoUrl: videoUrl,
    );
    _postController.clear();
    if (!mounted) return;
    setState(() {
      _selectedImage = null;
      _selectedVideo = null;
    });

    showGhostToast(context, 'Gönderin yayınlandı.',
        type: GhostToastType.success, duration: const Duration(seconds: 2));
  }

  void _openSearch() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (routeContext) => SearchView(
          onOpenChat: () {
            Navigator.of(routeContext).pop();
            widget.onOpenChat();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final rawPosts = data.posts;

        // Spam filtresi uygulanacak mı?
        final filteredPosts = data.spamFilterEnabled
            ? rawPosts.where((post) {
                // Spam içerik kontrolü
                if (SpamDetectionService.isSpamContent(post.content)) {
                  return false;
                }

                // Bot hesap kontrolü (yazar bilgisi mevcutsa)
                final author = data.allUsers.firstWhere(
                  (u) => u.uid == post.authorUid,
                  orElse: () => GhostUserModel(
                    uid: post.authorUid,
                    username: post.authorUsername,
                    fullName: post.authorName,
                    email: '',
                  ),
                );
                if (SpamDetectionService.isBotAccount(author)) {
                  return false;
                }

                return true;
              }).toList()
            : rawPosts;

        // Sıralama algoritması uygula
        final posts = _feedFilterIndex == 1
            ? TrendingAlgorithmService.rankPosts(filteredPosts)
            : filteredPosts;
        final currentUser = data.currentUser;

        return Scaffold(
          backgroundColor: AppColors.background,
          body: LayoutBuilder(
            builder: (context, constraints) {
              final hPad =
                  constraints.maxWidth < 480 ? AppSpacing.md : AppSpacing.lg;

              Widget constrained(Widget child) => Center(
                    child: ConstrainedBox(
                      constraints:
                          const BoxConstraints(maxWidth: _maxContentWidth),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: hPad),
                        child: child,
                      ),
                    ),
                  );

              return CustomScrollView(
                slivers: [
                  // Başlık
                  SliverToBoxAdapter(
                    child: constrained(
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                            4, AppSpacing.xl, 0, AppSpacing.lg),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Ana Akış',
                                    style: TextStyle(
                                      color: AppColors.textPrimary,
                                      fontSize: 22,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.3,
                                      height: 1.2,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Topluluktan son paylaşımlar',
                                    style: TextStyle(
                                      color: AppColors.textSecondary,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                      height: 1.3,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            GhostIconButton(
                              icon: Icons.search_rounded,
                              tooltip: 'Keşfet ve ara',
                              onPressed: _openSearch,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Gönderi oluşturma kutusu
                  SliverToBoxAdapter(
                      child: constrained(_buildComposer(currentUser))),

                  // Filtre sekmeleri
                  SliverToBoxAdapter(
                    child: constrained(
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                            0, AppSpacing.lg, 0, AppSpacing.md),
                        child: Row(
                          children: [
                            _FilterTab(
                              label: 'En yeniler',
                              icon: Icons.schedule_rounded,
                              selected: _feedFilterIndex == 0,
                              onTap: () => setState(() => _feedFilterIndex = 0),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            _FilterTab(
                              label: 'Popüler',
                              icon: Icons.trending_up_rounded,
                              selected: _feedFilterIndex == 1,
                              onTap: () => setState(() => _feedFilterIndex = 1),
                            ),
                            const Spacer(),
                            if (posts.isNotEmpty)
                              Text(
                                '${posts.length} gönderi',
                                style: TextStyle(
                                  color: AppColors.textMuted,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  height: 1.3,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Gönderiler veya boş durum
                  if (posts.isEmpty)
                    SliverToBoxAdapter(
                      child: constrained(
                        const GhostCard(
                          child: GhostEmptyState(
                            icon: Icons.forum_outlined,
                            title: 'Henüz gönderi yok',
                            message:
                                'Aklındakileri yukarıdan yazarak ilk gönderiyi sen paylaş.',
                          ),
                        ),
                      ),
                    )
                  else
                    SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final post = posts[index];
                          return constrained(
                            Padding(
                              padding:
                                  const EdgeInsets.only(bottom: AppSpacing.md),
                              child: _buildPostCard(post, data),
                            ),
                          );
                        },
                        childCount: posts.length,
                      ),
                    ),

                  const SliverToBoxAdapter(child: SizedBox(height: 80)),
                ],
              );
            },
          ),
        );
      },
    );
  }

  // ------------------------------------------------------------------
  // GÖNDERİ OLUŞTURMA
  // ------------------------------------------------------------------

  Widget _buildComposer(GhostUserModel currentUser) {
    final canSubmit = !_isUploadingImage &&
        (_postController.text.trim().isNotEmpty ||
            _selectedImage != null ||
            _selectedVideo != null);

    return GhostCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ProfileAvatar(
                imageUrl: currentUser.profileImageUrl,
                name: currentUser.fullName,
                size: 40,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _postController,
                  maxLines: 8,
                  minLines: 2,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w400,
                    height: 1.4,
                  ),
                  cursorColor: AppColors.accent,
                  decoration: InputDecoration(
                    hintText: 'Aklından ne geçiyor?',
                    hintStyle: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 14,
                    ),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
            ],
          ),
          if (_selectedImage != null) ...[
            const SizedBox(height: 12),
            Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  child: Image.file(
                    _selectedImage!,
                    height: 220,
                    width: double.infinity,
                    fit: BoxFit.cover,
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: GhostIconButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Görseli kaldır',
                    size: 32,
                    color: Colors.white,
                    background: Colors.black.withOpacity(0.6),
                    onPressed: _removeSelectedImage,
                  ),
                ),
              ],
            ),
          ],
          if (_selectedVideo != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surfaceAlt,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.accentSoft,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Icon(Icons.videocam_outlined,
                        color: AppColors.accent, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _fileName(_selectedVideo!.path),
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            height: 1.3,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Paylaşıma hazır video',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 13,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  GhostIconButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Videoyu kaldır',
                    size: 32,
                    onPressed: _removeSelectedVideo,
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Divider(height: 1, color: AppColors.border),
          const SizedBox(height: 12),
          Row(
            children: [
              GhostIconButton(
                icon: Icons.image_outlined,
                tooltip: 'Fotoğraf ekle',
                size: 36,
                color: _selectedImage != null ? AppColors.accent : null,
                onPressed: _pickImage,
              ),
              const SizedBox(width: AppSpacing.xs),
              GhostIconButton(
                icon: Icons.videocam_outlined,
                tooltip: 'Video ekle',
                size: 36,
                color: _selectedVideo != null ? AppColors.accent : null,
                onPressed: _pickVideo,
              ),
              const Spacer(),
              GhostButton(
                label: 'Paylaş',
                compact: true,
                loading: _isUploadingImage,
                onPressed: canSubmit ? _submitPost : null,
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------
  // GÖNDERİ KARTI
  // ------------------------------------------------------------------

  Widget _buildPostCard(GhostPostModel post, AppDataService data) {
    final isMyPost = post.authorUid == data.currentUser.uid;
    final isMutual = data.isMutualFollow(post.authorUid);
    final linkScan =
        GhostGuardService.instance.scanTextForMaliciousLinks(post.content);
    final authorUser = data.allUsers.firstWhere(
      (u) => u.uid == post.authorUid || u.username == post.authorUsername,
      orElse: () => isMyPost
          ? data.currentUser
          : GhostUserModel(
              uid: post.authorUid,
              username: post.authorUsername,
              fullName: post.authorName,
              email: ''),
    );
    final avatarSource =
        (post.authorAvatar != null && post.authorAvatar!.isNotEmpty)
            ? post.authorAvatar
            : authorUser.profileImageUrl;

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(
          color: linkScan.isThreat
              ? AppColors.errorColor.withOpacity(0.45)
              : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Yazar başlığı
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 8, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ProfileAvatar(
                    imageUrl: avatarSource, name: post.authorName, size: 42),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              post.authorName,
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.w600,
                                fontSize: 15,
                                height: 1.3,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (authorUser.isVerified) ...[
                            const SizedBox(width: 4),
                            Icon(Icons.verified_rounded,
                                color: AppColors.accent, size: 16),
                          ],
                          if (authorUser.badge.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Flexible(child: _SmallTag(label: authorUser.badge)),
                          ],
                          if (isMutual) ...[
                            const SizedBox(width: 6),
                            const _SmallTag(
                                label: 'Karşılıklı',
                                color: AppColors.successColor),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '@${post.authorUsername} · ${_formatDate(post.createdAt)}',
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 13,
                          fontWeight: FontWeight.w400,
                          height: 1.3,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (isMyPost)
                  PopupMenuButton<String>(
                    tooltip: 'Seçenekler',
                    icon: Icon(Icons.more_horiz_rounded,
                        color: AppColors.textMuted, size: 20),
                    color: AppColors.surfaceAlt,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      side: BorderSide(color: AppColors.border),
                    ),
                    onSelected: (value) async {
                      if (value != 'delete') return;
                      final ok = await showGhostConfirm(
                        context,
                        title: 'Gönderi silinsin mi?',
                        message: 'Bu işlem geri alınamaz.',
                        confirmLabel: 'Sil',
                        variant: GhostButtonVariant.danger,
                      );
                      if (!ok) return;
                      data.deletePost(post.id);
                      if (mounted) showGhostToast(context, 'Gönderi silindi.');
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(Icons.delete_outline_rounded,
                                color: AppColors.errorColor, size: 18),
                            SizedBox(width: 10),
                            Text('Gönderiyi sil',
                                style: TextStyle(color: AppColors.errorColor)),
                          ],
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),

          // Ghost Guard zararlı bağlantı uyarısı
          if (linkScan.isThreat)
            Container(
              margin: const EdgeInsets.fromLTRB(
                  AppSpacing.lg, AppSpacing.md, AppSpacing.lg, 0),
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: AppColors.errorColor.withOpacity(0.1),
                borderRadius: BorderRadius.circular(AppRadius.sm),
                border:
                    Border.all(color: AppColors.errorColor.withOpacity(0.35)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.shield_outlined,
                      color: AppColors.errorColor, size: 18),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'Ghost Guard uyarısı: ${linkScan.reason ?? 'Şüpheli oltalama bağlantısı tespit edildi.'}',
                      style: const TextStyle(
                        color: AppColors.errorColor,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Gönderi metni
          if (post.content.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: SelectableText(
                post.content,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w400,
                  height: 1.4,
                ),
              ),
            ),

          // Gönderi görseli
          if (post.imageUrl != null && post.imageUrl!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 420),
                child: GhostMediaView(
                  imageSource: post.imageUrl!,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
              ),
            ),

          // Gönderi videosu
          if (post.videoUrl != null && post.videoUrl!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg, AppSpacing.md, AppSpacing.lg, 0),
              child: _buildVideoPlayerCard(post.videoUrl!),
            ),

          // Eylem satırı
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.sm, AppSpacing.sm, AppSpacing.sm, AppSpacing.sm),
            child: Row(
              children: [
                _ActionButton(
                  icon: post.isLiked
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  label: post.likesCount > 0 ? '${post.likesCount}' : 'Beğen',
                  tooltip: post.isLiked ? 'Beğeniyi geri al' : 'Beğen',
                  activeColor: const Color(0xFFEF4444),
                  active: post.isLiked,
                  onTap: () => data.toggleLikePost(post.id),
                ),
                _ActionButton(
                  icon: Icons.chat_bubble_outline_rounded,
                  label: post.commentsCount > 0
                      ? '${post.commentsCount}'
                      : 'Yorum',
                  tooltip: 'Yorum yap',
                  onTap: () => _showCommentBottomSheet(post, data),
                ),
                _ActionButton(
                  icon: Icons.repeat_rounded,
                  label: 'Paylaş',
                  tooltip: 'Yeniden paylaş',
                  onTap: () {
                    showGhostToast(
                        context, 'Gönderi akışında yeniden paylaşıldı.',
                        type: GhostToastType.success);
                  },
                ),
                const Spacer(),
                _ActionButton(
                  icon: Icons.send_outlined,
                  label: null,
                  tooltip: 'Mesaj olarak gönder',
                  onTap: widget.onOpenChat,
                ),
              ],
            ),
          ),

          // Yorum önizlemesi
          if (post.comments.isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.md),
              decoration: BoxDecoration(
                color: AppColors.background.withOpacity(0.5),
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ...post.comments.take(2).map((comment) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Icon(Icons.subdirectory_arrow_right_rounded,
                                size: 14, color: AppColors.textMuted),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              comment,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: 13,
                                  height: 1.4),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                  if (post.comments.length > 2)
                    InkWell(
                      onTap: () => _showCommentBottomSheet(post, data),
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text(
                          'Tüm yorumları gör (${post.comments.length})',
                          style: TextStyle(
                            color: AppColors.accent,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------
  // YORUMLAR
  // ------------------------------------------------------------------

  void _showCommentBottomSheet(GhostPostModel post, AppDataService data) {
    final commentCtrl = TextEditingController();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: _maxContentWidth),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            // Güncel gönderiyi al (yorum eklendikçe liste yenilensin)
            final livePost = data.posts
                .firstWhere((p) => p.id == post.id, orElse: () => post);
            final comments = livePost.comments;

            void send() {
              final text = commentCtrl.text.trim();
              if (text.isNotEmpty) {
                data.addCommentToPost(post.id, text);
                commentCtrl.clear();
                setModalState(() {});
                setState(() {});
              }
            }

            return Padding(
              padding:
                  EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
              child: Container(
                constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(ctx).size.height * 0.7),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(AppRadius.xl)),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      margin: const EdgeInsets.only(top: 10, bottom: 4),
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceHover,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(AppSpacing.xl,
                          AppSpacing.sm, AppSpacing.sm, AppSpacing.sm),
                      child: Row(
                        children: [
                          Text(
                            'Yorumlar',
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          if (comments.isNotEmpty)
                            Text(
                              '${comments.length}',
                              style: TextStyle(
                                  color: AppColors.textMuted, fontSize: 14),
                            ),
                          const Spacer(),
                          GhostIconButton(
                            icon: Icons.close_rounded,
                            tooltip: 'Kapat',
                            size: 36,
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: AppColors.border),
                    Flexible(
                      child: comments.isEmpty
                          ? const Padding(
                              padding:
                                  EdgeInsets.symmetric(vertical: AppSpacing.lg),
                              child: GhostEmptyState(
                                icon: Icons.chat_bubble_outline_rounded,
                                title: 'Henüz yorum yok',
                                message: 'İlk yorumu sen yaz.',
                              ),
                            )
                          : ListView.builder(
                              shrinkWrap: true,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.lg,
                                  vertical: AppSpacing.md),
                              itemCount: comments.length,
                              itemBuilder: (ctx, i) {
                                return Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 6),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        width: 30,
                                        height: 30,
                                        decoration: BoxDecoration(
                                          color: AppColors.surfaceAlt,
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(
                                            Icons.person_outline_rounded,
                                            size: 16,
                                            color: AppColors.textMuted),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 9),
                                          decoration: BoxDecoration(
                                            color: AppColors.surfaceAlt,
                                            borderRadius: BorderRadius.circular(
                                                AppRadius.md),
                                          ),
                                          child: Text(
                                            comments[i],
                                            style: TextStyle(
                                              color: AppColors.textPrimary,
                                              fontSize: 13.5,
                                              height: 1.4,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                    Container(
                      padding: EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        AppSpacing.md,
                        AppSpacing.sm,
                        AppSpacing.md + MediaQuery.of(ctx).padding.bottom,
                      ),
                      decoration: BoxDecoration(
                        border:
                            Border(top: BorderSide(color: AppColors.border)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: GhostTextField(
                              controller: commentCtrl,
                              hint: 'Bir yorum yaz...',
                              textInputAction: TextInputAction.send,
                              onSubmitted: (_) => send(),
                              autofocus: true,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          GhostIconButton(
                            icon: Icons.send_rounded,
                            tooltip: 'Gönder',
                            color: AppColors.accent,
                            onPressed: send,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _formatDate(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) {
      return 'şimdi';
    } else if (diff.inMinutes < 60) {
      return '${diff.inMinutes} dk';
    } else if (diff.inHours < 24) {
      return '${diff.inHours} sa';
    } else if (diff.inDays < 7) {
      return '${diff.inDays} g';
    } else {
      return '${dt.day}.${dt.month}.${dt.year}';
    }
  }

  String _fileName(String path) => path.split(RegExp(r'[\\/]')).last;

  Widget _buildVideoPlayerCard(String videoUrl) {
    return Container(
      height: 200,
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Stack(
        children: [
          Center(
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black.withOpacity(0.45),
                border: Border.all(color: Colors.white24),
              ),
              child: const Icon(Icons.play_arrow_rounded,
                  color: Colors.white, size: 32),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.surface.withOpacity(0.85),
                borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(AppRadius.md - 1)),
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: Row(
                children: [
                  Icon(Icons.videocam_outlined,
                      color: AppColors.textSecondary, size: 16),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      _fileName(videoUrl),
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ======================================================================
// YARDIMCI BİLEŞENLER
// ======================================================================

class _FilterTab extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _FilterTab({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.textPrimary : AppColors.textSecondary;
    return Material(
      color: selected ? AppColors.surfaceAlt : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.pill),
        side:
            BorderSide(color: selected ? AppColors.border : Colors.transparent),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: selected ? AppColors.accent : fg),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String? label;
  final String tooltip;
  final VoidCallback? onTap;
  final bool active;
  final Color? activeColor;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.active = false,
    this.activeColor,
  });

  @override
  Widget build(BuildContext context) {
    final color =
        active ? (activeColor ?? AppColors.accent) : AppColors.textSecondary;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          hoverColor: AppColors.surfaceHover.withOpacity(0.5),
          child: Padding(
            padding: EdgeInsets.symmetric(
                horizontal: label == null ? 10 : 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 18, color: color),
                if (label != null) ...[
                  const SizedBox(width: 6),
                  Text(
                    label!,
                    style: TextStyle(
                      color: color,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SmallTag extends StatelessWidget {
  final String label;
  final Color? color;
  const _SmallTag({required this.label, this.color});

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.accent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: c.withOpacity(0.12),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            color: c, fontSize: 10.5, fontWeight: FontWeight.w600, height: 1.2),
      ),
    );
  }
}
