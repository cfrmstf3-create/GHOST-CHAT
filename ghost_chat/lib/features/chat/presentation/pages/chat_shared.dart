part of 'chat_page.dart';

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
/// Sohbet listesi araması: kişinin adı / kullanıcı adı ya da o kişiyle
/// yazışılan (çözülmüş) mesajlardan biri tüm arama kelimelerini içeriyorsa
/// eşleşir. Türkçe karakter ve büyük/küçük harf farkı önemsenmez.
bool chatContactMatches(
    AppDataService data, GhostUserModel user, List<String> tokens) {
  if (tokens.isEmpty) return true;
  if (SearchText.matchesAll(tokens, [user.fullName, user.username])) {
    return true;
  }
  for (final m in data.getMessagesForUser(user.uid)) {
    final text = AppDataService.searchableChatText(m);
    if (text != null && SearchText.matchesAll(tokens, [text])) return true;
  }
  return false;
}

String chatPreviewText(GhostChatMessage msg, String myUid) {
  final trimmed = msg.text.trim();
  final body = trimmed.isNotEmpty
      ? (E2EEService.isEncrypted(trimmed)
          ? '🔒 Şifreli mesaj'
          : trimmed.replaceAll(RegExp(r'\s+'), ' '))
      : ((msg.audioDataUri != null && msg.audioDataUri!.isNotEmpty)
          ? '🎤 Sesli mesaj'
          : ((msg.imageUrl != null && msg.imageUrl!.isNotEmpty)
              ? '📷 Fotoğraf'
              : ''));
  return msg.senderUid == myUid ? 'Sen: $body' : body;
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Görünüm katmanının kullandığı zengin mesaj modeli.
class ChatMessageItem {
  final String id;
  final String senderUid;
  final String text;
  final String? imageUrl;
  final String? audioDataUri;
  final int? audioDurationSec;
  final String? replyToText;
  final String? replyToSender;
  final bool isEdited;
  final Map<String, String> reactions;
  final bool isMe;
  final DateTime? time;
  final bool isRead;
  final bool isEncrypted;
  final String ghostLife;
  final DateTime? ghostExpiresAt;
  final DateTime? ghostOpenedAt;

  /// Orijinal mesaj nesnesi (ör. [GhostChatMessage]).
  final Object? source;

  const ChatMessageItem({
    required this.id,
    required this.senderUid,
    required this.text,
    this.imageUrl,
    this.audioDataUri,
    this.audioDurationSec,
    this.replyToText,
    this.replyToSender,
    this.isEdited = false,
    this.reactions = const {},
    required this.isMe,
    this.time,
    required this.isRead,
    this.isEncrypted = true,
    this.ghostLife = '',
    this.ghostExpiresAt,
    this.ghostOpenedAt,
    this.source,
  });

  factory ChatMessageItem.fromLocal(GhostChatMessage msg, String myUid) =>
      ChatMessageItem(
        id: msg.id,
        senderUid: msg.senderUid,
        text: msg.text,
        imageUrl: msg.imageUrl,
        audioDataUri: msg.audioDataUri,
        audioDurationSec: msg.audioDurationSec,
        replyToText: msg.replyToText,
        replyToSender: msg.replyToSender,
        isEdited: msg.isEdited,
        reactions: msg.reactions,
        isMe: msg.senderUid == myUid,
        time: msg.timestamp,
        isRead: msg.isRead,
        isEncrypted: msg.isEncrypted,
        ghostLife: msg.ghostLife,
        ghostExpiresAt: msg.ghostExpiresAt,
        ghostOpenedAt: msg.ghostOpenedAt,
        source: msg,
      );

  bool get isGhost => GhostView.isLife(ghostLife);

  bool get ghostSpent => GhostView.spent(
        life: ghostLife,
        text: text,
        openedAt: ghostOpenedAt,
        expiresAt: ghostExpiresAt,
      );

  bool get hasImage => imageUrl != null && imageUrl!.isNotEmpty;
  bool get hasAudio => audioDataUri != null && audioDataUri!.isNotEmpty;
  bool get hasReply =>
      (replyToText != null && replyToText!.isNotEmpty) ||
      (replyToSender != null && replyToSender!.isNotEmpty);
}

/// Kronolojik mesaj listesini en yeni altta olacak şekilde, gruplanmış
/// balonlar ve tarih ayırıcılarıyla çizer.
class ChatMessageList extends StatelessWidget {
  final List<ChatMessageItem> messages;
  final ScrollController? controller;
  final EdgeInsetsGeometry padding;
  final void Function(ChatMessageItem item, Offset globalPosition)?
      onMessageContextMenu;
  final void Function(ChatMessageItem item, Offset globalPosition)?
      onMessageLongPress;
  final void Function(ChatMessageItem item, String emoji)? onToggleReaction;
  final Widget? header;
  final String? highlightText;

  const ChatMessageList({
    super.key,
    required this.messages,
    this.controller,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    this.onMessageContextMenu,
    this.onMessageLongPress,
    this.onToggleReaction,
    this.header,
    this.highlightText,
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

        final isHighlighted = highlightText != null &&
            highlightText!.isNotEmpty &&
            SearchText.fold(msg.text).contains(SearchText.fold(highlightText));

        final bubble = ChatMessageBubble(
          item: msg,
          groupedWithPrevious: groupedPrev,
          groupedWithNext: groupedNext,
          onContextMenu: onMessageContextMenu,
          onLongPress: onMessageLongPress ?? onMessageContextMenu,
          onToggleReaction: onToggleReaction,
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showDate) ChatDateSeparator(date: msg.time!),
            Padding(
              padding:
                  EdgeInsets.only(top: groupedPrev ? 2 : (showDate ? 0 : 10)),
              child: isHighlighted
                  ? AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: AppColors.accent.withOpacity(0.14),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppColors.accent.withOpacity(0.55),
                        ),
                      ),
                      child: bubble,
                    )
                  : bubble,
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

/// Tek bakışlık özel mesaj: açılmadan mühürlü, açılınca kaybolur.
class _GhostSeal extends StatelessWidget {
  final ChatMessageItem item;
  final Color color;
  const _GhostSeal({required this.item, required this.color});

  Future<void> _open(BuildContext context) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Bu bir kez görünecek'),
        content: Text(
          '${GhostView.label(item.ghostLife)} içinde açılmazsa kaybolur. Açtıktan sonra iki taraftan da silinir.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Aç'),
          ),
        ],
      ),
    );
    if (go != true || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(GhostView.label(item.ghostLife)),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (item.hasImage)
                GhostMediaView(
                  imageSource: item.imageUrl!,
                  width: 260,
                  height: 180,
                  borderRadius: BorderRadius.circular(12),
                ),
              if (item.hasAudio)
                TextButton(
                  onPressed: () => VoiceNoteService.instance
                      .playVoiceNote(item.audioDataUri!),
                  child: Text(
                    'Ses kaydı · ${item.audioDurationSec ?? 0} sn',
                  ),
                ),
              if (item.text.isNotEmpty && item.text != GhostView.tombstone)
                Text(item.text),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Kapat'),
          ),
        ],
      ),
    );
    await AppDataService.instance.consumeGhostMessage(item.id);
  }

  @override
  Widget build(BuildContext context) {
    if (item.ghostSpent) {
      final expired =
          item.ghostOpenedAt == null && item.text != GhostView.tombstone;
      return Text(
        expired ? 'Süresi doldu' : 'Açıldı',
        style: TextStyle(color: color, fontWeight: FontWeight.w600),
      );
    }
    return TextButton(
      onPressed: () => _open(context),
      child: Text(
        'Tek bakış · ${GhostView.label(item.ghostLife)} · aç',
        style: TextStyle(color: color),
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
  final void Function(ChatMessageItem item, String emoji)? onToggleReaction;

  const ChatMessageBubble({
    super.key,
    required this.item,
    this.groupedWithPrevious = false,
    this.groupedWithNext = false,
    this.onContextMenu,
    this.onLongPress,
    this.onToggleReaction,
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
    if (!context.mounted) return;

    if (safetyResult.requiresWarning) {
      // Uyarı dialog'u göster
      final shouldOpen = await UrlWarningDialog.show(
        context,
        url: url,
        safetyResult: safetyResult,
      );
      if (!context.mounted) return;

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
            if (item.isGhost && isMe && !item.ghostSpent)
              Text(
                'Tek bakış',
                style: TextStyle(fontSize: 10.5, color: meta, height: 1),
              ),
            if (item.isEdited) ...[
              Text(
                AppL10n.instance.tr('(düzenlendi) ', '(edited) '),
                style: TextStyle(
                  fontSize: 10,
                  color: meta,
                  fontStyle: FontStyle.italic,
                  height: 1,
                ),
              ),
            ],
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
                color: item.isRead ? const Color(0xFF38BDF8) : meta,
              ),
            ],
          ],
        );

        Widget? replyHeader;
        if (item.hasReply) {
          replyHeader = Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(isMe ? 0.18 : 0.14),
              borderRadius: BorderRadius.circular(8),
              border: Border(
                left: BorderSide(
                  color: isMe ? Colors.white70 : AppColors.accent,
                  width: 3,
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (item.replyToSender != null &&
                    item.replyToSender!.isNotEmpty)
                  Text(
                    item.replyToSender!,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: isMe ? Colors.white : AppColors.accent,
                    ),
                  ),
                Text(
                  item.replyToText ?? '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: fg.withOpacity(0.82),
                  ),
                ),
              ],
            ),
          );
        }

        Widget? voiceBlock;
        if (item.hasAudio) {
          final dur = item.audioDurationSec ?? 1;
          voiceBlock = InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () =>
                VoiceNoteService.instance.playVoiceNote(item.audioDataUri!),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isMe
                          ? Colors.white.withOpacity(0.22)
                          : AppColors.accentSoft,
                    ),
                    child: Icon(
                      Icons.play_arrow_rounded,
                      color: isMe ? Colors.white : AppColors.accent,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        AppL10n.instance.tr('Sesli Mesaj', 'Voice Note'),
                        style: TextStyle(
                          color: fg,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        '0:${dur.toString().padLeft(2, '0')}',
                        style: TextStyle(color: meta, fontSize: 11),
                      ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  metaRow,
                ],
              ),
            ),
          );
        }

        Widget? textBlock;
        final decision = DecisionCard.tryParse(item.text);
        if (decision != null) {
          final me = AppDataService.instance.currentUser.uid;
          var pinned = false;
          final source = item.source;
          if (source is GhostChatMessage) {
            final other = source.senderUid == me
                ? source.receiverUid
                : source.senderUid;
            pinned = ChatPins.instance.isPinned(other, item.id);
          } else if (source is GhostChannelMessage) {
            pinned = source.pinned;
          }
          textBlock = DecisionCardView(
            card: decision,
            votes: item.reactions,
            myUid: me,
            pinned: pinned,
            onVote: (index) {
              if (source is GhostChatMessage) {
                final other = source.senderUid == me
                    ? source.receiverUid
                    : source.senderUid;
                voteOnDirectCard(other, item.id, index);
              } else if (source is GhostChannelMessage) {
                voteOnChannelCard(source.channelId, item.id, index);
              }
            },
          );
        } else if (hasText) {
          textBlock = Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 10,
            runSpacing: 2,
            children: [
              if (item.isMe)
                MarkdownBody(
                  data: item.text,
                  selectable: false,
                  onTapLink: (text, href, title) => _onLink(context, href),
                  styleSheet: _markdownStyle(fg, isMe),
                )
              else
                IncomingMessageText(
                  text: item.text,
                  color: fg,
                  original: MarkdownBody(
                    data: item.text,
                    selectable: false,
                    onTapLink: (text, href, title) => _onLink(context, href),
                    styleSheet: _markdownStyle(fg, isMe),
                  ),
                ),
              Padding(
                  padding: const EdgeInsets.only(bottom: 1), child: metaRow),
            ],
          );
        }

        Widget content;
        if (item.isGhost && (item.ghostSpent || !isMe)) {
          content = _GhostSeal(item: item, color: fg);
        } else if (item.hasImage) {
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
        } else if (voiceBlock != null) {
          content = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (replyHeader != null) replyHeader,
              voiceBlock,
            ],
          );
        } else {
          final inner = textBlock ?? metaRow;
          content = replyHeader != null
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [replyHeader, inner],
                )
              : inner;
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

        // Emoji tepkilerini grupla (emoji -> sayı)
        final groupedReactions = <String, int>{};
        for (final emoji in item.reactions.values) {
          if (emoji.isNotEmpty && !DecisionCard.isVoteToken(emoji)) {
            groupedReactions[emoji] = (groupedReactions[emoji] ?? 0) + 1;
          }
        }

        return Align(
          alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment:
                isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onSecondaryTapDown: onContextMenu == null
                    ? null
                    : (d) => onContextMenu!(item, d.globalPosition),
                onLongPressStart: onLongPress == null
                    ? null
                    : (d) => onLongPress!(item, d.globalPosition),
                child: bubble,
              ),
              if (groupedReactions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final entry in groupedReactions.entries)
                        InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: onToggleReaction == null
                              ? null
                              : () => onToggleReaction!(item, entry.key),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.cardColor,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.borderColor),
                            ),
                            child: Text(
                              '${entry.key} ${entry.value}',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: AppColors.primaryText,
                                fontWeight: FontWeight.w600,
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

  MarkdownStyleSheet _markdownStyle(Color fg, bool isMe) {
    final codeBg =
        isMe ? Colors.black.withOpacity(0.22) : AppColors.veryLightGray;
    return MarkdownStyleSheet(
      p: TextStyle(
          color: fg,
          fontSize: AppDataService.instance.chatFontSize,
          height: 1.38),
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
    if (!isEnter || HardwareKeyboard.instance.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    // IME kompozisyonu sürerken Enter'ı yutma.
    if (widget.controller.value.composing.isValid) {
      return KeyEventResult.ignored;
    }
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
                                  fontSize:
                                      AppDataService.instance.chatFontSize,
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
                isOnline: user.isRecentlyActive ? true : null,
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
                        if (user.isRecentlyActive) ...[
                          const SizedBox(width: 5),
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: Color(0xFF10B981),
                            ),
                          ),
                        ],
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

  /// Seçici açılırken arama kutusuna yazılacak metin (ör. sohbet listesinde
  /// aranan isim).
  final String initialQuery;

  const ChatUserPicker({
    super.key,
    required this.onSelected,
    this.maxListHeight = 300,
    this.initialQuery = '',
  });

  @override
  State<ChatUserPicker> createState() => _ChatUserPickerState();
}

class _ChatUserPickerState extends State<ChatUserPicker> {
  late final TextEditingController _searchCtrl =
      TextEditingController(text: widget.initialQuery.trim());
  List<GhostUserModel> _results = [];
  bool _searching = false;
  Timer? _debounce;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    if (_searchCtrl.text.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onChanged(_searchCtrl.text, immediate: true);
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onChanged(String val, {bool immediate = false}) {
    _debounce?.cancel();
    final seq = ++_seq;
    final query = val.trim();
    if (!SearchText.hasQuery(query)) {
      setState(() {
        _results = [];
        _searching = false;
      });
      return;
    }
    // Yerel eşleşmeleri anında göster, bulutu kısa bir gecikmeyle sor.
    setState(() {
      _results = AppDataService.instance.searchUsersLocal(query);
      _searching = true;
    });
    Future<void> runRemote() async {
      final res = await AppDataService.instance.searchUsers(query);
      // Eski bir sorgunun geç gelen sonucunu yok say.
      if (!mounted || seq != _seq) return;
      setState(() {
        _results = res;
        _searching = false;
      });
    }

    if (immediate) {
      unawaited(runRemote());
    } else {
      _debounce = Timer(const Duration(milliseconds: 300), () {
        if (mounted && seq == _seq) unawaited(runRemote());
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = AppDataService.instance;
    final query = _searchCtrl.text.trim();
    final mutualFriends = data.allUsers
        .where(
            (u) => u.uid != data.currentUser.uid && data.isMutualFollow(u.uid))
        .toList();
    final showingResults = SearchText.hasQuery(query);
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
                isOnline: u.isRecentlyActive ? true : null,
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
          onChanged: (v) => _onChanged(v),
          onSubmitted: (v) => _onChanged(v, immediate: true),
        ),
        GhostSectionHeader(
          title: showingResults
              ? 'Arama sonuçları (${_results.length})'
              : 'Takipleştiğin kişiler (GT)',
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
          trailing: showingResults && _searching && _results.isNotEmpty
              ? SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: AppColors.primaryNeonPurple),
                )
              : null,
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

/// TOFU anahtar değişikliği tespit edildiğinde sohbet üstünde gösterilen uyarı bandı.
class ChatTofuWarningBanner extends StatelessWidget {
  final String peerName;
  final VoidCallback onVerify;

  const ChatTofuWarningBanner({
    super.key,
    required this.peerName,
    required this.onVerify,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.warningColor.withOpacity(0.14),
        border: Border(
          bottom: BorderSide(
            color: AppColors.warningColor.withOpacity(0.35),
          ),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            size: 18,
            color: AppColors.warningColor,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              AppL10n.instance.tr(
                '$peerName güvenlik anahtarı değişti. Mesajlaşmadan önce anahtarı doğrulayın.',
                '$peerName security key changed. Verify key before messaging.',
              ),
              style: TextStyle(
                color: AppColors.primaryText,
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: onVerify,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.warningColor,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              AppL10n.instance.tr('Doğrula', 'Verify'),
              style:
                  const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }
}
