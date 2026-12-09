import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/chat/decision_card.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/chat/link_preview_fetch.dart';
import '../../../../core/chat/search_text.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/channel_mute_service.dart';
import '../../../../core/services/community_desk.dart';
import '../../../../core/services/firestore_service.dart';
import '../../../../core/widgets/ghost_rich_text.dart';
import '../../../../core/widgets/owned_controllers.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../../../chat/presentation/widgets/decision_card_view.dart';
import '../../../chat/presentation/widgets/group_dm_dialog.dart';
import '../../../chat/presentation/widgets/live_translation_line.dart';
import 'community_hub.dart';
import 'gif_picker_dialog.dart';
import 'mention_suggest_bar.dart';
import 'mentions_and_search_dialog.dart';
import 'scheduled_events_dialog.dart';
import 'server_common.dart';
import 'server_v32_hub_dialog.dart';
import 'slash_command_bar.dart';

/// Metin kanalı: başlık, mesaj akışı ve mesaj yazma alanı.
class ServerTextChannel extends StatefulWidget {
  final GhostServer server;
  final GhostChannel channel;
  final List<GhostChannelMessage> messages;
  final GhostUserModel user;
  final ScrollController scrollController;
  final TextEditingController messageController;
  final VoidCallback onSend;
  final VoidCallback onAttach;
  final VoidCallback onCopyCode;
  final VoidCallback onToggleMembers;
  final bool membersVisible;
  final Widget? leading;

  /// "Sunucuda ara" sonucundan başka bir kanala geçmek için.
  final ValueChanged<String>? onOpenChannel;

  const ServerTextChannel({
    super.key,
    required this.server,
    required this.channel,
    required this.messages,
    required this.user,
    required this.scrollController,
    required this.messageController,
    required this.onSend,
    required this.onAttach,
    required this.onCopyCode,
    required this.onToggleMembers,
    required this.membersVisible,
    this.leading,
    this.onOpenChannel,
  });

  @override
  State<ServerTextChannel> createState() => _ServerTextChannelState();
}

class _ServerTextChannelState extends State<ServerTextChannel> {
  final _search = TextEditingController();
  Timer? _typingPoll;

  @override
  void initState() {
    super.initState();
    CommunityDesk.instance.addListener(_onDesk);
    _typingPoll =
        Timer.periodic(const Duration(seconds: 3), (_) => _pullTyping());
  }

