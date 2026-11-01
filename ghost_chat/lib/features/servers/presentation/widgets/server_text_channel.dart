import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import 'server_common.dart';

/// Metin kanalı: başlık, mesaj akışı ve mesaj yazma alanı.
class ServerTextChannel extends StatelessWidget {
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
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.background,
      child: Column(
        children: [
          ChannelHeaderBar(
            icon: Icons.tag_rounded,
            title: channel.name,
            topic: server.description,
            leading: leading,
            actions: [
              GhostIconButton(
                icon: Icons.person_add_alt_1_rounded,
                size: 36,
                tooltip: 'Davet Kodunu Kopyala (${server.code})',
                onPressed: onCopyCode,
              ),
              const SizedBox(width: 2),
              GhostIconButton(
                icon: Icons.people_alt_rounded,
                size: 36,
                tooltip: membersVisible
                    ? 'Üye listesini gizle'
                    : 'Üye listesini göster',
                active: membersVisible,
                onPressed: onToggleMembers,
              ),
            ],
          ),
          Expanded(
            child: messages.isEmpty
                ? _WelcomeState(channel: channel)
                : ListView.builder(
                    controller: scrollController,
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
                          ),
                        ],
                      );
                    },
                  ),
          ),
          _Composer(
            controller: messageController,
            channelName: channel.name,
            onSend: onSend,
            onAttach: onAttach,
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

  const _MessageRow(
      {required this.message, required this.isMine, required this.grouped});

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
                  SelectableText(
                    message.text,
                    style: TextStyle(
                      color: AppColors.textPrimary.withOpacity(0.92),
                      fontSize: 14.5,
                      height: 1.4,
                    ),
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

class _Composer extends StatelessWidget {
  final TextEditingController controller;
  final String channelName;
  final VoidCallback onSend;
  final VoidCallback onAttach;

  const _Composer({
    required this.controller,
    required this.channelName,
    required this.onSend,
    required this.onAttach,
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
              Expanded(
                child: TextField(
                  controller: controller,
                  textInputAction: TextInputAction.send,
                  style:
                      TextStyle(color: AppColors.textPrimary, fontSize: 14.5),
                  cursorColor: AppColors.accent,
                  decoration: InputDecoration(
                    hintText: '#$channelName kanalına mesaj gönder',
                    hintStyle:
                        TextStyle(color: AppColors.textMuted, fontSize: 14.5),
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 15),
                  ),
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
