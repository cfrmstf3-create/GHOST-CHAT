import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import 'profile_view.dart' show ProfileAvatar;

class SearchView extends StatefulWidget {
  final VoidCallback onOpenChat;
  const SearchView({super.key, required this.onOpenChat});

  @override
  State<SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends State<SearchView> {
  static const double _maxContentWidth = 720;

  final _searchController = TextEditingController();
  List<GhostUserModel> _matchedUsers = [];
  bool _searchingUsers = false;

  final List<String> _trendingTags = [
    '#genel',
    '#sohbet',
    '#linux',
    '#windows',
    '#desktop',
    '#yazilim',
  ];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String val) async {
    setState(() {});
    final trimmed = val.trim();
    if (trimmed.isEmpty) {
      setState(() => _matchedUsers = []);
      return;
    }
    setState(() => _searchingUsers = true);
    try {
      final users = await AppDataService.instance.searchUsers(trimmed);
      if (mounted) {
        setState(() {
          _matchedUsers = users;
          _searchingUsers = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _searchingUsers = false);
    }
  }

  void _clearSearch() {
    _searchController.clear();
    _onSearchChanged('');
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final query = _searchController.text.trim().toLowerCase();

        final filteredPosts = data.posts.where((p) {
          if (query.isEmpty) return true;
          return p.content.toLowerCase().contains(query) ||
              (p.tag?.toLowerCase().contains(query) ?? false) ||
              p.authorUsername.toLowerCase().contains(query);
        }).toList();

        final displayUsers = query.isNotEmpty
            ? _matchedUsers
            : data.allUsers.where((u) => u.uid != data.currentUser.uid).take(6).toList();

        return Scaffold(
          backgroundColor: AppColors.background,
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: _maxContentWidth),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    GhostPageHeader(
                      title: 'Keşfet',
                      subtitle: 'Gönderi, etiket veya kişi ara',
                      padding: const EdgeInsets.fromLTRB(12, 12, 16, 8),
                      leading: GhostIconButton(
                        icon: Icons.arrow_back_rounded,
                        tooltip: 'Geri',
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
                      child: Row(
                        children: [
                          Expanded(
                            child: GhostSearchField(
                              controller: _searchController,
                              hint: 'Gönderi, #etiket veya kişi ara...',
                              onChanged: _onSearchChanged,
                              autofocus: true,
                            ),
                          ),
                          if (query.isNotEmpty) ...[
                            const SizedBox(width: AppSpacing.sm),
                            GhostIconButton(
                              icon: Icons.close_rounded,
                              tooltip: 'Temizle',
                              onPressed: _clearSearch,
                            ),
                          ],
                        ],
                      ),
                    ),
                    Divider(height: 1, color: AppColors.border),
                    Expanded(
                      child: CustomScrollView(
                        slivers: [
                          // Popüler etiketler
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                            sliver: SliverToBoxAdapter(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const GhostSectionHeader(title: 'Popüler etiketler'),
                                  Wrap(
                                    spacing: AppSpacing.sm,
                                    runSpacing: AppSpacing.sm,
                                    children: _trendingTags.map((tag) {
                                      final active = query == tag.toLowerCase();
                                      return _TagChip(
                                        label: tag,
                                        active: active,
                                        onTap: () {
                                          _searchController.text = tag;
                                          _onSearchChanged(tag);
                                        },
                                      );
                                    }).toList(),
                                  ),
                                ],
                              ),
                            ),
                          ),

                          // Kullanıcılar
                          if (!(displayUsers.isEmpty && query.isEmpty))
                            SliverPadding(
                              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                              sliver: SliverToBoxAdapter(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    GhostSectionHeader(
                                      title: query.isNotEmpty
                                          ? 'Kullanıcılar (${_matchedUsers.length})'
                                          : 'Tanıyor olabileceğin kişiler',
                                      padding: const EdgeInsets.fromLTRB(4, AppSpacing.xl, 4, AppSpacing.sm),
                                      trailing: _searchingUsers
                                          ? SizedBox(
                                              width: 14,
                                              height: 14,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: AppColors.accent,
                                              ),
                                            )
                                          : null,
                                    ),
                                    if (displayUsers.isEmpty && !_searchingUsers)
                                      GhostCard(
                                        child: Row(
                                          children: [
                                            Icon(Icons.person_search_outlined,
                                                color: AppColors.textMuted, size: 20),
                                            const SizedBox(width: AppSpacing.md),
                                            Expanded(
                                              child: Text(
                                                'Eşleşen kullanıcı bulunamadı.',
                                                style: TextStyle(
                                                    color: AppColors.textSecondary, fontSize: 13.5),
                                              ),
                                            ),
                                          ],
                                        ),
                                      )
                                    else if (displayUsers.isNotEmpty)
                                      GhostCard(
                                        padding: const EdgeInsets.all(AppSpacing.xs),
                                        child: Column(
                                          children: [
                                            for (var i = 0; i < displayUsers.length; i++) ...[
                                              if (i > 0)
                                                Divider(
                                                  height: 1,
                                                  indent: 64,
                                                  color: AppColors.border,
                                                ),
                                              _buildUserRow(data, displayUsers[i]),
                                            ],
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),

                          // Gönderiler
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                            sliver: SliverToBoxAdapter(
                              child: GhostSectionHeader(
                                title: query.isEmpty
                                    ? 'Tüm gönderiler'
                                    : 'Gönderi sonuçları (${filteredPosts.length})',
                                padding: const EdgeInsets.fromLTRB(4, AppSpacing.xl, 4, AppSpacing.sm),
                              ),
                            ),
                          ),
                          if (filteredPosts.isEmpty)
                            SliverPadding(
                              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                              sliver: SliverToBoxAdapter(
                                child: GhostCard(
                                  child: GhostEmptyState(
                                    icon: Icons.search_off_rounded,
                                    title: query.isEmpty ? 'Henüz gönderi yok' : 'Sonuç bulunamadı',
                                    message: query.isEmpty
                                        ? 'Toplulukta paylaşılan gönderiler burada listelenecek.'
                                        : 'Farklı bir kelime veya etiketle tekrar dene.',
                                  ),
                                ),
                              ),
                            )
                          else
                            SliverPadding(
                              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                              sliver: SliverList(
                                delegate: SliverChildBuilderDelegate(
                                  (context, index) => Padding(
                                    padding: const EdgeInsets.only(bottom: AppSpacing.md),
                                    child: _buildPostResult(data, filteredPosts[index]),
                                  ),
                                  childCount: filteredPosts.length,
                                ),
                              ),
                            ),
                          const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xxl)),
                        ],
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

  Widget _buildUserRow(AppDataService data, GhostUserModel u) {
    final isMutual = data.isMutualFollow(u.uid);
    final iFollow = data.isFollowing(u.uid);
    final followsMe = data.isFollower(u.uid);

    Widget followAction;
    if (isMutual) {
      followAction = const GhostChip(
        label: 'Karşılıklı',
        icon: Icons.sync_alt_rounded,
        color: AppColors.successColor,
      );
    } else if (iFollow) {
      followAction = GhostButton.secondary(
        label: 'Takipten Çık',
        compact: true,
        onPressed: () => data.toggleFollow(u.uid),
      );
    } else {
      followAction = GhostButton(
        label: followsMe ? 'Geri Takip' : 'Takip Et',
        compact: true,
        onPressed: () => data.toggleFollow(u.uid),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: 10),
      child: Row(
        children: [
          ProfileAvatar(
            imageUrl: u.profileImageUrl,
            name: u.fullName,
            size: 40,
            isOnline: u.isOnline ? true : null,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        u.fullName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    if (u.isVerified) ...[
                      const SizedBox(width: 4),
                      Icon(Icons.verified_rounded, color: AppColors.accent, size: 15),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '@${u.username}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          followAction,
          const SizedBox(width: AppSpacing.xs),
          GhostIconButton(
            icon: Icons.chat_bubble_outline_rounded,
            tooltip: 'Mesaj gönder',
            size: 36,
            onPressed: () {
              data.addContact(u);
              widget.onOpenChat();
            },
          ),
        ],
      ),
    );
  }

  Widget _buildPostResult(AppDataService data, GhostPostModel p) {
    final author = data.findUserByUid(p.authorUid);
    return GhostCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ProfileAvatar(
                imageUrl: p.authorAvatar ?? author?.profileImageUrl,
                name: p.authorName,
                size: 32,
              ),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Text(
                  p.authorName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  '@${p.authorUsername}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
                ),
              ),
              const Spacer(),
              if (p.tag != null && p.tag!.isNotEmpty) ...[
                const SizedBox(width: AppSpacing.sm),
                GhostChip(label: p.tag!),
              ],
            ],
          ),
          if (p.content.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              p.content,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 14, height: 1.5),
            ),
          ],
        ],
      ),
    );
  }
}

class _TagChip extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _TagChip({required this.label, required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? AppColors.accentSoft : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.pill),
        side: BorderSide(color: active ? AppColors.accent.withOpacity(0.5) : AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              color: active ? AppColors.accent : AppColors.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
