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

import '../../../../core/chat/chat_pins.dart';
import '../../../../core/chat/live_translate.dart';
import '../../../../core/chat/decision_card.dart';
import '../../../../core/chat/ghost_view.dart';
import '../../../../core/chat/search_text.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/security/e2ee_service.dart';
import '../../../../core/security/input_sanitizer.dart';
import '../../../../core/security/screenshot_service.dart';
import '../../../../core/security/url_security_service.dart';
import '../../../../core/services/ai_moderation_service.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/firestore_service.dart';
import '../../../../core/services/ghost_guard_service.dart';
import '../../../../core/services/local_message_store.dart';
import '../../../../core/services/media_service.dart';
import '../../../../core/services/media_security_service.dart';
import '../../../../core/services/voice_note_service.dart';
import '../../../../core/widgets/ghost_media_gallery_dialog.dart';
import '../../../../core/widgets/ghost_media_view.dart';
import '../../../../core/widgets/ghost_report_dialog.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../../../../core/widgets/url_warning_dialog.dart';
import '../chat_exports.dart';
import '../widgets/decision_card_view.dart';
import '../widgets/ghost_hangout_sheet.dart';
import '../widgets/live_translation_line.dart';
import 'call_screen.dart';

part 'chat_shared.dart';

// =====================================================================
// SOHBET SAYFASI (mobil / dar ekran)
// =====================================================================

class ChatPage extends StatefulWidget {
  final Map<String, dynamic> otherUser;

  const ChatPage({super.key, required this.otherUser});

  /// E2EE aktifken Firestore `notifications.body` alanında düz metin mesaj
  /// içeriğinin sızmasını önler.
  static String buildMessageNotificationBody({
    required String currentUsername,
    required String text,
    required bool hasGhostLife,
    required bool isE2eeReady,
  }) {
    if (hasGhostLife) {
      return '$currentUsername tek bakışlık bir gönderi yolladı';
    }
    if (text.isNotEmpty) {
      return isE2eeReady
          ? '$currentUsername: 🔒 Yeni şifreli mesaj'
          : '$currentUsername: $text';
    }
    return '$currentUsername sana bir fotoğraf gönderdi';
  }

  static const String encryptedPendingPlaceholder = '🔒 Şifreli mesaj...';
  static const String encryptedFailedPlaceholder =
      '🔒 Şifreli mesaj çözülemedi';

  static bool isDecryptionPlaceholder(String text) =>
      text == encryptedPendingPlaceholder ||
      text == encryptedFailedPlaceholder ||
      text == '🔒 Şifreli mesaj' ||
      text == '🔒 Bu mesaj başka bir cihazın anahtarıyla şifrelenmiş' ||
      text == '⚠️ Mesaj doğrulanamadı (kurcalanmış olabilir)';

  /// Uzak Firestore belgesindeki E2EE şifreli metni çözer.
  /// Şifreli metin asla ham `e2ee:v1:...` olarak UI'ya sızdırılmaz.
  static Future<String> decryptRemotePayload({
    required String payload,
    required String senderUid,
    required String receiverUid,
  }) async {
    if (!E2EEService.isEncrypted(payload)) return payload;
    try {
      final clear = await E2EEService.instance.decrypt(
        payload,
        senderUid: senderUid,
        receiverUid: receiverUid,
      );
      if (E2EEService.isEncrypted(clear) || clear.isEmpty) {
        return encryptedFailedPlaceholder;
      }
      return clear;
    } catch (_) {
      return encryptedFailedPlaceholder;
    }
  }

