import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/chat/chat_pins.dart';
import '../../../../core/chat/live_translate.dart';
import '../../../../core/chat/ghost_view.dart';
import '../../../../core/chat/search_text.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/security/e2ee_service.dart';
import '../../../../core/security/screenshot_service.dart';
import '../../../../core/services/ai_moderation_service.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/firestore_service.dart';
import '../../../../core/services/global_shortcut_service.dart';
import '../../../../core/services/local_message_store.dart';
import '../../../../core/services/media_service.dart';
import '../../../../core/services/media_security_service.dart';
import '../../../../core/services/offline_sync_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../../../servers/presentation/widgets/community_hub.dart';
import '../chat_exports.dart';
import '../widgets/decision_card_view.dart';
import '../widgets/live_translation_line.dart';
import 'call_screen.dart';
import 'chat_page.dart';
import '../widgets/ghost_hangout_sheet.dart';

class DesktopChatView extends StatefulWidget {
  final bool narrowScreen;

  const DesktopChatView({super.key, this.narrowScreen = false});

  @override
  State<DesktopChatView> createState() => _DesktopChatViewState();
}

class _DesktopChatViewState extends State<DesktopChatView> {
  String? _selectedUserUid;
  int _activeTab = 0;
  final _messageController = TextEditingController();
  String _ghostLife = '';
  final _scrollController = ScrollController();
  final _searchController = TextEditingController();
  final _inputFocusNode = FocusNode();
  File? _selectedChatImage;
  bool _isUploadingMedia = false;
  bool _showJumpToBottom = false;

  int _messageLimit = 20;
  String? _highlightedMessageText;
  Timer? _highlightTimer;
  final Map<String, String> _decryptedCache = {};
  final Set<String> _decryptingKeys = {};

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    E2EEService.instance.addListener(_onE2eeChanged);
    AppDataService.instance.lastDirectMessageError
        .addListener(_onDirectMessageError);

    // Screenshot protection kontrolü
    if (AppDataService.instance.screenshotProtectionEnabled) {
      ScreenshotService.instance.enableScreenshotProtection();
    }

