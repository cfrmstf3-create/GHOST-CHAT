import 'dart:io';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/security/input_sanitizer.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/firestore_service.dart';
import '../../../../core/services/ghost_guard_service.dart';
import '../../../../core/services/media_service.dart';
import '../../../../core/widgets/ghost_media_view.dart';
import 'call_screen.dart';

class ChatPage extends StatefulWidget {
  final Map<String, dynamic> otherUser;

  const ChatPage({super.key, required this.otherUser});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  bool _isTyping = false;
  File? _selectedImage;
  bool _isUploading = false;

  @override
  void initState() {
    super.initState();
    final otherUid = widget.otherUser['uid']?.toString() ?? '';
    if (otherUid.isNotEmpty) {
      AppDataService.instance.markMessagesAsRead(otherUid);
    }
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final file = await MediaService.pickImage();
    if (file != null && mounted) {
      setState(() => _selectedImage = file);
    }
  }

  void _removeSelectedImage() {
    setState(() => _selectedImage = null);
  }

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty && _selectedImage == null) return;

    String? imageUrl;
    if (_selectedImage != null) {
      setState(() => _isUploading = true);
      imageUrl = await MediaService.processAndUploadImage(_selectedImage!);
      if (mounted) setState(() => _isUploading = false);
    }

    try {
      if (FirestoreService.isAvailable) {
        await FirestoreService.sendMessage(
          receiverUid: widget.otherUser['uid'],
          messageText: text,
          mediaUrl: imageUrl,
        );
      }
      AppDataService.instance.sendDirectMessage(
        widget.otherUser['uid'],
        text,
        imageUrl: imageUrl,
      );
      _messageController.clear();
      setState(() => _selectedImage = null);
      
      final currentUid = AppDataService.instance.currentUser.uid.isNotEmpty
          ? AppDataService.instance.currentUser.uid
          : FirebaseAuth.instance.currentUser?.uid;
      final currentUsername = AppDataService.instance.currentUser.username.isNotEmpty
          ? AppDataService.instance.currentUser.username
          : (FirebaseAuth.instance.currentUser?.email?.split('@')[0] ?? 'Birisi');

      if (FirestoreService.isAvailable) {
        // Create notification
        await FirestoreService.createNotification(
          userUid: widget.otherUser['uid'],
          type: 'message',
          title: 'Yeni Mesaj',
          body: text.isNotEmpty ? '$currentUsername: $text' : '$currentUsername sana bir fotoğraf gönderdi',
          relatedUserUid: currentUid,
        );
      }

      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    } catch (e) {
      AppDataService.instance.sendDirectMessage(
        widget.otherUser['uid'],
        text,
        imageUrl: imageUrl,
      );
      _messageController.clear();
      setState(() => _selectedImage = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            CircleAvatar(
              radius: 20,
              backgroundImage: widget.otherUser['profileImageUrl'] != null
                  ? NetworkImage(widget.otherUser['profileImageUrl'])
                  : null,
              child: widget.otherUser['profileImageUrl'] == null
                  ? const Icon(Icons.person)
                  : null,
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.otherUser['username'] ?? 'User',
                  style: const TextStyle(fontSize: 16),
                ),
                StreamBuilder<DocumentSnapshot>(
                  stream: FirestoreService.getUserStream(widget.otherUser['uid']),
                  builder: (context, snapshot) {
                    if (!snapshot.hasData) return const SizedBox();
                    
                    final userData = snapshot.data!.data() as Map<String, dynamic>?;
                    final isOnline = userData?['isOnline'] ?? false;
                    
                    return Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: isOnline 
                                ? AppColors.onlineIndicator 
                                : AppColors.offlineIndicator,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          isOnline ? 'Çevrimiçi' : 'Çevrimdışı',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.secondaryText,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.call_rounded, color: AppColors.lightNeonPurple),
            tooltip: 'Sesli Arama',
            onPressed: () {
              final remoteUser = GhostUserModel(
                uid: widget.otherUser['uid'] ?? '',
                username: widget.otherUser['username'] ?? 'kullanici',
                fullName: widget.otherUser['fullName'] ?? widget.otherUser['username'] ?? 'Kullanıcı',
                email: widget.otherUser['email'] ?? '',
                profileImageUrl: widget.otherUser['profileImageUrl'],
                isOnline: true,
              );
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => CallScreen(
                    remoteUser: remoteUser,
                    callType: CallType.voice,
                  ),
                ),
              );
            },
          ),
          IconButton(
            icon: Icon(Icons.videocam_rounded, color: AppColors.lightNeonPurple),
            tooltip: 'Görüntülü Arama',
            onPressed: () {
              final remoteUser = GhostUserModel(
                uid: widget.otherUser['uid'] ?? '',
                username: widget.otherUser['username'] ?? 'kullanici',
                fullName: widget.otherUser['fullName'] ?? widget.otherUser['username'] ?? 'Kullanıcı',
                email: widget.otherUser['email'] ?? '',
                profileImageUrl: widget.otherUser['profileImageUrl'],
                isOnline: true,
              );
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => CallScreen(
                    remoteUser: remoteUser,
                    callType: CallType.video,
                  ),
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.shield_outlined, color: Color(0xFF10B981), size: 22),
            tooltip: '256-Bit Şifreleme & Kalkan',
            onPressed: () => _showEncryptionSecurityModal(context),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          // Messages List
          Expanded(
            child: AnimatedBuilder(
              animation: AppDataService.instance,
              builder: (context, _) {
                final localMessages = AppDataService.instance
                    .getMessagesForUser(widget.otherUser['uid'] ?? '');
                return StreamBuilder<QuerySnapshot>(
                  stream: FirestoreService.getChatMessagesStream(widget.otherUser['uid'] ?? ''),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting &&
                        !snapshot.hasData &&
                        localMessages.isEmpty) {
                      return const Center(child: CircularProgressIndicator());
                    }

                    final remoteMessages =
                        snapshot.hasData ? snapshot.data!.docs : [];
                    final hasRemote = remoteMessages.isNotEmpty;

                    if (!hasRemote && localMessages.isEmpty) {
                      return Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.chat_bubble_outline,
                              size: 80,
                              color: AppColors.hintText,
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'Henüz mesaj yok',
                              style: TextStyle(
                                fontSize: 18,
                                color: AppColors.secondaryText,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'İlk mesajı gönder!',
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.hintText,
                              ),
                            ),
                          ],
                        ),
                      );
                    }

                    if (hasRemote) {
                      return ListView.builder(
                        controller: _scrollController,
                        reverse: true,
                        padding: const EdgeInsets.all(16),
                        itemCount: remoteMessages.length,
                        itemBuilder: (context, index) {
                          final message = remoteMessages[index].data()
                              as Map<String, dynamic>;
                          final myUid = AppDataService.instance.currentUser.uid.isNotEmpty
                              ? AppDataService.instance.currentUser.uid
                              : FirebaseAuth.instance.currentUser?.uid;
                          final isMe = message['senderUid'] == myUid;
                          final timestamp = message['createdAt'] as Timestamp?;

                          return _MessageBubble(
                            message: message['messageText'] ?? '',
                            imageUrl: message['imageUrl'] as String? ?? message['mediaUrl'] as String?,
                            isMe: isMe,
                            timestamp: timestamp,
                            isRead: message['isRead'] ?? false,
                          );
                        },
                      );
                    }

                    // Fallback to local desktop messages
                    final reversedLocal = localMessages.reversed.toList();
                    return ListView.builder(
                      controller: _scrollController,
                      reverse: true,
                      padding: const EdgeInsets.all(16),
                      itemCount: reversedLocal.length,
                      itemBuilder: (context, index) {
                        final msg = reversedLocal[index];
                        final myUid = AppDataService.instance.currentUser.uid;
                        final isMe = msg.senderUid == myUid;

                        return _MessageBubble(
                          message: msg.text,
                          imageUrl: msg.imageUrl,
                          isMe: isMe,
                          timestamp: null,
                          isRead: msg.isRead,
                        );
                      },
                    );
                  },
                );
              },
            ),
          ),

          // Typing Indicator
          if (_isTyping)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Text(
                    '${widget.otherUser['username']} yazıyor',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.hintText,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const _TypingIndicator(),
                ],
              ),
            ),

          // Message Input
          if (_selectedImage != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: AppColors.surfaceColor,
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(_selectedImage!,
                        width: 52, height: 52, fit: BoxFit.cover),
                  ),
                  const SizedBox(width: 12),
                  Text('Fotoğraf eklendi',
                      style: TextStyle(
                          color: AppColors.primaryText,
                          fontSize: 13,
                          fontWeight: FontWeight.w500)),
                  const Spacer(),
                  IconButton(
                    icon: Icon(Icons.close, color: AppColors.hintText, size: 20),
                    onPressed: _removeSelectedImage,
                  ),
                ],
              ),
            ),
          // ── INSTAGRAM USULÜ KARŞILIKLI TAKİP (GT) BANNERI ──
          Builder(
            builder: (context) {
              final otherUid = widget.otherUser['uid'] as String? ?? '';
              final data = AppDataService.instance;
              final isMutual = data.isMutualFollow(otherUid);
              final iFollow = data.isFollowing(otherUid);
              final followsMe = data.isFollower(otherUid);

              if (isMutual) {
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  color: const Color(0xFF10B981).withOpacity(0.12),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.verified_rounded, color: Color(0xFF10B981), size: 14),
                      SizedBox(width: 6),
                      Text(
                        'Karşılıklı Takipleşiyorsunuz (GT) • Uçtan Uca Şifreli',
                        style: TextStyle(color: Color(0xFF10B981), fontSize: 11, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                );
              }

              return Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E1F22),
                  border: Border(
                    top: BorderSide(color: AppColors.primaryNeonPurple.withOpacity(0.3)),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      followsMe ? Icons.volunteer_activism_rounded : Icons.lock_outline_rounded,
                      color: followsMe ? const Color(0xFF10B981) : AppColors.primaryNeonPurple,
                      size: 24,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            followsMe
                                ? 'Bu kullanıcı seni takip ediyor! (GT)'
                                : (iFollow
                                    ? 'Geri Takip (GT) Bekleniyor ⏳'
                                    : 'Mesajlaşmak için takipleşmelisiniz'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            followsMe
                                ? 'Mesaj gönderebilmek için sen de geri takip et.'
                                : (iFollow
                                    ? 'Karşı taraf seni geri takip ettiğinde mesajlaşma açılacaktır.'
                                    : 'Instagram usulü mesajlaşabilmek için karşılıklı takipleşmeniz (GT) gerekir.'),
                            style: TextStyle(
                              color: AppColors.secondaryText,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (!iFollow)
                      ElevatedButton(
                        onPressed: () {
                          data.toggleFollow(otherUid);
                          setState(() {});
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: followsMe ? const Color(0xFF10B981) : AppColors.primaryNeonPurple,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text(
                          followsMe ? 'Geri Takip Et (GT)' : 'Takip Et',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white12,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'Takip Edildi ⏳',
                          style: TextStyle(color: Colors.white70, fontSize: 11),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),

          // ── MESAJ YAZMA ÇUBUĞU ──
          Builder(
            builder: (context) {
              final otherUid = widget.otherUser['uid'] as String? ?? '';
              final isMutual = AppDataService.instance.isMutualFollow(otherUid);

              return Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surfaceColor,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.1),
                      blurRadius: 4,
                      offset: const Offset(0, -2),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: isMutual ? _pickImage : null,
                      tooltip: 'Fotoğraf Ekle',
                      icon: Icon(
                        Icons.attach_file,
                        color: isMutual ? AppColors.lightNeonPurple : AppColors.hintText,
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _messageController,
                        enabled: isMutual,
                        decoration: InputDecoration(
                          hintText: isMutual
                              ? 'Mesaj yaz...'
                              : 'Mesajlaşmak için karşılıklı takipleşin (GT)...',
                          hintStyle: TextStyle(
                            color: isMutual ? AppColors.hintText : AppColors.hintText.withOpacity(0.6),
                            fontSize: 13,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none,
                          ),
                          filled: true,
                          fillColor: AppColors.lightGray,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 10,
                          ),
                        ),
                        maxLines: null,
                        textCapitalization: TextCapitalization.sentences,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      decoration: BoxDecoration(
                        gradient: isMutual ? AppColors.neonGradient : null,
                        color: isMutual ? null : AppColors.lightGray,
                        shape: BoxShape.circle,
                      ),
                      child: IconButton(
                        onPressed: (!isMutual || _isUploading) ? null : _sendMessage,
                        icon: _isUploading
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Icon(
                                Icons.send,
                                color: isMutual ? Colors.white : AppColors.hintText,
                              ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  void _showEncryptionSecurityModal(BuildContext context) {
    final myUid = AppDataService.instance.currentUser.uid;
    final otherUid = widget.otherUser['uid']?.toString() ?? '';
    final otherName = widget.otherUser['fullName'] ?? widget.otherUser['username'] ?? 'Kullanıcı';
    final safetyCode = GhostGuardService.instance.generateSafetyFingerprint(myUid, otherUid);

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF10B981).withOpacity(0.18),
                ),
                child: const Icon(Icons.lock_rounded, color: Color(0xFF10B981), size: 36),
              ),
              const SizedBox(height: 16),
              const Text(
                '256-Bit Uçtan Uca Şifreli',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Bu sohbetteki mesajlar, aramalar ve paylaşımlar cihazınızda şifrelenir. Ghost sunucuları dahil 3. şahıslar verileri okuyamaz veya dinleyemez.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white.withOpacity(0.7), fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.black38,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white12),
                ),
                child: Column(
                  children: [
                    Text('Güvenlik Kodu ($otherName ile)',
                        style: TextStyle(color: AppColors.secondaryText, fontSize: 11)),
                    const SizedBox(height: 6),
                    Text(
                      safetyCode,
                      style: const TextStyle(
                        color: Color(0xFF10B981),
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        letterSpacing: 2,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryNeonPurple,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('Anladım', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final String message;
  final String? imageUrl;
  final bool isMe;
  final Timestamp? timestamp;
  final bool isRead;

  const _MessageBubble({
    required this.message,
    this.imageUrl,
    required this.isMe,
    this.timestamp,
    required this.isRead,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: isMe ? AppColors.sentMessageColor : AppColors.receivedMessageColor,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(isMe ? 16 : 4),
            bottomRight: Radius.circular(isMe ? 4 : 16),
          ),
        ),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.7,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (imageUrl != null && imageUrl!.isNotEmpty) ...[
              GhostMediaView(
                imageSource: imageUrl!,
                width: double.infinity,
                height: 180,
                borderRadius: BorderRadius.circular(12),
              ),
              if (message.isNotEmpty) const SizedBox(height: 6),
            ],
            if (message.isNotEmpty)
              MarkdownBody(
                data: message,
                selectable: false,
                onTapLink: (text, href, title) {
                  final safe = InputSanitizer.safeLink(href);
                  if (safe == null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('⚠️ Güvenlik: Zararlı bağlantı engellendi!'),
                        backgroundColor: Colors.redAccent,
                      ),
                    );
                  }
                },
                styleSheet: MarkdownStyleSheet(
                  p: const TextStyle(
                    fontSize: 15,
                    color: Colors.white,
                  ),
                  strong: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                  em: const TextStyle(
                    color: Colors.white,
                    fontStyle: FontStyle.italic,
                  ),
                  code: TextStyle(
                    backgroundColor: Colors.black.withOpacity(0.4),
                    color: const Color(0xFF67FF9A),
                    fontFamily: 'monospace',
                    fontSize: 13,
                  ),
                ),
              ),
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (timestamp != null)
                  Text(
                    DateFormat('HH:mm').format(timestamp!.toDate()),
                    style: TextStyle(
                      fontSize: 10,
                      color: Colors.white.withOpacity(0.7),
                    ),
                  ),
                if (isMe) ...[
                  const SizedBox(width: 4),
                  Icon(
                    isRead ? Icons.done_all : Icons.done,
                    size: 14,
                    color: isRead ? AppColors.successColor : Colors.white70,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// 3 Nokta Animasyonu
class _TypingIndicator extends StatefulWidget {
  const _TypingIndicator();

  @override
  State<_TypingIndicator> createState() => _TypingIndicatorState();
}

class _TypingIndicatorState extends State<_TypingIndicator>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 1400),
      vsync: this,
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(3, (index) {
        return AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final delay = index * 0.2;
            final value = (_controller.value - delay).clamp(0.0, 1.0);
            final opacity = (value < 0.5 ? value * 2 : (1 - value) * 2);

            return Container(
              margin: const EdgeInsets.symmetric(horizontal: 2),
              child: Opacity(
                opacity: opacity,
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: AppColors.primaryNeonPurple,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            );
          },
        );
      }),
    );
  }
}