import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/services/ai_moderation_service.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/security/explicit_content_guard.dart';
import '../../../../core/security/input_sanitizer.dart';
import '../../../../core/services/ghost_guard_service.dart';
import '../../../../core/services/media_service.dart';
import '../../../../core/services/media_security_service.dart';
import '../../../../core/widgets/ghost_media_view.dart';
import '../../../../core/widgets/ghost_report_dialog.dart';
import '../../../../core/widgets/ghost_user_quick_sheet.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../../../../core/algorithms/trending_algorithm_service.dart';
import '../../../../core/algorithms/spam_detection_service.dart';
import '../../../admin/presentation/pages/admin_panel_view.dart';
import 'profile_view.dart' show ProfileAvatar;
import 'search_view.dart';
import '../widgets/story_rail.dart';

class FeedView extends StatefulWidget {
  final VoidCallback onOpenChat;
  final VoidCallback? onOpenServer;
  const FeedView({super.key, required this.onOpenChat, this.onOpenServer});

  @override
  State<FeedView> createState() => _FeedViewState();
}

class _FeedViewState extends State<FeedView> {
  static const double _maxContentWidth = 660;

  final _postController = TextEditingController();
  final _feedScroll = ScrollController();
  double _feedOffset = 0;
  File? _selectedImage;
  File? _selectedVideo;
  bool _isSubmittingPost = false;
  int _feedFilterIndex = 0; // 0: En yeniler, 1: Popüler
  String _selectedTopicTag = ''; // '' = Tümü
  String _composerTag = '#genel';
  bool _isAdminUser = false;

  static const List<String> _feedTopics = [
    '#genel',
    '#sohbet',
    '#yazilim',
    '#siber',
    '#oyun',
    '#duyuru',
  ];

  @override
  void initState() {
    super.initState();
    _postController.addListener(_onComposerChanged);
    _feedScroll.addListener(() {
      if (_feedScroll.hasClients) _feedOffset = _feedScroll.offset;
    });
    AppDataService.instance.addListener(_holdFeedScroll);
    AdminPanelView.isCurrentUserAdmin().then((v) {
      if (mounted && v != _isAdminUser) {
        setState(() => _isAdminUser = v);
      }
    });
  }

  void _onComposerChanged() {
    if (mounted) setState(() {});
  }

