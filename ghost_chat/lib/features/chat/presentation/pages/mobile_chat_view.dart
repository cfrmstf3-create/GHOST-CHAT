import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import 'chat_page.dart';

class MobileChatView extends StatefulWidget {
  const MobileChatView({super.key});

  @override
  State<MobileChatView> createState() => _MobileChatViewState();
}

class _MobileChatViewState extends State<MobileChatView> {
  final TextEditingController _searchCtrl = TextEditingController();
  int _activeTab = 0; // 0: Tümü, 1: Takipleşenler (GT)

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Color _avatarColor(String key) {
    final colors = [
      AppColors.primaryNeonPurple,
      const Color(0xFF00F0FF),
      const Color(0xFFFF007F),
      const Color(0xFF6366F1),
      const Color(0xFF10B981),
      const Color(0xFFF59E0B),
    ];
    return colors[key.hashCode.abs() % colors.length];
  }

  String _formatTime(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final msgDate = DateTime(dt.year, dt.month, dt.day);
    if (today == msgDate) {
      return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    }
    if (today.difference(msgDate).inDays == 1) return 'Dün';
    return '${dt.day}.${dt.month}';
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

  void _showNewChatModal(BuildContext context, AppDataService data) {
    final searchCtrl = TextEditingController();
    List<GhostUserModel> results = [];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final mutualFriends = data.allUsers
                .where((u) => u.uid != data.currentUser.uid && data.isMutualFollow(u.uid))
                .toList();

            return Padding(
              padding: EdgeInsets.only(
                top: 16,
                left: 20,
                right: 20,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Yeni Sohbet Başlat',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primaryText,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, color: AppColors.hintText),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: searchCtrl,
                    style: const TextStyle(color: Colors.white),
                    onChanged: (val) async {
                      if (val.trim().isEmpty) {
                        setModalState(() => results = []);
                        return;
                      }
                      final res = await data.searchUsers(val);
                      setModalState(() => results = res);
                    },
                    decoration: InputDecoration(
                      hintText: 'Kullanıcı adı veya isim ile ara...',
                      hintStyle: const TextStyle(color: AppColors.hintText, fontSize: 14),
                      prefixIcon: const Icon(Icons.search_rounded, color: AppColors.primaryNeonPurple),
                      filled: true,
                      fillColor: AppColors.backgroundColor,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (results.isNotEmpty) ...[
                    const Text(
                      'Arama Sonuçları',
                      style: TextStyle(color: AppColors.secondaryText, fontSize: 13, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 250),
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: results.length,
                        itemBuilder: (_, i) {
                          final u = results[i];
                          final isGT = data.isMutualFollow(u.uid);
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: CircleAvatar(
                              backgroundColor: _avatarColor(u.username),
                              backgroundImage: u.profileImageUrl != null
                                  ? NetworkImage(u.profileImageUrl!)
                                  : null,
                              child: u.profileImageUrl == null
                                  ? Text(u.fullName.isNotEmpty ? u.fullName[0].toUpperCase() : '?',
                                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))
                                  : null,
                            ),
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(u.fullName,
                                      style: const TextStyle(color: AppColors.primaryText, fontWeight: FontWeight.bold)),
                                ),
                                if (isGT)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF10B981).withOpacity(0.2),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: const Color(0xFF10B981), width: 0.8),
                                    ),
                                    child: const Text('GT 🤝', style: TextStyle(color: Color(0xFF10B981), fontSize: 10, fontWeight: FontWeight.bold)),
                                  ),
                              ],
                            ),
                            subtitle: Text('@${u.username}', style: const TextStyle(color: AppColors.hintText, fontSize: 12)),
                            onTap: () {
                              Navigator.pop(ctx);
                              _openChatWith(context, u);
                            },
                          );
                        },
                      ),
                    ),
                  ] else ...[
                    const Text(
                      'Takipleştiğin Kişiler (GT)',
                      style: TextStyle(color: AppColors.secondaryText, fontSize: 13, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    if (mutualFriends.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: Text(
                            'Henüz karşılıklı takipleştiğin (GT) kimse yok.\nKeşfet sekmesinden kullanıcıları takip et!',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppColors.hintText, fontSize: 13, height: 1.4),
                          ),
                        ),
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 220),
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: mutualFriends.length,
                          itemBuilder: (_, i) {
                            final u = mutualFriends[i];
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: CircleAvatar(
                                backgroundColor: _avatarColor(u.username),
                                backgroundImage: u.profileImageUrl != null
                                    ? NetworkImage(u.profileImageUrl!)
                                    : null,
                                child: u.profileImageUrl == null
                                    ? Text(u.fullName.isNotEmpty ? u.fullName[0].toUpperCase() : '?',
                                        style: const TextStyle(color: Colors.white))
                                    : null,
                              ),
                              title: Text(u.fullName, style: const TextStyle(color: AppColors.primaryText, fontWeight: FontWeight.w600)),
                              subtitle: Text('@${u.username}', style: const TextStyle(color: AppColors.hintText, fontSize: 12)),
                              trailing: const Icon(Icons.arrow_forward_ios_rounded, color: AppColors.hintText, size: 14),
                              onTap: () {
                                Navigator.pop(ctx);
                                _openChatWith(context, u);
                              },
                            );
                          },
                        ),
                      ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final myUid = data.currentUser.uid;
        final allContacts = data.allUsers.where((u) => u.uid != myUid).toList();

        // Filtreleme
        final query = _searchCtrl.text.trim().toLowerCase();
        final filtered = allContacts.where((u) {
          if (_activeTab == 1 && !data.isMutualFollow(u.uid)) return false;
          if (query.isEmpty) return true;
          return u.fullName.toLowerCase().contains(query) ||
              u.username.toLowerCase().contains(query);
        }).toList();

        // Aktif sohbetleri son mesaj tarihine göre sırala
        filtered.sort((a, b) {
          final msgsA = data.getMessagesForUser(a.uid);
          final msgsB = data.getMessagesForUser(b.uid);
          final timeA = msgsA.isNotEmpty ? msgsA.last.timestamp : DateTime.fromMillisecondsSinceEpoch(0);
          final timeB = msgsB.isNotEmpty ? msgsB.last.timestamp : DateTime.fromMillisecondsSinceEpoch(0);
          return timeB.compareTo(timeA);
        });

        // Çevrimiçi / GT arkadaşlar strip'i
        final onlineMutuals = allContacts.where((u) => u.isOnline || data.isMutualFollow(u.uid)).toList();

        return Scaffold(
          backgroundColor: AppColors.backgroundColor,
          appBar: AppBar(
            backgroundColor: AppColors.surfaceColor,
            elevation: 0,
            title: ShaderMask(
              shaderCallback: (bounds) => AppColors.neonGradient.createShader(bounds),
              child: const Text(
                'Sohbetler',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.5,
                  color: Colors.white,
                ),
              ),
            ),
            actions: [
              IconButton(
                icon: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    gradient: AppColors.neonGradient,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.add, color: Colors.white, size: 20),
                ),
                tooltip: 'Yeni Sohbet',
                onPressed: () => _showNewChatModal(context, data),
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: Column(
            children: [
              // Arama Çubuğu
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: TextField(
                  controller: _searchCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Sohbetlerde veya kişilerde ara...',
                    hintStyle: const TextStyle(color: AppColors.hintText, fontSize: 13),
                    prefixIcon: const Icon(Icons.search_rounded, color: AppColors.hintText, size: 20),
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, color: AppColors.hintText, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() {});
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: AppColors.surfaceColor,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: AppColors.lightGray.withOpacity(0.5)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: AppColors.lightGray.withOpacity(0.5)),
                    ),
                  ),
                ),
              ),

              // Instagram Tarzı Hikaye / Hızlı Sohbet Strip'i
              if (onlineMutuals.isNotEmpty)
                SizedBox(
                  height: 95,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: onlineMutuals.length,
                    itemBuilder: (_, i) {
                      final u = onlineMutuals[i];
                      final isGT = data.isMutualFollow(u.uid);
                      return GestureDetector(
                        onTap: () => _openChatWith(context, u),
                        child: Container(
                          width: 68,
                          margin: const EdgeInsets.only(right: 12),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Stack(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(2.5),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: isGT
                                          ? AppColors.neonGradient
                                          : const LinearGradient(colors: [Color(0xFF3B82F6), Color(0xFF10B981)]),
                                    ),
                                    child: CircleAvatar(
                                      radius: 24,
                                      backgroundColor: AppColors.surfaceColor,
                                      backgroundImage: u.profileImageUrl != null
                                          ? NetworkImage(u.profileImageUrl!)
                                          : null,
                                      child: u.profileImageUrl == null
                                          ? Text(
                                              u.fullName.isNotEmpty ? u.fullName[0].toUpperCase() : '?',
                                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                                            )
                                          : null,
                                    ),
                                  ),
                                  if (u.isOnline)
                                    Positioned(
                                      right: 2,
                                      bottom: 2,
                                      child: Container(
                                        width: 12,
                                        height: 12,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF10B981),
                                          shape: BoxShape.circle,
                                          border: Border.all(color: AppColors.backgroundColor, width: 2),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 5),
                              Text(
                                u.fullName.split(' ').first,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: AppColors.primaryText, fontSize: 11, fontWeight: FontWeight.w500),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),

              // Sekme Seçici: [Tümü] | [Takipleşenler (GT)]
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Row(
                  children: [
                    _buildFilterChip('Tüm Sohbetler', 0),
                    const SizedBox(width: 8),
                    _buildFilterChip('🤝 Takipleşenler (GT)', 1),
                  ],
                ),
              ),

              // Sohbet Listesi
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              query.isNotEmpty ? Icons.search_off_rounded : Icons.chat_bubble_outline_rounded,
                              size: 56,
                              color: AppColors.hintText.withOpacity(0.5),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              query.isNotEmpty ? '"$query" sohbetlerde bulunamadı' : 'Henüz sohbet bulunmuyor',
                              style: const TextStyle(color: AppColors.secondaryText, fontSize: 16, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 8),
                            if (query.isNotEmpty)
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primaryNeonPurple,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                ),
                                icon: const Icon(Icons.person_search_rounded, size: 18),
                                label: const Text('Yeni Kişi Ara ve Sohbet Et'),
                                onPressed: () => _showNewChatModal(context, data),
                              )
                            else
                              const Text(
                                'Yeni bir sohbet başlatmak için sağ üstteki (+) butonuna dokun.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: AppColors.hintText, fontSize: 13),
                              ),
                          ],
                        ),
                      )
                    : ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => Divider(
                          height: 1,
                          color: AppColors.lightGray.withOpacity(0.3),
                          indent: 74,
                        ),
                        itemBuilder: (context, index) {
                          final user = filtered[index];
                          final messages = data.getMessagesForUser(user.uid);
                          final lastMsg = messages.isNotEmpty ? messages.last : null;
                          final unreadCount = messages.where((m) => m.senderUid == user.uid && !m.isRead).length;
                          final isGT = data.isMutualFollow(user.uid);

                          return InkWell(
                            onTap: () => _openChatWith(context, user),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              child: Row(
                                children: [
                                  // Avatar
                                  Stack(
                                    children: [
                                      CircleAvatar(
                                        radius: 26,
                                        backgroundColor: _avatarColor(user.username),
                                        backgroundImage: user.profileImageUrl != null
                                            ? NetworkImage(user.profileImageUrl!)
                                            : null,
                                        child: user.profileImageUrl == null
                                            ? Text(
                                                user.fullName.isNotEmpty ? user.fullName[0].toUpperCase() : '?',
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 18,
                                                ),
                                              )
                                            : null,
                                      ),
                                      if (user.isOnline)
                                        Positioned(
                                          right: 0,
                                          bottom: 0,
                                          child: Container(
                                            width: 14,
                                            height: 14,
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF10B981),
                                              shape: BoxShape.circle,
                                              border: Border.all(color: AppColors.surfaceColor, width: 2),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(width: 14),

                                  // İsim ve Son Mesaj
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Expanded(
                                              child: Row(
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      user.fullName,
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        color: AppColors.primaryText,
                                                        fontSize: 16,
                                                        fontWeight: unreadCount > 0 ? FontWeight.bold : FontWeight.w600,
                                                      ),
                                                    ),
                                                  ),
                                                  if (isGT) ...[
                                                    const SizedBox(width: 6),
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                                      decoration: BoxDecoration(
                                                        color: const Color(0xFF10B981).withOpacity(0.15),
                                                        borderRadius: BorderRadius.circular(4),
                                                      ),
                                                      child: const Text('GT', style: TextStyle(color: Color(0xFF10B981), fontSize: 9, fontWeight: FontWeight.bold)),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                            if (lastMsg != null)
                                              Text(
                                                _formatTime(lastMsg.timestamp),
                                                style: TextStyle(
                                                  color: unreadCount > 0 ? AppColors.primaryNeonPurple : AppColors.hintText,
                                                  fontSize: 12,
                                                  fontWeight: unreadCount > 0 ? FontWeight.bold : FontWeight.normal,
                                                ),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                lastMsg != null
                                                    ? (lastMsg.text.isNotEmpty
                                                        ? lastMsg.text
                                                        : (lastMsg.imageUrl != null ? '📷 Fotoğraf' : ''))
                                                    : (isGT ? 'Karşılıklı takipleşiyorsunuz • Mesaj yaz 💬' : 'Mesajlaşmak için dokun'),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: unreadCount > 0 ? Colors.white : AppColors.secondaryText,
                                                  fontSize: 13,
                                                  fontWeight: unreadCount > 0 ? FontWeight.w600 : FontWeight.normal,
                                                ),
                                              ),
                                            ),
                                            if (unreadCount > 0)
                                              Container(
                                                margin: const EdgeInsets.only(left: 8),
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                                decoration: BoxDecoration(
                                                  gradient: AppColors.neonGradient,
                                                  borderRadius: BorderRadius.circular(10),
                                                ),
                                                child: Text(
                                                  '$unreadCount',
                                                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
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

  Widget _buildFilterChip(String label, int index) {
    final isSelected = _activeTab == index;
    return GestureDetector(
      onTap: () => setState(() => _activeTab = index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primaryNeonPurple : AppColors.surfaceColor,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? AppColors.primaryNeonPurple : AppColors.lightGray.withOpacity(0.4),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.white : AppColors.secondaryText,
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