  void _onDesk() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant ServerTextChannel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Kanal değişince eski kanalın arama filtresi yeni kanalda mesajları
    // gizlemesin.
    if (oldWidget.channel.id != widget.channel.id && _search.text.isNotEmpty) {
      _search.clear();
    }
  }

  @override
  void dispose() {
    CommunityDesk.instance.removeListener(_onDesk);
    AppDataService.instance.setChannelDraft(
      widget.channel.id,
      widget.messageController.text,
    );
    _typingPoll?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _openServerSearch(String serverId) async {
    final picked = await showServerSearch(context, serverId);
    if (picked == null || !mounted) return;
    if (picked.channelId != widget.channel.id && widget.onOpenChannel != null) {
      widget.onOpenChannel!(picked.channelId);
      // Kanal değişimi didUpdateWidget'ta aramayı temizler; filtreyi yeni
      // kanal çizildikten sonra uygula.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() => _search.text = picked.query);
      });
    } else {
      setState(() => _search.text = picked.query);
    }
  }

  void _onTyping(String text) {
    AppDataService.instance.setChannelTyping(widget.channel.id, text);
  }

  Future<void> _pullTyping() async {
    try {
      final rows = await FirestoreService.fetchChannelTyping(widget.channel.id);
      for (final row in rows) {
        final at = DateTime.tryParse('${row['at'] ?? ''}');
        if (at == null) continue;
        AppDataService.instance.noteRemoteTyping(
          widget.channel.id,
          '${row['uid'] ?? ''}',
          '${row['name'] ?? ''}',
          at,
        );
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final server = widget.server;
    final channel = widget.channel;
    final user = widget.user;
    final desk = CommunityDesk.instance;
    final kind = desk.kindOf(server.id, channel.id);
    final rawFocus = desk.focusThreadId;
    final inThread = rawFocus != null &&
        rawFocus.isNotEmpty &&
        desk.threads(server.id, channel.id).any((t) => t['id'] == rawFocus);
    final focus = inThread ? rawFocus : '';
    final threaded = focus.isEmpty
        ? widget.messages.where((m) => m.threadId.isEmpty).toList()
        : widget.messages.where((m) => m.threadId == focus).toList();
    final tokens = SearchText.tokens(_search.text);
    final messages = tokens.isEmpty
        ? threaded
        : threaded.where((m) {
            final sender = AppDataService.instance.findUserByUid(m.senderUid);
            return SearchText.matchesAll(tokens, [
              m.text,
              m.senderUsername,
              sender?.fullName,
              sender?.username,
              m.forwardFrom,
            ]);
          }).toList();
    final pinned = widget.messages.where((m) => m.pinned).toList();
    final typing = AppDataService.instance.typingIn(channel.id);
    final reply = AppDataService.instance.replyingTo;
    return Container(
      color: AppColors.background,
      child: Column(
        children: [
          ChannelHeaderBar(
            icon: Icons.tag_rounded,
            title: channel.name,
            topic: server.description,
            leading: widget.leading,
            actions: [
              GhostIconButton(
                icon: Icons.manage_search_rounded,
                size: 34,
                tooltip: 'Gelişmiş Arama & @Bahsedilenler',
                onPressed: () => showMentionsAndSearchDialog(
                  context,
                  messages: widget.messages,
                  currentUsername: widget.user.username,
                ),
              ),
              GhostIconButton(
                icon: ChannelMuteService.instance.isMuted(channel.id)
                    ? Icons.notifications_off_rounded
                    : Icons.notifications_outlined,
                size: 34,
                tooltip: 'Kanalı Süreli Sustur',
                onPressed: () async {
                  await showChannelMuteDialog(
                    context,
                    targetId: channel.id,
                    title: '#${channel.name}',
                  );
                  if (mounted) setState(() {});
                },
              ),
              GhostIconButton(
                icon: Icons.event_rounded,
                size: 34,
                tooltip: 'Planlı Etkinlikler',
                onPressed: () => showScheduledEventsDialog(
                  context,
                  serverId: server.id,
                ),
              ),
              GhostIconButton(
                icon: Icons.folder_special_outlined,
                size: 34,
                tooltip: 'Sunucu Klasörleri',
                onPressed: () => showServerFoldersDialog(
                  context,
                  servers: AppDataService.instance.getServers(),
                ),
              ),
              GhostIconButton(
                icon: Icons.groups_rounded,
                size: 34,
                tooltip: 'Grup DM & Grup Araması',
                onPressed: () => showGroupDmDialog(context),
              ),
              GhostIconButton(
                icon: Icons.tune_rounded,
                size: 34,
                tooltip: 'Sunucu Yönetimi, Şablon, İstatistik & Botlar',
                onPressed: () => showServerV32HubDialog(
                  context,
                  server: server,
                  channel: channel,
                  messages: widget.messages,
                ),
              ),
              SizedBox(
                width: 150,
                child: TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  textInputAction: TextInputAction.search,
                  style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Kanalda ara',
                    isDense: true,
                    hintStyle:
                        TextStyle(color: AppColors.textMuted, fontSize: 13),
                    border: InputBorder.none,
                    prefixIcon: Icon(Icons.search_rounded,
                        size: 16, color: AppColors.textMuted),
                    prefixIconConstraints:
                        const BoxConstraints(minWidth: 24, minHeight: 24),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : InkWell(
                            onTap: () => setState(_search.clear),
                            child: Icon(Icons.close_rounded,
                                size: 16, color: AppColors.textMuted),
                          ),
                    suffixIconConstraints:
                        const BoxConstraints(minWidth: 24, minHeight: 24),
                  ),
                ),
              ),
              GhostIconButton(
                icon: AppDataService.instance.isChannelMuted(channel.id)
                    ? Icons.notifications_off_rounded
                    : Icons.notifications_none_rounded,
                size: 36,
                tooltip: AppDataService.instance.isChannelMuted(channel.id)
                    ? 'Kanal sessiz'
                    : 'Kanalı sessize al',
                onPressed: () =>
                    AppDataService.instance.toggleChannelMute(channel.id),
              ),
              GhostIconButton(
                icon: Icons.travel_explore_rounded,
                size: 36,
                tooltip: 'Sunucuda ara',
                onPressed: () => _openServerSearch(server.id),
              ),
              GhostIconButton(
                icon: Icons.person_add_alt_1_rounded,
                size: 36,
                tooltip: 'Davet Kodunu Kopyala (${server.code})',
                onPressed: widget.onCopyCode,
              ),
              const SizedBox(width: 2),
              GhostIconButton(
                icon: Icons.people_alt_rounded,
                size: 36,
                tooltip: widget.membersVisible
                    ? 'Üye listesini gizle'
                    : 'Üye listesini göster',
                active: widget.membersVisible,
                onPressed: widget.onToggleMembers,
              ),
            ],
          ),
          if (pinned.isNotEmpty)
            Container(
              width: double.infinity,
              color: AppColors.surfaceAlt,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                'Sabit: ${pinned.first.senderUsername}: ${pinned.first.text}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
              ),
            ),
          if (kind == 'forum' && focus.isEmpty)
            SizedBox(
              height: 120,
              child: ListView(
                children: [
                  for (final thread in desk.threads(server.id, channel.id))
                    ListTile(
                      title: Text('${thread['title']}'),
                      subtitle: Text('${thread['author']}'),
                      onTap: () => desk.setFocusThread('${thread['id']}'),
                    ),
                ],
              ),
            ),
          if (focus.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => desk.setFocusThread(null),
                child: const Text('Konudan çık'),
              ),
            ),
          Expanded(
            child: messages.isEmpty
                ? (tokens.isNotEmpty
                    ? GhostEmptyState(
                        icon: Icons.search_off_rounded,
                        title: 'Sonuç bulunamadı',
                        message:
                            '"${_search.text.trim()}" #${channel.name} kanalındaki mesajlarda geçmiyor.',
                        action: GhostButton.secondary(
                          label: 'Aramayı temizle',
                          icon: Icons.close_rounded,
                          compact: true,
                          onPressed: () => setState(_search.clear),
                        ),
                      )
                    : _WelcomeState(channel: channel))
                : ListView.builder(
                    controller: widget.scrollController,
                    cacheExtent: 600,
                    padding: const EdgeInsets.only(top: 16, bottom: 12),
                    itemCount: messages.length,
                    itemBuilder: (context, index) {
                      final msg = messages[index];
                      final prev = index > 0 ? messages[index - 1] : null;
                      final newDay = prev == null ||
                          !_sameDay(prev.timestamp, msg.timestamp);
                      final grouped = !newDay &&
                          prev.senderUid == msg.senderUid &&
                          msg.timestamp
                                  .difference(prev.timestamp)
                                  .inMinutes
                                  .abs() <
                              5;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (newDay) _DaySeparator(date: msg.timestamp),
                          _MessageRow(
                            message: msg,
                            isMine: msg.senderUid == user.uid,
                            grouped: grouped,
                            serverId: server.id,
                            kind: kind,
                          ),
                        ],
                      );
                    },
                  ),
          ),
          if (typing.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 16, bottom: 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '${typing.values.join(', ')} yazıyor',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
              ),
            ),
          if (reply != null && reply.channelId == channel.id)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Yanıt: ${reply.senderUsername}: ${reply.text}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: AppColors.textSecondary, fontSize: 12),
                    ),
                  ),
                  IconButton(
                    onPressed: () =>
                        AppDataService.instance.setReplyingTo(null),
                    icon: Icon(Icons.close_rounded,
                        size: 16, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
          if (desk.emoji(server.id).isNotEmpty ||
              desk.stickers(server.id).isNotEmpty)
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final item in desk.emoji(server.id))
                    TextButton(
                      onPressed: () =>
                          widget.messageController.text += ':${item.name}:',
                      child: Text(item.glyph),
                    ),
                  for (final item in desk.stickers(server.id))
                    TextButton(
                      onPressed: () async {
                        final err =
                            await AppDataService.instance.sendChannelMessage(
                          channel.id,
                          item.glyph,
                          threadId: focus,
                        );
                        if (err != null && context.mounted) {
                          showGhostToast(context, err,
                              type: GhostToastType.error);
                        }
                      },
                      child: Text(item.glyph),
                    ),
                ],
              ),
            ),
          SlashCommandBar(controller: widget.messageController),
          MentionSuggestBar(
            controller: widget.messageController,
            server: server,
          ),
          _Composer(
            controller: widget.messageController,
            channelName: channel.name,
            onSend: widget.onSend,
            onAttach: widget.onAttach,
            onChanged: _onTyping,
          ),
        ],
      ),
    );
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