    final pendingPeer = AppDataService.instance.takePendingChatPeerUid();
    final pendingJump = AppDataService.instance.takePendingJumpMessageText();
    if (pendingPeer != null && pendingPeer.isNotEmpty) {
      _selectedUserUid = pendingPeer;
      AppDataService.instance.markMessagesAsRead(pendingPeer);
      if (pendingJump != null && pendingJump.isNotEmpty) {
        final total =
            AppDataService.instance.getMessagesForUser(pendingPeer).length;
        if (total > _messageLimit) _messageLimit = total;
        _highlightedMessageText = pendingJump;
        _highlightTimer?.cancel();
        _highlightTimer = Timer(const Duration(seconds: 4), () {
          if (mounted) setState(() => _highlightedMessageText = null);
        });
      }
    }
  }

  bool _announcedKeyPublishFailure = false;

  void _onE2eeChanged() {
    if (!mounted) return;
    setState(() {
      _decryptedCache.clear();
      _decryptingKeys.clear();
    });
    final warning = E2EEService.instance.keyPublishWarning;
    if (E2EEService.instance.keyPublishFailed &&
        warning != null &&
        warning.isNotEmpty &&
        !_announcedKeyPublishFailure) {
      _announcedKeyPublishFailure = true;
      showGhostToast(context, warning, type: GhostToastType.warning);
    }
  }

  void _onDirectMessageError() {
    final err = AppDataService.instance.lastDirectMessageError.value;
    if (err == null || err.isEmpty || !mounted) return;
    AppDataService.instance.clearDirectMessageError();
    final peerUid = _selectedUserUid ?? '';
    if (peerUid.isNotEmpty &&
        E2EEService.instance.hasUnverifiedKeyChange(peerUid)) {
      final peer = AppDataService.instance.findUserByUid(peerUid);
      final peerName = (peer != null && peer.fullName.trim().isNotEmpty)
          ? peer.fullName
          : (peer?.username ?? peerUid);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(err),
          backgroundColor: AppColors.errorColor,
          duration: const Duration(seconds: 5),
          action: SnackBarAction(
            label: AppL10n.instance.tr('Anahtarı Doğrula', 'Verify Key'),
            textColor: Colors.white,
            onPressed: () {
              if (mounted) {
                ChatPage.showEncryptionSecurityModal(
                  context,
                  otherUid: peerUid,
                  otherName: peerName,
                );
              }
            },
          ),
        ),
      );
    } else {
      showGhostToast(context, err, type: GhostToastType.error);
    }
  }

  /// Liste ters (reverse) çalışır: ofset 0 = en alt, maxScrollExtent = en üst.
  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;

    // En üste yaklaşıldığında daha eski mesajları yükle.
    if (pos.pixels >= pos.maxScrollExtent - 60) {
      if (_selectedUserUid != null) {
        final total = AppDataService.instance
            .getMessagesForUser(_selectedUserUid!)
            .length;
        if (_messageLimit < total) {
          setState(() {
            _messageLimit = (_messageLimit + 20).clamp(20, total);
          });
        }
      }
    }

    final showJump = pos.pixels > 400;
    if (showJump != _showJumpToBottom) {
      setState(() => _showJumpToBottom = showJump);
    }
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    E2EEService.instance.removeListener(_onE2eeChanged);
    AppDataService.instance.lastDirectMessageError
        .removeListener(_onDirectMessageError);
    // Screenshot protection'ı devre dışı bırak
    if (AppDataService.instance.screenshotProtectionEnabled) {
      ScreenshotService.instance.disableScreenshotProtection();
    }
    // Açık sohbetin taslağını kaybetme.
    if (_selectedUserUid != null && _messageController.text.trim().isNotEmpty) {
      OfflineSyncService.instance
          .saveDraft(_selectedUserUid!, _messageController.text);
    }
    _scrollController.removeListener(_onScroll);
    _messageController.dispose();
    _scrollController.dispose();
    _searchController.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  void _scrollToBottom({bool animate = true}) {
    if (!_scrollController.hasClients) return;
    if (animate) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    } else {
      _scrollController.jumpTo(0);
    }
  }

  /// Konuşmayı seç, taslağı yükle, mesajları okundu yap, en alta scroll et.
  void _selectUser(String uid) {
    // Önceki kullanıcının taslağını kaydet
    if (_selectedUserUid != null && _messageController.text.trim().isNotEmpty) {
      OfflineSyncService.instance
          .saveDraft(_selectedUserUid!, _messageController.text);
    }

    // Narrow screen: navigate to ChatPage instead of showing split view
    if (widget.narrowScreen) {
      final user = AppDataService.instance.allUsers.firstWhere(
        (u) => u.uid == uid,
        orElse: () => GhostUserModel(
          uid: uid,
          username: uid,
          fullName: uid,
          email: '',
        ),
      );
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ChatPage(
            otherUser: {
              'uid': user.uid,
              'username': user.username,
              'fullName': user.fullName,
              'email': user.email,
              'profileImageUrl': user.profileImageUrl,
              'isOnline': user.isOnline,
            },
          ),
        ),
      );
      return;
    }

    setState(() {
      _selectedUserUid = uid;
      _messageLimit = 20;
      _selectedChatImage = null;
      _showJumpToBottom = false;
    });

    // Yeni kullanıcının taslağını geri getir
    final draft = OfflineSyncService.instance.getDraft(uid);
    _messageController.text = draft;
    _messageController.selection =
        TextSelection.collapsed(offset: draft.length);

    AppDataService.instance.markMessagesAsRead(uid);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToBottom(animate: false);
      if (mounted) _inputFocusNode.requestFocus();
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
      showGhostToast(
        context,
        'Mesaj gönderebilmek için karşılıklı takipleşmeniz (GT) gerekiyor.',
        type: GhostToastType.warning,
      );
      return;
    }

    final text = _messageController.text.trim();
    if (text.isEmpty && _selectedChatImage == null) return;

    if (AppDataService.instance.aiModerationEnabled && text.isNotEmpty) {
      final verdict = AiModerationService.instance.analyzeContent(text);
      if (verdict.shouldBlock) {
        if (mounted) {
          showGhostToast(
            context,
            '🛡️ Güvenlik Kalkanı: ${verdict.reasons.isNotEmpty ? verdict.reasons.first : 'Şüpheli içerik engellendi.'}',
            type: GhostToastType.error,
          );
        }
        return;
      }
    }

    final targetUid = _selectedUserUid!;
    String? imageUrl;
    if (_selectedChatImage != null) {
      setState(() => _isUploadingMedia = true);

      // Önce güvenli yükleme dene (backend ClamAV + EXIF temizleme)
      try {
        imageUrl = await MediaSecurityService.uploadSecure(_selectedChatImage!);
      } on BackendUnavailableException catch (e) {
        if (mounted) {
          setState(() => _isUploadingMedia = false);
          showGhostToast(
            context,
            '❌ Yükleme hatası: $e',
            type: GhostToastType.error,
          );
        }
        return;
      } catch (e) {
        // Virüs, rate limit, auth hataları - fallback yapma
        if (mounted) {
          setState(() => _isUploadingMedia = false);
          showGhostToast(
            context,
            '❌ Yükleme hatası: $e',
            type: GhostToastType.error,
          );
        }
        return; // Mesajı gönderme
      }

      if (mounted) setState(() => _isUploadingMedia = false);
    }

    try {
      AppDataService.instance.sendDirectMessage(
        targetUid,
        text,
        imageUrl: imageUrl,
        ghostLife: _ghostLife,
      );
      if (text.isNotEmpty) {
        final meUid = AppDataService.instance.currentUser.uid;
        unawaited(
          LocalMessageStoreService.instance.saveMessage(
            LocalStoredMessage(
              id: 'local_${DateTime.now().microsecondsSinceEpoch}',
              chatId: FirestoreService.getChatId(meUid, targetUid),
              senderUid: meUid,
              receiverUid: targetUid,
              text: text,
              createdAt: DateTime.now(),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        showGhostToast(context, e.toString(), type: GhostToastType.error);
      }
      return;
    }

    final sendFuture = AppDataService.instance.lastSendFuture;
    final sentOk = sendFuture == null ? true : await sendFuture;
    if (!sentOk || !mounted) return;

    _messageController.clear();
    OfflineSyncService.instance.clearDraft(targetUid);
    setState(() => _selectedChatImage = null);

    if (FirestoreService.isAvailable) {
      final currentUser = AppDataService.instance.currentUser;
      final currentUsername =
          currentUser.username.isNotEmpty ? currentUser.username : 'Birisi';
      try {
        await FirestoreService.createNotification(
          userUid: targetUid,
          type: 'message',
          title: 'Yeni Mesaj',
          body: ChatPage.buildMessageNotificationBody(
            currentUsername: currentUsername,
            text: text,
            hasGhostLife: _ghostLife.isNotEmpty,
            isE2eeReady: E2EEService.instance.isReady,
          ),
          relatedUserUid: currentUser.uid.isNotEmpty ? currentUser.uid : null,
          sendPush: false,
        );
      } catch (_) {}
    }

    Future.delayed(const Duration(milliseconds: 80), () {
      if (mounted) _scrollToBottom();
    });
  }

  Future<void> _openGhostHangout() async {
    final draft = await GhostHangoutSheet.show(context);
    if (!mounted || draft == null) return;
    _messageController
      ..text = draft
      ..selection = TextSelection.collapsed(offset: draft.length);
    _inputFocusNode.requestFocus();
    showGhostToast(
      context,
      AppL10n.instance.tr(
        'Kart hazır! İstersen düzenleyip gönder 🎉',
        'Card is ready! Edit it or send it 🎉',
      ),
      duration: const Duration(seconds: 2),
    );
  }

  String _peerName(String uid) {
    final user = AppDataService.instance.findUserByUid(uid);
    if (user == null) return 'Sohbet';
    final full = user.fullName.trim();
    return full.isNotEmpty ? full : user.username;
  }

  void _showMessageContextMenu(BuildContext context, Offset tapPosition,
      GhostChatMessage msg, bool isMe) {
    final RenderBox overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox;
    final relativePosition = RelativeRect.fromRect(
      tapPosition & const Size(40, 40),
      Offset.zero & overlay.size,
    );

    PopupMenuItem<void> item(IconData icon, String label, VoidCallback onTap) {
      return PopupMenuItem<void>(
        height: 40,
        onTap: onTap,
        child: Row(
          children: [
            Icon(icon, color: AppColors.secondaryText, size: 18),
            const SizedBox(width: 12),
            Text(label,
                style: TextStyle(color: AppColors.primaryText, fontSize: 13.5)),
          ],
        ),
      );
    }

    showMenu<void>(
      context: context,
      position: relativePosition,
      color: AppColors.cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: BorderSide(color: AppColors.borderColor),
      ),
      elevation: 8,
      items: [
        PopupMenuItem<void>(
          height: 44,
          enabled: false,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final emoji in const ['❤️', '👍', '😂', '🔥', '😮', '👏'])
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    Navigator.pop(context);
                    if (_selectedUserUid != null) {
                      AppDataService.instance.toggleDirectMessageReaction(
                        _selectedUserUid!,
                        msg.id,
                        emoji,
                      );
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Text(emoji, style: const TextStyle(fontSize: 20)),
                  ),
                ),
            ],
          ),
        ),
        if (msg.text.isNotEmpty &&
            !E2EEService.isEncrypted(msg.text) &&
            msg.text != ChatPage.encryptedPendingPlaceholder &&
            msg.text != ChatPage.encryptedFailedPlaceholder)
          item(Icons.copy_rounded,
              AppL10n.instance.tr('Metni Kopyala', 'Copy Text'), () {
            Clipboard.setData(ClipboardData(text: msg.text));
            showGhostToast(
                context,
                AppL10n.instance
                    .tr('Mesaj panoya kopyalandı', 'Copied to clipboard'),
                type: GhostToastType.success,
                duration: const Duration(seconds: 2));
          }),
        if (msg.text.isNotEmpty &&
            !E2EEService.isEncrypted(msg.text) &&
            msg.text != ChatPage.encryptedPendingPlaceholder &&
            msg.text != ChatPage.encryptedFailedPlaceholder)
          item(Icons.reply_rounded,
              AppL10n.instance.tr('Alıntı Yap / Yanıtla', 'Quote / Reply'), () {
            final quoteText =
                msg.text.split('\n').map((l) => '> $l').join('\n');
            _messageController.text = '$quoteText\n${_messageController.text}';
            _messageController.selection = TextSelection.fromPosition(
              TextPosition(offset: _messageController.text.length),
            );
            _inputFocusNode.requestFocus();
          }),
        item(Icons.push_pin_rounded, 'Sabitle', () {
          final uid = _selectedUserUid;
          if (uid == null) return;
          ChatPins.instance.toggle(uid, msg.id);
        }),
        item(Icons.download_rounded, AppL10n.instance.tr('İndir', 'Download'),
            () {
          final uid = _selectedUserUid;
          if (uid == null) return;
          ChatExports.downloadMessage(
            context,
            name: _peerName(uid),
            text: msg.text,
            imageUrl: msg.imageUrl,
            audioDataUri: msg.audioDataUri,
            time: msg.timestamp,
          );
        }),
        if (_selectedUserUid != null)
          item(Icons.visibility_off_outlined,
              AppL10n.instance.tr('Kendin için sil', 'Delete for me'), () {
            ChatExports.deleteForMe(
              context,
              otherUid: _selectedUserUid!,
              messageId: msg.id,
            );
          }),
        if (isMe && _selectedUserUid != null)
          item(Icons.delete_forever_outlined,
              AppL10n.instance.tr('Herkesten sil', 'Delete for everyone'), () {
            ChatExports.deleteForEveryone(
              context,
              otherUid: _selectedUserUid!,
              messageId: msg.id,
            );
          }),
        if (_selectedUserUid != null)
          item(Icons.forum_outlined,
              AppL10n.instance.tr('Sohbeti sil', 'Delete chat'), () async {
            final uid = _selectedUserUid!;
            await ChatExports.deleteChat(
              context,
              otherUid: uid,
              name: _peerName(uid),
            );
            if (!mounted) return;
            if (_selectedUserUid == uid) {
              setState(() => _selectedUserUid = null);
            }
          }),
        if (msg.imageUrl != null && msg.imageUrl!.isNotEmpty)
          item(Icons.image_outlined,
              AppL10n.instance.tr('Görsel Linkini Kopyala', 'Copy Image Link'),
              () {
            Clipboard.setData(ClipboardData(text: msg.imageUrl!));
            showGhostToast(
                context,
                AppL10n.instance
                    .tr('Görsel bağlantısı kopyalandı', 'Image link copied'),
                type: GhostToastType.success,
                duration: const Duration(seconds: 2));
          }),
      ],
    );
  }

  Future<void> _showNewChatDialog(BuildContext context, AppDataService data,
      {String initialQuery = ''}) async {
    final selected = await showDialog<GhostUserModel>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppColors.surfaceColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(color: AppColors.borderColor),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Yeni Sohbet',
                        style: TextStyle(
                          color: AppColors.primaryText,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    GhostIconButton(
                      icon: Icons.close_rounded,
                      size: 34,
                      tooltip: 'Kapat',
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Mesajlaşmak istediğin kişiyi ara.',
                  style:
                      TextStyle(color: AppColors.secondaryText, fontSize: 13),
                ),
                const SizedBox(height: 14),
                ChatUserPicker(
                  maxListHeight: 320,
                  initialQuery: initialQuery,
                  onSelected: (u) => Navigator.pop(ctx, u),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (selected == null || !mounted) return;
    data.addContact(selected);
    _selectUser(selected.uid);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final myUid = data.currentUser.uid;
        final allContacts = data.chatContacts();

        final query = _searchController.text.trim();
        final tokens = SearchText.tokens(query);
        final filteredContacts = allContacts.where((u) {
          if (u.uid == myUid) return false;
          if (_activeTab == 1 && !u.isOnline) return false;
          if (_activeTab == 2 && !data.isMutualFollow(u.uid)) return false;
          if (tokens.isEmpty) return true;
          return chatContactMatches(data, u, tokens);
        }).toList();

        // En son mesajlaşılan sohbet en üstte
        filteredContacts.sort((a, b) {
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

        final list = _buildConversationList(
            context, data, filteredContacts, query, myUid);

        return Scaffold(
          backgroundColor: AppColors.backgroundColor,
          body: LayoutBuilder(
            builder: (context, constraints) {
              if (widget.narrowScreen) {
                return Container(color: AppColors.surfaceColor, child: list);
              }
              final listWidth = constraints.maxWidth >= 1100 ? 360.0 : 320.0;
              return Row(
                children: [
                  Container(
                    width: listWidth,
                    decoration: BoxDecoration(
                      color: AppColors.surfaceColor,
                      border: Border(
                          right: BorderSide(color: AppColors.borderColor)),
                    ),
                    child: list,
                  ),
                  Expanded(
                    child: _selectedUserUid == null
                        ? _buildNoSelection(context, data)
                        : _buildConversation(context, data),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  // ── Sol panel: sohbet listesi ─────────────────────────────────────
  Widget _buildConversationList(
    BuildContext context,
    AppDataService data,
    List<GhostUserModel> contacts,
    String query,
    String myUid,
  ) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 16, 16),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Sohbetler',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    color: AppColors.primaryText,
                    height: 1.2,
                  ),
                ),
              ),
              GhostIconButton(
                icon: Icons.groups_rounded,
                tooltip: 'Grup sohbeti',
                size: 38,
                onPressed: () => showGroupChats(context),
              ),
              GhostIconButton(
                icon: Icons.edit_square,
                tooltip: 'Yeni Sohbet',
                size: 38,
                onPressed: () => _showNewChatDialog(context, data),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: GhostSearchField(
            controller: _searchController,
            hint: 'Sohbet veya kişi ara',
            onChanged: (_) => setState(() {}),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildDesktopFilterChip('Tümü', 0),
                const SizedBox(width: 6),
                _buildDesktopFilterChip(
                  'Çevrimiçi (${data.allUsers.where((u) => u.uid != myUid && u.isOnline).length})',
                  1,
                  hasOnlineDot: true,
                ),
                const SizedBox(width: 6),
                _buildDesktopFilterChip('Takipleşenler (GT)', 2),
              ],
            ),
          ),
        ),
        Expanded(
          child: contacts.isEmpty
              ? GhostEmptyState(
                  icon: query.isNotEmpty
                      ? Icons.search_off_rounded
                      : Icons.chat_bubble_outline_rounded,
                  title: query.isNotEmpty
                      ? 'Sonuç bulunamadı'
                      : 'Henüz bir sohbet yok',
                  message: query.isNotEmpty
                      ? '"${_searchController.text.trim()}" ile eşleşen bir sohbet yok.'
                      : 'Yeni bir sohbet başlatarak arkadaşlarınla mesajlaşmaya başla.',
                  action: GhostButton(
                    label: query.isNotEmpty ? 'Kişi Ara' : 'Sohbet Başlat',
                    icon: query.isNotEmpty
                        ? Icons.person_search_rounded
                        : Icons.add_rounded,
                    compact: true,
                    onPressed: () => _showNewChatDialog(context, data,
                        initialQuery: _searchController.text.trim()),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                  itemCount: contacts.length,
                  itemBuilder: (context, index) {
                    final contact = contacts[index];
                    final userMsgs = data.getMessagesForUser(contact.uid);
                    final last = userMsgs.isNotEmpty ? userMsgs.last : null;
                    final preview =
                        last != null ? chatPreviewText(last, myUid) : '';
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: ChatConversationTile(
                        user: contact,
                        preview:
                            preview.isNotEmpty ? preview : 'Sohbeti başlatın',
                        previewIsPlaceholder: preview.isEmpty,
                        time: last != null ? chatListTime(last.timestamp) : '',
                        unread: data.unreadCount(contact.uid),
                        selected: contact.uid == _selectedUserUid,
                        isMutual: data.isMutualFollow(contact.uid),
                        onTap: () => _selectUser(contact.uid),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildDesktopFilterChip(String label, int index,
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
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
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
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Sağ panel: seçim yokken ──────────────────────────────────────
  Widget _buildNoSelection(BuildContext context, AppDataService data) {
    return Container(
      color: AppColors.backgroundColor,
      child: GhostEmptyState(
        icon: Icons.forum_outlined,
        title: 'Bir sohbet seçin',
        message:
            'Soldaki listeden bir sohbet seçin ya da yeni bir sohbet başlatın. '
            'Mesajlarınız uçtan uca şifrelenir.',
        action: GhostButton(
          label: 'Yeni Sohbet',
          icon: Icons.add_rounded,
          compact: true,
          onPressed: () => _showNewChatDialog(context, data),
        ),
      ),
    );
  }

  String _resolveMessageTextSync({
    required String rawText,
    required String senderUid,
    required String receiverUid,
  }) {
    if (!E2EEService.isEncrypted(rawText)) return rawText;
    final cacheKey = '$senderUid|$receiverUid|$rawText';
    final cached = _decryptedCache[cacheKey];
    if (cached != null) return cached;

    if (_decryptingKeys.add(cacheKey)) {
      ChatPage.decryptRemotePayload(
        payload: rawText,
        senderUid: senderUid,
        receiverUid: receiverUid,
      ).then((clear) {
        _decryptingKeys.remove(cacheKey);
        if (!mounted) return;
        if (_decryptedCache[cacheKey] != clear) {
          setState(() {
            _decryptedCache[cacheKey] = clear;
          });
        }
      });
    }

    return ChatPage.encryptedPendingPlaceholder;
  }

  // ── Sağ panel: aktif sohbet ──────────────────────────────────────
  Widget _buildConversation(BuildContext context, AppDataService data) {
    final selectedContact = data.allUsers.firstWhere(
      (u) => u.uid == _selectedUserUid,
      orElse: () => GhostUserModel(
        uid: _selectedUserUid ?? 'unknown',
        username: _selectedUserUid ?? 'kullanici',
        fullName: _selectedUserUid ?? 'Kullanıcı',
        email: '',
      ),
    );

    final allMessages = data.getMessagesForUser(_selectedUserUid!);
    final messages = allMessages.length > _messageLimit
        ? allMessages.sublist(allMessages.length - _messageLimit)
        : allMessages;
    final myUid = data.currentUser.uid;
    final items = messages.map((m) {
      final resolvedText = _resolveMessageTextSync(
        rawText: m.text,
        senderUid: m.senderUid,
        receiverUid: m.receiverUid,
      );
      final resolvedReply = m.replyToText == null
          ? null
          : _resolveMessageTextSync(
              rawText: m.replyToText!,
              senderUid: m.senderUid,
              receiverUid: m.receiverUid,
            );
      if (resolvedText == m.text && resolvedReply == m.replyToText) {
        return ChatMessageItem.fromLocal(m, myUid);
      }
      return ChatMessageItem(
        id: m.id,
        senderUid: m.senderUid,
        text: resolvedText,
        imageUrl: m.imageUrl,
        audioDataUri: m.audioDataUri,
        audioDurationSec: m.audioDurationSec,
        replyToText: resolvedReply,
        replyToSender: m.replyToSender,
        isEdited: m.isEdited,
        reactions: m.reactions,
        isMe: m.senderUid == myUid,
        time: m.timestamp,
        isRead: m.isRead,
        isEncrypted: m.isEncrypted,
        ghostLife: m.ghostLife,
        ghostExpiresAt: m.ghostExpiresAt,
        ghostOpenedAt: m.ghostOpenedAt,
        source: m.copyWith(text: resolvedText),
      );
    }).toList();
    final isMutual = data.isMutualFollow(selectedContact.uid);
    final name = selectedContact.fullName.trim().isNotEmpty
        ? selectedContact.fullName
        : selectedContact.username;
    final keyChanged =
        E2EEService.instance.hasUnverifiedKeyChange(selectedContact.uid);

    return Column(
      children: [
        _buildHeader(context, selectedContact, name, isMutual),
        if (keyChanged)
          ChatTofuWarningBanner(
            peerName: name,
            onVerify: () => ChatPage.showEncryptionSecurityModal(
              context,
              otherUid: selectedContact.uid,
              otherName: name,
            ),
          ),

        // Mesajlar
        Expanded(
          child: Container(
            color: AppColors.backgroundColor,
            child: items.isEmpty
                ? GhostEmptyState(
                    icon: Icons.waving_hand_rounded,
                    title: '$name ile henüz mesajlaşmadınız',
                    message: 'İlk mesajı göndererek sohbeti başlat.',
                  )
                : Stack(
                    children: [
                      ChatMessageList(
                        messages: items,
                        controller: _scrollController,
                        padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
                        highlightText: _highlightedMessageText,
                        header: allMessages.length <= _messageLimit
                            ? const _EncryptionNotice()
                            : null,
                        onMessageContextMenu: (item, pos) {
                          final msg = item.source as GhostChatMessage;
                          _showMessageContextMenu(context, pos, msg, item.isMe);
                        },
                        onToggleReaction: (item, emoji) {
                          if (_selectedUserUid != null) {
                            AppDataService.instance.toggleDirectMessageReaction(
                              _selectedUserUid!,
                              item.id,
                              emoji,
                            );
                          }
                        },
                      ),
                      Positioned(
                        right: 20,
                        bottom: 16,
                        child: AnimatedScale(
                          scale: _showJumpToBottom ? 1 : 0,
                          duration: const Duration(milliseconds: 160),
                          child: Material(
                            color: AppColors.cardColor,
                            shape: CircleBorder(
                                side: BorderSide(color: AppColors.borderColor)),
                            elevation: 4,
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: _scrollToBottom,
                              child: SizedBox(
                                width: 40,
                                height: 40,
                                child: Icon(Icons.keyboard_arrow_down_rounded,
                                    color: AppColors.primaryText),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),

        // Seçilen görsel önizlemesi
        if (_selectedChatImage != null)
          ChatAttachmentPreview(
            file: _selectedChatImage!,
            uploading: _isUploadingMedia,
            onRemove: _removeSelectedImage,
          ),

        // Karşılıklı takip (GT) bandı
        ChatFollowBanner(otherUid: selectedContact.uid),

        // Mesaj yazma alanı
        ChatComposer(
          controller: _messageController,
          focusNode: _inputFocusNode,
          sending: _isUploadingMedia,
          hasAttachment: _selectedChatImage != null,
          hint: '$name kişisine mesaj yaz',
          onAttach: _pickImage,
          onSend: _sendMessage,
          submitOnEnter: true,
          extraActions: [
            GhostIconButton(
              icon: Icons.how_to_vote_rounded,
              tooltip: 'Oylama, buluşma veya hesap kartı',
              onPressed: () async {
                final encoded = await showDecisionCardSheet(context);
                if (encoded == null || !mounted) return;
                AppDataService.instance.sendDirectMessage(
                  selectedContact.uid,
                  encoded,
                  ghostLife: _ghostLife,
                );
              },
            ),
            GhostIconButton(
              icon: Icons.translate_rounded,
              tooltip: 'Okuma dili: ${LiveTranslate.instance.languageLabel}',
              onPressed: () => showReadLanguageSheet(context),
            ),
            GhostIconButton(
              icon: Icons.auto_awesome_rounded,
              tooltip: AppL10n.instance.tr('Hangout oyunları', 'Hangout games'),
              onPressed:
                  AppDataService.instance.isMutualFollow(selectedContact.uid)
                      ? _openGhostHangout
                      : null,
            ),
            _buildGhostButton(),
            _buildPushToTalkButton(),
          ],
        ),
      ],
    );
  }

  Widget _buildHeader(BuildContext context, GhostUserModel contact, String name,
      bool isMutual) {
    return Container(
      height: 72,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.surfaceColor,
        border:
            Border(bottom: BorderSide(color: AppColors.borderColor, width: 1)),
      ),
      child: Row(
        children: [
          GhostAvatar(
            imageUrl: contact.profileImageUrl,
            name: name,
            size: 44,
            isOnline: contact.isOnline ? true : null,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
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
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          height: 1.2,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                    if (contact.isVerified) ...[
                      const SizedBox(width: 5),
                      Icon(Icons.verified_rounded,
                          size: 17, color: AppColors.primaryNeonPurple),
                    ],
                    const SizedBox(width: 8),
                    Builder(
                      builder: (context) {
                        final keyChanged = E2EEService.instance
                            .hasUnverifiedKeyChange(contact.uid);
                        return Tooltip(
                          message: keyChanged
                              ? 'Güvenlik anahtarı değişti — doğrulama gerekli'
                              : 'Uçtan uca şifreli sohbet · Güvenlik numarası',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => ChatPage.showEncryptionSecurityModal(
                              context,
                              otherUid: contact.uid,
                              otherName: name,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(3),
                              child: Icon(
                                keyChanged
                                    ? Icons.warning_amber_rounded
                                    : Icons.lock_rounded,
                                size: keyChanged ? 16 : 14,
                                color: keyChanged
                                    ? AppColors.warningColor
                                    : AppColors.hintText,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  contact.customStatus.isNotEmpty
                      ? contact.customStatus
                      : contact.isOnline
                          ? (isMutual
                              ? '🟢 Çevrimiçi · Karşılıklı takip'
                              : '🟢 Çevrimiçi')
                          : (isMutual
                              ? '${contact.onlineStatusText} · @${contact.username}'
                              : contact.onlineStatusText),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: contact.isOnline
                        ? AppColors.onlineIndicator
                        : AppColors.hintText,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          GhostIconButton(
            icon: Icons.download_rounded,
            tooltip: 'Sohbeti indir',
            size: 38,
            onPressed: () {
              ChatExports.downloadChat(
                context,
                name: name,
                messages: AppDataService.instance.getMessagesForUser(contact.uid),
                myUid: AppDataService.instance.currentUser.uid,
              );
            },
          ),
          const SizedBox(width: 4),
          GhostIconButton(
            icon: Icons.delete_outline_rounded,
            tooltip: 'Sohbeti sil',
            size: 38,
            onPressed: () async {
              await ChatExports.deleteChat(
                context,
                otherUid: contact.uid,
                name: name,
              );
              if (!mounted) return;
              if (_selectedUserUid == contact.uid) {
                setState(() => _selectedUserUid = null);
              }
            },
          ),
          const SizedBox(width: 4),
          GhostIconButton(
            icon: Icons.call_outlined,
            tooltip: 'Sesli Arama',
            size: 38,
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => CallScreen(
                    remoteUser: contact,
                    callType: CallType.voice,
                    isIncoming: false,
                  ),
                ),
              );
            },
          ),
          const SizedBox(width: 4),
          GhostIconButton(
            icon: Icons.videocam_outlined,
            tooltip: 'Görüntülü Arama',
            size: 38,
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => CallScreen(
                    remoteUser: contact,
                    callType: CallType.video,
                    isIncoming: false,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  /// Bas-Konuş (PTT) anahtarı.
  Widget _buildGhostButton() {
    final on = _ghostLife.isNotEmpty;
    return GhostIconButton(
      icon: Icons.timer_outlined,
      active: on,
      tooltip: on
          ? 'Tek bakış: ${GhostView.label(_ghostLife)}'
          : 'Tek bakışlık gönder',
      onPressed: () => setState(() {
        const order = ['', 'once', 'hour', 'tonight'];
        final i = order.indexOf(_ghostLife);
        _ghostLife = order[(i + 1) % order.length];
      }),
    );
  }

  Widget _buildPushToTalkButton() {
    return AnimatedBuilder(
      animation: GlobalShortcutService.instance,
      builder: (context, _) {
        final isPtt = GlobalShortcutService.instance.isPushToTalkEnabled;
        final isTalking = GlobalShortcutService.instance.isTalking;
        return GhostIconButton(
          icon: isPtt
              ? (isTalking ? Icons.mic_rounded : Icons.mic_off_rounded)
              : Icons.mic_none_rounded,
          active: isPtt,
          color: isTalking ? AppColors.successColor : null,
          tooltip: isPtt
              ? (isTalking
                  ? 'Konuşuyorsunuz (Alt basılı)'
                  : 'Bas-Konuş aktif (Alt tuşunu basılı tutun)')
              : 'Bas-Konuş modunu aç (Alt)',
          onPressed: () {
            GlobalShortcutService.instance.setPushToTalkEnabled(!isPtt);
            showGhostToast(
              context,
              !isPtt
                  ? 'Bas-Konuş aktif. [Alt] tuşunu basılı tutarak konuşabilirsiniz.'
                  : 'Normal mikrofon moduna geçildi.',
              duration: const Duration(seconds: 2),
            );
          },
        );
      },
    );
  }
}

/// Sohbetin en başında gösterilen şifreleme bilgisi.
class _EncryptionNotice extends StatelessWidget {
  const _EncryptionNotice();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.surfaceColor,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: AppColors.borderColor),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline_rounded,
                  size: 14, color: AppColors.hintText),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Mesajlar uçtan uca şifrelidir. Bu sohbetin dışındaki hiç kimse onları okuyamaz.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: AppColors.secondaryText,
                      fontSize: 12,
                      height: 1.35),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