  void _holdFeedScroll() {
    final keep = _feedOffset;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_feedScroll.hasClients || keep < 24) return;
      if (_feedScroll.offset < 8) {
        final max = _feedScroll.position.maxScrollExtent;
        _feedScroll.jumpTo(keep.clamp(0, max));
      }
    });
  }

  @override
  void dispose() {
    AppDataService.instance.removeListener(_holdFeedScroll);
    _postController.removeListener(_onComposerChanged);
    _postController.dispose();
    _feedScroll.dispose();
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
    if (mounted) setState(() => _selectedImage = null);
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
    if (mounted) setState(() => _selectedVideo = null);
  }

  Future<void> _submitPost() async {
    if (_isSubmittingPost) return;

    final text = _postController.text.trim();
    if (text.isEmpty && _selectedImage == null && _selectedVideo == null) {
      return;
    }

    final selectedImage = _selectedImage;
    final selectedVideo = _selectedVideo;
    setState(() => _isSubmittingPost = true);
    var posted = false;

    try {
      String? uploadedUrl;
      if (selectedImage != null) {
        try {
          uploadedUrl = await MediaSecurityService.uploadSecure(selectedImage);
        } on BackendUnavailableException {
          uploadedUrl = null;
        }
        if (uploadedUrl == null) {
          throw StateError('Image upload failed');
        }
      }

      String? videoUrl;
      if (selectedVideo != null) {
        videoUrl = await MediaService.processAndUploadVideo(selectedVideo);
        if (videoUrl == null && mounted) {
          showGhostToast(
            context,
            AppL10n.instance.tr(
              'Video yüklenemedi. Kısa bir klip deneyebilir veya metin olarak paylaşabilirsin.',
              'Video upload failed. Try a shorter clip or share as text.',
            ),
            type: GhostToastType.warning,
          );
        }
        if (videoUrl == null && text.isEmpty && uploadedUrl == null) {
          return;
        }
      }

      if (AppDataService.instance.aiModerationEnabled && text.isNotEmpty) {
        final verdict = AiModerationService.instance.analyzeContent(text);
        if (verdict.shouldBlock) {
          if (mounted) {
            showGhostToast(
              context,
              '🛡️ Yapay Zeka Moderasyonu: ${verdict.reasons.isNotEmpty ? verdict.reasons.first : 'Gönderi güvenlik politikasına aykırı bulundu.'}',
              type: GhostToastType.error,
            );
          }
          return;
        }
      }

      AppDataService.instance.addPost(
        text,
        tag: _composerTag,
        mediaUrl: uploadedUrl,
        videoUrl: videoUrl,
      );
      posted = true;
    } on ExplicitContentException catch (e) {
      if (mounted) {
        showGhostToast(context, e.message, type: GhostToastType.error);
      }
    } catch (e) {
      if (mounted) {
        showGhostToast(
          context,
          AppL10n.instance.tr(
            'Gönderi paylaşılırken bir hata oluştu.',
            'Something went wrong while posting.',
          ),
          type: GhostToastType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmittingPost = false);
    }

    if (!posted || !mounted) return;
    _postController.clear();
    setState(() {
      _selectedImage = null;
      _selectedVideo = null;
    });
    showGhostToast(
      context,
      AppL10n.instance.tr('Gönderin yayınlandı.', 'Your post is live.'),
      type: GhostToastType.success,
      duration: const Duration(seconds: 2),
    );
  }

  void _openSearch() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (routeContext) => SearchView(
          onOpenChat: () {
            Navigator.of(routeContext).pop();
            widget.onOpenChat();
          },
          onOpenServer: widget.onOpenServer == null
              ? null
              : () {
                  Navigator.of(routeContext).pop();
                  widget.onOpenServer!();
                },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.instance;
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final rawPosts = data.posts;
        final announcements = data.activeAnnouncements;
        final onlineCount =
            data.allUsers.where((u) => u.isRecentlyActive).length +
                (data.currentUser.isOnline ? 1 : 0);

        final spamFiltered =
            (data.spamFilterEnabled || data.aiModerationEnabled)
                ? rawPosts.where((post) {
                    if (data.aiModerationEnabled) {
                      final verdict =
                          AiModerationService.instance.analyzeContent(
                        post.content,
                        targetId: post.authorUid,
                      );
                      if (verdict.shouldBlock) return false;
                    }
                    if (data.spamFilterEnabled) {
                      if (SpamDetectionService.isSpamContent(post.content)) {
                        return false;
                      }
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
                    }
                    return true;
                  }).toList()
                : rawPosts;

        final topicFiltered = _selectedTopicTag.isEmpty
            ? spamFiltered
            : spamFiltered.where((p) {
                final tagMatch = (p.tag ?? '').toLowerCase() ==
                    _selectedTopicTag.toLowerCase();
                final contentMatch = p.content
                    .toLowerCase()
                    .contains(_selectedTopicTag.toLowerCase());
                return tagMatch || contentMatch;
              }).toList();

        final posts = _feedFilterIndex == 1
            ? TrendingAlgorithmService.rankPosts(topicFiltered)
            : topicFiltered;
        final currentUser = data.currentUser;

        return Scaffold(
          backgroundColor: AppColors.background,
          body: LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 750;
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
                controller: _feedScroll,
                primary: false,
                slivers: [
                  // Üst Başlık & Hızlı Arama Çubuğu
                  SliverToBoxAdapter(
                    child: constrained(
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                            2, narrow ? 12 : AppSpacing.xl, 2, AppSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          if (!narrow) ...[
                                            Text(
                                              l10n.tr('Ana Akış', 'Home Feed'),
                                              style: TextStyle(
                                                color: AppColors.textPrimary,
                                                fontSize: 23,
                                                fontWeight: FontWeight.w800,
                                                letterSpacing: -0.4,
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                          ],
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 9, vertical: 3.5),
                                            decoration: BoxDecoration(
                                              color: AppColors.successColor
                                                  .withOpacity(0.12),
                                              borderRadius:
                                                  BorderRadius.circular(
                                                      AppRadius.pill),
                                              border: Border.all(
                                                color: AppColors.successColor
                                                    .withOpacity(0.28),
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Container(
                                                  width: 7,
                                                  height: 7,
                                                  decoration:
                                                      const BoxDecoration(
                                                    color:
                                                        AppColors.successColor,
                                                    shape: BoxShape.circle,
                                                  ),
                                                ),
                                                const SizedBox(width: 5),
                                                Text(
                                                  l10n.tr(
                                                    '$onlineCount çevrimiçi',
                                                    '$onlineCount online',
                                                  ),
                                                  style: const TextStyle(
                                                    color:
                                                        AppColors.successColor,
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (!narrow) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          l10n.tr(
                                            'Topluluktan gerçek zamanlı güvenli paylaşımlar',
                                            'Real-time encrypted community stream',
                                          ),
                                          style: TextStyle(
                                            color: AppColors.textSecondary,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                GhostIconButton(
                                  icon: Icons.sync_rounded,
                                  tooltip: l10n.tr('Akışı yenile', 'Refresh'),
                                  background: AppColors.surface,
                                  onPressed: () => data.syncNow(),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            // Tıklanabilir hızlı keşfet çubuğu
                            Material(
                              color: AppColors.surface,
                              shape: RoundedRectangleBorder(
                                borderRadius:
                                    BorderRadius.circular(AppRadius.md),
                                side: BorderSide(color: AppColors.border),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: _openSearch,
                                hoverColor:
                                    AppColors.surfaceHover.withOpacity(0.35),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 11),
                                  child: Row(
                                    children: [
                                      Icon(Icons.search_rounded,
                                          size: 19, color: AppColors.accent),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          l10n.tr(
                                            'Gönderi, #etiket veya @kullanıcı ara...',
                                            'Search posts, #hashtags or @users...',
                                          ),
                                          style: TextStyle(
                                            color: AppColors.textMuted,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: AppColors.surfaceAlt,
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          border: Border.all(
                                              color: AppColors.border),
                                        ),
                                        child: Text(
                                          l10n.tr('Keşfet', 'Explore'),
                                          style: TextStyle(
                                            color: AppColors.textSecondary,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Küresel Sistem Duyuruları (Admin Konsolu üzerinden canlı)
                  if (announcements.isNotEmpty)
                    SliverToBoxAdapter(
                      child: constrained(
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.md),
                          child: Column(
                            children: [
                              for (final ann in announcements.take(2))
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: _AnnouncementBannerCard(
                                    announcement: ann,
                                    onDismiss: () =>
                                        data.dismissAnnouncement(ann.id),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // 24 saatlik hikayeler
                  SliverToBoxAdapter(
                    child: constrained(
                      const Padding(
                        padding: EdgeInsets.only(bottom: AppSpacing.md),
                        child: StoryRail(),
                      ),
                    ),
                  ),

                  // Gönderi Oluşturucu
                  SliverToBoxAdapter(
                    child: constrained(_buildComposer(currentUser)),
                  ),

                  // Konu Etiketleri + Sıralama Sekmeleri
                  SliverToBoxAdapter(
                    child: constrained(
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                            0, AppSpacing.lg, 0, AppSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  _TopicPill(
                                    label: l10n.tr('Tümü', 'All'),
                                    selected: _selectedTopicTag.isEmpty,
                                    onTap: () =>
                                        setState(() => _selectedTopicTag = ''),
                                  ),
                                  for (final t in _feedTopics) ...[
                                    const SizedBox(width: 6),
                                    _TopicPill(
                                      label: t,
                                      selected: _selectedTopicTag == t,
                                      onTap: () => setState(() =>
                                          _selectedTopicTag =
                                              _selectedTopicTag == t ? '' : t),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                _FilterTab(
                                  label: l10n.tr('En yeniler', 'Latest'),
                                  icon: Icons.schedule_rounded,
                                  selected: _feedFilterIndex == 0,
                                  onTap: () =>
                                      setState(() => _feedFilterIndex = 0),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                _FilterTab(
                                  label: l10n.tr('Popüler', 'Trending'),
                                  icon: Icons.local_fire_department_outlined,
                                  selected: _feedFilterIndex == 1,
                                  onTap: () =>
                                      setState(() => _feedFilterIndex = 1),
                                ),
                                const Spacer(),
                                if (posts.isNotEmpty)
                                  Text(
                                    l10n.tr('${posts.length} gönderi',
                                        '${posts.length} posts'),
                                    style: TextStyle(
                                      color: AppColors.textMuted,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Gönderiler veya Boş Durum
                  if (posts.isEmpty)
                    SliverToBoxAdapter(
                      child: constrained(
                        GhostCard(
                          child: GhostEmptyState(
                            icon: Icons.forum_outlined,
                            title: _selectedTopicTag.isNotEmpty
                                ? l10n.tr(
                                    '$_selectedTopicTag etiketinde gönderi yok',
                                    'No posts in $_selectedTopicTag',
                                  )
                                : l10n.tr('Henüz gönderi yok', 'No posts yet'),
                            message: l10n.tr(
                              'Yukarıdaki kutudan ilk paylaşımı yaparak sohbeti başlatabilirsin.',
                              'Share your thoughts above to start the conversation.',
                            ),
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
  // GÖNDERİ OLUŞTURMA KUTUSU
  // ------------------------------------------------------------------

  Widget _buildComposer(GhostUserModel currentUser) {
    final l10n = AppL10n.instance;
    final charCount = _postController.text.length;
    final canSubmit = !_isSubmittingPost &&
        (_postController.text.trim().isNotEmpty ||
            _selectedImage != null ||
            _selectedVideo != null);

    return GhostCard(
      padding: const EdgeInsets.all(16),
      borderColor: _postController.text.isNotEmpty
          ? AppColors.accent.withOpacity(0.45)
          : AppColors.border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ProfileAvatar(
                imageUrl: currentUser.profileImageUrl,
                name: currentUser.fullName,
                size: 42,
                isOnline: currentUser.isOnline,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _postController,
                  enabled: !_isSubmittingPost,
                  maxLines: 8,
                  minLines: 2,
                  maxLength: 500,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 14.5,
                    height: 1.45,
                  ),
                  cursorColor: AppColors.accent,
                  decoration: InputDecoration(
                    hintText: l10n.tr(
                      'Toplulukla ne paylaşmak istersin?',
                      'What would you like to share?',
                    ),
                    hintStyle: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 14.5,
                    ),
                    counterText: '',
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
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
                    tooltip: l10n.tr('Görseli kaldır', 'Remove image'),
                    size: 32,
                    color: Colors.white,
                    background: Colors.black.withOpacity(0.65),
                    onPressed: _isSubmittingPost ? null : _removeSelectedImage,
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
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          l10n.tr('Paylaşıma hazır video', 'Video ready'),
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  GhostIconButton(
                    icon: Icons.close_rounded,
                    tooltip: l10n.tr('Videoyu kaldır', 'Remove video'),
                    size: 32,
                    onPressed: _isSubmittingPost ? null : _removeSelectedVideo,
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Divider(height: 1, color: AppColors.border),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GhostIconButton(
                    icon: Icons.image_outlined,
                    tooltip: l10n.tr('Fotoğraf ekle', 'Add photo'),
                    size: 36,
                    color: _selectedImage != null ? AppColors.accent : null,
                    background:
                        _selectedImage != null ? AppColors.accentSoft : null,
                    onPressed: _isSubmittingPost ? null : _pickImage,
                  ),
                  const SizedBox(width: 4),
                  GhostIconButton(
                    icon: Icons.videocam_outlined,
                    tooltip: l10n.tr('Video ekle', 'Add video'),
                    size: 36,
                    color: _selectedVideo != null ? AppColors.accent : null,
                    background:
                        _selectedVideo != null ? AppColors.accentSoft : null,
                    onPressed: _isSubmittingPost ? null : _pickVideo,
                  ),
                  const SizedBox(width: 8),
                  PopupMenuButton<String>(
                    tooltip: l10n.tr('Konu etiketi seç', 'Choose topic'),
                    enabled: !_isSubmittingPost,
                    onSelected: (v) => setState(() => _composerTag = v),
                    itemBuilder: (_) => [
                      for (final t in _feedTopics)
                        PopupMenuItem(value: t, child: Text(t)),
                    ],
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceAlt,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.tag_rounded,
                              size: 14, color: AppColors.accent),
                          const SizedBox(width: 4),
                          Text(
                            _composerTag.replaceFirst('#', ''),
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(Icons.expand_more_rounded,
                              size: 15, color: AppColors.textMuted),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (charCount > 0) ...[
                    Text(
                      '$charCount/500',
                      style: TextStyle(
                        color: charCount > 450
                            ? AppColors.warningColor
                            : AppColors.textMuted,
                        fontSize: 11.5,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  GhostButton(
                    label: l10n.tr('Paylaş', 'Post'),
                    icon: Icons.send_rounded,
                    compact: true,
                    loading: _isSubmittingPost,
                    onPressed: canSubmit ? _submitPost : null,
                  ),
                ],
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
    final l10n = AppL10n.instance;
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
              email: '',
            ),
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
          // Yazar Başlığı
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 15, 8, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ProfileAvatar(
                  imageUrl: avatarSource,
                  name: post.authorName,
                  size: 42,
                  isOnline: authorUser.isRecentlyActive ? true : null,
                  onTap: () => GhostUserQuickSheet.show(context, authorUser),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: GestureDetector(
                    onTap: () => GhostUserQuickSheet.show(context, authorUser),
                    behavior: HitTestBehavior.opaque,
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
                                  fontWeight: FontWeight.w700,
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
                              Flexible(
                                  child: _SmallTag(label: authorUser.badge)),
                            ],
                            if (isMutual && !isMyPost) ...[
                              const SizedBox(width: 6),
                              _SmallTag(
                                label: l10n.tr('Karşılıklı', 'Mutual'),
                                color: AppColors.successColor,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                '@${post.authorUsername} · ${_formatDate(post.createdAt)}',
                                style: TextStyle(
                                  color: AppColors.textMuted,
                                  fontSize: 12.5,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (post.tag != null && post.tag!.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: () => setState(
                                    () => _selectedTopicTag = post.tag!),
                                child: Text(
                                  post.tag!,
                                  style: TextStyle(
                                    color: AppColors.accent,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: l10n.tr('Seçenekler', 'Options'),
                  icon: Icon(Icons.more_horiz_rounded,
                      color: AppColors.textMuted, size: 20),
                  color: AppColors.surfaceAlt,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    side: BorderSide(color: AppColors.border),
                  ),
                  onSelected: (value) async {
                    if (value == 'copy') {
                      Clipboard.setData(ClipboardData(text: post.content));
                      showGhostToast(context,
                          l10n.tr('Gönderi metni kopyalandı.', 'Copied.'));
                    } else if (value == 'delete') {
                      final ok = await showGhostConfirm(
                        context,
                        title: l10n.tr('Gönderi silinsin mi?', 'Delete post?'),
                        message: l10n.tr(
                            'Bu işlem geri alınamaz.', 'Cannot be undone.'),
                        confirmLabel: l10n.tr('Sil', 'Delete'),
                        variant: GhostButtonVariant.danger,
                      );
                      if (!ok) return;
                      data.deletePost(post.id);
                      if (mounted) {
                        showGhostToast(
                            context, l10n.tr('Gönderi silindi.', 'Deleted.'));
                      }
                    } else if (value == 'admin_delete') {
                      final ok = await showGhostConfirm(
                        context,
                        title: 'Yönetici: Gönderi kaldırılsın mı?',
                        message:
                            '@${post.authorUsername} gönderisi moderasyon kapsamında silinecek.',
                        confirmLabel: 'Kaldır',
                        destructive: true,
                      );
                      if (!ok) return;
                      data.adminDeletePost(post.id);
                      if (mounted) {
                        showGhostToast(
                            context, 'Gönderi yönetici tarafından kaldırıldı.',
                            type: GhostToastType.warning);
                      }
                    } else if (value == 'report_post') {
                      await GhostReportDialog.show(
                        context,
                        targetId: post.id,
                        targetType: 'post',
                        targetLabel: '@${post.authorUsername} gönderisi',
                      );
                    } else if (value == 'report_user') {
                      await GhostReportDialog.show(
                        context,
                        targetId: post.authorUid,
                        targetType: 'user',
                        targetLabel: '@${post.authorUsername}',
                      );
                    }
                  },
                  itemBuilder: (_) => [
                    if (post.content.isNotEmpty)
                      PopupMenuItem(
                        value: 'copy',
                        child: Row(
                          children: [
                            Icon(Icons.copy_rounded,
                                color: AppColors.textSecondary, size: 17),
                            const SizedBox(width: 10),
                            Text(l10n.tr('Metni kopyala', 'Copy text'),
                                style: TextStyle(color: AppColors.textPrimary)),
                          ],
                        ),
                      ),
                    if (isMyPost)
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
                      )
                    else ...[
                      PopupMenuItem(
                        value: 'report_post',
                        child: Row(
                          children: [
                            const Icon(Icons.flag_outlined,
                                color: AppColors.warningColor, size: 18),
                            const SizedBox(width: 10),
                            Text(l10n.tr('Gönderiyi bildir', 'Report post'),
                                style: TextStyle(color: AppColors.textPrimary)),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'report_user',
                        child: Row(
                          children: [
                            const Icon(Icons.person_off_outlined,
                                color: AppColors.errorColor, size: 18),
                            const SizedBox(width: 10),
                            Text(l10n.tr('Kullanıcıyı bildir', 'Report user'),
                                style: TextStyle(color: AppColors.textPrimary)),
                          ],
                        ),
                      ),
                    ],
                    if (_isAdminUser && !isMyPost)
                      const PopupMenuItem(
                        value: 'admin_delete',
                        child: Row(
                          children: [
                            Icon(Icons.admin_panel_settings_rounded,
                                color: AppColors.errorColor, size: 18),
                            SizedBox(width: 10),
                            Text('Yönetici: Gönderiyi Kaldır',
                                style: TextStyle(
                                    color: AppColors.errorColor,
                                    fontWeight: FontWeight.w600)),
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

          // Gönderi Metni (#etiket ve @mention vurgulu)
          if (post.content.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: _buildFormattedContent(post.content),
            ),

          // Gönderi Görseli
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

          // Gönderi Videosu
          if (post.videoUrl != null && post.videoUrl!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg, AppSpacing.md, AppSpacing.lg, 0),
              child: _buildVideoPlayerCard(post.videoUrl!),
            ),

          // Eylem Satırı
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
            child: Row(
              children: [
                _ActionButton(
                  icon: post.isLiked
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  label: post.likesCount > 0
                      ? '${post.likesCount}'
                      : l10n.tr('Beğen', 'Like'),
                  tooltip: post.isLiked
                      ? l10n.tr('Beğeniyi geri al', 'Unlike')
                      : l10n.tr('Beğen', 'Like'),
                  activeColor: const Color(0xFFEF4444),
                  active: post.isLiked,
                  onTap: () => data.toggleLikePost(post.id),
                ),
                const SizedBox(width: 4),
                _ActionButton(
                  icon: Icons.chat_bubble_outline_rounded,
                  label: post.commentsCount > 0
                      ? '${post.commentsCount}'
                      : l10n.tr('Yorum', 'Reply'),
                  tooltip: l10n.tr('Yorum yap', 'Comment'),
                  onTap: () => _showCommentBottomSheet(post, data),
                ),
                const SizedBox(width: 4),
                _ActionButton(
                  icon: Icons.repeat_rounded,
                  label: l10n.tr('Paylaş', 'Repost'),
                  tooltip: l10n.tr('Yeniden paylaş', 'Repost'),
                  onTap: () {
                    showGhostToast(
                      context,
                      l10n.tr('Gönderi akışında yeniden paylaşıldı.',
                          'Reposted to your stream.'),
                      type: GhostToastType.success,
                    );
                  },
                ),
                const Spacer(),
                _ActionButton(
                  icon: Icons.send_outlined,
                  label: null,
                  tooltip: l10n.tr('Mesaj olarak gönder', 'Direct message'),
                  onTap: widget.onOpenChat,
                ),
              ],
            ),
          ),

          // Yorum Önizlemesi
          if (post.comments.isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg, 10, AppSpacing.lg, 12),
              decoration: BoxDecoration(
                color: AppColors.background.withOpacity(0.45),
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
                          Container(
                            width: 6,
                            height: 6,
                            margin: const EdgeInsets.only(top: 7),
                            decoration: BoxDecoration(
                              color: AppColors.accent.withOpacity(0.75),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              comment,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 13,
                                height: 1.4,
                              ),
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
                          l10n.tr(
                            'Tüm yorumları gör (${post.comments.length})',
                            'View all comments (${post.comments.length})',
                          ),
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

  Widget _buildFormattedContent(String content) {
    final words = content.split(' ');
    final spans = <TextSpan>[];
    for (var i = 0; i < words.length; i++) {
      final w = words[i];
      final isHighlight = w.startsWith('#') || w.startsWith('@');
      spans.add(
        TextSpan(
          text: i < words.length - 1 ? '$w ' : w,
          style: TextStyle(
            color: isHighlight ? AppColors.accent : AppColors.textPrimary,
            fontWeight: isHighlight ? FontWeight.w600 : FontWeight.w400,
            fontSize: 14.5,
            height: 1.48,
          ),
        ),
      );
    }
    return SelectableText.rich(TextSpan(children: spans));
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
            final livePost = data.posts
                .firstWhere((p) => p.id == post.id, orElse: () => post);
            final comments = livePost.comments;

            void send() {
              final text = commentCtrl.text.trim();
              if (GhostGuardService.instance
                  .isPotentiallySensitiveContent(text, null)) {
                showGhostToast(
                  context,
                  const ExplicitContentException().message,
                  type: GhostToastType.error,
                );
                return;
              }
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
                    maxHeight: MediaQuery.of(ctx).size.height * 0.72),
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
                            GhostChip(label: '${comments.length}'),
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
                                final raw = comments[i];
                                final colon = raw.indexOf(':');
                                final authorLabel = colon > 0
                                    ? raw.substring(0, colon)
                                    : 'hayalet';
                                return Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 6),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      GhostAvatar(
                                        name: authorLabel,
                                        size: 30,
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
                                            border: Border.all(
                                                color: AppColors.border),
                                          ),
                                          child: Text(
                                            raw,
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
                            background: AppColors.accentSoft,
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

  Future<void> _openVideoSource(String videoUrl) async {
    try {
      final Uri uri;
      if (videoUrl.startsWith('http://') || videoUrl.startsWith('https://')) {
        final safe = InputSanitizer.safeLink(videoUrl);
        if (safe == null) {
          if (mounted) {
            showGhostToast(
              context,
              AppL10n.instance.tr(
                'Güvenlik: bu video bağlantısı engellendi.',
                'Security: this video link was blocked.',
              ),
              type: GhostToastType.error,
            );
          }
          return;
        }
        uri = safe;
      } else if (videoUrl.startsWith('/') || videoUrl.startsWith('file:')) {
        uri = Uri.file(videoUrl.replaceFirst('file://', ''));
      } else {
        return;
      }
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else if (mounted) {
        showGhostToast(
          context,
          AppL10n.instance.tr(
            'Video oynatıcı açılamadı: ${_fileName(videoUrl)}',
            'Could not open video player: ${_fileName(videoUrl)}',
          ),
          type: GhostToastType.warning,
        );
      }
    } catch (e) {
      if (mounted) {
        showGhostToast(context, 'Video açılamadı: $e',
            type: GhostToastType.error);
      }
    }
  }

  Widget _buildVideoPlayerCard(String videoUrl) {
    return Material(
      color: AppColors.surfaceAlt,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: () => _openVideoSource(videoUrl),
        child: Container(
          height: 200,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: AppColors.border),
          ),
          child: Stack(
            children: [
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 58,
                      height: 58,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: AppColors.neonGradient,
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.accent.withOpacity(0.35),
                            blurRadius: 16,
                          ),
                        ],
                      ),
                      child: const Icon(Icons.play_arrow_rounded,
                          color: Colors.white, size: 34),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      AppL10n.instance.tr('Videoyu Oynat', 'Tap to Play Video'),
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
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
                    color: AppColors.surface.withOpacity(0.88),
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
                      Icon(Icons.open_in_new_rounded,
                          color: AppColors.textMuted, size: 15),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ======================================================================
// YARDIMCI BİLEŞENLER
// ======================================================================

class _AnnouncementBannerCard extends StatelessWidget {
  final GhostAnnouncement announcement;
  final VoidCallback onDismiss;

  const _AnnouncementBannerCard({
    required this.announcement,
    required this.onDismiss,
  });

  Color get _tint {
    switch (announcement.priority) {
      case 'important':
        return AppColors.warningColor;
      case 'maintenance':
        return AppColors.infoColor;
      case 'event':
        return AppColors.successColor;
      default:
        return AppColors.accent;
    }
  }

  IconData get _icon {
    switch (announcement.priority) {
      case 'important':
        return Icons.bolt_rounded;
      case 'maintenance':
        return Icons.build_circle_outlined;
      case 'event':
        return Icons.celebration_outlined;
      default:
        return Icons.campaign_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _tint;
    return GhostCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      borderColor: c.withOpacity(0.45),
      gradient: LinearGradient(
        colors: [c.withOpacity(0.16), AppColors.surface],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: c.withOpacity(0.18),
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Icon(_icon, color: c, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  announcement.title,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  announcement.body,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          GhostIconButton(
            icon: Icons.close_rounded,
            size: 30,
            tooltip: 'Duyuruyu gizle',
            onPressed: onDismiss,
          ),
        ],
      ),
    );
  }
}

class _TopicPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TopicPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.accentSoft : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.pill),
        side: BorderSide(
          color: selected ? AppColors.accent : AppColors.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? AppColors.accent : AppColors.textSecondary,
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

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
        color: active ? color.withOpacity(0.11) : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          canRequestFocus: false,
          onTap: onTap,
          hoverColor: AppColors.surfaceHover.withOpacity(0.5),
          child: Padding(
            padding: EdgeInsets.symmetric(
                horizontal: label == null ? 10 : 12, vertical: 7),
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
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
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