String _hhmm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String _dayLabel(DateTime t) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(t.year, t.month, t.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Bugün';
  if (diff == 1) return 'Dün';
  return '${t.day.toString().padLeft(2, '0')}.${t.month.toString().padLeft(2, '0')}.${t.year}';
}

class _WelcomeState extends StatelessWidget {
  final GhostChannel channel;
  const _WelcomeState({required this.channel});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomLeft,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: AppColors.surfaceAlt,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.tag_rounded,
                  size: 36, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 14),
            Text(
              '#${channel.name} kanalına hoş geldin!',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 24,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Bu, #${channel.name} kanalının başlangıcı. İlk mesajı sen gönder.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }
}

class _DaySeparator extends StatelessWidget {
  final DateTime date;
  const _DaySeparator({required this.date});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Row(
        children: [
          Expanded(child: Divider(color: AppColors.border)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              _dayLabel(date),
              style: TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(child: Divider(color: AppColors.border)),
        ],
      ),
    );
  }
}

class _MessageRow extends StatelessWidget {
  final GhostChannelMessage message;
  final bool isMine;
  final bool grouped;
  final String serverId;
  final String kind;

  const _MessageRow({
    required this.message,
    required this.isMine,
    required this.grouped,
    required this.serverId,
    required this.kind,
  });

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      builder: (context, hovered) => Container(
        color: hovered ? AppColors.surface : Colors.transparent,
        padding: EdgeInsets.fromLTRB(16, grouped ? 2 : 10, 16, 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 40,
              child: grouped
                  ? (hovered
                      ? Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            _hhmm(message.timestamp),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: AppColors.textMuted, fontSize: 10),
                          ),
                        )
                      : const SizedBox.shrink())
                  : GhostAvatar(
                      imageUrl: avatarUrlFor(message.senderUid),
                      name: message.senderUsername.isNotEmpty
                          ? message.senderUsername
                          : '?',
                      size: 40,
                    ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!grouped)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Flexible(
                            child: Text(
                              message.senderUsername,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: isMine
                                    ? AppColors.accent
                                    : AppColors.textPrimary,
                                fontWeight: FontWeight.w600,
                                fontSize: 14.5,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${_dayLabel(message.timestamp)} ${_hhmm(message.timestamp)}',
                            style: TextStyle(
                                color: AppColors.textMuted, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                  if (message.replyToText != null &&
                      message.replyToText!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '${message.replyToSender ?? ''}: ${message.replyToText}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            TextStyle(color: AppColors.textMuted, fontSize: 12),
                      ),
                    ),
                  if (message.pinned)
                    Text('Sabitlendi',
                        style:
                            TextStyle(color: AppColors.accent, fontSize: 11)),
                  if (message.forwardFrom.isNotEmpty)
                    Text('İletildi · ${message.forwardFrom}',
                        style: TextStyle(
                            color: AppColors.textMuted, fontSize: 11)),
                  if (DecisionCard.tryParse(message.text) != null)
                    DecisionCardView(
                      card: DecisionCard.tryParse(message.text)!,
                      votes: message.reactions,
                      myUid: AppDataService.instance.currentUser.uid,
                      pinned: message.pinned,
                      onVote: (index) => voteOnChannelCard(
                        message.channelId,
                        message.id,
                        index,
                      ),
                    )
                  else if (message.text.startsWith('[dosya:'))
                    SelectableText(
                      _fileLabel(message.text),
                      style: TextStyle(
                        color: AppColors.accent,
                        fontSize: AppDataService.instance.chatFontSize,
                      ),
                    )
                  else ...[
                    if (message.senderUid ==
                        AppDataService.instance.currentUser.uid)
                      GhostRichText(
                        text: CommunityDesk.instance
                            .expandEmoji(serverId, message.text),
                        fontSize: AppDataService.instance.chatFontSize,
                      )
                    else
                      IncomingMessageText(
                        text: message.text,
                        color: AppColors.textPrimary,
                        original: GhostRichText(
                          text: CommunityDesk.instance
                              .expandEmoji(serverId, message.text),
                          fontSize: AppDataService.instance.chatFontSize,
                        ),
                      ),
                  ],
                  if (!message.text.startsWith('[dosya:') &&
                      !message.text.startsWith('!['))
                    _LinkLine(text: message.text),
                  if (message.editedAt != null)
                    Text('düzenlendi',
                        style: TextStyle(
                            color: AppColors.textMuted, fontSize: 11)),
                  _PollBox(serverId: serverId, message: message),
                  if (hovered)
                    Wrap(
                      children: [
                        _mini(
                            'Yanıtla',
                            () =>
                                AppDataService.instance.setReplyingTo(message)),
                        _mini(
                            'Sabitle',
                            () => AppDataService.instance
                                .togglePinChannelMessage(
                                    message.channelId, message.id)),
                        _mini(
                            '👍',
                            () => AppDataService.instance.toggleChannelReaction(
                                message.channelId, message.id, '👍')),
                        _mini(
                            '❤️',
                            () => AppDataService.instance.toggleChannelReaction(
                                message.channelId, message.id, '❤️')),
                        if (isMine)
                          _mini(
                              'Düzenle', () => _editMessage(context, message)),
                        _mini('İlet', () async {
                          final target =
                              await pickForwardChannel(context, serverId);
                          if (target == null) return;
                          final err =
                              await AppDataService.instance.sendChannelMessage(
                            target,
                            message.text,
                            forwardFrom: message.senderUsername,
                          );
                          if (err != null && context.mounted) {
                            showGhostToast(context, err,
                                type: GhostToastType.error);
                          }
                        }),
                        _mini('Konu', () {
                          CommunityDesk.instance.addThread(
                            serverId: serverId,
                            channelId: message.channelId,
                            title: message.text,
                            author: message.senderUsername,
                          );
                        }),
                        _mini('Kaydet', () {
                          CommunityDesk.instance.saveMessage({
                            'id': message.id,
                            'sender': message.senderUsername,
                            'text': message.text,
                          });
                        }),
                        _mini('Okunmadı', () {
                          ChannelMuteService.instance.markRead(
                            message.channelId,
                            at: message.timestamp
                                .subtract(const Duration(seconds: 1)),
                          );
                        }),
                        _mini(
                            'Anket',
                            () =>
                                _askPoll(context, serverId, message.channelId)),
                        if (kind == 'announcement' && isMine)
                          _mini('Yayınla', () {
                            final server =
                                AppDataService.instance.getServerById(serverId);
                            CommunityDesk.instance.publishAnnouncement(
                              serverId: serverId,
                              serverName: server?.name ?? '',
                              text: message.text,
                              authorUid: message.senderUid,
                            );
                          }),
                      ],
                    ),
                  if (message.reactions.values
                      .any((e) => e.isNotEmpty && !DecisionCard.isVoteToken(e)))
                    Text(
                      message.reactions.values
                          .where((e) => !DecisionCard.isVoteToken(e))
                          .join(' '),
                      style: const TextStyle(fontSize: 13),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _mini(String label, VoidCallback onTap) {
  return TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
    child: Text(label, style: TextStyle(fontSize: 12, color: AppColors.accent)),
  );
}

class _Composer extends StatelessWidget {
  final TextEditingController controller;
  final String channelName;
  final VoidCallback onSend;
  final VoidCallback onAttach;
  final ValueChanged<String> onChanged;

  const _Composer({
    required this.controller,
    required this.channelName,
    required this.onSend,
    required this.onAttach,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surfaceAlt,
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            children: [
              GhostIconButton(
                icon: Icons.add_circle_rounded,
                size: 38,
                tooltip: 'Dosya / Medya',
                onPressed: onAttach,
              ),
              GhostIconButton(
                icon: Icons.how_to_vote_rounded,
                size: 36,
                tooltip: 'Oylama, buluşma veya hesap kartı',
                onPressed: () async {
                  final encoded = await showDecisionCardSheet(context);
                  if (encoded == null) return;
                  controller.text = encoded;
                  onSend();
                },
              ),
              GhostIconButton(
                icon: Icons.gif_box_outlined,
                size: 36,
                tooltip: 'GIF Gönder',
                onPressed: () async {
                  final gifMd = await showGifPickerDialog(context);
                  if (gifMd != null && gifMd.isNotEmpty) {
                    controller.text = gifMd;
                    onSend();
                  }
                },
              ),
              Expanded(
                child: TextField(
                  controller: controller,
                  textInputAction: TextInputAction.send,
                  style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: AppDataService.instance.chatFontSize),
                  cursorColor: AppColors.accent,
                  decoration: InputDecoration(
                    hintText: '#$channelName kanalına mesaj gönder',
                    hintStyle: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: AppDataService.instance.chatFontSize),
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 15),
                  ),
                  onChanged: onChanged,
                  onSubmitted: (_) => onSend(),
                ),
              ),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: controller,
                builder: (context, value, _) {
                  final canSend = value.text.trim().isNotEmpty;
                  return GhostIconButton(
                    icon: Icons.send_rounded,
                    size: 38,
                    tooltip: 'Gönder',
                    color: canSend ? Colors.white : AppColors.textMuted,
                    background: canSend ? AppColors.accent : Colors.transparent,
                    onPressed: canSend ? onSend : null,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _editMessage(
    BuildContext context, GhostChannelMessage message) async {
  final ctrl = TextEditingController(text: message.text);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => OwnedControllers(
      controllers: [ctrl],
      child: AlertDialog(
        title: const Text('Düzenle'),
        content: TextField(controller: ctrl, autofocus: true, maxLines: 4),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Vazgeç')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Kaydet')),
        ],
      ),
    ),
  );
  final text = ctrl.text;
  if (ok != true || text.trim().isEmpty || text == message.text) return;
  final err = AppDataService.instance
      .editChannelMessage(message.channelId, message.id, text);
  if (err != null && context.mounted) {
    showGhostToast(context, err, type: GhostToastType.error);
  }
}

Future<void> _askPoll(
    BuildContext context, String serverId, String channelId) async {
  final question = TextEditingController();
  final options = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => OwnedControllers(
      controllers: [question, options],
      child: AlertDialog(
        title: const Text('Anket'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
                controller: question,
                decoration: const InputDecoration(labelText: 'Soru')),
            TextField(
              controller: options,
              decoration:
                  const InputDecoration(labelText: 'Seçenekler, virgülle'),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Vazgeç')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Aç')),
        ],
      ),
    ),
  );
  final q = question.text.trim();
  final opts = options.text
      .split(',')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
  if (ok != true) return;
  if (q.length < 2 || opts.length < 2) {
    if (context.mounted) {
      showGhostToast(
        context,
        'Anket için en az 2 karakterlik bir soru ve virgülle ayrılmış en az 2 seçenek girin.',
        type: GhostToastType.warning,
      );
    }
    return;
  }
  final err =
      await AppDataService.instance.sendChannelMessage(channelId, 'Anket: $q');
  if (err != null) {
    if (context.mounted) {
      showGhostToast(context, err, type: GhostToastType.error);
    }
    return;
  }
  final sent = AppDataService.instance.getChannelMessages(channelId);
  if (sent.isEmpty) return;
  await CommunityDesk.instance.addPoll(
    serverId: serverId,
    messageId: sent.last.id,
    question: q,
    options: opts,
  );
}

