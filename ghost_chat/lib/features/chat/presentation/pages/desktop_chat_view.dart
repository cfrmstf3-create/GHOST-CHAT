import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/security/input_sanitizer.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/media_service.dart';
import '../../../../core/services/offline_sync_service.dart';
import '../../../../core/services/rich_presence_service.dart';
import '../../../../core/services/global_shortcut_service.dart';
import '../../../../core/widgets/ghost_media_view.dart';
import '../../../../core/widgets/ghost_media_gallery_dialog.dart';
import 'call_screen.dart';

class DesktopChatView extends StatefulWidget {
  const DesktopChatView({super.key});

  @override
  State<DesktopChatView> createState() => _DesktopChatViewState();
}

class _DesktopChatViewState extends State<DesktopChatView> {
  String? _selectedUserUid;
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  final _searchController = TextEditingController();
  final _inputFocusNode = FocusNode();
  File? _selectedChatImage;
  bool _isUploadingMedia = false;
  bool _showEmojiPicker = false;

  int _messageLimit = 40;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (_scrollController.hasClients && _scrollController.position.pixels <= 60) {
      if (_selectedUserUid != null) {
        final total = AppDataService.instance.getMessagesForUser(_selectedUserUid!).length;
        if (_messageLimit < total) {
          setState(() {
            _messageLimit = (_messageLimit + 40).clamp(40, total);
          });
        }
      }
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _messageController.dispose();
    _scrollController.dispose();
    _searchController.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  /// Konuşmayı seç, taslağı yükle, mesajları okundu yap, en alta scroll et.
  void _selectUser(String uid) {
    // Önceki kullanıcının taslağını kaydet
    if (_selectedUserUid != null && _messageController.text.trim().isNotEmpty) {
      OfflineSyncService.instance.saveDraft(_selectedUserUid!, _messageController.text);
    }

    setState(() {
      _selectedUserUid = uid;
      _messageLimit = 40;
    });

    // Yeni kullanıcının taslağını geri getir
    final draft = OfflineSyncService.instance.getDraft(uid);
    _messageController.text = draft;

    AppDataService.instance.markMessagesAsRead(uid);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  Future<void> _pickImage() async {
    final file = await MediaService.pickImage();
    if (file != null && mounted) {
      setState(() => _selectedChatImage = file);
    }
  }

  void _removeSelectedImage() {
    setState(() => _selectedChatImage = null);
  }

  Future<void> _sendMessage() async {
    if (_selectedUserUid == null || _selectedUserUid!.isEmpty) return;

    final isMutual = AppDataService.instance.isMutualFollow(_selectedUserUid!);
    if (!isMutual) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('⚠️ Mesaj gönderebilmek için Instagram tarzı karşılıklı takipleşmeniz (GT) gerekmektedir.'),
          backgroundColor: AppColors.surfaceColor,
        ),
      );
      return;
    }

    final text = _messageController.text.trim();
    if (text.isEmpty && _selectedChatImage == null) return;

    String? imageUrl;
    if (_selectedChatImage != null) {
      setState(() => _isUploadingMedia = true);
      imageUrl = await MediaService.processAndUploadImage(_selectedChatImage!);
      if (mounted) setState(() => _isUploadingMedia = false);
    }

    AppDataService.instance.sendDirectMessage(
      _selectedUserUid!,
      text,
      imageUrl: imageUrl,
    );
    _messageController.clear();
    OfflineSyncService.instance.clearDraft(_selectedUserUid!);
    setState(() => _selectedChatImage = null);

