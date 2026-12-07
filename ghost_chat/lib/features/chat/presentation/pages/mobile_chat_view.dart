import 'package:flutter/material.dart';

import '../../../../core/chat/search_text.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import 'chat_page.dart';

class MobileChatView extends StatefulWidget {
  final bool showAppBar;
  const MobileChatView({super.key, this.showAppBar = false});

  @override
  State<MobileChatView> createState() => _MobileChatViewState();
}

class _MobileChatViewState extends State<MobileChatView> {
  final TextEditingController _searchCtrl = TextEditingController();
  int _activeTab = 0; // 0: Tümü, 1: Takipleşenler (GT)

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final pendingPeer = AppDataService.instance.takePendingChatPeerUid();
      if (pendingPeer == null || pendingPeer.isEmpty) return;
      final user = AppDataService.instance.findUserByUid(pendingPeer);
      if (user != null) {
        _openChatWith(context, user);
      }
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openChatWith(BuildContext context, GhostUserModel user) {
    AppDataService.instance.addContact(user);
    AppDataService.instance.markMessagesAsRead(user.uid);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatPage(
          otherUser: {
            'uid': user.uid,
            'username': user.username,
            'fullName': user.fullName,
            'email': user.email,
            'profileImageUrl': user.profileImageUrl,
          },
        ),
      ),
    );
  }

  Future<void> _showNewChatModal(BuildContext context, AppDataService data,
      {String initialQuery = ''}) async {
    final selected = await showModalBottomSheet<GhostUserModel>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.only(
            top: 10,
            left: 16,
            right: 16,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.veryLightGray,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Yeni Sohbet',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryText,
                        ),
                      ),
                    ),
                    GhostIconButton(
                      icon: Icons.close_rounded,
                      size: 36,
                      tooltip: 'Kapat',
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ChatUserPicker(
                  maxListHeight: 280,
                  initialQuery: initialQuery,
                  onSelected: (u) => Navigator.pop(ctx, u),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (selected == null || !mounted) return;
    _openChatWith(this.context, selected);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final myUid = data.currentUser.uid;
        final allContacts = data.chatContacts();

        // Filtreleme
        final onlineCount = allContacts.where((u) => u.isOnline).length;
        final query = _searchCtrl.text.trim();
        final tokens = SearchText.tokens(query);
        final filtered = allContacts.where((u) {
          if (_activeTab == 1 && !u.isOnline) return false;
          if (_activeTab == 2 && !data.isMutualFollow(u.uid)) return false;
          if (tokens.isEmpty) return true;
          return chatContactMatches(data, u, tokens);
        }).toList();

        // Aktif sohbetleri son mesaj tarihine göre sırala
        filtered.sort((a, b) {
          final msgsA = data.getMessagesForUser(a.uid);
          final msgsB = data.getMessagesForUser(b.uid);
          final timeA = msgsA.isNotEmpty
              ? msgsA.last.timestamp
              : DateTime.fromMillisecondsSinceEpoch(0);
          final timeB = msgsB.isNotEmpty
              ? msgsB.last.timestamp
              : DateTime.fromMillisecondsSinceEpoch(0);
          return timeB.compareTo(timeA);
        });

        // Çevrimiçi / GT arkadaşlar şeridi (Önce çevrim içi olanlar)
        final onlineUsers = allContacts.where((u) => u.isOnline).toList();
        final onlineMutuals = [
          ...onlineUsers,
          ...allContacts
              .where((u) => !u.isOnline && data.isMutualFollow(u.uid)),
        ];

        return Scaffold(
          backgroundColor: AppColors.backgroundColor,
          floatingActionButton: FloatingActionButton(
            backgroundColor: AppColors.primaryNeonPurple,
            foregroundColor: Colors.white,
            elevation: 2,
            highlightElevation: 4,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.lg)),
            tooltip: 'Yeni Sohbet',
            onPressed: () => _showNewChatModal(context, data),
            child: const Icon(Icons.edit_rounded, size: 22),
          ),
          appBar: widget.showAppBar
              ? AppBar(
                  backgroundColor: AppColors.surfaceColor,
                  surfaceTintColor: Colors.transparent,
                  elevation: 0,
                  scrolledUnderElevation: 0,
                  shape:
                      Border(bottom: BorderSide(color: AppColors.borderColor)),
                  title: Text(
                    'Sohbetler',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primaryText,
                      height: 1.2,
                    ),
                  ),
                  actions: [
                    GhostIconButton(
                      icon: Icons.edit_square,
                      tooltip: 'Yeni Sohbet',
                      onPressed: () => _showNewChatModal(context, data),
                    ),
                    const SizedBox(width: 8),
                  ],
                )
              : null,
          body: Column(
            children: [
              // Arama çubuğu
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: GhostSearchField(
                  controller: _searchCtrl,
                  hint: 'Sohbetlerde veya kişilerde ara',
                  onChanged: (_) => setState(() {}),
                ),
              ),

              // Hızlı sohbet şeridi (çevrimiçi / GT)
              if (onlineMutuals.isNotEmpty && query.isEmpty)
                SizedBox(
                  height: 92,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    itemCount: onlineMutuals.length,
                    itemBuilder: (_, i) {
                      final u = onlineMutuals[i];
                      final isGT = data.isMutualFollow(u.uid);
                      final name = u.fullName.trim().isNotEmpty
                          ? u.fullName
                          : u.username;
                      return InkWell(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        onTap: () => _openChatWith(context, u),
                        child: SizedBox(
                          width: 66,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              GhostAvatar(
                                imageUrl: u.profileImageUrl,
                                name: name,
                                size: 50,
                                showRing: isGT,
                                isOnline: u.isOnline ? true : null,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                name.split(' ').first,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppColors.secondaryText,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),

              // Sekme seçici: [Tümü] | [Çevrimiçi (N)] | [Takipleşenler (GT)]
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _buildFilterChip('Tümü', 0),
                      const SizedBox(width: 8),
                      _buildFilterChip('Çevrimiçi ($onlineCount)', 1,
                          hasOnlineDot: true),
                      const SizedBox(width: 8),
                      _buildFilterChip('Takipleşenler (GT)', 2),
                    ],
                  ),
                ),
              ),

              // Sohbet listesi
              Expanded(
                child: filtered.isEmpty && !data.hasCompletedInitialSync
                    ? const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 24,
                              height: 24,
                              child:
                                  CircularProgressIndicator(strokeWidth: 2.4),
                            ),
                            SizedBox(height: 14),
                            Text('Sohbetler eşitleniyor…'),
                          ],
                        ),
                      )
                    : filtered.isEmpty
                        ? GhostEmptyState(
                            icon: query.isNotEmpty
                                ? Icons.search_off_rounded
                                : Icons.chat_bubble_outline_rounded,
                            title: query.isNotEmpty
                                ? 'Sonuç bulunamadı'
                                : 'Henüz sohbet yok',
                            message: query.isNotEmpty
                                ? '"${_searchCtrl.text.trim()}" sohbetlerinde bulunamadı.'
                                : (_activeTab == 1
                                    ? 'Karşılıklı takipleştiğin kimse yok. Keşfet sekmesinden kullanıcıları takip edebilirsin.'
                                    : 'Yeni bir sohbet başlatmak için sağ alttaki butona dokun.'),
                            action: query.isNotEmpty
                                ? GhostButton(
                                    label: 'Yeni Kişi Ara',
                                    icon: Icons.person_search_rounded,
                                    compact: true,
                                    onPressed: () => _showNewChatModal(
                                        context, data,
                                        initialQuery: _searchCtrl.text.trim()),
                                  )
                                : null,
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(8, 0, 8, 96),
                            itemCount: filtered.length,
                            itemBuilder: (context, index) {
                              final user = filtered[index];
                              final messages =
                                  data.getMessagesForUser(user.uid);
                              final lastMsg =
                                  messages.isNotEmpty ? messages.last : null;
                              final isGT = data.isMutualFollow(user.uid);
                              final preview = lastMsg != null
                                  ? chatPreviewText(lastMsg, myUid)
                                  : '';

                              return ChatConversationTile(
                                user: user,
                                avatarSize: 50,
                                preview: preview.isNotEmpty
                                    ? preview
                                    : (isGT
                                        ? 'Karşılıklı takipleşiyorsunuz · Mesaj yaz'
                                        : 'Mesajlaşmak için dokun'),
                                previewIsPlaceholder: preview.isEmpty,
                                time: lastMsg != null
                                    ? chatListTime(lastMsg.timestamp)
                                    : '',
                                unread: data.unreadCount(user.uid),
                                isMutual: isGT,
                                onTap: () => _openChatWith(context, user),
                              );
                            },
                          ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFilterChip(String label, int index,
      {bool hasOnlineDot = false}) {
    final isSelected = _activeTab == index;
    return Material(
      color: isSelected ? AppColors.accentSoft : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.pill),
        side: BorderSide(
            color: isSelected ? Colors.transparent : AppColors.borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => setState(() => _activeTab = index),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasOnlineDot) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0xFF10B981),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  color: isSelected
                      ? AppColors.primaryNeonPurple
                      : AppColors.secondaryText,
                  fontSize: 12.5,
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
