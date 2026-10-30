import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/widgets/ghost_media_view.dart';

class SearchView extends StatefulWidget {
  final VoidCallback onOpenChat;
  const SearchView({super.key, required this.onOpenChat});

  @override
  State<SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends State<SearchView> {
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

        return Scaffold(
          backgroundColor: AppColors.backgroundColor,
          body: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
                Text(
                  'Keşfet & Arama',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primaryText,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Gönderilerde, etiketlerde veya kullanıcı adlarında arama yapın',
                  style: TextStyle(color: AppColors.secondaryText, fontSize: 13),
                ),
                const SizedBox(height: 18),

                // Search Bar
                TextField(
                  controller: _searchController,
                  onChanged: _onSearchChanged,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    hintText: 'Gönderi, #etiket veya kişi ara...',
                    hintStyle: TextStyle(color: AppColors.hintText),
                    prefixIcon: Icon(Icons.search,
                        color: AppColors.lightNeonPurple),
                    filled: true,
                    fillColor: AppColors.surfaceColor,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(
                          color: AppColors.primaryNeonPurple, width: 1),
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                // Trending Tags
                Text(
                  '🔥 Popüler Etiketler',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primaryText,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: _trendingTags.map((tag) {
                    return ActionChip(
                      label: Text(tag,
                          style: TextStyle(
                              color: AppColors.lightNeonPurple,
                              fontWeight: FontWeight.w600)),
                      backgroundColor: AppColors.surfaceColor,
                      side: BorderSide(
                          color: AppColors.lightGray, width: 1),
                      onPressed: () {
                        _searchController.text = tag;
                        _onSearchChanged(tag);
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 24),

                // Users Section (Eşleşen Kullanıcılar veya Önerilenler)
                Builder(
                  builder: (context) {
                    final displayUsers = query.isNotEmpty
                        ? _matchedUsers
                        : data.allUsers.where((u) => u.uid != data.currentUser.uid).take(6).toList();

                    if (displayUsers.isEmpty && query.isEmpty) {
                      return const SizedBox.shrink();
                    }

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              query.isNotEmpty
                                  ? '👥 Kullanıcılar (${_matchedUsers.length})'
                                  : '✨ Tanıyor Olabileceğin Kişiler',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: AppColors.primaryText,
                              ),
                            ),
                            if (_searchingUsers) ...[
                              const SizedBox(width: 10),
                              SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation(
                                      AppColors.lightNeonPurple),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 10),
                        if (displayUsers.isEmpty && !_searchingUsers)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(16),
                            margin: const EdgeInsets.only(bottom: 20),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceColor,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              'Eşleşen kullanıcı bulunamadı.',
                              style: TextStyle(color: AppColors.hintText, fontSize: 13),
                            ),
                          )
                        else
                          Container(
                            margin: const EdgeInsets.only(bottom: 24),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceColor,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                  color: AppColors.lightGray.withOpacity(0.5)),
                            ),
                            child: ListView.separated(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: displayUsers.length,
                              separatorBuilder: (_, __) =>
                                  Divider(color: AppColors.lightGray, height: 1),
                              itemBuilder: (context, i) {
                                final u = displayUsers[i];
                                final hasAvatar = u.profileImageUrl != null &&
                                    u.profileImageUrl!.isNotEmpty;

                                return ListTile(
                                  leading: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      Container(
                                        width: 44,
                                        height: 44,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: AppColors.primaryNeonPurple.withOpacity(0.5),
                                            width: 1.5,
                                          ),
                                        ),
                                        child: ClipOval(
                                          child: hasAvatar
                                              ? GhostMediaView(
                                                  imageSource: u.profileImageUrl!,
                                                  width: 44,
                                                  height: 44,
                                                  fit: BoxFit.cover,
                                                )
                                              : Container(
                                                  color: AppColors.primaryNeonPurple,
                                                  alignment: Alignment.center,
                                                  child: Text(
                                                    u.fullName.isNotEmpty
                                                        ? u.fullName[0].toUpperCase()
                                                        : '?',
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontWeight: FontWeight.bold,
                                                      fontSize: 16,
                                                    ),
                                                  ),
                                                ),
                                        ),
                                      ),
                                      if (u.isOnline)
                                        Positioned(
                                          bottom: 0,
                                          right: 0,
                                          child: Container(
                                            width: 12,
                                            height: 12,
                                            decoration: BoxDecoration(
                                              color: AppColors.onlineIndicator,
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: AppColors.surfaceColor,
                                                width: 2,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  title: Text(
                                    u.fullName,
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w600),
                                  ),
                                  subtitle: Text(
                                    '@${u.username}',
                                    style: TextStyle(
                                        color: AppColors.hintText, fontSize: 12),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Builder(
                                        builder: (context) {
                                          final isMutual = data.isMutualFollow(u.uid);
                                          final iFollow = data.isFollowing(u.uid);
                                          final followsMe = data.isFollower(u.uid);

                                          if (isMutual) {
                                            return Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                                              margin: const EdgeInsets.only(right: 6),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF10B981).withOpacity(0.15),
                                                borderRadius: BorderRadius.circular(8),
                                                border: Border.all(color: const Color(0xFF10B981), width: 0.8),
                                              ),
                                              child: const Text('GT 🤝',
                                                  style: TextStyle(color: Color(0xFF10B981), fontSize: 11, fontWeight: FontWeight.bold)),
                                            );
                                          }

                                          return TextButton(
                                            onPressed: () => data.toggleFollow(u.uid),
                                            style: TextButton.styleFrom(
                                              backgroundColor: iFollow
                                                  ? AppColors.lightGray
                                                  : (followsMe ? const Color(0xFF10B981) : AppColors.primaryNeonPurple),
                                              foregroundColor: Colors.white,
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                              minimumSize: Size.zero,
                                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                            ),
                                            child: Text(
                                              iFollow
                                                  ? 'Takipten Çık'
                                                  : (followsMe ? 'Geri Takip (GT)' : 'Takip Et'),
                                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                                            ),
                                          );
                                        },
                                      ),
                                      const SizedBox(width: 4),
                                      IconButton(
                                        onPressed: () {
                                          data.addContact(u);
                                          widget.onOpenChat();
                                        },
                                        icon: Icon(Icons.chat_bubble_rounded, size: 18, color: AppColors.lightNeonPurple),
                                        tooltip: 'Mesaj',
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                      ],
                    );
                  },
                ),

                // Results Section
                Text(
                  query.isEmpty
                      ? 'Tüm Gönderiler'
                      : 'Gönderi Sonuçları (${filteredPosts.length})',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primaryText,
                  ),
                ),
                const SizedBox(height: 14),

                if (filteredPosts.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(32),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceColor,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Center(
                      child: Text(
                        'Aramanızla eşleşen bir sonuç bulunamadı.',
                        style: TextStyle(color: AppColors.hintText),
                      ),
                    ),
                  )
                else
                  ListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: filteredPosts.length,
                    itemBuilder: (context, index) {
                      final p = filteredPosts[index];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceColor,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                              color: AppColors.lightGray.withOpacity(0.5)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 16,
                                  backgroundColor: AppColors.primaryNeonPurple,
                                  child: Text(
                                    p.authorName.isNotEmpty
                                        ? p.authorName.substring(0, 1)
                                        : 'G',
                                    style: const TextStyle(
                                        color: Colors.white, fontSize: 12),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  p.authorName,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '@${p.authorUsername}',
                                  style: TextStyle(
                                      color: AppColors.hintText, fontSize: 12),
                                ),
                                const Spacer(),
                                if (p.tag != null)
                                  Text(
                                    p.tag!,
                                    style: TextStyle(
                                      color: AppColors.lightNeonPurple,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 12,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              p.content,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 14),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