    Future.delayed(const Duration(milliseconds: 80), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _showMessageContextMenu(
      BuildContext context, Offset tapPosition, GhostChatMessage msg, bool isMe) {
    final RenderBox overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox;
    final relativePosition = RelativeRect.fromRect(
      tapPosition & const Size(40, 40),
      Offset.zero & overlay.size,
    );

    showMenu(
      context: context,
      position: relativePosition,
      color: const Color(0xFF2B2D31),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      elevation: 8,
      items: [
        PopupMenuItem(
          onTap: () {
            Clipboard.setData(ClipboardData(text: msg.text));
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Mesaj panoya kopyalandı 📋'),
                duration: Duration(seconds: 2),
                backgroundColor: AppColors.surfaceColor,
              ),
            );
          },
          child: const Row(
            children: [
              Icon(Icons.copy_rounded, color: Colors.white70, size: 18),
              SizedBox(width: 10),
              Text('Metni Kopyala',
                  style: TextStyle(color: Colors.white, fontSize: 13)),
            ],
          ),
        ),
        PopupMenuItem(
          onTap: () {
            final quoteText =
                msg.text.split('\n').map((l) => '> $l').join('\n');
            _messageController.text =
                '$quoteText\n${_messageController.text}';
            _messageController.selection = TextSelection.fromPosition(
              TextPosition(offset: _messageController.text.length),
            );
            _inputFocusNode.requestFocus();
          },
          child: const Row(
            children: [
              Icon(Icons.reply_rounded, color: Colors.white70, size: 18),
              SizedBox(width: 10),
              Text('Alıntı Yap / Yanıtla',
                  style: TextStyle(color: Colors.white, fontSize: 13)),
            ],
          ),
        ),
        if (msg.imageUrl != null && msg.imageUrl!.isNotEmpty)
          PopupMenuItem(
            onTap: () {
              Clipboard.setData(ClipboardData(text: msg.imageUrl!));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Görsel bağlantısı kopyalandı 🖼️'),
                  duration: Duration(seconds: 2),
                  backgroundColor: AppColors.surfaceColor,
                ),
              );
            },
            child: const Row(
              children: [
                Icon(Icons.image_outlined, color: Colors.white70, size: 18),
                SizedBox(width: 10),
                Text('Görsel Linkini Kopyala',
                    style: TextStyle(color: Colors.white, fontSize: 13)),
              ],
            ),
          ),
      ],
    );
  }

  void _showNewChatDialog(BuildContext context, AppDataService data) {
    final searchCtrl = TextEditingController();
    List<GhostUserModel> results = [];

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surfaceColor,
          title: Row(
            children: [
              Icon(Icons.person_add_alt_1_rounded,
                  color: AppColors.lightNeonPurple),
              SizedBox(width: 8),
              Text('Yeni Sohbet Başlat',
                  style: TextStyle(color: Colors.white)),
            ],
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Kullanıcı adı veya isim ile arayın:',
                  style: TextStyle(
                      color: AppColors.secondaryText, fontSize: 13),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: searchCtrl,
                  autofocus: true,
                  style: const TextStyle(color: Colors.white),
                  onChanged: (val) async {
                    final searchRes = await data.searchUsers(val);
                    setDialogState(() {
                      results = searchRes;
                    });
                  },
                  decoration: InputDecoration(
                    labelText: 'Ara...',
                    labelStyle: TextStyle(color: AppColors.hintText),
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                ),
                if (results.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: results.length,
                      itemBuilder: (_, i) {
                        final u = results[i];
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor: _avatarColor(u.username),
                            child: Text(
                              u.fullName.isNotEmpty
                                  ? u.fullName[0].toUpperCase()
                                  : '?',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold),
                            ),
                          ),
                          title: Text(u.fullName,
                              style:
                                  TextStyle(color: AppColors.primaryText)),
                          subtitle: Text('@${u.username}',
                              style: TextStyle(
                                  color: AppColors.hintText, fontSize: 12)),
                          onTap: () {
                            data.addContact(u);
                            Navigator.pop(ctx);
                            _selectUser(u.uid);
                          },
                        );
                      },
                    ),
                  ),
                ] else if (searchCtrl.text.trim().isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Center(
                    child: Text(
                      'Kayıtlı kullanıcı bulunamadı.',
                      style: TextStyle(
                          color: AppColors.secondaryText, fontSize: 13),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('İptal',
                  style: TextStyle(color: AppColors.hintText)),
            ),
          ],
        ),
      ),
    );
  }

  /// Kullanıcı adından deterministik renk üretir.
  Color _avatarColor(String seed) {
    const colors = [
      Color(0xFF7C3AED),
      Color(0xFF2563EB),
      Color(0xFF059669),
      Color(0xFFD97706),
      Color(0xFFDC2626),
      Color(0xFF7C3AED),
      Color(0xFF0891B2),
    ];
    final idx = seed.codeUnits.fold(0, (a, b) => a + b) % colors.length;
    return colors[idx];
  }

  /// Tarihi insan dostu biçimde gösterir (Bugün / Dün / gün.ay.yıl).
  String _dateLabel(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(dt.year, dt.month, dt.day);
    final diff = today.difference(d).inDays;
    if (diff == 0) return 'Bugün';
    if (diff == 1) return 'Dün';
    return '${dt.day.toString().padLeft(2, '0')}.${dt.month.toString().padLeft(2, '0')}.${dt.year}';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final allContacts = data.allUsers;

        final filteredContacts = allContacts.where((u) {
          final query = _searchController.text.trim().toLowerCase();
          if (query.isEmpty) return true;
          return u.fullName.toLowerCase().contains(query) ||
              u.username.toLowerCase().contains(query);
        }).toList();

        // İlk konuşmayı otomatik seç
        if (_selectedUserUid == null && filteredContacts.isNotEmpty) {
          _selectedUserUid = filteredContacts.first.uid;
        }

        final selectedContact = allContacts.firstWhere(
          (u) => u.uid == _selectedUserUid,
          orElse: () => GhostUserModel(
            uid: _selectedUserUid ?? 'unknown',
            username: _selectedUserUid ?? 'kullanici',
            fullName: _selectedUserUid ?? 'Kullanıcı',
            email: '',
          ),
        );

        final allMessages = _selectedUserUid != null
            ? data.getMessagesForUser(_selectedUserUid!)
            : <GhostChatMessage>[];
        final messages = allMessages.length > _messageLimit
            ? allMessages.sublist(allMessages.length - _messageLimit)
            : allMessages;

        return Scaffold(
          backgroundColor: AppColors.backgroundColor,
          body: Row(
            children: [
              // ── Sol Panel: Sohbet Listesi ──────────────────────────
              Container(
                width: 320,
                decoration: BoxDecoration(
                  color: AppColors.surfaceColor,
                  border: Border(
                    right:
                        BorderSide(color: AppColors.lightGray, width: 1),
                  ),
                ),
                child: Column(
                  children: [
                    // Header
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment:
                                MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Sohbetler',
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.primaryText,
                                ),
                              ),
                              ElevatedButton.icon(
                                onPressed: () =>
                                    _showNewChatDialog(context, data),
                                icon: const Icon(Icons.add, size: 16),
                                label: const Text('Yeni'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor:
                                      AppColors.primaryNeonPurple,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 8),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _searchController,
                            onChanged: (_) => setState(() {}),
                            style: TextStyle(
                                color: AppColors.primaryText,
                                fontSize: 13),
                            decoration: InputDecoration(
                              hintText: 'Sohbet veya kişi ara...',
                              hintStyle: TextStyle(
                                  color: AppColors.hintText),
                              prefixIcon: Icon(Icons.search,
                                  size: 18,
                                  color: AppColors.hintText),
                              filled: true,
                              fillColor: AppColors.darkGray,
                              contentPadding:
                                  const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 8),
                              border: OutlineInputBorder(
                                borderRadius:
                                    BorderRadius.circular(10),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Divider(
                        color: AppColors.lightGray, height: 1),

                    // Sohbet Listesi
                    Expanded(
                      child: filteredContacts.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisAlignment:
                                      MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                        Icons
                                            .chat_bubble_outline_rounded,
                                        size: 40,
                                        color: AppColors.hintText),
                                    const SizedBox(height: 12),
                                    const Text(
                                      'Henüz bir sohbet yok',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '"Yeni" butonuna basarak ilk sohbetini başlat.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          color:
                                              AppColors.secondaryText,
                                          fontSize: 12),
                                    ),
                                    const SizedBox(height: 14),
                                    OutlinedButton.icon(
                                      onPressed: () =>
                                          _showNewChatDialog(
                                              context, data),
                                      icon: const Icon(Icons.add,
                                          size: 16),
                                      label: const Text(
                                          'Sohbet Başlat'),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor:
                                            AppColors.lightNeonPurple,
                                        side: BorderSide(
                                            color: AppColors
                                                .primaryNeonPurple),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : ListView.builder(
                              itemCount: filteredContacts.length,
                              itemBuilder: (context, index) {
                                final contact =
                                    filteredContacts[index];
                                final isSelected =
                                    contact.uid == _selectedUserUid;
                                final userMsgs = data
                                    .getMessagesForUser(contact.uid);
                                final lastMsg = userMsgs.isNotEmpty
                                    ? userMsgs.last.text
                                    : 'Sohbeti başlatın...';
                                final lastTime = userMsgs.isNotEmpty
                                    ? _formatTime(
                                        userMsgs.last.timestamp)
                                    : '';
                                final unread =
                                    data.unreadCount(contact.uid);

                                return Material(
                                  color: isSelected
                                      ? AppColors.primaryNeonPurple
                                          .withOpacity(0.18)
                                      : Colors.transparent,
                                  child: InkWell(
                                    onTap: () =>
                                        _selectUser(contact.uid),
                                    child: Container(
                                      padding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 10),
                                      decoration: BoxDecoration(
                                        border: isSelected
                                            ? Border(
                                                left: BorderSide(
                                                  color: AppColors
                                                      .primaryNeonPurple,
                                                  width: 3,
                                                ),
                                              )
                                            : null,
                                      ),
                                      child: Row(
                                        children: [
                                          // Avatar
                                          Stack(
                                            children: [
                                              CircleAvatar(
                                                radius: 22,
                                                backgroundColor:
                                                    _avatarColor(
                                                        contact
                                                            .username),
                                                child: Text(
                                                  contact.fullName
                                                          .isNotEmpty
                                                      ? contact
                                                          .fullName[0]
                                                          .toUpperCase()
                                                      : '?',
                                                  style:
                                                      const TextStyle(
                                                    color: Colors.white,
                                                    fontWeight:
                                                        FontWeight.bold,
                                                    fontSize: 16,
                                                  ),
                                                ),
                                              ),
                                              // Çevrimiçi nokta
                                              if (contact.isOnline)
                                                Positioned(
                                                  right: 0,
                                                  bottom: 0,
                                                  child: Container(
                                                    width: 11,
                                                    height: 11,
                                                    decoration:
                                                        BoxDecoration(
                                                      color: AppColors
                                                          .onlineIndicator,
                                                      shape: BoxShape
                                                          .circle,
                                                      border: Border.all(
                                                          color: AppColors
                                                              .surfaceColor,
                                                          width: 2),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                          const SizedBox(width: 10),
                                          // İsim + Son mesaj
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment
                                                      .start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Expanded(
                                                      child: Text(
                                                        contact.fullName,
                                                        overflow:
                                                            TextOverflow
                                                                .ellipsis,
                                                        style: TextStyle(
                                                          fontWeight:
                                                              unread > 0
                                                                  ? FontWeight
                                                                      .bold
                                                                  : FontWeight
                                                                      .w600,
                                                          color: AppColors
                                                              .primaryText,
                                                          fontSize: 14,
                                                        ),
                                                      ),
                                                    ),
                                                    Text(
                                                      lastTime,
                                                      style:
                                                          TextStyle(
                                                        fontSize: 10,
                                                        color: AppColors
                                                            .hintText,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 3),
                                                Row(
                                                  children: [
                                                    Expanded(
                                                      child: Text(
                                                        lastMsg,
                                                        maxLines: 1,
                                                        overflow:
                                                            TextOverflow
                                                                .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 12,
                                                          color: unread >
                                                                  0
                                                              ? AppColors
                                                                  .primaryText
                                                              : AppColors
                                                                  .secondaryText,
                                                          fontWeight:
                                                              unread > 0
                                                                  ? FontWeight
                                                                      .w600
                                                                  : FontWeight
                                                                      .normal,
                                                        ),
                                                      ),
                                                    ),
                                                    if (unread > 0)
                                                      Container(
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                                horizontal:
                                                                    6,
                                                                vertical:
                                                                    2),
                                                        decoration:
                                                            BoxDecoration(
                                                          color: Colors
                                                              .redAccent,
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(
                                                                      10),
                                                        ),
                                                        child: Text(
                                                          '$unread',
                                                          style:
                                                              const TextStyle(
                                                            color: Colors
                                                                .white,
                                                            fontSize: 11,
                                                            fontWeight:
                                                                FontWeight
                                                                    .bold,
                                                          ),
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
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),

              // ── Sağ Panel: Aktif Sohbet ────────────────────────────
              Expanded(
                child: _selectedUserUid == null
                    ? Center(
                        child: Text(
                          'Soldan bir kişi seçin veya yeni sohbet başlatın.',
                          style: TextStyle(color: AppColors.hintText),
                        ),
                      )
                    : Column(
                        children: [
                          // Başlık
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 24, vertical: 12),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceColor,
                              border: Border(
                                bottom: BorderSide(
                                    color: AppColors.lightGray,
                                    width: 1),
                              ),
                            ),
                            child: Row(
                              children: [
                                Stack(
                                  children: [
                                    CircleAvatar(
                                      radius: 20,
                                      backgroundColor: _avatarColor(
                                          selectedContact.username),
                                      child: Text(
                                        selectedContact.fullName
                                                .isNotEmpty
                                            ? selectedContact
                                                .fullName[0]
                                                .toUpperCase()
                                            : '?',
                                        style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight:
                                                FontWeight.bold),
                                      ),
                                    ),
                                    if (selectedContact.isOnline)
                                      Positioned(
                                        right: 0,
                                        bottom: 0,
                                        child: Container(
                                          width: 10,
                                          height: 10,
                                          decoration: BoxDecoration(
                                            color:
                                                AppColors.onlineIndicator,
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                                color:
                                                    AppColors.surfaceColor,
                                                width: 2),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Text(
                                            selectedContact.fullName,
                                            style: TextStyle(
                                              color: AppColors.primaryText,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 16,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: AppColors.primaryNeonPurple.withOpacity(0.18),
                                              borderRadius: BorderRadius.circular(6),
                                              border: Border.all(color: AppColors.primaryNeonPurple.withOpacity(0.4)),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(Icons.lock_rounded, size: 11, color: AppColors.lightNeonPurple),
                                                SizedBox(width: 4),
                                                Text('E2EE 🔒', style: TextStyle(color: AppColors.lightNeonPurple, fontSize: 10, fontWeight: FontWeight.w600)),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      AnimatedBuilder(
                                        animation: RichPresenceService.instance,
                                        builder: (context, _) {
                                          final act = RichPresenceService.instance.currentActivity;
                                          return Text(
                                            selectedContact.isOnline
                                                ? '${act.icon} ${act.title}'
                                                : '@${selectedContact.username}',
                                            style: TextStyle(
                                              color: selectedContact.isOnline
                                                  ? AppColors.onlineIndicator
                                                  : AppColors.hintText,
                                              fontSize: 12,
                                            ),
                                          );
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                                Tooltip(
                                  message: 'Sesli Arama',
                                  child: IconButton(
                                    icon: Icon(Icons.call_rounded,
                                        color:
                                            AppColors.lightNeonPurple),
                                    onPressed: () {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => CallScreen(
                                            remoteUser: selectedContact,
                                            callType: CallType.voice,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                                Tooltip(
                                  message: 'Görüntülü Arama',
                                  child: Container(
                                    margin:
                                        const EdgeInsets.only(right: 4),
                                    decoration: BoxDecoration(
                                      gradient: AppColors.neonGradient,
                                      borderRadius:
                                          BorderRadius.circular(8),
                                    ),
                                    child: IconButton(
                                      icon: const Icon(
                                          Icons.videocam_rounded,
                                          color: Colors.white),
                                      onPressed: () {
                                        Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) => CallScreen(
                                              remoteUser: selectedContact,
                                              callType: CallType.video,
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // Mesajlar
                          Expanded(
                            child: Container(
                              color: AppColors.backgroundColor,
                              child: messages.isEmpty
                                  ? Center(
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                              Icons.waving_hand_rounded,
                                              size: 40,
                                              color: AppColors
                                                  .lightNeonPurple),
                                          const SizedBox(height: 12),
                                          Text(
                                            '${selectedContact.fullName} ile henüz mesajlaşmadınız',
                                            style: const TextStyle(
                                                color: Colors.white,
                                                fontWeight:
                                                    FontWeight.bold),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            'İlk mesajı gönderin!',
                                            style: TextStyle(
                                                color:
                                                    AppColors.secondaryText,
                                                fontSize: 13),
                                          ),
                                        ],
                                      ),
                                    )
                                  : ListView.builder(
                                      controller: _scrollController,
                                      padding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 24,
                                              vertical: 16),
                                      itemCount: messages.length,
                                      itemBuilder: (context, index) {
                                        final msg = messages[index];
                                        final isMe = msg.senderUid ==
                                            AppDataService
                                                .instance.currentUser.uid;

                                        // Tarih ayırıcı
                                        final showDate = index == 0 ||
                                            _dateLabel(msg.timestamp) !=
                                                _dateLabel(messages[
                                                        index - 1]
                                                    .timestamp);

                                        return Column(
                                          children: [
                                            if (showDate)
                                              _buildDateDivider(
                                                  msg.timestamp),
                                            _buildMessageBubble(
                                                msg, isMe),
                                          ],
                                        );
                                      },
                                    ),
                            ),
                          ),

                          // Seçilen Görsel Önizleme Barı
                          if (_selectedChatImage != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 8),
                              color: AppColors.surfaceColor,
                              child: Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Image.file(_selectedChatImage!,
                                        width: 56, height: 56, fit: BoxFit.cover),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    'Fotoğraf seçildi',
                                    style: TextStyle(
                                        color: AppColors.primaryText,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500),
                                  ),
                                  const Spacer(),
                                  IconButton(
                                    icon: Icon(Icons.close,
                                        color: AppColors.hintText, size: 20),
                                    onPressed: _removeSelectedImage,
                                    tooltip: 'Kaldır',
                                  ),
                                ],
                              ),
                            ),

                          // Instagram Tarzı Karşılıklı Takip (GT) Bannerı
                          Builder(
                            builder: (context) {
                              final isMutual = data.isMutualFollow(selectedContact.uid);
                              final iFollow = data.isFollowing(selectedContact.uid);
                              final followsMe = data.isFollower(selectedContact.uid);

                              if (isMutual) {
                                return Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(vertical: 3),
                                  color: const Color(0xFF10B981).withOpacity(0.1),
                                  child: const Center(
                                    child: Text(
                                      '🤝 Karşılıklı Takipleşiyorsunuz (GT) • Uçtan Uca Şifreli',
                                      style: TextStyle(color: Color(0xFF10B981), fontSize: 11, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                );
                              }

                              return Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                color: const Color(0xFF1E1F22),
                                child: Row(
                                  children: [
                                    Icon(
                                      followsMe ? Icons.volunteer_activism_rounded : Icons.lock_outline_rounded,
                                      color: followsMe ? const Color(0xFF10B981) : AppColors.primaryNeonPurple,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        followsMe
                                            ? 'Bu kullanıcı seni takip ediyor! Mesajlaşabilmek için sen de geri takip et (GT).'
                                            : (iFollow
                                                ? 'Karşı tarafın geri takip etmesi (GT) bekleniyor ⏳'
                                                : 'Mesajlaşabilmek için karşılıklı takipleşmeniz (GT) gerekir.'),
                                        style: const TextStyle(color: Colors.white70, fontSize: 12),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    if (!iFollow)
                                      ElevatedButton(
                                        onPressed: () => data.toggleFollow(selectedContact.uid),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: followsMe ? const Color(0xFF10B981) : AppColors.primaryNeonPurple,
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                          minimumSize: Size.zero,
                                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        child: Text(followsMe ? 'Geri Takip Et' : 'Takip Et', style: const TextStyle(fontSize: 11)),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),

                          // Input alanı
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 10),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceColor,
                              border: Border(
                                top: BorderSide(
                                    color: AppColors.lightGray,
                                    width: 1),
                              ),
                            ),
                            child: Row(
                              children: [
                                // Fotoğraf / Dosya Ekle butonu
                                IconButton(
                                  icon: Icon(
                                      Icons.attach_file_rounded,
                                      color: AppColors.lightNeonPurple),
                                  onPressed: _pickImage,
                                  tooltip: 'Fotoğraf Ekle',
                                ),
                                // Emoji butonu
                                IconButton(
                                  icon: Icon(
                                      _showEmojiPicker
                                          ? Icons.keyboard_rounded
                                          : Icons.emoji_emotions_outlined,
                                      color: _showEmojiPicker
                                          ? AppColors.primaryNeonPurple
                                          : AppColors.hintText),
                                  onPressed: () {
                                    setState(
                                        () => _showEmojiPicker = !_showEmojiPicker);
                                  },
                                  tooltip: _showEmojiPicker
                                      ? 'Klavyeye Dön'
                                      : 'Emoji',
                                ),
                                // Bas-Konuş (PTT) Butonu
                                AnimatedBuilder(
                                  animation: GlobalShortcutService.instance,
                                  builder: (context, _) {
                                    final isPtt = GlobalShortcutService.instance.isPushToTalkEnabled;
                                    final isTalking = GlobalShortcutService.instance.isTalking;
                                    return IconButton(
                                      icon: Icon(
                                        isPtt
                                            ? (isTalking ? Icons.mic : Icons.mic_off)
                                            : Icons.mic_none_rounded,
                                        color: isTalking
                                            ? Colors.greenAccent
                                            : (isPtt ? AppColors.warningColor : AppColors.hintText),
                                      ),
                                      tooltip: isPtt
                                          ? (isTalking
                                              ? 'Konuşuyorsunuz (Alt basılı)'
                                              : 'Bas-Konuş Aktif (Alt tuşuna basılı tutun)')
                                          : 'Bas-Konuş Modunu Aç (Alt)',
                                      onPressed: () {
                                        GlobalShortcutService.instance.setPushToTalkEnabled(!isPtt);
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(
                                            content: Text(!isPtt
                                                ? '🎙️ Bas-Konuş Aktif! [Alt] tuşuna basılı tutarak konuşabilirsiniz.'
                                                : '🎙️ Normal Mikrofon moduna geçildi.'),
                                            duration: const Duration(seconds: 2),
                                            backgroundColor: AppColors.surfaceColor,
                                          ),
                                        );
                                      },
                                    );
                                  },
                                ),
                                const SizedBox(width: 4),
                                // Mesaj alanı
                                Expanded(
                                  child: Focus(
                                    focusNode: _inputFocusNode,
                                    onKeyEvent: (node, event) {
                                      if (event is KeyDownEvent &&
                                          event.logicalKey ==
                                              LogicalKeyboardKey.enter &&
                                          !HardwareKeyboard
                                              .instance.isShiftPressed) {
                                        _sendMessage();
                                        return KeyEventResult.handled;
                                      }
                                      return KeyEventResult.ignored;
                                    },
                                    child: TextField(
                                      controller: _messageController,
                                      maxLines: null,
                                      style: TextStyle(
                                          color: AppColors.primaryText),
                                      decoration: InputDecoration(
                                        hintText:
                                            '@${selectedContact.username} ile sohbet...',
                                        hintStyle: TextStyle(
                                            color: AppColors.hintText,
                                            fontSize: 13),
                                        filled: true,
                                        fillColor: AppColors.darkGray,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                                horizontal: 16,
                                                vertical: 12),
                                        border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(24),
                                          borderSide: BorderSide.none,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                // Gönder butonu — Telegram tarzı yuvarlak
                                Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    borderRadius:
                                        BorderRadius.circular(24),
                                    onTap: _isUploadingMedia ? null : _sendMessage,
                                    child: Ink(
                                      decoration: BoxDecoration(
                                        gradient: AppColors.neonGradient,
                                        shape: BoxShape.circle,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: _isUploadingMedia
                                            ? const SizedBox(
                                                width: 20,
                                                height: 20,
                                                child: CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                  color: Colors.white,
                                                ),
                                              )
                                            : const Icon(Icons.send_rounded,
                                                color: Colors.white,
                                                size: 20),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (_showEmojiPicker)
                            SizedBox(
                              height: 260,
                              child: EmojiPicker(
                                textEditingController: _messageController,
                                config: Config(
                                  height: 260,
                                  checkPlatformCompatibility: false,
                                  emojiViewConfig: EmojiViewConfig(
                                    backgroundColor: AppColors.surfaceColor,
                                    columns: 8,
                                  ),
                                  categoryViewConfig: CategoryViewConfig(
                                    backgroundColor: AppColors.surfaceColor,
                                    iconColor: AppColors.hintText,
                                    iconColorSelected: AppColors.primaryNeonPurple,
                                    indicatorColor: AppColors.primaryNeonPurple,
                                  ),
                                  bottomActionBarConfig: const BottomActionBarConfig(
                                    enabled: false,
                                  ),
                                  searchViewConfig: SearchViewConfig(
                                    backgroundColor: AppColors.surfaceColor,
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
      },
    );
  }

  Widget _buildDateDivider(DateTime dt) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Expanded(
              child: Divider(color: AppColors.lightGray, height: 1)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              _dateLabel(dt),
              style: TextStyle(
                color: AppColors.hintText,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
              child: Divider(color: AppColors.lightGray, height: 1)),
        ],
      ),
    );
  }

  Widget _buildMessageBubble(GhostChatMessage msg, bool isMe) {
    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onSecondaryTapDown: (details) =>
            _showMessageContextMenu(context, details.globalPosition, msg, isMe),
        onLongPressStart: (details) =>
            _showMessageContextMenu(context, details.globalPosition, msg, isMe),
        child: Container(
          margin: const EdgeInsets.only(bottom: 6),
          constraints: const BoxConstraints(maxWidth: 520),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: isMe
                ? AppColors.primaryNeonPurple.withOpacity(0.92)
                : const Color(0xFF2B2D31), // Discord mesaj balonu rengi
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(16),
              topRight: const Radius.circular(16),
              bottomLeft: Radius.circular(isMe ? 16 : 4),
              bottomRight: Radius.circular(isMe ? 4 : 16),
            ),
            border: Border.all(
              color: isMe
                  ? AppColors.primaryNeonPurple
                  : AppColors.lightGray.withOpacity(0.3),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: isMe
                    ? AppColors.primaryNeonPurple.withOpacity(0.25)
                    : Colors.black.withOpacity(0.2),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment:
                isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              if (msg.imageUrl != null && msg.imageUrl!.isNotEmpty) ...[
                GestureDetector(
                  onTap: () => GhostMediaGalleryDialog.show(
                    context,
                    imageUrl: msg.imageUrl!,
                    title: 'Paylaşılan Medya',
                  ),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GhostMediaView(
                      imageSource: msg.imageUrl!,
                      width: 320,
                      height: 200,
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                if (msg.text.isNotEmpty) const SizedBox(height: 8),
              ],
              if (msg.text.isNotEmpty)
                MarkdownBody(
                  data: msg.text,
                  selectable: false,
                  onTapLink: (text, href, title) {
                    final safe = InputSanitizer.safeLink(href);
                    if (safe == null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('⚠️ Güvenlik: Şüpheli veya zararlı bağlantı engellendi!'),
                          backgroundColor: Colors.redAccent,
                        ),
                      );
                    } else {
                      Clipboard.setData(ClipboardData(text: safe.toString()));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Bağlantı kopyalandı: '),
                          backgroundColor: AppColors.surfaceColor,
                        ),
                      );
                    }
                  },
                  styleSheet: MarkdownStyleSheet(
                    p: const TextStyle(
                      color: Colors.white,
                      fontSize: 14.5,
                      height: 1.35,
                    ),
                    strong: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                    em: const TextStyle(
                      color: Colors.white,
                      fontStyle: FontStyle.italic,
                    ),
                    del: const TextStyle(
                      color: Colors.white70,
                      decoration: TextDecoration.lineThrough,
                    ),
                    code: TextStyle(
                      backgroundColor: Colors.black.withOpacity(0.4),
                      color: const Color(0xFF67FF9A),
                      fontFamily: 'monospace',
                      fontSize: 13,
                    ),
                    codeblockDecoration: BoxDecoration(
                      color: const Color(0xFF1E1F22),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: AppColors.lightGray.withOpacity(0.4),
                      ),
                    ),
                    blockquote: TextStyle(
                      color: Colors.white.withOpacity(0.85),
                      fontStyle: FontStyle.italic,
                    ),
                    blockquoteDecoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.2),
                      borderRadius:
                          const BorderRadius.horizontal(right: Radius.circular(4)),
                      border: Border(
                        left: BorderSide(
                          color: AppColors.primaryNeonPurple,
                          width: 3,
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _formatTime(msg.timestamp),
                    style: TextStyle(
                      fontSize: 10,
                      color: Colors.white.withOpacity(0.7),
                    ),
                  ),
                  if (isMe) ...[
                    const SizedBox(width: 4),
                    Icon(
                      msg.isRead ? Icons.done_all : Icons.done,
                      size: 13,
                      color: msg.isRead
                          ? Colors.lightBlueAccent
                          : Colors.white70,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatTime(DateTime dt) {
    final hour = dt.hour.toString().padLeft(2, '0');
    final minute = dt.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }
}