String _fileLabel(String text) {
  final match = RegExp(r'^\[dosya:([^\]]+)\]').firstMatch(text);
  return match == null ? text : 'Dosya: ${match.group(1)}';
}

class _LinkLine extends StatelessWidget {
  final String text;
  const _LinkLine({required this.text});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: LinkPreviewFetch.load(text),
      builder: (context, snapshot) {
        final preview = snapshot.data;
        if (preview == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(preview.title,
                  style: TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 13)),
              if (preview.description.isNotEmpty)
                Text(preview.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: AppColors.textSecondary, fontSize: 12)),
            ],
          ),
        );
      },
    );
  }
}

class _PollBox extends StatelessWidget {
  final String serverId;
  final GhostChannelMessage message;
  const _PollBox({required this.serverId, required this.message});

  @override
  Widget build(BuildContext context) {
    final poll = CommunityDesk.instance.pollFor(serverId, message.id);
    if (poll == null) return const SizedBox.shrink();
    final options = poll['options'];
    if (options is! List) return const SizedBox.shrink();
    final votes = poll['votes'] is Map
        ? Map<String, dynamic>.from(poll['votes'] as Map)
        : {};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < options.length; i++)
          TextButton(
            onPressed: () => CommunityDesk.instance.vote(
              serverId,
              message.id,
              AppDataService.instance.currentUser.uid,
              i,
            ),
            child: Text(
              '${options[i]} · ${votes.values.where((v) => '$v' == '$i').length}',
            ),
          ),
      ],
    );
  }
}