  /// Masaüstü ve mobil sohbetlerde ortak güvenlik/TOFU onay penceresi.
  static void showEncryptionSecurityModal(
    BuildContext context, {
    required String otherUid,
    required String otherName,
  }) {
    final safetyFuture =
        GhostGuardService.instance.getCryptographicSafetyNumber(otherUid);
    final keyChanged = E2EEService.instance.hasUnverifiedKeyChange(otherUid);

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
                    color: (keyChanged
                            ? AppColors.warningColor
                            : AppColors.successColor)
                        .withOpacity(0.14),
                  ),
                  child: Icon(
                    keyChanged
                        ? Icons.warning_amber_rounded
                        : Icons.lock_rounded,
                    color: keyChanged
                        ? AppColors.warningColor
                        : AppColors.successColor,
                    size: 28,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  keyChanged
                      ? 'Güvenlik Anahtarı Değişti!'
                      : 'X25519 + AES-256-GCM Uçtan Uca Şifreleme',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.primaryText,
                    fontWeight: FontWeight.w700,
                    fontSize: 17,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  keyChanged
                      ? '$otherName cihazını değiştirmiş olabilir. Güvenlik numarasını karşı tarafla doğruladıktan sonra yeni anahtarı onaylayın.'
                      : 'Bu sohbetteki mesajlar ve WebRTC aramaları X25519 ECDH + AES-256-GCM ile cihazınızda şifrelenir. Aşağıdaki 60 haneli güvenlik numarasını karşı tarafla doğrulayabilirsiniz.',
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
                        'Kriptografik Güvenlik Numarası ($otherName)',
                        style: TextStyle(
                            color: AppColors.secondaryText, fontSize: 12),
                      ),
                      const SizedBox(height: 6),
                      FutureBuilder<String?>(
                        future: safetyFuture,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState ==
                              ConnectionState.waiting) {
                            return const Padding(
                              padding: EdgeInsets.all(8),
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              ),
                            );
                          }
                          final code = snapshot.data ??
                              'Karşı taraf henüz E2EE anahtarı yayımlamadı';
                          return SelectableText(
                            code,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: snapshot.data != null
                                  ? AppColors.successColor
                                  : AppColors.textMuted,
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                              letterSpacing: 1.5,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                if (keyChanged) ...[
                  GhostButton(
                    label: 'Yeni Anahtarı Onayla',
                    icon: Icons.verified_user_rounded,
                    expand: true,
                    onPressed: () async {
                      await E2EEService.instance.acceptKeyChange(otherUid);
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                  ),
                  const SizedBox(height: 8),
                ],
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

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> with WidgetsBindingObserver {
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  final _inputFocusNode = FocusNode();
  // Karşı tarafın yazıyor durumu (Firestore üzerinden gerçek zamanlı).
  bool _isPartnerTyping = false;
  StreamSubscription<bool>? _partnerTypingSub;
  Timer? _typingTimer;
  bool _sentTypingTrue = false;
  File? _selectedImage;
  bool _isUploading = false;
  bool _isRecordingVoice = false;
  String _ghostLife = '';

  // Yanıtlama ve düzenleme durumu
  ChatMessageItem? _replyingTo;
  ChatMessageItem? _editingItem;

  // Canlı Firestore akışından gelen E2EE mesajlar için yerel çözümleme önbelleği
  final Map<String, String> _decryptedCache = {};
  final Set<String> _decryptingKeys = {};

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
    E2EEService.instance.addListener(_onE2eeChanged);
    AppDataService.instance.addListener(_onChatPrefs);
    AppDataService.instance.lastDirectMessageError
        .addListener(_onDirectMessageError);
    final otherUid = _otherUid;
    if (otherUid.isNotEmpty) {
      AppDataService.instance.markMessagesAsRead(otherUid);
      FirestoreService.markConversationRead(otherUid);
      _partnerTypingSub =
          FirestoreService.watchPartnerTyping(otherUid).listen((active) {
        if (mounted && _isPartnerTyping != active) {
          setState(() => _isPartnerTyping = active);
        }
      });
    }
    _messageController.addListener(_handleLocalTyping);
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
      final jump = AppDataService.instance.takePendingJumpMessageText();
      if (jump != null && jump.isNotEmpty && mounted) {
        setState(() => _highlightedMessageText = jump);
        _highlightTimer?.cancel();
        _highlightTimer = Timer(const Duration(seconds: 4), () {
          if (mounted) setState(() => _highlightedMessageText = null);
        });
      }
    });
  }

  String? _highlightedMessageText;
  Timer? _highlightTimer;

  void _onChatPrefs() {
    if (mounted) setState(() {});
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
    if (E2EEService.instance.hasUnverifiedKeyChange(_otherUid)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(err),
          backgroundColor: AppColors.errorColor,
          duration: const Duration(seconds: 5),
          action: SnackBarAction(
            label: AppL10n.instance.tr('Anahtarı Doğrula', 'Verify Key'),
            textColor: Colors.white,
            onPressed: () {
              if (mounted) _showEncryptionSecurityModal(context);
            },
          ),
        ),
      );
    } else {
      showGhostToast(context, err, type: GhostToastType.error);
    }
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    E2EEService.instance.removeListener(_onE2eeChanged);
    AppDataService.instance.lastDirectMessageError
        .removeListener(_onDirectMessageError);
    AppDataService.instance.removeListener(_onChatPrefs);
    WidgetsBinding.instance.removeObserver(this);
    // Screenshot protection'ı devre dışı bırak
    if (AppDataService.instance.screenshotProtectionEnabled) {
      ScreenshotService.instance.disableScreenshotProtection();
    }
    _typingTimer?.cancel();
    _partnerTypingSub?.cancel();
    if (_sentTypingTrue && _otherUid.isNotEmpty) {
      FirestoreService.setTypingStatus(_otherUid, false);
    }
    if (_isRecordingVoice) {
      VoiceNoteService.instance.cancelRecording();
    }
    _messageController.removeListener(_handleLocalTyping);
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

  Future<void> _pickImage() async {
    final file = await MediaService.pickImage();
    if (file != null && mounted) {
      setState(() => _selectedImage = file);
    }
  }

  void _removeSelectedImage() {
    setState(() => _selectedImage = null);
  }

  void _handleLocalTyping() {
    final other = _otherUid;
    if (other.isEmpty) return;
    final hasText = _messageController.text.trim().isNotEmpty;
    if (hasText && !_sentTypingTrue) {
      _sentTypingTrue = true;
      FirestoreService.setTypingStatus(other, true);
    }
    _typingTimer?.cancel();
    if (hasText) {
      _typingTimer = Timer(const Duration(seconds: 3), () {
        _sentTypingTrue = false;
        FirestoreService.setTypingStatus(other, false);
      });
    } else if (_sentTypingTrue) {
      _sentTypingTrue = false;
      FirestoreService.setTypingStatus(other, false);
    }
  }

  Future<void> _toggleVoiceRecording() async {
    if (_isRecordingVoice) {
      setState(() => _isRecordingVoice = false);
      final recorded = await VoiceNoteService.instance.stopRecording();
      if (recorded == null) {
        if (mounted) {
          showGhostToast(
            context,
            AppL10n.instance.tr(
              'Sesli mesaj kaydedilemedi.',
              'Could not record voice note.',
            ),
            type: GhostToastType.warning,
          );
        }
        return;
      }
      AppDataService.instance.sendDirectMessage(
        _otherUid,
        '',
        audioDataUri: recorded.dataUri,
        audioDurationSec: recorded.durationSec,
        replyToId: _replyingTo?.id,
        replyToText: _replyingTo?.text,
        replyToSender: _replyingTo != null
            ? (_replyingTo!.isMe ? 'Sen' : _displayName)
            : null,
        ghostLife: _ghostLife,
      );
      final sendFuture = AppDataService.instance.lastSendFuture;
      final sentOk = sendFuture == null ? true : await sendFuture;
      if (sentOk && mounted) setState(() => _replyingTo = null);
    } else {
      final ok = await VoiceNoteService.instance.startRecording();
      if (ok && mounted) {
        setState(() => _isRecordingVoice = true);
        showGhostToast(
          context,
          AppL10n.instance.tr(
            '🎤 Kaydediliyor... Göndermek için tekrar mikrofon simgesine dokun.',
            '🎤 Recording... Tap mic again to send.',
          ),
          duration: const Duration(seconds: 2),
        );
      } else if (mounted) {
        showGhostToast(
          context,
          AppL10n.instance.tr(
            'Mikrofona erişilemedi.',
            'Microphone unavailable.',
          ),
          type: GhostToastType.error,
        );
      }
    }
  }

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (_editingItem != null) {
      final editing = _editingItem!;
      if (text.isEmpty) return;
      _messageController.clear();
      setState(() => _editingItem = null);
      await AppDataService.instance
          .editDirectMessage(_otherUid, editing.id, text);
      return;
    }
    if (text.isEmpty && _selectedImage == null) return;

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

    String? imageUrl;
    if (_selectedImage != null) {
      setState(() => _isUploading = true);

      // Önce güvenli yükleme dene (backend ClamAV + EXIF temizleme)
      try {
        imageUrl = await MediaSecurityService.uploadSecure(_selectedImage!);
      } on BackendUnavailableException catch (e) {
        if (mounted) {
          setState(() => _isUploading = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('❌ Yükleme hatası: $e'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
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
      final replyTarget = _replyingTo;
      final replySenderLabel = replyTarget != null
          ? (replyTarget.isMe ? 'Sen' : _displayName)
          : null;

      // AppDataService.sendDirectMessage E2EE şifreleyip Firestore'a yazar ve Push tetikler
      AppDataService.instance.sendDirectMessage(
        widget.otherUser['uid'],
        text,
        imageUrl: imageUrl,
        replyToId: replyTarget?.id,
        replyToText: replyTarget?.text,
        replyToSender: replySenderLabel,
        ghostLife: _ghostLife,
      );

      if (text.isNotEmpty) {
        final meUid = AppDataService.instance.currentUser.uid;
        final otherUid = '${widget.otherUser['uid'] ?? ''}';
        unawaited(
          LocalMessageStoreService.instance.saveMessage(
            LocalStoredMessage(
              id: 'local_${DateTime.now().microsecondsSinceEpoch}',
              chatId: FirestoreService.getChatId(meUid, otherUid),
              senderUid: meUid,
              receiverUid: otherUid,
              text: text,
              createdAt: DateTime.now(),
            ),
          ),
        );
      }

      final sendFuture = AppDataService.instance.lastSendFuture;
      final sentOk = sendFuture == null ? true : await sendFuture;
      if (!sentOk) return;

      _messageController.clear();
      if (_sentTypingTrue) {
        _sentTypingTrue = false;
        FirestoreService.setTypingStatus(_otherUid, false);
      }
      if (mounted) {
        setState(() {
          _selectedImage = null;
          _replyingTo = null;
        });
      }

      final currentUid = AppDataService.instance.currentUser.uid.isNotEmpty
          ? AppDataService.instance.currentUser.uid
          : FirebaseAuth.instance.currentUser?.uid;
      final currentUsername =
          AppDataService.instance.currentUser.username.isNotEmpty
              ? AppDataService.instance.currentUser.username
              : (FirebaseAuth.instance.currentUser?.email?.split('@')[0] ??
                  'Birisi');

      if (FirestoreService.isAvailable) {
        try {
          await FirestoreService.createNotification(
            userUid: widget.otherUser['uid'],
            type: 'message',
            title: 'Yeni Mesaj',
            body: ChatPage.buildMessageNotificationBody(
              currentUsername: currentUsername,
              text: text,
              hasGhostLife: _ghostLife.isNotEmpty,
              isE2eeReady: E2EEService.instance.isReady,
            ),
            relatedUserUid: currentUid,
            sendPush: false,
          );
        } catch (_) {}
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
      if (mounted) {
        showGhostToast(context, e.toString(), type: GhostToastType.error);
      }
    }
  }

  Future<void> _sendDecisionCard() async {
    final encoded = await showDecisionCardSheet(context);
    if (encoded == null || !mounted) return;
    AppDataService.instance.sendDirectMessage(
      _otherUid,
      encoded,
      ghostLife: _ghostLife,
    );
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

  bool _presenceFresh(Map<String, dynamic> data) {
    if (data['isOnline'] != true) return false;
    final raw = data['lastSeen'];
    DateTime? seen;
    if (raw is Timestamp) seen = raw.toDate();
    if (raw is String) seen = DateTime.tryParse(raw);
    if (seen == null) return false;
    return DateTime.now().difference(seen) <= const Duration(seconds: 90);
  }

  String _resolveRemoteTextSync({
    required String rawText,
    required String messageId,
    required String senderUid,
    required String receiverUid,
    required List<GhostChatMessage> localMessages,
  }) {
    if (!E2EEService.isEncrypted(rawText)) return rawText;
    final cacheKey = '$senderUid|$receiverUid|$rawText';
    final cached = _decryptedCache[cacheKey];
    if (cached != null) return cached;

    for (final m in localMessages) {
      if (m.id == messageId &&
          m.text.isNotEmpty &&
          !E2EEService.isEncrypted(m.text) &&
          !ChatPage.isDecryptionPlaceholder(m.text)) {
        _decryptedCache[cacheKey] = m.text;
        return m.text;
      }
    }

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

  /// Firestore akışı yoksa yerel veriden çevrimiçi bilgisini çıkarır.
  bool _fallbackOnline() {
    final uid = _otherUid;
    for (final u in AppDataService.instance.allUsers) {
      if (u.uid == uid) return u.isRecentlyActive;
    }
    return widget.otherUser['isOnline'] == true;
  }

  @override
  Widget build(BuildContext context) {
    final keyChanged = E2EEService.instance.hasUnverifiedKeyChange(_otherUid);
    return Scaffold(
      backgroundColor: AppColors.backgroundColor,
      appBar: _buildAppBar(context),
      body: Column(
        children: [
          if (keyChanged)
            ChatTofuWarningBanner(
              peerName: _displayName,
              onVerify: () => _showEncryptionSecurityModal(context),
            ),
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

                    if (snapshot.hasError &&
                        !hasRemote &&
                        localMessages.isEmpty) {
                      return GhostEmptyState(
                        icon: Icons.cloud_off_rounded,
                        title: 'Mesajlar yüklenemedi',
                        message:
                            'Sohbet akışına şu an ulaşılamıyor (${snapshot.error}).',
                      );
                    }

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
                        final receiver = message['receiverUid']?.toString() ??
                            (sender == myUid ? _otherUid : (myUid ?? ''));
                        if (sender == _otherUid && message['isRead'] != true) {
                          FirestoreService.markMessageAsRead(doc.id);
                        }
                        final rawReacts = message['reactions'];
                        final reacts = rawReacts is Map
                            ? rawReacts.map((k, v) => MapEntry('$k', '$v'))
                            : const <String, String>{};
                        final rawText =
                            (message['messageText'] ?? '').toString();
                        final resolvedText = _resolveRemoteTextSync(
                          rawText: rawText,
                          messageId: doc.id,
                          senderUid: sender,
                          receiverUid: receiver,
                          localMessages: localMessages,
                        );
                        final rawReply = message['replyToText'] as String?;
                        final resolvedReply = rawReply == null
                            ? null
                            : _resolveRemoteTextSync(
                                rawText: rawReply,
                                messageId: '${doc.id}_reply',
                                senderUid: sender,
                                receiverUid: receiver,
                                localMessages: localMessages,
                              );
                        final rawIsEncrypted = message['isEncrypted'];
                        final bool isMsgEncrypted = rawIsEncrypted is bool
                            ? rawIsEncrypted
                            : (rawText.isEmpty ||
                                rawText == GhostView.tombstone ||
                                E2EEService.isEncrypted(rawText));
                        return ChatMessageItem(
                          id: doc.id,
                          senderUid: sender,
                          text: resolvedText,
                          imageUrl: message['imageUrl'] as String? ??
                              message['mediaUrl'] as String?,
                          audioDataUri: message['audioDataUri'] as String?,
                          audioDurationSec:
                              (message['audioDurationSec'] as num?)?.toInt(),
                          replyToText: resolvedReply,
                          replyToSender: message['replyToSender'] as String?,
                          isEdited: message['isEdited'] == true,
                          reactions: reacts,
                          isMe: sender == myUid,
                          time: ts is Timestamp ? ts.toDate() : null,
                          isRead: message['isRead'] == true,
                          isEncrypted: isMsgEncrypted,
                          ghostLife: '${message['ghostLife'] ?? ''}',
                          ghostExpiresAt: DateTime.tryParse(
                              '${message['ghostExpiresAt'] ?? ''}'),
                          ghostOpenedAt: DateTime.tryParse(
                              '${message['ghostOpenedAt'] ?? ''}'),
                        );
                      }).toList()
                        ..sort((a, b) {
                          final ta = a.time ?? DateTime.now();
                          final tb = b.time ?? DateTime.now();
                          return ta.compareTo(tb);
                        });
                    } else {
                      // Yerel (masaüstü) mesajlara geri dönüş
                      final myUid = AppDataService.instance.currentUser.uid;
                      items = localMessages.map((msg) {
                        final item = ChatMessageItem.fromLocal(msg, myUid);
                        if (!E2EEService.isEncrypted(item.text) &&
                            (item.replyToText == null ||
                                !E2EEService.isEncrypted(item.replyToText!))) {
                          return item;
                        }
                        final resolvedText = _resolveRemoteTextSync(
                          rawText: item.text,
                          messageId: item.id,
                          senderUid: msg.senderUid,
                          receiverUid: msg.receiverUid,
                          localMessages: localMessages,
                        );
                        final resolvedReply = item.replyToText == null
                            ? null
                            : _resolveRemoteTextSync(
                                rawText: item.replyToText!,
                                messageId: '${item.id}_reply',
                                senderUid: msg.senderUid,
                                receiverUid: msg.receiverUid,
                                localMessages: localMessages,
                              );
                        return ChatMessageItem(
                          id: item.id,
                          senderUid: item.senderUid,
                          text: resolvedText,
                          imageUrl: item.imageUrl,
                          audioDataUri: item.audioDataUri,
                          audioDurationSec: item.audioDurationSec,
                          replyToText: resolvedReply,
                          replyToSender: item.replyToSender,
                          isEdited: item.isEdited,
                          reactions: item.reactions,
                          isMe: item.isMe,
                          time: item.time,
                          isRead: item.isRead,
                          isEncrypted: item.isEncrypted,
                          ghostLife: item.ghostLife,
                          ghostExpiresAt: item.ghostExpiresAt,
                          ghostOpenedAt: item.ghostOpenedAt,
                          source: item.source,
                        );
                      }).toList();
                    }

                    return Column(
                      children: [
                        _PinnedBar(chatId: _otherUid, items: items),
                        Expanded(
                          child: ChatMessageList(
                      messages: items,
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                      highlightText: _highlightedMessageText,
                      onMessageLongPress: (item, _) =>
                          _showMobileMessageActions(item),
                      onToggleReaction: (item, emoji) => AppDataService.instance
                          .toggleDirectMessageReaction(
                              _otherUid, item.id, emoji),
                    ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),

          // Yazıyor göstergesi
          if (_isPartnerTyping)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
              child: Row(
                children: [
                  Text(
                    '$_displayName ${AppL10n.instance.tr('yazıyor', 'is typing')}',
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

          if (_replyingTo != null || _editingItem != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.surfaceColor,
                border: Border(top: BorderSide(color: AppColors.borderColor)),
              ),
              child: Row(
                children: [
                  Icon(
                    _editingItem != null
                        ? Icons.edit_outlined
                        : Icons.reply_rounded,
                    size: 18,
                    color: AppColors.accent,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _editingItem != null
                          ? '${AppL10n.instance.tr('Mesaj düzenleniyor', 'Editing message')}: ${_editingItem!.text}'
                          : '${AppL10n.instance.tr('Yanıtlanıyor', 'Replying')}: ${_replyingTo!.text.isNotEmpty ? _replyingTo!.text : 'Medya'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.secondaryText,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                  GhostIconButton(
                    icon: Icons.close_rounded,
                    size: 28,
                    onPressed: () {
                      setState(() {
                        if (_editingItem != null) {
                          _messageController.clear();
                        }
                        _replyingTo = null;
                        _editingItem = null;
                      });
                    },
                  ),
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
                        ? AppL10n.instance
                            .tr('Mesaj yaz...', 'Write a message...')
                        : AppL10n.instance.tr(
                            'Mesajlaşmak için karşılıklı takipleşin (GT)',
                            'Follow each other to message',
                          ),
                    onAttach: isMutual ? _pickImage : null,
                    onSend: _sendMessage,
                    submitOnEnter: chatIsDesktopPlatform,
                    extraActions: [
                      GhostIconButton(
                        icon: Icons.how_to_vote_rounded,
                        tooltip: 'Oylama, buluşma veya hesap kartı',
                        onPressed: isMutual ? _sendDecisionCard : null,
                      ),
                      GhostIconButton(
                        icon: Icons.translate_rounded,
                        tooltip: 'Okuma dili: ${LiveTranslate.instance.languageLabel}',
                        onPressed: () => showReadLanguageSheet(context),
                      ),
                      GhostIconButton(
                        icon: Icons.auto_awesome_rounded,
                        tooltip: AppL10n.instance
                            .tr('Hangout oyunları', 'Hangout games'),
                        onPressed: isMutual ? _openGhostHangout : null,
                      ),
                      GhostIconButton(
                        icon: Icons.timer_outlined,
                        active: _ghostLife.isNotEmpty,
                        tooltip: _ghostLife.isEmpty
                            ? 'Tek bakışlık gönder'
                            : 'Tek bakış: ${GhostView.label(_ghostLife)}',
                        onPressed: isMutual
                            ? () => setState(() {
                                  const order = ['', 'once', 'hour', 'tonight'];
                                  final i = order.indexOf(_ghostLife);
                                  _ghostLife = order[(i + 1) % order.length];
                                })
                            : null,
                      ),
                      GhostIconButton(
                        icon: _isRecordingVoice
                            ? Icons.stop_circle_rounded
                            : Icons.mic_none_rounded,
                        active: _isRecordingVoice,
                        color: _isRecordingVoice ? AppColors.errorColor : null,
                        tooltip: _isRecordingVoice
                            ? AppL10n.instance
                                .tr('Kaydı Gönder', 'Send Voice Note')
                            : AppL10n.instance.tr('Sesli Mesaj', 'Voice Note'),
                        onPressed: isMutual ? _toggleVoiceRecording : null,
                      ),
                    ],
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
            isOnline = userData == null ? false : _presenceFresh(userData);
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
                      () {
                        final other = AppDataService.instance.findUserByUid(
                            widget.otherUser['uid']?.toString() ?? '');
                        final activity = other?.customStatus ?? '';
                        if (activity.isNotEmpty) return activity;
                        if (isOnline) return 'Çevrimiçi';
                        return other?.onlineStatusText ?? 'Çevrimdışı';
                      }(),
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
          icon: E2EEService.instance.hasUnverifiedKeyChange(_otherUid)
              ? Icons.warning_amber_rounded
              : Icons.shield_outlined,
          color: E2EEService.instance.hasUnverifiedKeyChange(_otherUid)
              ? AppColors.warningColor
              : null,
          tooltip: E2EEService.instance.hasUnverifiedKeyChange(_otherUid)
              ? 'Güvenlik anahtarı değişti — doğrulama gerekli'
              : '256-Bit Şifreleme & Kalkan',
          onPressed: () => _showEncryptionSecurityModal(context),
        ),
        GhostIconButton(
          icon: Icons.more_vert_rounded,
          tooltip: 'Sohbet',
          onPressed: () => _showChatMenu(context),
        ),
        GhostIconButton(
          icon: Icons.flag_outlined,
          tooltip: 'Kullanıcıyı Bildir',
          onPressed: () => GhostReportDialog.show(
            context,
            targetId: _otherUid,
            targetType: 'user',
            targetLabel: _displayName,
          ),
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  void _showMobileMessageActions(ChatMessageItem item) {
    const quickEmojis = ['❤️', '👍', '😂', '🔥', '😮', '👏'];
    final l10n = AppL10n.instance;
    final hasDecryptedText = item.text.isNotEmpty &&
        !E2EEService.isEncrypted(item.text) &&
        item.text != ChatPage.encryptedPendingPlaceholder &&
        item.text != ChatPage.encryptedFailedPlaceholder;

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
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final emoji in quickEmojis)
                      InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () {
                          Navigator.pop(ctx);
                          AppDataService.instance.toggleDirectMessageReaction(
                            _otherUid,
                            item.id,
                            emoji,
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child:
                              Text(emoji, style: const TextStyle(fontSize: 24)),
                        ),
                      ),
                  ],
                ),
              ),
              Divider(color: AppColors.borderColor, height: 8),
              GhostListTile(
                icon: Icons.reply_rounded,
                title: l10n.tr('Yanıtla', 'Reply'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() {
                    _editingItem = null;
                    _replyingTo = item;
                  });
                  _inputFocusNode.requestFocus();
                },
              ),
              if (item.isMe && hasDecryptedText)
                GhostListTile(
                  icon: Icons.edit_outlined,
                  title: l10n.tr('Mesajı düzenle', 'Edit message'),
                  onTap: () {
                    Navigator.pop(ctx);
                    setState(() {
                      _replyingTo = null;
                      _editingItem = item;
                      _messageController.text = item.text;
                      _messageController.selection = TextSelection.fromPosition(
                        TextPosition(offset: item.text.length),
                      );
                    });
                    _inputFocusNode.requestFocus();
                  },
                ),
              GhostListTile(
                icon: Icons.push_pin_rounded,
                title: ChatPins.instance.isPinned(_otherUid, item.id)
                    ? 'Sabitlemeyi kaldır'
                    : 'Sabitle',
                onTap: () {
                  Navigator.pop(ctx);
                  ChatPins.instance.toggle(_otherUid, item.id);
                },
              ),
              if (hasDecryptedText)
                GhostListTile(
                  icon: Icons.copy_rounded,
                  title: l10n.tr('Metni kopyala', 'Copy text'),
                  onTap: () {
                    Navigator.pop(ctx);
                    Clipboard.setData(ClipboardData(text: item.text));
                    showGhostToast(
                      context,
                      l10n.tr('Mesaj panoya kopyalandı', 'Copied to clipboard'),
                      type: GhostToastType.success,
                    );
                  },
                ),
              if (item.imageUrl != null && item.imageUrl!.isNotEmpty)
                GhostListTile(
                  icon: Icons.image_outlined,
                  title: l10n.tr('Görseli aç', 'Open image'),
                  onTap: () {
                    Navigator.pop(ctx);
                    GhostMediaGalleryDialog.show(context,
                        imageUrl: item.imageUrl!, title: 'Paylaşılan Medya');
                  },
                ),
              GhostListTile(
                icon: Icons.download_rounded,
                title: l10n.tr('İndir', 'Download'),
                onTap: () {
                  Navigator.pop(ctx);
                  ChatExports.downloadMessage(
                    context,
                    name: _displayName,
                    text: item.text,
                    imageUrl: item.imageUrl,
                    audioDataUri: item.audioDataUri,
                    time: item.time,
                  );
                },
              ),
              GhostListTile(
                icon: Icons.visibility_off_outlined,
                title: l10n.tr('Kendin için sil', 'Delete for me'),
                onTap: () {
                  Navigator.pop(ctx);
                  ChatExports.deleteForMe(
                    context,
                    otherUid: _otherUid,
                    messageId: item.id,
                  );
                },
              ),
              if (item.isMe)
                GhostListTile(
                  icon: Icons.delete_forever_outlined,
                  title: l10n.tr('Herkesten sil', 'Delete for everyone'),
                  variant: GhostButtonVariant.danger,
                  onTap: () {
                    Navigator.pop(ctx);
                    ChatExports.deleteForEveryone(
                      context,
                      otherUid: _otherUid,
                      messageId: item.id,
                    );
                  },
                ),
              GhostListTile(
                icon: Icons.forum_outlined,
                title: l10n.tr('Sohbeti sil', 'Delete chat'),
                variant: GhostButtonVariant.danger,
                onTap: () async {
                  Navigator.pop(ctx);
                  await ChatExports.deleteChat(
                    context,
                    otherUid: _otherUid,
                    name: _displayName,
                  );
                  if (!mounted) return;
                  if (Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showChatMenu(BuildContext context) {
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
              GhostListTile(
                icon: Icons.download_rounded,
                title: 'Sohbeti indir',
                onTap: () {
                  Navigator.pop(ctx);
                  ChatExports.downloadChat(
                    context,
                    name: _displayName,
                    messages:
                        AppDataService.instance.getMessagesForUser(_otherUid),
                    myUid: AppDataService.instance.currentUser.uid,
                  );
                },
              ),
              GhostListTile(
                icon: Icons.delete_outline_rounded,
                title: 'Sohbeti sil',
                variant: GhostButtonVariant.danger,
                onTap: () async {
                  final navigator = Navigator.of(context);
                  Navigator.pop(ctx);
                  await ChatExports.deleteChat(
                    context,
                    otherUid: _otherUid,
                    name: _displayName,
                  );
                  if (!context.mounted) return;
                  if (navigator.canPop()) navigator.pop();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showEncryptionSecurityModal(BuildContext context) {
    ChatPage.showEncryptionSecurityModal(
      context,
      otherUid: widget.otherUser['uid']?.toString() ?? '',
      otherName: widget.otherUser['fullName']?.toString() ??
          widget.otherUser['username']?.toString() ??
          'Kullanıcı',
    );
  }
}

class _PinnedBar extends StatelessWidget {
  final String chatId;
  final List<ChatMessageItem> items;

  const _PinnedBar({required this.chatId, required this.items});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ChatPins.instance,
      builder: (context, _) {
        final ids = ChatPins.instance.idsFor(chatId);
        ChatMessageItem? pinned;
        for (final item in items) {
          if (ids.contains(item.id)) {
            pinned = item;
            break;
          }
        }
        if (pinned == null) return const SizedBox.shrink();
        final card = DecisionCard.tryParse(pinned.text);
        final label = card?.title.isNotEmpty == true ? card!.title : pinned.text;
        return Material(
          color: AppColors.surface,
          child: ListTile(
            dense: true,
            leading: Icon(Icons.push_pin_rounded, color: AppColors.accent, size: 18),
            title: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
            ),
            subtitle: Text(
              'Sabitlendi · dokununca kalkar',
              style: TextStyle(color: AppColors.textMuted, fontSize: 11),
            ),
            onTap: () => ChatPins.instance.toggle(chatId, pinned!.id),
          ),
        );
      },
    );
  }
}

