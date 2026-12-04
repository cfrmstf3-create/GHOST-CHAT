import 'dart:async';
import 'package:flutter/material.dart';
import '../../../../core/chat/message_search_filter.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/mssql_api_service.dart';
import '../../../../core/widgets/ghost_user_quick_sheet.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import 'profile_view.dart' show ProfileAvatar;

class SearchView extends StatefulWidget {
  final VoidCallback onOpenChat;
  final VoidCallback? onOpenServer;
  const SearchView({
    super.key,
    required this.onOpenChat,
    this.onOpenServer,
  });

  @override
  State<SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends State<SearchView> {
  static const double _maxContentWidth = 720;

  final _searchController = TextEditingController();
  List<GhostUserModel> _matchedUsers = [];
  List<GhostPostModel> _remotePosts = [];
  List<GhostServer> _remoteServers = [];
  List<_ChatHit> _remoteChats = [];
  bool _searchingUsers = false;
  int _scope = 0;
  final List<String> _recent = [];
  Timer? _debounce;
  int _searchSeq = 0;

  static const List<String> _scopes = [
    'Hepsi',
    'Kişiler',
    'Gönderiler',
    'Sunucular',
    'Sohbetler',
  ];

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
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _recordRecent(String term) {
    final trimmed = term.trim();
    if (trimmed.length < 2) return;
    final norm = MessageSearchFilter.normalize(trimmed);
    _recent.removeWhere((e) => MessageSearchFilter.normalize(e) == norm);
    _recent.insert(0, trimmed);
    if (_recent.length > 6) _recent.removeLast();
  }

  void _onSearchChanged(String val, {bool immediate = false}) {
    _debounce?.cancel();
    final trimmed = val.trim();
    final seq = ++_searchSeq;

    if (trimmed.isEmpty) {
      setState(() {
        _matchedUsers = [];
        _remotePosts = [];
        _remoteServers = [];
        _remoteChats = [];
        _searchingUsers = false;
      });
      return;
    }

    setState(() => _searchingUsers = true);

    Future<void> runSearch() async {
      try {
        final usersFuture = AppDataService.instance.searchUsers(trimmed);
        final sqlFuture = MssqlApiService.isEnabled
            ? MssqlApiService.searchAll(trimmed)
            : Future.value(const MssqlSearchResult());
        final users = await usersFuture;
        final sqlRes = await sqlFuture;
        if (!mounted || seq != _searchSeq) return;

        final parsedPosts = sqlRes.posts
            .map((m) => GhostPostModel(
                  id: '${m['id'] ?? ''}',
                  authorUid: '${m['authorUid'] ?? ''}',
                  authorUsername: '${m['authorUsername'] ?? ''}',
                  authorName: '${m['authorName'] ?? m['authorUsername'] ?? ''}',
                  authorAvatar: m['authorAvatar'] as String?,
                  content: '${m['content'] ?? ''}',
                  tag: m['tag'] as String?,
                  imageUrl: m['imageUrl'] as String?,
                  videoUrl: m['videoUrl'] as String?,
                  createdAt: DateTime.tryParse('${m['createdAt'] ?? ''}') ??
                      DateTime.now(),
                  likesCount: (m['likesCount'] as num?)?.toInt() ?? 0,
                  commentsCount: (m['commentsCount'] as num?)?.toInt() ?? 0,
                ))
            .where((p) => p.id.isNotEmpty)
            .toList();

        final parsedServers = sqlRes.servers
            .map((m) => GhostServer(
                  id: '${m['id'] ?? ''}',
                  name: '${m['name'] ?? ''}',
                  iconEmoji: '${m['iconEmoji'] ?? '#'}',
                  ownerId: '${m['ownerId'] ?? ''}',
                  description: '${m['description'] ?? ''}',
                  createdAt: DateTime.tryParse('${m['createdAt'] ?? ''}') ??
                      DateTime.now(),
                  code: '${m['code'] ?? ''}',
                  category: '${m['category'] ?? 'Topluluk'}',
                  memberCount: (m['memberCount'] as num?)?.toInt() ?? 1,
                  tags: m['tags'] is List
                      ? (m['tags'] as List).map((e) => '$e').toList()
                      : const [],
                ))
            .where((s) => s.id.isNotEmpty)
            .toList();

        final parsedChats = sqlRes.messages
            .map((m) => _ChatHit(
                  peerUid: '${m['peerUid'] ?? ''}',
                  text: '${m['text'] ?? ''}'.trim(),
                ))
            .where((c) => c.peerUid.isNotEmpty && c.text.length >= 2)
            .toList();

        setState(() {
          _matchedUsers = users;
          _remotePosts = parsedPosts;
          _remoteServers = parsedServers;
          _remoteChats = parsedChats;
          _searchingUsers = false;
        });
      } catch (_) {
        if (!mounted || seq != _searchSeq) return;
        setState(() => _searchingUsers = false);
      }
    }

    if (immediate) {
      _recordRecent(trimmed);
      unawaited(runSearch());
    } else {
      _debounce = Timer(const Duration(milliseconds: 280), () {
        if (!mounted || seq != _searchSeq) return;
        _recordRecent(trimmed);
        unawaited(runSearch());
      });
    }
  }

  void _clearSearch() {
    _debounce?.cancel();
    _searchSeq++;
    _searchController.clear();
    setState(() {
      _matchedUsers = [];
      _remotePosts = [];
      _remoteServers = [];
      _remoteChats = [];
      _searchingUsers = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final query = MessageSearchFilter.normalize(_searchController.text.trim());

        final seenPostIds = <String>{};
        final filteredPosts = <GhostPostModel>[];
        if (query.isNotEmpty) {
          for (final p in data.posts) {
            if (MessageSearchFilter.normalize(p.content).contains(query) ||
                (p.tag != null &&
                    MessageSearchFilter.normalize(p.tag!).contains(query)) ||
                MessageSearchFilter.normalize(p.authorUsername)
                    .contains(query) ||
                MessageSearchFilter.normalize(p.authorName).contains(query)) {
              if (seenPostIds.add(p.id)) filteredPosts.add(p);
              if (filteredPosts.length >= 30) break;
            }
          }
          for (final p in _remotePosts) {
            if (filteredPosts.length >= 30) break;
            if (seenPostIds.add(p.id)) filteredPosts.add(p);
          }
        }

        final seenServerIds = <String>{};
        final matchedServers = <GhostServer>[];
        if (query.isNotEmpty) {
          for (final s in data.getServers()) {
            if (MessageSearchFilter.normalize(s.name).contains(query) ||
                MessageSearchFilter.normalize(s.description).contains(query) ||
                MessageSearchFilter.normalize(s.code).contains(query) ||
                s.tags.any(
                    (t) => MessageSearchFilter.normalize(t).contains(query))) {
              if (seenServerIds.add(s.id)) matchedServers.add(s);
              if (matchedServers.length >= 12) break;
            }
          }
          for (final s in _remoteServers) {
            if (matchedServers.length >= 12) break;
            if (seenServerIds.add(s.id)) matchedServers.add(s);
          }
        }

        final seenChatKeys = <String>{};
        final matchedChats = <_ChatHit>[];
        if (query.length >= 2) {
          data.chatMessages.forEach((peer, messages) {
            for (final m in messages) {
              if (matchedChats.length >= 20) return;
              final text = m.text.trim();
              if (text.length < 2 ||
                  (text.length > 240 && !text.contains(' '))) {
                continue;
              }
              if (!MessageSearchFilter.normalize(text).contains(query)) continue;
              if (seenChatKeys.add('$peer|$text')) {
                matchedChats.add(_ChatHit(peerUid: peer, text: text));
              }
            }
          });
          for (final c in _remoteChats) {
            if (matchedChats.length >= 20) break;
            if (seenChatKeys.add('${c.peerUid}|${c.text}')) {
              matchedChats.add(c);
            }
          }
        }

        bool show(int scope) => _scope == 0 || _scope == scope;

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
                              onChanged: (v) => _onSearchChanged(v),
                              onSubmitted: (v) =>
                                  _onSearchChanged(v, immediate: true),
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
                    SizedBox(
                      height: 40,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                        children: [
                          for (var i = 0; i < _scopes.length; i++) ...[
                            if (i > 0) const SizedBox(width: 8),
                            _TagChip(
                              label: _scopes[i],
                              active: _scope == i,
                              onTap: () => setState(() => _scope = i),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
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
                                          _onSearchChanged(tag, immediate: true);
                                        },
                                      );
                                    }).toList(),
                                  ),
                                ],
                              ),
                            ),
                          ),

                          if (query.isEmpty && _recent.isNotEmpty)
                            SliverPadding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.lg),
                              sliver: SliverToBoxAdapter(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const GhostSectionHeader(title: 'Son aramalar'),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        for (final item in _recent)
                                          _TagChip(
                                            label: item,
                                            active: false,
                                            onTap: () {
                                              _searchController.text = item;
                                              _onSearchChanged(item,
                                                  immediate: true);
                                            },
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),

                          // Kullanıcılar
                          if (show(1) && !(displayUsers.isEmpty && query.isEmpty))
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

                          if (show(3) && query.isNotEmpty)
                            SliverPadding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.lg),
                              sliver: SliverToBoxAdapter(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    GhostSectionHeader(
                                      title: 'Sunucular (${matchedServers.length})',
                                      padding: const EdgeInsets.fromLTRB(
                                          4, AppSpacing.xl, 4, AppSpacing.sm),
                                    ),
                                    if (matchedServers.isEmpty)
                                      const GhostCard(
                                        child: Text('Eşleşen sunucu yok.'),
                                      )
                                    else
                                      GhostCard(
                                        padding: const EdgeInsets.all(AppSpacing.xs),
                                        child: Column(
                                          children: [
                                            for (final s in matchedServers)
                                              ListTile(
                                                leading: Text(
                                                  s.iconEmoji.isEmpty
                                                      ? '#'
                                                      : s.iconEmoji,
                                                  style: const TextStyle(fontSize: 20),
                                                ),
                                                title: Text(s.name),
                                                subtitle: Text(
                                                  '${s.category} · ${s.memberCount} üye',
                                                ),
                                                trailing: Icon(
                                                  Icons.chevron_right_rounded,
                                                  color: AppColors.textMuted,
                                                ),
                                                onTap: () {
                                                  data.joinServer(s.id);
                                                  data.requestOpenServer(s.id);
                                                  if (widget.onOpenServer != null) {
                                                    widget.onOpenServer!();
                                                  } else {
                                                    Navigator.of(context).pop();
                                                  }
                                                },
                                              ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),

                          if (show(4) && query.isNotEmpty)
                            SliverPadding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.lg),
                              sliver: SliverToBoxAdapter(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    GhostSectionHeader(
                                      title: 'Sohbetler (${matchedChats.length})',
                                      padding: const EdgeInsets.fromLTRB(
                                          4, AppSpacing.xl, 4, AppSpacing.sm),
                                    ),
                                    if (matchedChats.isEmpty)
                                      const GhostCard(
                                        child: Text('Eşleşen mesaj yok.'),
                                      )
                                    else
                                      GhostCard(
                                        padding: const EdgeInsets.all(AppSpacing.xs),
                                        child: Column(
                                          children: [
                                            for (final hit in matchedChats)
                                              ListTile(
                                                leading: const Icon(Icons.chat_bubble_outline_rounded),
                                                title: Text(
                                                  data.findUserByUid(hit.peerUid)
                                                          ?.fullName ??
                                                      'Sohbet',
                                                ),
                                                subtitle: Text(
                                                  hit.text,
                                                  maxLines: 2,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                                onTap: () {
                                                  final peerUser =
                                                      data.findUserByUid(hit.peerUid);
                                                  if (peerUser != null) {
                                                    data.addContact(peerUser);
                                                  }
                                                  data.requestOpenChatWith(
                                                    hit.peerUid,
                                                    jumpToText: hit.text,
                                                  );
                                                  widget.onOpenChat();
                                                },
                                              ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),

                          // Gönderiler
                          if (show(2) && query.isNotEmpty)
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                            sliver: SliverToBoxAdapter(
                              child: GhostSectionHeader(
                                title: 'Gönderi sonuçları (${filteredPosts.length})',
                                padding: const EdgeInsets.fromLTRB(4, AppSpacing.xl, 4, AppSpacing.sm),
                              ),
                            ),
                          ),
                          if (show(2) && query.isNotEmpty && filteredPosts.isEmpty)
                            SliverPadding(
                              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                              sliver: SliverToBoxAdapter(
                                child: GhostCard(
                                  child: GhostEmptyState(
                                    icon: Icons.search_off_rounded,
                                    title: 'Sonuç bulunamadı',
                                    message: 'Farklı bir kelime veya etiketle tekrar dene.',
                                  ),
                                ),
                              ),
                            ),
                          if (show(2) && filteredPosts.isNotEmpty)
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
            isOnline: u.isRecentlyActive ? true : null,
            onTap: () => GhostUserQuickSheet.show(context, u),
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
              data.requestOpenChatWith(u.uid);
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

class _ChatHit {
  final String peerUid;
  final String text;
  const _ChatHit({required this.peerUid, required this.text});
}
