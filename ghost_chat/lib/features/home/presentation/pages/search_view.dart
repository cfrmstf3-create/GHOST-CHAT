import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/chat/local_search_index.dart';
import '../../../../core/chat/search_text.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/widgets/ghost_user_quick_sheet.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import 'profile_view.dart' show ProfileAvatar;

/// Keşfet / Global arama: kişiler, gönderiler, sunucular ve özel mesajlar.
///
/// Yerel sonuçlar yazarken anında gösterilir; Firebase sonuçları kısa bir
/// gecikmeyle eklenir. Türkçe karakter ve büyük/küçük harf farkı aramayı
/// etkilemez (`isik` → `Işık`).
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
  static const String _recentKey = 'search_recent_v1';
  static const int _recentLimit = 8;

  static const int _scopeAll = 0;
  static const int _scopeUsers = 1;
  static const int _scopePosts = 2;
  static const int _scopeServers = 3;
  static const int _scopeChats = 4;

  static const List<String> _scopes = [
    'Hepsi',
    'Kişiler',
    'Gönderiler',
    'Sunucular',
    'Sohbetler',
  ];

  static const List<String> _fallbackTags = [
    '#genel',
    '#sohbet',
    '#oyun',
    '#yazilim',
    '#linux',
    '#windows',
  ];

  final _searchController = TextEditingController();
  int _scope = _scopeAll;
  final List<String> _recent = [];
  Timer? _debounce;
  int _searchSeq = 0;

  /// Bulut sonuçlarının ait olduğu (katlanmış) sorgu.
  String _remoteQuery = '';
  bool _loadingRemote = false;
  List<GhostUserModel> _remoteUsers = const [];
  List<GhostPostModel> _remotePosts = const [];
  List<GhostServer> _remoteServers = const [];

  @override
  void initState() {
    super.initState();
    _loadRecent();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  // ───────────────────────── Son aramalar ─────────────────────────

  Future<void> _loadRecent() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_recentKey) ?? const <String>[];
      if (!mounted) return;
      setState(() {
        _recent
          ..clear()
          ..addAll(saved.take(_recentLimit));
      });
    } catch (_) {}
  }

  Future<void> _persistRecent() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_recentKey, List<String>.from(_recent));
    } catch (_) {}
  }

  void _recordRecent(String term) {
    final trimmed = term.trim();
    if (trimmed.length < 2 || !SearchText.hasQuery(trimmed)) return;
    final norm = SearchText.fold(trimmed);
    _recent.removeWhere((e) => SearchText.fold(e) == norm);
    _recent.insert(0, trimmed);
    while (_recent.length > _recentLimit) {
      _recent.removeLast();
    }
    unawaited(_persistRecent());
  }

  void _clearRecent() {
    setState(_recent.clear);
    unawaited(_persistRecent());
  }

  // ───────────────────────── Arama akışı ─────────────────────────

  void _onSearchChanged(String val, {bool immediate = false}) {
    _debounce?.cancel();
    final trimmed = val.trim();
    final seq = ++_searchSeq;

    if (!SearchText.hasQuery(trimmed)) {
      setState(() {
        _remoteQuery = '';
        _loadingRemote = false;
        _remoteUsers = const [];
        _remotePosts = const [];
        _remoteServers = const [];
      });
      return;
    }

    // Yerel sonuçlar build sırasında anında hesaplanır; burada yalnızca
    // bulut aramasını planlıyoruz.
    setState(() => _loadingRemote = true);

    if (immediate) {
      _recordRecent(trimmed);
      unawaited(_runRemoteSearch(trimmed, seq));
    } else {
      _debounce = Timer(const Duration(milliseconds: 320), () {
        if (!mounted || seq != _searchSeq) return;
        unawaited(_runRemoteSearch(trimmed, seq));
      });
    }
  }

  Future<void> _runRemoteSearch(String query, int seq) async {
    final data = AppDataService.instance;
    List<GhostUserModel> users = const [];
    List<GhostPostModel> posts = const [];
    List<GhostServer> servers = const [];
    try {
      final results = await Future.wait<Object>([
        data.searchUsers(query),
        data.searchPostsRemote(query),
        data.searchServersRemote(query),
      ]);
      users = results[0] as List<GhostUserModel>;
      posts = results[1] as List<GhostPostModel>;
      servers = results[2] as List<GhostServer>;
    } catch (e) {
      debugPrint('Keşfet araması tamamlanamadı: $e');
    }
    if (!mounted || seq != _searchSeq) return;
    setState(() {
      _remoteQuery = SearchText.fold(query);
      _remoteUsers = users;
      _remotePosts = posts;
      _remoteServers = servers;
      _loadingRemote = false;
    });
  }

  void _applyTerm(String term) {
    _searchController.value = TextEditingValue(
      text: term,
      selection: TextSelection.collapsed(offset: term.length),
    );
    _onSearchChanged(term, immediate: true);
  }

  // ───────────────────────── Sonuç hesaplama ─────────────────────────

  List<String> _trendingTags(AppDataService data) {
    final counts = <String, int>{};
    final display = <String, String>{};
    for (final p in data.posts.take(300)) {
      final tags = <String>{
        if (p.tag != null && p.tag!.trim().isNotEmpty) p.tag!.trim(),
        ...RegExp(r'#[\wçğıöşüÇĞİÖŞÜ]{2,30}')
            .allMatches(p.content)
            .map((m) => m.group(0)!),
      };
      for (final raw in tags) {
        final tag = raw.startsWith('#') ? raw : '#$raw';
        final key = SearchText.fold(tag);
        counts[key] = (counts[key] ?? 0) + 1;
        display.putIfAbsent(key, () => tag);
      }
    }
    final ranked = counts.keys.toList()
      ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    final out = ranked.take(8).map((k) => display[k]!).toList();
    for (final t in _fallbackTags) {
      if (out.length >= 8) break;
      if (!out.any((e) => SearchText.fold(e) == SearchText.fold(t))) {
        out.add(t);
      }
    }
    return out;
  }

  List<GhostUserModel> _users(AppDataService data, String query, String key) {
    final local = data.searchUsersLocal(query);
    if (key != _remoteQuery) return local;
    final byUid = <String, GhostUserModel>{
      for (final u in local) u.uid: u,
      for (final u in _remoteUsers) u.uid: u,
    };
    final tokens = SearchText.tokens(query);
    final list = byUid.values.toList()
      ..sort((a, b) {
        int score(GhostUserModel u) => SearchText.score(
              tokens,
              primary: [u.username],
              secondary: [u.fullName],
            );
        return score(b).compareTo(score(a));
      });
    return list;
  }

  List<GhostPostModel> _posts(
      AppDataService data, List<String> tokens, String key) {
    final seen = <String>{};
    final out = <GhostPostModel>[];
    for (final p in data.posts) {
      if (SearchText.matchesAll(
          tokens, [p.content, p.tag, p.authorUsername, p.authorName])) {
        if (seen.add(p.id)) out.add(p);
      }
    }
    if (key == _remoteQuery) {
      for (final p in _remotePosts) {
        if (seen.add(p.id)) out.add(p);
      }
    }
    out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return out.take(60).toList();
  }

  List<GhostServer> _servers(
      AppDataService data, List<String> tokens, String key) {
    final seen = <String>{};
    final out = <GhostServer>[];
    bool matches(GhostServer s) => SearchText.matchesAll(tokens, [
          s.name,
          s.description,
          s.code,
          s.category,
          ...s.tags,
        ]);
    for (final s in data.getServers()) {
      if (s.id.startsWith('srv_topluyo_')) continue;
      if (matches(s) && seen.add(s.id)) out.add(s);
    }
    if (key == _remoteQuery) {
      for (final s in _remoteServers) {
        if (seen.add(s.id)) out.add(s);
      }
    }
    out.sort((a, b) {
      int score(GhostServer s) => SearchText.score(
            tokens,
            primary: [s.name, s.code],
            secondary: [s.description],
          );
      final byScore = score(b).compareTo(score(a));
      return byScore != 0 ? byScore : b.memberCount.compareTo(a.memberCount);
    });
    return out.take(40).toList();
  }

  bool _isMember(AppDataService data, GhostServer s) {
    final me = data.currentUser.uid;
    return s.ownerId == me ||
        data.getMembers(s.id).any((m) => m.userId == me);
  }

  // ───────────────────────── Eylemler ─────────────────────────

  /// Kullanıcı bir sonuca dokunduğunda aramayı "son aramalar"a kaydet.
  void _rememberCurrentQuery() => _recordRecent(_searchController.text);

  Widget _localCard(AppDataService data, List<LocalSearchHit> hits) {
    return GhostCard(
      child: Column(
        children: [
          for (final hit in hits.take(8))
            ListTile(
              dense: true,
              leading: Icon(
                hit.doc.kind == 'bağlantı'
                    ? Icons.link_rounded
                    : hit.doc.kind == 'dosya'
                        ? Icons.insert_drive_file_outlined
                        : Icons.manage_search_rounded,
                color: AppColors.accent,
              ),
              title: Text(
                hit.doc.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppColors.textPrimary, fontSize: 13.5),
              ),
              subtitle: Text(
                hit.doc.kind,
                style: TextStyle(color: AppColors.textMuted, fontSize: 11),
              ),
              onTap: () {
                if (hit.doc.kind == 'kanal') {
                  widget.onOpenServer?.call();
                  return;
                }
                final user = data.findUserByUid(hit.doc.ref);
                if (user != null) {
                  _openChatWith(data, user, jumpToText: hit.doc.title);
                }
              },
            ),
        ],
      ),
    );
  }

  void _openChatWith(AppDataService data, GhostUserModel u,
      {String? jumpToText}) {
    _rememberCurrentQuery();
    data.addContact(u);
    data.requestOpenChatWith(u.uid, jumpToText: jumpToText);
    widget.onOpenChat();
  }

  void _openServer(AppDataService data, GhostServer s) {
    data.requestOpenServer(s.id);
    if (widget.onOpenServer != null) {
      widget.onOpenServer!();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _onServerTap(AppDataService data, GhostServer s) async {
    _rememberCurrentQuery();
    if (_isMember(data, s)) {
      _openServer(data, s);
      return;
    }
    final join = await showGhostConfirm(
      context,
      title: '${s.iconEmoji.isEmpty ? '#' : s.iconEmoji} ${s.name}',
      message: [
        if (s.description.trim().isNotEmpty) s.description.trim(),
        '${s.category} · ${s.memberCount} üye',
        'Bu sunucuya katılıp açmak ister misin?',
      ].join('\n\n'),
      confirmLabel: 'Katıl ve Aç',
    );
    if (!join || !mounted) return;
    data.joinServer(s.id);
    _openServer(data, s);
  }

  void _showPost(AppDataService data, GhostPostModel p) {
    _rememberCurrentQuery();
    final author = data.findUserByUid(p.authorUid);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            ProfileAvatar(
              imageUrl: p.authorAvatar ?? author?.profileImageUrl,
              name: p.authorName,
              size: 34,
              onTap: author == null
                  ? null
                  : () {
                      Navigator.of(ctx).pop();
                      GhostUserQuickSheet.show(context, author);
                    },
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.authorName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w700)),
                  Text('@${p.authorUsername} · ${_ago(p.createdAt)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: AppColors.textMuted, fontSize: 12.5)),
                ],
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520, maxHeight: 460),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (p.tag != null && p.tag!.isNotEmpty) ...[
                  GhostChip(label: p.tag!),
                  const SizedBox(height: 10),
                ],
                SelectableText(
                  p.content.isEmpty ? '(Görsel gönderi)' : p.content,
                  style: TextStyle(
                      color: AppColors.textPrimary, fontSize: 14.5, height: 1.5),
                ),
                if (p.imageUrl != null && p.imageUrl!.startsWith('http')) ...[
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.network(
                      p.imageUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  '❤ ${p.likesCount}   💬 ${p.commentsCount}',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Kapat'),
          ),
        ],
      ),
    );
  }

  static String _ago(DateTime t) {
    final diff = DateTime.now().difference(t);
    if (diff.inMinutes < 1) return 'şimdi';
    if (diff.inMinutes < 60) return '${diff.inMinutes} dk';
    if (diff.inHours < 24) return '${diff.inHours} sa';
    if (diff.inDays < 7) return '${diff.inDays} g';
    return '${t.day.toString().padLeft(2, '0')}.${t.month.toString().padLeft(2, '0')}.${t.year}';
  }

  // ───────────────────────── Arayüz ─────────────────────────

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final rawQuery = _searchController.text.trim();
        final tokens = SearchText.tokens(rawQuery);
        final hasQuery = tokens.isNotEmpty;
        final key = SearchText.fold(rawQuery);

        final users =
            hasQuery ? _users(data, rawQuery, key) : const <GhostUserModel>[];
        final posts =
            hasQuery ? _posts(data, tokens, key) : const <GhostPostModel>[];
        final servers =
            hasQuery ? _servers(data, tokens, key) : const <GhostServer>[];
        final chats = hasQuery
            ? data.searchChatMessages(rawQuery, limit: 40)
            : const <({String peerUid, GhostChatMessage message, String text})>[];
        final localHits = hasQuery
            ? LocalSearchIndex.query(
                LocalSearchIndex.catalog(data),
                rawQuery,
              )
            : const <LocalSearchHit>[];

        final counts = [
          users.length + posts.length + servers.length + chats.length,
          users.length,
          posts.length,
          servers.length,
          chats.length,
        ];
        final remotePending = _loadingRemote || (hasQuery && key != _remoteQuery);

        final suggestions = AppDataService.dedupeUsers(
          data.allUsers.where((u) => u.uid != data.currentUser.uid),
          excludeEmail: data.currentUser.email,
        ).take(6).toList();

        final slivers = <Widget>[];
        if (!hasQuery) {
          slivers.addAll(_buildIdle(data, suggestions));
        } else {
          final limited = _scope == _scopeAll;
          if ((_scope == _scopeAll || _scope == _scopeUsers) &&
              (users.isNotEmpty || _scope == _scopeUsers)) {
            slivers.add(_section(
              title: 'Kişiler',
              count: users.length,
              scope: _scopeUsers,
              showMore: limited && users.length > 5,
              loading: remotePending,
              child: users.isEmpty
                  ? _emptyCard(Icons.person_search_outlined,
                      remotePending ? 'Aranıyor…' : 'Eşleşen kişi bulunamadı.')
                  : _usersCard(data, limited ? users.take(5).toList() : users),
            ));
          }
          if ((_scope == _scopeAll || _scope == _scopeServers) &&
              (servers.isNotEmpty || _scope == _scopeServers)) {
            slivers.add(_section(
              title: 'Sunucular',
              count: servers.length,
              scope: _scopeServers,
              showMore: limited && servers.length > 4,
              loading: remotePending,
              child: servers.isEmpty
                  ? _emptyCard(Icons.dns_outlined,
                      remotePending ? 'Aranıyor…' : 'Eşleşen sunucu yok.')
                  : _serversCard(
                      data, limited ? servers.take(4).toList() : servers),
            ));
          }
          if ((_scope == _scopeAll || _scope == _scopeChats) &&
              localHits.isNotEmpty) {
            slivers.add(_section(
              title: 'Yerel arama',
              count: localHits.length,
              scope: _scopeChats,
              showMore: false,
              child: _localCard(data, localHits),
            ));
          }
          if ((_scope == _scopeAll || _scope == _scopeChats) &&
              (chats.isNotEmpty || _scope == _scopeChats)) {
            slivers.add(_section(
              title: 'Sohbetler',
              count: chats.length,
              scope: _scopeChats,
              showMore: limited && chats.length > 4,
              child: chats.isEmpty
                  ? _emptyCard(Icons.chat_bubble_outline_rounded,
                      'Özel mesajlarında eşleşen mesaj yok.')
                  : _chatsCard(
                      data, limited ? chats.take(4).toList() : chats),
            ));
          }
          if ((_scope == _scopeAll || _scope == _scopePosts) &&
              (posts.isNotEmpty || _scope == _scopePosts)) {
            final shown = limited ? posts.take(6).toList() : posts;
            slivers.add(_section(
              title: 'Gönderiler',
              count: posts.length,
              scope: _scopePosts,
              showMore: limited && posts.length > 6,
              loading: remotePending,
              child: posts.isEmpty
                  ? _emptyCard(Icons.article_outlined,
                      remotePending ? 'Aranıyor…' : 'Eşleşen gönderi yok.')
                  : Column(
                      children: [
                        for (final p in shown)
                          Padding(
                            padding:
                                const EdgeInsets.only(bottom: AppSpacing.md),
                            child: _buildPostResult(data, p),
                          ),
                      ],
                    ),
            ));
          }
          if (slivers.isEmpty) {
            slivers.add(SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg, AppSpacing.xl, AppSpacing.lg, 0),
              sliver: SliverToBoxAdapter(
                child: remotePending
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 40),
                        child: Center(
                          child: SizedBox(
                            width: 26,
                            height: 26,
                            child: CircularProgressIndicator(strokeWidth: 2.4),
                          ),
                        ),
                      )
                    : GhostCard(
                        child: GhostEmptyState(
                          icon: Icons.search_off_rounded,
                          title: 'Sonuç bulunamadı',
                          message:
                              '"$rawQuery" için kişi, gönderi, sunucu veya mesaj bulunamadı. Farklı bir kelime ya da #etiket dene.',
                        ),
                      ),
              ),
            ));
          }
        }
        slivers.add(
            const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xxl)));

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
                      subtitle: 'Kişi, gönderi, #etiket, sunucu veya mesaj ara',
                      padding: const EdgeInsets.fromLTRB(12, 12, 16, 8),
                      leading: GhostIconButton(
                        icon: Icons.arrow_back_rounded,
                        tooltip: 'Geri',
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
                      child: GhostSearchField(
                        controller: _searchController,
                        hint: 'Kişi, gönderi, #etiket veya sunucu ara...',
                        onChanged: (v) => _onSearchChanged(v),
                        onSubmitted: (v) =>
                            _onSearchChanged(v, immediate: true),
                        autofocus: true,
                      ),
                    ),
                    SizedBox(
                      height: 40,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.lg),
                        children: [
                          for (var i = 0; i < _scopes.length; i++) ...[
                            if (i > 0) const SizedBox(width: 8),
                            _TagChip(
                              label: hasQuery && !remotePending
                                  ? '${_scopes[i]} (${counts[i]})'
                                  : _scopes[i],
                              active: _scope == i,
                              onTap: () => setState(() => _scope = i),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (remotePending && hasQuery)
                      LinearProgressIndicator(
                        minHeight: 2,
                        color: AppColors.accent,
                        backgroundColor: Colors.transparent,
                      )
                    else
                      Divider(height: 2, thickness: 1, color: AppColors.border),
                    Expanded(
                      child: CustomScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        slivers: slivers,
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

  List<Widget> _buildIdle(
      AppDataService data, List<GhostUserModel> suggestions) {
    final tags = _trendingTags(data);
    return [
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
                children: [
                  for (final tag in tags)
                    _TagChip(
                      label: tag,
                      active: false,
                      onTap: () => _applyTerm(tag),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      if (_recent.isNotEmpty)
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GhostSectionHeader(
                  title: 'Son aramalar',
                  trailing: TextButton(
                    onPressed: _clearRecent,
                    child: const Text('Temizle'),
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final item in _recent)
                      _TagChip(
                        label: item,
                        icon: Icons.history_rounded,
                        active: false,
                        onTap: () => _applyTerm(item),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      if (suggestions.isNotEmpty)
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const GhostSectionHeader(
                  title: 'Tanıyor olabileceğin kişiler',
                  padding: EdgeInsets.fromLTRB(4, AppSpacing.xl, 4, AppSpacing.sm),
                ),
                _usersCard(data, suggestions),
              ],
            ),
          ),
        ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg, AppSpacing.xl, AppSpacing.lg, 0),
        sliver: SliverToBoxAdapter(
          child: Text(
            'İpucu: Türkçe karakter yazmana gerek yok — "sener" yazınca "Şener" de bulunur. '
            '@kullanıcı ile kişi, #etiket ile gönderi, davet koduyla sunucu arayabilirsin.',
            style: TextStyle(
                color: AppColors.textMuted, fontSize: 12.5, height: 1.45),
          ),
        ),
      ),
    ];
  }

  Widget _section({
    required String title,
    required int count,
    required int scope,
    required Widget child,
    bool showMore = false,
    bool loading = false,
  }) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      sliver: SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GhostSectionHeader(
              title: '$title ($count)',
              padding:
                  const EdgeInsets.fromLTRB(4, AppSpacing.xl, 4, AppSpacing.sm),
              trailing: showMore
                  ? TextButton(
                      onPressed: () => setState(() => _scope = scope),
                      child: const Text('Tümünü gör'),
                    )
                  : (loading
                      ? SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.accent,
                          ),
                        )
                      : null),
            ),
            child,
          ],
        ),
      ),
    );
  }

  Widget _emptyCard(IconData icon, String text) {
    return GhostCard(
      child: Row(
        children: [
          Icon(icon, color: AppColors.textMuted, size: 20),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _usersCard(AppDataService data, List<GhostUserModel> users) {
    return GhostCard(
      padding: const EdgeInsets.all(AppSpacing.xs),
      child: Column(
        children: [
          for (var i = 0; i < users.length; i++) ...[
            if (i > 0)
              Divider(height: 1, indent: 64, color: AppColors.border),
            _buildUserRow(data, users[i]),
          ],
        ],
      ),
    );
  }

  Widget _serversCard(AppDataService data, List<GhostServer> servers) {
    return GhostCard(
      padding: const EdgeInsets.all(AppSpacing.xs),
      child: Column(
        children: [
          for (final s in servers)
            ListTile(
              leading: CircleAvatar(
                backgroundColor: AppColors.surfaceAlt,
                child: Text(
                  s.iconEmoji.isEmpty ? '#' : s.iconEmoji,
                  style: const TextStyle(fontSize: 18),
                ),
              ),
              title: Row(
                children: [
                  Flexible(
                    child: Text(s.name,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                  if (s.isVerified) ...[
                    const SizedBox(width: 4),
                    Icon(Icons.verified_rounded,
                        color: AppColors.accent, size: 15),
                  ],
                ],
              ),
              subtitle: Text(
                [
                  s.category,
                  '${s.memberCount} üye',
                  if (s.description.trim().isNotEmpty) s.description.trim(),
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: _isMember(data, s)
                  ? const GhostChip(label: 'Üyesin', color: AppColors.successColor)
                  : Icon(Icons.chevron_right_rounded,
                      color: AppColors.textMuted),
              onTap: () => _onServerTap(data, s),
            ),
        ],
      ),
    );
  }

  Widget _chatsCard(AppDataService data,
      List<({String peerUid, GhostChatMessage message, String text})> hits) {
    final me = data.currentUser.uid;
    return GhostCard(
      padding: const EdgeInsets.all(AppSpacing.xs),
      child: Column(
        children: [
          for (final hit in hits)
            Builder(builder: (context) {
              final peer = data.findUserByUid(hit.peerUid);
              final name = (peer?.fullName.trim().isNotEmpty ?? false)
                  ? peer!.fullName
                  : (peer?.username ?? 'Sohbet');
              final mine = hit.message.senderUid == me;
              return ListTile(
                leading: ProfileAvatar(
                  imageUrl: peer?.profileImageUrl,
                  name: name,
                  size: 38,
                ),
                title: Row(
                  children: [
                    Expanded(
                      child: Text(name,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    Text(
                      _ago(hit.message.timestamp),
                      style:
                          TextStyle(color: AppColors.textMuted, fontSize: 11.5),
                    ),
                  ],
                ),
                subtitle: Text(
                  mine ? 'Sen: ${hit.text}' : hit.text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () {
                  final user = peer ??
                      GhostUserModel(
                        uid: hit.peerUid,
                        username: 'hayalet',
                        fullName: 'Sohbet',
                        email: '',
                      );
                  // Şifreli mesajlarda ekranda görünen düz metin vurgulanır.
                  _openChatWith(data, user, jumpToText: hit.text);
                },
              );
            }),
        ],
      ),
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

    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.md),
      onTap: () {
        _rememberCurrentQuery();
        GhostUserQuickSheet.show(context, u);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md, vertical: 10),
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
                        Icon(Icons.verified_rounded,
                            color: AppColors.accent, size: 15),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '@${u.username}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(color: AppColors.textMuted, fontSize: 12.5),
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
              onPressed: () => _openChatWith(data, u),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPostResult(AppDataService data, GhostPostModel p) {
    final author = data.findUserByUid(p.authorUid);
    return GhostCard(
      onTap: () => _showPost(data, p),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ProfileAvatar(
                imageUrl: p.authorAvatar ?? author?.profileImageUrl,
                name: p.authorName,
                size: 32,
                onTap: author == null
                    ? null
                    : () => GhostUserQuickSheet.show(context, author),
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
                  '@${p.authorUsername} · ${_ago(p.createdAt)}',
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
              maxLines: 6,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  color: AppColors.textPrimary, fontSize: 14, height: 1.5),
            ),
          ] else if (p.imageUrl != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text('📷 Görsel gönderi',
                style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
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
  final IconData? icon;

  const _TagChip({
    required this.label,
    required this.active,
    required this.onTap,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? AppColors.accentSoft : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.pill),
        side: BorderSide(
            color: active
                ? AppColors.accent.withValues(alpha: 0.5)
                : AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon,
                    size: 14,
                    color: active ? AppColors.accent : AppColors.textMuted),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  color: active ? AppColors.accent : AppColors.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
