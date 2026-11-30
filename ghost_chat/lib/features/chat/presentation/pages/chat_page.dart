import 'dart:io';
import 'dart:async';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/security/input_sanitizer.dart';
import '../../../../core/security/screenshot_service.dart';
import '../../../../core/security/url_security_service.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/firestore_service.dart';
import '../../../../core/services/ghost_guard_service.dart';
import '../../../../core/services/media_service.dart';
import '../../../../core/services/media_security_service.dart';
import '../../../../core/widgets/ghost_media_gallery_dialog.dart';
import '../../../../core/widgets/ghost_media_view.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../../../../core/widgets/url_warning_dialog.dart';
import 'call_screen.dart';

// =====================================================================
// SOHBET SAYFASI (mobil / dar ekran)
// =====================================================================

class ChatPage extends StatefulWidget {
  final Map<String, dynamic> otherUser;

  const ChatPage({super.key, required this.otherUser});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> with WidgetsBindingObserver {
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  final _inputFocusNode = FocusNode();
  // Karşı tarafın yazıyor durumu.
  bool _isTyping = false;
  Timer? _typingTimer;
  File? _selectedImage;
  bool _isUploading = false;

  Stream<DocumentSnapshot>? _userStream;
  late final Stream<QuerySnapshot> _messagesStream;

  // Keyboard scroll jump fix
  double _lastViewInsetBottom = 0.0;
  double _savedScrollOffset = 0.0;

  String get _otherUid => widget.otherUser['uid']?.toString() ?? '';

  String get _displayName {
    final full = widget.otherUser['fullName']?.toString() ?? '';
    if (full.trim().isNotEmpty) return full;
    return widget.otherUser['username']?.toString() ?? 'Kullanıcı';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final otherUid = _otherUid;
    if (otherUid.isNotEmpty) {
      AppDataService.instance.markMessagesAsRead(otherUid);
    }
    // Akışlar her yeniden çizimde yeniden abone olmasın diye bir kez oluşturulur.
    _userStream = FirestoreService.getUserStream(widget.otherUser['uid'] ?? '');
    _messagesStream =
        FirestoreService.getChatMessagesStream(widget.otherUser['uid'] ?? '');

    // Screenshot protection kontrolü
    if (AppDataService.instance.screenshotProtectionEnabled) {
      ScreenshotService.instance.enableScreenshotProtection();
    }

    // Bildirimden gelince mesaj listesi en alta kaydır (görünür scroll olmadan)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController
            .jumpTo(0); // ListView reverse olduğu için 0 = en yeni mesajlar
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Screenshot protection'ı devre dışı bırak
    if (AppDataService.instance.screenshotProtectionEnabled) {
      ScreenshotService.instance.disableScreenshotProtection();
    }
    _typingTimer?.cancel();
    _messageController.dispose();
    _scrollController.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    // Detect keyboard open/close to fix scroll jumping
    final bottomInset = View.of(context).viewInsets.bottom;

    if (_scrollController.hasClients) {
      // Keyboard is opening (inset increased)
      if (bottomInset > _lastViewInsetBottom) {
        _savedScrollOffset = _scrollController.offset;
      }
      // Keyboard opened or closed - adjust scroll position after frame
      else if (bottomInset != _lastViewInsetBottom) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scrollController.hasClients && mounted) {
            // If we were at bottom (offset near 0 in reverse list), stay at bottom
            if (_savedScrollOffset < 50) {
              _scrollController.jumpTo(0);
            }
          }
        });
      }
    }

    _lastViewInsetBottom = bottomInset;
  }

  // Yazıyor göstergesi — mesaj kutusu değişince çağrılır
  void _onMessageChanged(String val) {
    if (!mounted) return;
    if (val.trim().isNotEmpty && !_isTyping) {
      setState(() => _isTyping = true);
    }
    _typingTimer?.cancel();
    _typingTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _isTyping = false);
    });
    if (val.trim().isEmpty && _isTyping) {
      setState(() => _isTyping = false);
    }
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

      // Önce güvenli yükleme dene (backend ClamAV + EXIF temizleme)
      try {
        imageUrl = await MediaSecurityService.uploadSecure(_selectedImage!);
      } on BackendUnavailableException catch (e) {
        // Backend kullanılamıyor, doğrudan yükleme yap (fallback)
        debugPrint('⚠️  Güvenli yükleme başarısız, fallback kullanılıyor: $e');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                  '⚠️  Güvenli yükleme kullanılamıyor, doğrudan yükleme yapılıyor'),
              duration: Duration(seconds: 3),
              backgroundColor: Colors.orange,
            ),
          );
        }
        imageUrl = await MediaService.processAndUploadImage(_selectedImage!);
      } catch (e) {
        // Virüs, rate limit, auth hataları - fallback yapma
        if (mounted) {
          setState(() => _isUploading = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('❌ Yükleme hatası: $e'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return; // Mesajı gönderme
      }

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
      if (mounted) setState(() => _selectedImage = null);

      final currentUid = AppDataService.instance.currentUser.uid.isNotEmpty
          ? AppDataService.instance.currentUser.uid
          : FirebaseAuth.instance.currentUser?.uid;
      final currentUsername =
          AppDataService.instance.currentUser.username.isNotEmpty
              ? AppDataService.instance.currentUser.username
              : (FirebaseAuth.instance.currentUser?.email?.split('@')[0] ??
                  'Birisi');

      if (FirestoreService.isAvailable) {
        // Create notification
        await FirestoreService.createNotification(
          userUid: widget.otherUser['uid'],
          type: 'message',
          title: 'Yeni Mesaj',
          body: text.isNotEmpty
              ? '$currentUsername: $text'
              : '$currentUsername sana bir fotoğraf gönderdi',
          relatedUserUid: currentUid,
        );
      }

      if (_scrollController.hasClients) {
        // Use post frame callback to ensure scroll happens after layout
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scrollController.hasClients && mounted) {
            _scrollController.animateTo(
              0,
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOut,
            );
          }
        });
      }
    } catch (e) {
      AppDataService.instance.sendDirectMessage(
        widget.otherUser['uid'],
        text,
        imageUrl: imageUrl,
      );
      _messageController.clear();
      if (mounted) setState(() => _selectedImage = null);
    }
  }

  GhostUserModel _buildRemoteUser() {
    return GhostUserModel(
      uid: widget.otherUser['uid'] ?? '',
      username: widget.otherUser['username'] ?? 'kullanici',
      fullName: widget.otherUser['fullName'] ??
          widget.otherUser['username'] ??
          'Kullanıcı',
      email: widget.otherUser['email'] ?? '',
      profileImageUrl: widget.otherUser['profileImageUrl'],
      isOnline: true,
    );
  }

  void _startCall(CallType type) {
    final remoteUser = _buildRemoteUser();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CallScreen(
          remoteUser: remoteUser,
          callType: type,
          isIncoming: false,
        ),
      ),
    );
  }

  /// Firestore akışı yoksa yerel veriden çevrimiçi bilgisini çıkarır.
  bool _fallbackOnline() {
    final uid = _otherUid;
    for (final u in AppDataService.instance.allUsers) {
      if (u.uid == uid) return u.isOnline;
    }
    return widget.otherUser['isOnline'] == true;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor,
      appBar: _buildAppBar(context),
      body: Column(
        children: [
          // Mesaj listesi
          Expanded(
            child: AnimatedBuilder(
              animation: AppDataService.instance,
              builder: (context, _) {
                final localMessages =
                    AppDataService.instance.getMessagesForUser(_otherUid);
                return StreamBuilder<QuerySnapshot>(
                  stream: _messagesStream,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting &&
                        !snapshot.hasData &&
                        localMessages.isEmpty) {
                      return Center(
                        child: SizedBox(
                          width: 26,
                          height: 26,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: AppColors.primaryNeonPurple,
                          ),
                        ),
                      );
                    }

                    final remoteMessages = snapshot.hasData
                        ? snapshot.data!.docs
                        : <QueryDocumentSnapshot>[];
                    final hasRemote = remoteMessages.isNotEmpty;

                    if (!hasRemote && localMessages.isEmpty) {
                      return GhostEmptyState(
                        icon: Icons.waving_hand_rounded,
                        title: 'Henüz mesaj yok',
                        message:
                            '$_displayName ile ilk mesajı göndererek sohbeti başlat.',
                      );
                    }

                    final List<ChatMessageItem> items;
                    if (hasRemote) {
                      final myUid =
                          AppDataService.instance.currentUser.uid.isNotEmpty
                              ? AppDataService.instance.currentUser.uid
                              : FirebaseAuth.instance.currentUser?.uid;
                      // Akış createdAt'e göre artan sıralı gelir (kronolojik).
                      items = remoteMessages.map((doc) {
                        final message =
                            (doc.data() as Map<String, dynamic>?) ?? const {};
                        final ts = message['createdAt'];
                        final sender = message['senderUid']?.toString() ?? '';
                        return ChatMessageItem(
                          id: doc.id,
                          senderUid: sender,
                          text: (message['messageText'] ?? '').toString(),
                          imageUrl: message['imageUrl'] as String? ??
                              message['mediaUrl'] as String?,
                          isMe: sender == myUid,
                          time: ts is Timestamp ? ts.toDate() : null,
                          isRead: message['isRead'] == true,
                        );
                      }).toList();
                    } else {
                      // Yerel (masaüstü) mesajlara geri dönüş
                      final myUid = AppDataService.instance.currentUser.uid;
                      items = localMessages
                          .map((msg) => ChatMessageItem.fromLocal(msg, myUid))
                          .toList();
                    }

                    return ChatMessageList(
                      messages: items,
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                      onMessageLongPress: (item, _) =>
                          _showMobileMessageActions(item),
                    );
                  },
                );
              },
            ),
          ),

          // Yazıyor göstergesi
          if (_isTyping)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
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

          if (_selectedImage != null)
            ChatAttachmentPreview(
              file: _selectedImage!,
              uploading: _isUploading,
              onRemove: _removeSelectedImage,
            ),

          // Karşılıklı takip (GT) bandı + mesaj yazma alanı
          AnimatedBuilder(
            animation: AppDataService.instance,
            builder: (context, _) {
              final otherUid = widget.otherUser['uid'] as String? ?? '';
              final isMutual = AppDataService.instance.isMutualFollow(otherUid);
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ChatFollowBanner(
                    otherUid: otherUid,
                    onToggled: () => setState(() {}),
                  ),
                  ChatComposer(
                    controller: _messageController,
                    focusNode: _inputFocusNode,
                    enabled: isMutual,
                    sending: _isUploading,
                    hasAttachment: _selectedImage != null,
                    hint: isMutual
                        ? 'Mesaj yaz...'
                        : 'Mesajlaşmak için karşılıklı takipleşin (GT)',
                    onAttach: isMutual ? _pickImage : null,
                    onSend: _sendMessage,
                    submitOnEnter: chatIsDesktopPlatform,
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context) {
    final avatarUrl = widget.otherUser['profileImageUrl']?.toString();
    return AppBar(
      backgroundColor: AppColors.surfaceColor,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleSpacing: 0,
      toolbarHeight: 64,
      shape: Border(bottom: BorderSide(color: AppColors.borderColor)),
      iconTheme: IconThemeData(color: AppColors.primaryText),
      title: StreamBuilder<DocumentSnapshot>(
        stream: _userStream,
        builder: (context, snapshot) {
          bool isOnline;
          if (snapshot.hasData) {
            final userData = snapshot.data!.data() as Map<String, dynamic>?;
            isOnline = userData?['isOnline'] ?? false;
          } else {
            isOnline = _fallbackOnline();
          }
          return Row(
            children: [
              GhostAvatar(
                imageUrl: avatarUrl,
                name: _displayName,
                size: 40,
                isOnline: isOnline ? true : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.primaryText,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      isOnline ? 'Çevrimiçi' : 'Çevrimdışı',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: isOnline
                            ? AppColors.onlineIndicator
                            : AppColors.hintText,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
      actions: [
        GhostIconButton(
          icon: Icons.call_outlined,
          tooltip: 'Sesli Arama',
          onPressed: () => _startCall(CallType.voice),
        ),
        const SizedBox(width: 2),
        GhostIconButton(
          icon: Icons.videocam_outlined,
          tooltip: 'Görüntülü Arama',
          onPressed: () => _startCall(CallType.video),
        ),
        const SizedBox(width: 2),
        GhostIconButton(
          icon: Icons.shield_outlined,
          tooltip: '256-Bit Şifreleme & Kalkan',
          onPressed: () => _showEncryptionSecurityModal(context),
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  void _showMobileMessageActions(ChatMessageItem item) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _SheetHandle(),
              if (item.text.isNotEmpty)
                GhostListTile(
                  icon: Icons.copy_rounded,
                  title: 'Metni kopyala',
                  onTap: () {
                    Navigator.pop(ctx);
                    Clipboard.setData(ClipboardData(text: item.text));
                    showGhostToast(context, 'Mesaj panoya kopyalandı',
                        type: GhostToastType.success);
                  },
                ),
              if (item.imageUrl != null && item.imageUrl!.isNotEmpty)
                GhostListTile(
                  icon: Icons.image_outlined,
                  title: 'Görseli aç',
                  onTap: () {
                    Navigator.pop(ctx);
                    GhostMediaGalleryDialog.show(context,
                        imageUrl: item.imageUrl!, title: 'Paylaşılan Medya');
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showEncryptionSecurityModal(BuildContext context) {
    final myUid = AppDataService.instance.currentUser.uid;
    final otherUid = widget.otherUser['uid']?.toString() ?? '';
    final otherName = widget.otherUser['fullName'] ??
        widget.otherUser['username'] ??
        'Kullanıcı';
    final safetyCode =
        GhostGuardService.instance.generateSafetyFingerprint(myUid, otherUid);

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const _SheetHandle(),
                const SizedBox(height: 12),
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    color: AppColors.successColor.withOpacity(0.14),
                  ),
                  child: const Icon(Icons.lock_rounded,
                      color: AppColors.successColor, size: 28),
                ),
                const SizedBox(height: 16),
                Text(
                  '256-Bit Uçtan Uca Şifreleme (Beta)',
                  style: TextStyle(
                    color: AppColors.primaryText,
                    fontWeight: FontWeight.w700,
                    fontSize: 17,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Bu sohbetteki mesajlar, aramalar ve paylaşımlar cihazınızda şifrelenir. Ghost sunucuları dahil 3. şahıslar verileri okuyamaz veya dinleyemez. Bu özellik entegrasyon sürecindedir.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: AppColors.secondaryText,
                      fontSize: 13.5,
                      height: 1.45),
                ),
                const SizedBox(height: 18),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.cardColor,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(color: AppColors.borderColor),
                  ),
                  child: Column(
                    children: [
                      Text(
                        'Güvenlik Kodu ($otherName ile)',
                        style: TextStyle(
                            color: AppColors.secondaryText, fontSize: 12),
                      ),
                      const SizedBox(height: 6),
                      SelectableText(
                        safetyCode,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppColors.successColor,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          letterSpacing: 2,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                GhostButton(
                  label: 'Anladım',
                  expand: true,
                  onPressed: () => Navigator.pop(ctx),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// =====================================================================
// ORTAK SOHBET BİLEŞENLERİ (masaüstü ve mobil görünümler de kullanır)
// =====================================================================

/// Masaüstü platformlarda Enter ile gönderim etkin olur.
bool get chatIsDesktopPlatform =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS);

const List<String> _trMonths = [
  'Ocak',
  'Şubat',
  'Mart',
  'Nisan',
  'Mayıs',
  'Haziran',
  'Temmuz',
  'Ağustos',
  'Eylül',
  'Ekim',
  'Kasım',
  'Aralık',
];
const List<String> _trWeekdays = [
  'Pazartesi',
  'Salı',
  'Çarşamba',
  'Perşembe',
  'Cuma',
  'Cumartesi',
  'Pazar',
];

/// 14:05 biçiminde saat.
String chatClockTime(DateTime dt) =>
    '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

/// Sohbet listesi için kısa zaman etiketi (saat / Dün / gün adı / tarih).
String chatListTime(DateTime dt) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final d = DateTime(dt.year, dt.month, dt.day);
  final diff = today.difference(d).inDays;
  if (diff <= 0) return chatClockTime(dt);
  if (diff == 1) return 'Dün';
  if (diff < 7) return _trWeekdays[dt.weekday - 1];
  return '${dt.day.toString().padLeft(2, '0')}.${dt.month.toString().padLeft(2, '0')}.${dt.year % 100}';
}

/// Mesaj listesindeki tarih ayırıcısı etiketi.
String chatDateLabel(DateTime dt) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final d = DateTime(dt.year, dt.month, dt.day);
  final diff = today.difference(d).inDays;
  if (diff == 0) return 'Bugün';
  if (diff == 1) return 'Dün';
  if (diff > 1 && diff < 7) return _trWeekdays[dt.weekday - 1];
  final base = '${dt.day} ${_trMonths[dt.month - 1]}';
  return dt.year == now.year ? base : '$base ${dt.year}';
}

/// Sohbet listesinde gösterilecek son mesaj özeti.
String chatPreviewText(GhostChatMessage msg, String myUid) {
  final body = msg.text.trim().isNotEmpty
      ? msg.text.trim().replaceAll(RegExp(r'\s+'), ' ')
      : ((msg.imageUrl != null && msg.imageUrl!.isNotEmpty) ? 'Fotoğraf' : '');
  return msg.senderUid == myUid ? 'Sen: $body' : body;
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Görünüm katmanının kullandığı sade mesaj modeli.
class ChatMessageItem {
  final String id;
  final String senderUid;
  final String text;
  final String? imageUrl;
  final bool isMe;
  final DateTime? time;
  final bool isRead;

  /// Orijinal mesaj nesnesi (ör. [GhostChatMessage]).
  final Object? source;

  const ChatMessageItem({
    required this.id,
    required this.senderUid,
    required this.text,
    this.imageUrl,
    required this.isMe,
    this.time,
    required this.isRead,
    this.source,
  });

  factory ChatMessageItem.fromLocal(GhostChatMessage msg, String myUid) =>
      ChatMessageItem(
        id: msg.id,
        senderUid: msg.senderUid,
        text: msg.text,
        imageUrl: msg.imageUrl,
        isMe: msg.senderUid == myUid,
        time: msg.timestamp,
        isRead: msg.isRead,
        source: msg,
      );

  bool get hasImage => imageUrl != null && imageUrl!.isNotEmpty;
}

/// Kronolojik mesaj listesini en yeni altta olacak şekilde, gruplanmış
/// balonlar ve tarih ayırıcılarıyla çizer. Liste ters (reverse) çalışır;
/// yani kaydırma ofseti 0 = en alt.
class ChatMessageList extends StatelessWidget {
  final List<ChatMessageItem> messages;
  final ScrollController? controller;
  final EdgeInsetsGeometry padding;
  final void Function(ChatMessageItem item, Offset globalPosition)?
      onMessageContextMenu;
  final void Function(ChatMessageItem item, Offset globalPosition)?
      onMessageLongPress;
  final Widget? header;

  const ChatMessageList({
    super.key,
    required this.messages,
    this.controller,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    this.onMessageContextMenu,
    this.onMessageLongPress,
    this.header,
  });

  static const Duration _groupGap = Duration(minutes: 5);

  bool _grouped(ChatMessageItem a, ChatMessageItem b) {
    if (a.senderUid != b.senderUid) return false;
    if (a.time == null || b.time == null) return true;
    if (!_sameDay(a.time!, b.time!)) return false;
    return b.time!.difference(a.time!).abs() < _groupGap;
  }

  @override
  Widget build(BuildContext context) {
    final n = messages.length;
    final extra = header != null ? 1 : 0;
    return ListView.builder(
      controller: controller,
      reverse: true,
      padding: padding,
      itemCount: n + extra,
      itemBuilder: (context, i) {
        if (i == n) return header!;
        final k = n - 1 - i;
        final msg = messages[k];
        final prev = k > 0 ? messages[k - 1] : null;
        final next = k < n - 1 ? messages[k + 1] : null;

        final showDate = msg.time != null &&
            (prev == null ||
                prev.time == null ||
                !_sameDay(prev.time!, msg.time!));
        final groupedPrev = prev != null && !showDate && _grouped(prev, msg);
        final nextShowsDate = next != null &&
            next.time != null &&
            msg.time != null &&
            !_sameDay(msg.time!, next.time!);
        final groupedNext =
            next != null && !nextShowsDate && _grouped(msg, next);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showDate) ChatDateSeparator(date: msg.time!),
            Padding(
              padding:
                  EdgeInsets.only(top: groupedPrev ? 2 : (showDate ? 0 : 10)),
              child: ChatMessageBubble(
                item: msg,
                groupedWithPrevious: groupedPrev,
                groupedWithNext: groupedNext,
                onContextMenu: onMessageContextMenu,
                onLongPress: onMessageLongPress ?? onMessageContextMenu,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Ortalanmış tarih hapı.
class ChatDateSeparator extends StatelessWidget {
  final DateTime date;
  const ChatDateSeparator({super.key, required this.date});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: AppColors.cardColor,
            borderRadius: BorderRadius.circular(AppRadius.pill),
            border: Border.all(color: AppColors.borderColor),
          ),
          child: Text(
            chatDateLabel(date),
            style: TextStyle(
              color: AppColors.secondaryText,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

/// Tek bir mesaj balonu.
class ChatMessageBubble extends StatelessWidget {
  final ChatMessageItem item;
  final bool groupedWithPrevious;
  final bool groupedWithNext;
  final void Function(ChatMessageItem item, Offset globalPosition)?
      onContextMenu;
  final void Function(ChatMessageItem item, Offset globalPosition)? onLongPress;

  const ChatMessageBubble({
    super.key,
    required this.item,
    this.groupedWithPrevious = false,
    this.groupedWithNext = false,
    this.onContextMenu,
    this.onLongPress,
  });

  void _onLink(BuildContext context, String? href) async {
    final safe = InputSanitizer.safeLink(href);
    if (safe == null) {
      showGhostToast(
          context, 'Güvenlik: Şüpheli veya zararlı bağlantı engellendi.',
          type: GhostToastType.error);
      return;
    }

    final url = safe.toString();

    // URL koruma ayarı kontrol et
    final data = AppDataService.instance;
    if (!data.urlProtectionEnabled) {
      // Koruma kapalı, direkt aç
      await _launchUrl(context, url);
      return;
    }

    // URL güvenlik kontrolü
    final safetyResult = await UrlSecurityService.checkUrlSafety(url);

    if (safetyResult.requiresWarning) {
      // Uyarı dialog'u göster
      final shouldOpen = await UrlWarningDialog.show(
        context,
        url: url,
        safetyResult: safetyResult,
      );

      if (shouldOpen == true) {
        // Kullanıcı "Yine de Aç" dedi, oturum whitelist'ine ekle
        UrlSecurityService.addToSessionWhitelist(url);
        await _launchUrl(context, url);
      }
    } else if (safetyResult.isSafe) {
      // Güvenli, direkt aç
      await _launchUrl(context, url);
    } else {
      // Hata durumu
      showGhostToast(
        context,
        safetyResult.message ?? 'Bağlantı güvenlik kontrolü başarısız.',
        type: GhostToastType.error,
      );
    }
  }

  Future<void> _launchUrl(BuildContext context, String url) async {
    try {
      final uri = Uri.parse(url);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        // Fallback: panoya kopyala
        await Clipboard.setData(ClipboardData(text: url));
        if (context.mounted) {
          showGhostToast(context, 'Bağlantı açılamadı, panoya kopyalandı.');
        }
      }
    } catch (e) {
      await Clipboard.setData(ClipboardData(text: url));
      if (context.mounted) {
        showGhostToast(context, 'Bağlantı açılamadı, panoya kopyalandı.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMe = item.isMe;
    final bg =
        isMe ? AppColors.sentMessageColor : AppColors.receivedMessageColor;
    final fg = isMe ? Colors.white : AppColors.primaryText;
    final meta = isMe ? Colors.white.withOpacity(0.72) : AppColors.hintText;

    const big = Radius.circular(18);
    const small = Radius.circular(5);
    final radius = BorderRadius.only(
      topLeft: !isMe && groupedWithPrevious ? small : big,
      bottomLeft: !isMe && groupedWithNext ? small : big,
      topRight: isMe && groupedWithPrevious ? small : big,
      bottomRight: isMe && groupedWithNext ? small : big,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = math.min(constraints.maxWidth * 0.78, 560.0);
        final imageW = math.min(300.0, maxW - 8);
        final hasText = item.text.isNotEmpty;

        final metaRow = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (item.time != null)
              Text(
                chatClockTime(item.time!),
                style: TextStyle(fontSize: 10.5, color: meta, height: 1),
              ),
            if (isMe) ...[
              const SizedBox(width: 3),
              Icon(
                item.isRead ? Icons.done_all_rounded : Icons.done_rounded,
                size: 14,
                color: item.isRead ? const Color(0xFFBAE6FD) : meta,
              ),
            ],
          ],
        );

        Widget? textBlock;
        if (hasText) {
          textBlock = Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 10,
            runSpacing: 2,
            children: [
              MarkdownBody(
                data: item.text,
                selectable: false,
                onTapLink: (text, href, title) => _onLink(context, href),
                styleSheet: _markdownStyle(fg, isMe),
              ),
              Padding(
                  padding: const EdgeInsets.only(bottom: 1), child: metaRow),
            ],
          );
        }

        Widget content;
        if (item.hasImage) {
          final image = MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => GhostMediaGalleryDialog.show(
                context,
                imageUrl: item.imageUrl!,
                title: 'Paylaşılan Medya',
              ),
              child: GhostMediaView(
                imageSource: item.imageUrl!,
                width: imageW,
                height: imageW * 0.68,
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          );
          content = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (hasText)
                image
              else
                Stack(
                  children: [
                    image,
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.45),
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                        ),
                        child: IconTheme(
                          data: const IconThemeData(color: Colors.white),
                          child: DefaultTextStyle.merge(
                            style: const TextStyle(color: Colors.white),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (item.time != null)
                                  Text(
                                    chatClockTime(item.time!),
                                    style: const TextStyle(
                                        fontSize: 10.5,
                                        color: Colors.white,
                                        height: 1),
                                  ),
                                if (isMe) ...[
                                  const SizedBox(width: 3),
                                  Icon(
                                    item.isRead
                                        ? Icons.done_all_rounded
                                        : Icons.done_rounded,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              if (textBlock != null)
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: imageW),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 7, 8, 3),
                    child: textBlock,
                  ),
                ),
            ],
          );
        } else {
          content = textBlock ?? metaRow;
        }

        final bubble = Container(
          constraints: BoxConstraints(maxWidth: maxW),
          padding: item.hasImage
              ? const EdgeInsets.all(4)
              : const EdgeInsets.fromLTRB(12, 8, 10, 7),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: radius,
            border: isMe
                ? null
                : Border.all(color: AppColors.borderColor.withOpacity(0.6)),
          ),
          child: content,
        );

        return Align(
          alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
          child: GestureDetector(
            onSecondaryTapDown: onContextMenu == null
                ? null
                : (d) => onContextMenu!(item, d.globalPosition),
            onLongPressStart: onLongPress == null
                ? null
                : (d) => onLongPress!(item, d.globalPosition),
            child: bubble,
          ),
        );
      },
    );
  }

  MarkdownStyleSheet _markdownStyle(Color fg, bool isMe) {
    final codeBg =
        isMe ? Colors.black.withOpacity(0.22) : AppColors.veryLightGray;
    return MarkdownStyleSheet(
      p: TextStyle(color: fg, fontSize: 14.5, height: 1.38),
      a: TextStyle(
        color: isMe ? Colors.white : AppColors.lightNeonPurple,
        decoration: TextDecoration.underline,
        decorationColor: isMe ? Colors.white70 : AppColors.lightNeonPurple,
      ),
      strong: TextStyle(color: fg, fontWeight: FontWeight.w700),
      em: TextStyle(color: fg, fontStyle: FontStyle.italic),
      del: TextStyle(
          color: fg.withOpacity(0.7), decoration: TextDecoration.lineThrough),
      code: TextStyle(
        backgroundColor: codeBg,
        color: fg,
        fontFamily: 'monospace',
        fontSize: 13,
      ),
      codeblockPadding: const EdgeInsets.all(10),
      codeblockDecoration: BoxDecoration(
        color: codeBg,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      blockquote: TextStyle(color: fg.withOpacity(0.85), fontSize: 14),
      blockquotePadding: const EdgeInsets.fromLTRB(10, 4, 8, 4),
      blockquoteDecoration: BoxDecoration(
        color: isMe
            ? Colors.black.withOpacity(0.14)
            : AppColors.veryLightGray.withOpacity(0.6),
        borderRadius: const BorderRadius.horizontal(right: Radius.circular(6)),
        border: Border(
          left: BorderSide(
            color: isMe
                ? Colors.white.withOpacity(0.75)
                : AppColors.primaryNeonPurple,
            width: 3,
          ),
        ),
      ),
    );
  }
}

/// Mesaj yazma alanı: ek, emoji, çok satırlı metin ve gönder butonu.
class ChatComposer extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final VoidCallback onSend;
  final VoidCallback? onAttach;
  final bool enabled;
  final bool sending;
  final bool hasAttachment;
  final String hint;
  final bool submitOnEnter;
  final List<Widget> extraActions;

  const ChatComposer({
    super.key,
    required this.controller,
    required this.onSend,
    this.focusNode,
    this.onAttach,
    this.enabled = true,
    this.sending = false,
    this.hasAttachment = false,
    this.hint = 'Mesaj yaz...',
    this.submitOnEnter = false,
    this.extraActions = const [],
  });

  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends State<ChatComposer> {
  bool _showEmoji = false;
  FocusNode? _ownFocusNode;

  FocusNode get _focusNode =>
      widget.focusNode ?? (_ownFocusNode ??= FocusNode());

  @override
  void dispose() {
    _ownFocusNode?.dispose();
    super.dispose();
  }

  void _toggleEmoji() {
    setState(() => _showEmoji = !_showEmoji);
    if (_showEmoji && !chatIsDesktopPlatform) {
      _focusNode.unfocus();
    } else if (!_showEmoji) {
      _focusNode.requestFocus();
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!widget.submitOnEnter) return KeyEventResult.ignored;
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final isEnter = event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (!isEnter || HardwareKeyboard.instance.isShiftPressed)
      return KeyEventResult.ignored;
    // IME kompozisyonu sürerken Enter'ı yutma.
    if (widget.controller.value.composing.isValid)
      return KeyEventResult.ignored;
    if (widget.enabled && !widget.sending) widget.onSend();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
          decoration: BoxDecoration(
            color: AppColors.surfaceColor,
            border: Border(top: BorderSide(color: AppColors.borderColor)),
          ),
          child: SafeArea(
            top: false,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: GhostIconButton(
                    icon: Icons.attach_file_rounded,
                    tooltip: 'Fotoğraf Ekle',
                    onPressed: enabled ? widget.onAttach : null,
                    color: enabled && widget.onAttach != null
                        ? null
                        : AppColors.hintText.withOpacity(0.5),
                  ),
                ),
                for (final a in widget.extraActions)
                  Padding(
                      padding: const EdgeInsets.only(bottom: 2, left: 2),
                      child: a),
                const SizedBox(width: 6),
                Expanded(
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    decoration: BoxDecoration(
                      color: AppColors.cardColor,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: AppColors.borderColor),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Focus(
                            canRequestFocus: false,
                            skipTraversal: true,
                            onKeyEvent: _onKey,
                            child: TextField(
                              controller: widget.controller,
                              focusNode: _focusNode,
                              enabled: enabled,
                              minLines: 1,
                              maxLines: 6,
                              keyboardType: TextInputType.multiline,
                              textCapitalization: TextCapitalization.sentences,
                              cursorColor: AppColors.primaryNeonPurple,
                              style: TextStyle(
                                  color: AppColors.primaryText,
                                  fontSize: 14.5,
                                  height: 1.35),
                              onTap: () {
                                if (_showEmoji && !chatIsDesktopPlatform) {
                                  setState(() => _showEmoji = false);
                                }
                              },
                              decoration: InputDecoration(
                                hintText: widget.hint,
                                hintMaxLines: 1,
                                hintStyle: TextStyle(
                                    color: AppColors.hintText, fontSize: 14),
                                filled: false,
                                isDense: true,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                disabledBorder: InputBorder.none,
                                contentPadding:
                                    const EdgeInsets.fromLTRB(16, 12, 4, 12),
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(right: 4, bottom: 4),
                          child: GhostIconButton(
                            icon: _showEmoji
                                ? Icons.keyboard_alt_outlined
                                : Icons.emoji_emotions_outlined,
                            tooltip: _showEmoji ? 'Klavyeye Dön' : 'Emoji',
                            size: 36,
                            active: _showEmoji,
                            onPressed: enabled ? _toggleEmoji : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: widget.controller,
                  builder: (context, value, _) {
                    final canSend = enabled &&
                        !widget.sending &&
                        (value.text.trim().isNotEmpty || widget.hasAttachment);
                    return Tooltip(
                      message: 'Gönder',
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: canSend || widget.sending
                              ? AppColors.primaryNeonPurple
                              : AppColors.cardColor,
                          shape: BoxShape.circle,
                        ),
                        child: Material(
                          type: MaterialType.transparency,
                          shape: const CircleBorder(),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: canSend ? widget.onSend : null,
                            child: Center(
                              child: widget.sending
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2, color: Colors.white),
                                    )
                                  : Icon(
                                      Icons.send_rounded,
                                      size: 20,
                                      color: canSend
                                          ? Colors.white
                                          : AppColors.hintText,
                                    ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        if (_showEmoji && enabled)
          SizedBox(
            height: 260,
            child: EmojiPicker(
              textEditingController: widget.controller,
              config: Config(
                height: 260,
                checkPlatformCompatibility: false,
                emojiViewConfig: EmojiViewConfig(
                  backgroundColor: AppColors.surfaceColor,
                  columns: chatIsDesktopPlatform ? 10 : 8,
                ),
                categoryViewConfig: CategoryViewConfig(
                  backgroundColor: AppColors.surfaceColor,
                  iconColor: AppColors.hintText,
                  iconColorSelected: AppColors.primaryNeonPurple,
                  indicatorColor: AppColors.primaryNeonPurple,
                ),
                bottomActionBarConfig:
                    const BottomActionBarConfig(enabled: false),
                searchViewConfig:
                    SearchViewConfig(backgroundColor: AppColors.surfaceColor),
              ),
            ),
          ),
      ],
    );
  }
}

/// Seçilen görselin gönderim öncesi önizlemesi.
class ChatAttachmentPreview extends StatelessWidget {
  final File file;
  final bool uploading;
  final VoidCallback onRemove;

  const ChatAttachmentPreview({
    super.key,
    required this.file,
    required this.onRemove,
    this.uploading = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceColor,
        border: Border(top: BorderSide(color: AppColors.borderColor)),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.sm),
            child: Image.file(file, width: 52, height: 52, fit: BoxFit.cover),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  uploading ? 'Fotoğraf yükleniyor…' : 'Fotoğraf eklendi',
                  style: TextStyle(
                      color: AppColors.primaryText,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  uploading
                      ? 'Lütfen bekleyin'
                      : 'İstersen bir açıklama yazıp gönder',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      TextStyle(color: AppColors.secondaryText, fontSize: 12),
                ),
              ],
            ),
          ),
          if (uploading)
            Padding(
              padding: const EdgeInsets.all(10),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: AppColors.primaryNeonPurple),
              ),
            )
          else
            GhostIconButton(
                icon: Icons.close_rounded,
                tooltip: 'Kaldır',
                onPressed: onRemove),
        ],
      ),
    );
  }
}

/// Karşılıklı takip (GT) olmayan sohbetlerde gösterilen bilgi bandı.
class ChatFollowBanner extends StatelessWidget {
  final String otherUid;
  final VoidCallback? onToggled;

  const ChatFollowBanner({super.key, required this.otherUid, this.onToggled});

  @override
  Widget build(BuildContext context) {
    final data = AppDataService.instance;
    final isMutual = data.isMutualFollow(otherUid);
    if (isMutual) return const SizedBox.shrink();

    final iFollow = data.isFollowing(otherUid);
    final followsMe = data.isFollower(otherUid);

    final title = followsMe
        ? 'Bu kullanıcı seni takip ediyor'
        : (iFollow
            ? 'Geri takip bekleniyor'
            : 'Mesajlaşmak için takipleşmelisiniz');
    final subtitle = followsMe
        ? 'Mesaj gönderebilmek için sen de geri takip et (GT).'
        : (iFollow
            ? 'Karşı taraf seni geri takip ettiğinde mesajlaşma açılacak.'
            : 'Mesaj gönderebilmek için karşılıklı takipleşmeniz (GT) gerekir.');
    final iconColor =
        followsMe ? AppColors.successColor : AppColors.primaryNeonPurple;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      decoration: BoxDecoration(
        color: AppColors.surfaceColor,
        border: Border(top: BorderSide(color: AppColors.borderColor)),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: iconColor.withOpacity(0.14),
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Icon(
              followsMe
                  ? Icons.person_add_alt_1_rounded
                  : (iFollow
                      ? Icons.hourglass_top_rounded
                      : Icons.lock_outline_rounded),
              color: iconColor,
              size: 18,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                      color: AppColors.primaryText,
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                      color: AppColors.secondaryText,
                      fontSize: 12,
                      height: 1.35),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (!iFollow)
            GhostButton(
              label: followsMe ? 'Geri Takip Et' : 'Takip Et',
              compact: true,
              onPressed: () {
                data.toggleFollow(otherUid);
                onToggled?.call();
              },
            )
          else
            const GhostChip(label: 'Takip edildi', icon: Icons.check_rounded),
        ],
      ),
    );
  }
}

/// Sohbet listesi satırı (masaüstü ve mobil).
class ChatConversationTile extends StatelessWidget {
  final GhostUserModel user;
  final String preview;
  final bool previewIsPlaceholder;
  final String time;
  final int unread;
  final bool selected;
  final bool isMutual;
  final VoidCallback onTap;
  final double avatarSize;

  const ChatConversationTile({
    super.key,
    required this.user,
    required this.preview,
    required this.time,
    required this.onTap,
    this.previewIsPlaceholder = false,
    this.unread = 0,
    this.selected = false,
    this.isMutual = false,
    this.avatarSize = 48,
  });

  @override
  Widget build(BuildContext context) {
    final hasUnread = unread > 0;
    final name =
        user.fullName.trim().isNotEmpty ? user.fullName : user.username;
    return Material(
      color: selected ? AppColors.accentSoft : Colors.transparent,
      borderRadius: BorderRadius.circular(AppRadius.md),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        hoverColor: AppColors.veryLightGray.withOpacity(0.45),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(
            children: [
              GhostAvatar(
                imageUrl: user.profileImageUrl,
                name: name,
                size: avatarSize,
                isOnline: user.isOnline ? true : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.primaryText,
                              fontSize: 14.5,
                              fontWeight:
                                  hasUnread ? FontWeight.w700 : FontWeight.w600,
                            ),
                          ),
                        ),
                        if (user.isVerified) ...[
                          const SizedBox(width: 4),
                          Icon(Icons.verified_rounded,
                              size: 14, color: AppColors.primaryNeonPurple),
                        ],
                        if (isMutual) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: AppColors.successColor.withOpacity(0.14),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              'GT',
                              style: TextStyle(
                                color: AppColors.successColor,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                        const Spacer(),
                        if (time.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: Text(
                              time,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: hasUnread
                                    ? AppColors.primaryNeonPurple
                                    : AppColors.hintText,
                                fontWeight: hasUnread
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            preview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontStyle: previewIsPlaceholder
                                  ? FontStyle.italic
                                  : FontStyle.normal,
                              color: hasUnread
                                  ? AppColors.primaryText
                                  : (previewIsPlaceholder
                                      ? AppColors.hintText
                                      : AppColors.secondaryText),
                              fontWeight:
                                  hasUnread ? FontWeight.w500 : FontWeight.w400,
                            ),
                          ),
                        ),
                        if (hasUnread) ...[
                          const SizedBox(width: 8),
                          ChatUnreadPill(count: unread),
                        ],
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
  }
}

/// Vurgu renginde okunmamış sayacı.
class ChatUnreadPill extends StatelessWidget {
  final int count;
  const ChatUnreadPill({super.key, required this.count});

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 20),
      height: 20,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.primaryNeonPurple,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            height: 1),
      ),
    );
  }
}

/// Yeni sohbet için kullanıcı arama/seçme içeriği (diyalog ve alt sayfa).
/// Arama boşken karşılıklı takipleşilen (GT) kişileri önerir.
class ChatUserPicker extends StatefulWidget {
  final ValueChanged<GhostUserModel> onSelected;
  final double maxListHeight;

  const ChatUserPicker(
      {super.key, required this.onSelected, this.maxListHeight = 300});

  @override
  State<ChatUserPicker> createState() => _ChatUserPickerState();
}

class _ChatUserPickerState extends State<ChatUserPicker> {
  final _searchCtrl = TextEditingController();
  List<GhostUserModel> _results = [];
  bool _searching = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _onChanged(String val) async {
    if (val.trim().isEmpty) {
      setState(() {
        _results = [];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    final res = await AppDataService.instance.searchUsers(val);
    // Eski bir sorgunun geç gelen sonucunu yok say.
    if (!mounted || _searchCtrl.text != val) return;
    setState(() {
      _results = res;
      _searching = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final data = AppDataService.instance;
    final query = _searchCtrl.text.trim();
    final mutualFriends = data.allUsers
        .where(
            (u) => u.uid != data.currentUser.uid && data.isMutualFollow(u.uid))
        .toList();
    final showingResults = query.isNotEmpty;
    final list = showingResults ? _results : mutualFriends;

    Widget body;
    if (showingResults && _searching && _results.isEmpty) {
      body = Padding(
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
                strokeWidth: 2, color: AppColors.primaryNeonPurple),
          ),
        ),
      );
    } else if (list.isEmpty) {
      body = Padding(
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 8),
        child: Center(
          child: Text(
            showingResults
                ? 'Kayıtlı kullanıcı bulunamadı.'
                : 'Henüz karşılıklı takipleştiğin (GT) kimse yok.\nKeşfet sekmesinden kullanıcıları takip edebilirsin.',
            textAlign: TextAlign.center,
            style: TextStyle(
                color: AppColors.hintText, fontSize: 13, height: 1.45),
          ),
        ),
      );
    } else {
      body = ConstrainedBox(
        constraints: BoxConstraints(maxHeight: widget.maxListHeight),
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: list.length,
          itemBuilder: (_, i) {
            final u = list[i];
            final isGT = data.isMutualFollow(u.uid);
            final name = u.fullName.trim().isNotEmpty ? u.fullName : u.username;
            return GhostListTile(
              dense: true,
              leading: GhostAvatar(
                imageUrl: u.profileImageUrl,
                name: name,
                size: 38,
                isOnline: u.isOnline ? true : null,
              ),
              title: name,
              subtitle: '@${u.username}',
              trailing: isGT
                  ? const GhostChip(label: 'GT', color: AppColors.successColor)
                  : Icon(Icons.chevron_right_rounded,
                      color: AppColors.hintText, size: 20),
              onTap: () => widget.onSelected(u),
            );
          },
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GhostSearchField(
          controller: _searchCtrl,
          hint: 'Kullanıcı adı veya isim ile ara',
          autofocus: chatIsDesktopPlatform,
          onChanged: _onChanged,
        ),
        GhostSectionHeader(
          title:
              showingResults ? 'Arama sonuçları' : 'Takipleştiğin kişiler (GT)',
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
        ),
        body,
      ],
    );
  }
}

class _SheetHandle extends StatelessWidget {
  const _SheetHandle();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 36,
        height: 4,
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: AppColors.veryLightGray,
          borderRadius: BorderRadius.circular(2),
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
