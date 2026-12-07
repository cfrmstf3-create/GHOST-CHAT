import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/server_game_event_service.dart';
import 'server_game_table_view.dart';

class ServerGamesView extends StatefulWidget {
  final GhostServer server;
  final GhostUserModel user;

  const ServerGamesView({
    super.key,
    required this.server,
    required this.user,
  });

  @override
  State<ServerGamesView> createState() => _ServerGamesViewState();
}

class _ServerGamesViewState extends State<ServerGamesView> {
  @override
  void initState() {
    super.initState();
    unawaited(ServerGameEventService.instance.load());
    ServerGameEventService.instance.watchServer(widget.server.id);
  }

  @override
  void didUpdateWidget(covariant ServerGamesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.server.id != widget.server.id) {
      ServerGameEventService.instance.stopWatchingServer(oldWidget.server.id);
      ServerGameEventService.instance.watchServer(widget.server.id);
    }
  }

  @override
  void dispose() {
    ServerGameEventService.instance.stopWatchingServer(widget.server.id);
    super.dispose();
  }

  Future<void> _create(ServerGameType type) async {
    final event = await showDialog<_NewGameEvent>(
      context: context,
      builder: (_) => _CreateGameEventDialog(game: type),
    );
    if (event == null || !mounted) return;
    try {
      await ServerGameEventService.instance.create(
        serverId: widget.server.id,
        game: type,
        title: event.title,
        hostUid: widget.user.uid,
        hostName: widget.user.fullName.isNotEmpty
            ? widget.user.fullName
            : widget.user.username,
        startsAt: event.startsAt,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(error.toString().replaceFirst('Bad state: ', ''))),
        );
      }
    }
  }

  Future<void> _openTable(ServerGameEvent event) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ServerGameTableView(
          event: event,
          uid: widget.user.uid,
          username: widget.user.fullName.isNotEmpty
              ? widget.user.fullName
              : widget.user.username,
        ),
      ),
    );
    if (mounted) {
      await ServerGameEventService.instance.refreshServer(widget.server.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final english = AppL10n.instance.isEnglish;
    return Container(
      color: AppColors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _GamesHeader(server: widget.server),
          Expanded(
            child: ListenableBuilder(
              listenable: ServerGameEventService.instance,
              builder: (context, _) {
                final events = ServerGameEventService.instance
                    .eventsForServer(widget.server.id);
                return ListView(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
                  children: [
                    Text(
                      english ? 'Choose a table' : 'Masanı seç',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      english
                          ? 'Create a scheduled game night or join an open table.'
                          : 'Planlı oyun etkinliği aç veya açık bir masaya katıl.',
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 18),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final cardWidth = (constraints.maxWidth - 14) / 2;
                        return Wrap(
                          spacing: 14,
                          runSpacing: 14,
                          children: [
                            _GameTypeCard(
                              width: cardWidth,
                              title: english ? 'Classic Okey' : 'Düz Okey',
                              subtitle: english
                                  ? 'Four seats · classic table night'
                                  : '4 kişilik masa · klasik oyun gecesi',
                              icon: Icons.grid_view_rounded,
                              color: const Color(0xFF7C6CF2),
                              onCreate: () =>
                                  _create(ServerGameType.okeyClassic),
                            ),
                            _GameTypeCard(
                              width: cardWidth,
                              title: '101 Okey',
                              subtitle: english
                                  ? 'Four seats · 101 format'
                                  : '4 kişilik masa · 101 formatı',
                              icon: Icons.filter_9_plus_rounded,
                              color: const Color(0xFF4FBF9F),
                              onCreate: () => _create(ServerGameType.okey101),
                            ),
                            _GameTypeCard(
                              width: cardWidth,
                              title: english ? 'Backgammon' : 'Tavla',
                              subtitle: english
                                  ? 'Two seats · head-to-head match'
                                  : '2 kişilik masa · bire bir maç',
                              icon: Icons.casino_rounded,
                              color: const Color(0xFFE5A84B),
                              onCreate: () => _create(ServerGameType.tavla),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 30),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            english ? 'Upcoming tables' : 'Yaklaşan masalar',
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Text(
                          '${events.length} ${english ? 'open' : 'açık'}',
                          style: TextStyle(color: AppColors.textMuted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (events.isEmpty)
                      _EmptyGamesState(english: english)
                    else
                      for (final event in events)
                        _GameEventCard(
                          event: event,
                          uid: widget.user.uid,
                          english: english,
                          onSeat: () async {
                            try {
                              final changed = await ServerGameEventService
                                  .instance
                                  .toggleSeat(event.id, widget.user.uid);
                              if (!changed && context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(event.isFull
                                        ? (english
                                            ? 'This table is full.'
                                            : 'Bu masa dolu.')
                                        : (english
                                            ? 'The host cannot leave their own table.'
                                            : 'Ev sahibi kendi masasından ayrılamaz.')),
                                  ),
                                );
                              }
                            } catch (error) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content: Text(error
                                          .toString()
                                          .replaceFirst('Bad state: ', ''))),
                                );
                              }
                            }
                          },
                          onOpen: () => _openTable(event),
                          canOpen: event.playerUids.contains(widget.user.uid),
                          onCancel: event.hostUid == widget.user.uid
                              ? () async {
                                  try {
                                    await ServerGameEventService.instance
                                        .cancel(event.id, widget.user.uid);
                                  } catch (error) {
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(
                                            content: Text(error
                                                .toString()
                                                .replaceFirst(
                                                    'Bad state: ', ''))),
                                      );
                                    }
                                  }
                                }
                              : null,
                        ),
                    const SizedBox(height: 14),
                    _DesktopOnlyNote(english: english),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _GamesHeader extends StatelessWidget {
  final GhostServer server;
  const _GamesHeader({required this.server});

  @override
  Widget build(BuildContext context) => Container(
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 22),
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border(bottom: BorderSide(color: AppColors.border)),
        ),
        child: Row(
          children: [
            Icon(Icons.sports_esports_rounded, color: AppColors.accent),
            const SizedBox(width: 11),
            Text(
              AppL10n.instance.tr('Oyun etkinlikleri', 'Game events'),
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            const Spacer(),
            Text(server.name, style: TextStyle(color: AppColors.textSecondary)),
          ],
        ),
      );
}

class _GameTypeCard extends StatelessWidget {
  final double width;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onCreate;

  const _GameTypeCard({
    required this.width,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onCreate,
  });

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: color.withOpacity(.14),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: color),
            ),
            const SizedBox(height: 13),
            Text(title,
                style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(subtitle,
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: onCreate,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(AppL10n.instance.tr('Etkinlik aç', 'Create event')),
              ),
            ),
          ],
        ),
      );
}

class _GameEventCard extends StatelessWidget {
  final ServerGameEvent event;
  final String uid;
  final bool english;
  final VoidCallback onSeat;
  final VoidCallback onOpen;
  final bool canOpen;
  final VoidCallback? onCancel;

  const _GameEventCard({
    required this.event,
    required this.uid,
    required this.english,
    required this.onSeat,
    required this.onOpen,
    required this.canOpen,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final isSeated = event.playerUids.contains(uid);
    final isTavla = event.game == ServerGameType.tavla;
    final gameColor =
        !isTavla ? const Color(0xFF7C6CF2) : const Color(0xFFE5A84B);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(17, 14, 12, 14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: gameColor.withOpacity(.14),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              !isTavla ? Icons.grid_view_rounded : Icons.casino_rounded,
              color: gameColor,
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(event.title,
                    style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(
                  '${event.game.label(english)} · ${event.startsAt.toLocal().toString().substring(0, 16)} · ${event.hostName}',
                  style:
                      TextStyle(color: AppColors.textSecondary, fontSize: 12),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 5,
                  children: [
                    for (var seat = 0; seat < event.maxPlayers; seat++)
                      Icon(
                        seat < event.playerUids.length
                            ? Icons.person_rounded
                            : Icons.person_outline_rounded,
                        size: 16,
                        color: seat < event.playerUids.length
                            ? gameColor
                            : AppColors.textMuted,
                      ),
                    Text(
                      '${event.playerUids.length}/${event.maxPlayers} ${english ? 'seats' : 'koltuk'}',
                      style:
                          TextStyle(color: AppColors.textMuted, fontSize: 11),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (onCancel != null)
            IconButton(
              tooltip: english ? 'Cancel event' : 'Etkinliği iptal et',
              onPressed: onCancel,
              icon: Icon(Icons.close_rounded, color: AppColors.textMuted),
            ),
          if (isSeated)
            FilledButton.icon(
              onPressed: canOpen ? onOpen : null,
              icon: Icon(event.status == 'playing'
                  ? Icons.play_arrow_rounded
                  : Icons.event_seat_rounded),
              label: Text(event.status == 'playing'
                  ? (english ? 'Resume' : 'Oyuna dön')
                  : (english ? 'Open table' : 'Masaya gir')),
            )
          else
            OutlinedButton(
              onPressed:
                  event.status == 'open' && !event.isFull ? onSeat : null,
              child: Text(english ? 'Take a seat' : 'Yerini al'),
            ),
        ],
      ),
    );
  }
}

class _EmptyGamesState extends StatelessWidget {
  final bool english;
  const _EmptyGamesState({required this.english});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 18),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          children: [
            Icon(Icons.event_seat_rounded,
                size: 30, color: AppColors.textMuted),
            const SizedBox(height: 9),
            Text(
              english ? 'No tables planned yet' : 'Henüz masa planlanmamış',
              style: TextStyle(
                  color: AppColors.textPrimary, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              english
                  ? 'Start a game night and invite your server.'
                  : 'Bir oyun gecesi başlatıp sunucunu davet et.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
            ),
          ],
        ),
      );
}

class _DesktopOnlyNote extends StatelessWidget {
  final bool english;
  const _DesktopOnlyNote({required this.english});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surfaceAlt,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(Icons.desktop_windows_rounded,
                size: 18, color: AppColors.accent),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                english
                    ? 'Tabletop events are available on the desktop app.'
                    : 'Masa oyunları yalnızca masaüstü uygulamasında kullanılabilir.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
            ),
          ],
        ),
      );
}

class _NewGameEvent {
  final String title;
  final DateTime startsAt;
  const _NewGameEvent(this.title, this.startsAt);
}

class _CreateGameEventDialog extends StatefulWidget {
  final ServerGameType game;
  const _CreateGameEventDialog({required this.game});

  @override
  State<_CreateGameEventDialog> createState() => _CreateGameEventDialogState();
}

class _CreateGameEventDialogState extends State<_CreateGameEventDialog> {
  late final TextEditingController _title = TextEditingController(
    text:
        '${widget.game.label(false)} ${widget.game == ServerGameType.tavla ? 'maçı' : 'gecesi'}',
  );
  int _hoursAhead = 1;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final english = AppL10n.instance.isEnglish;
    final gameName = widget.game.label(english);
    return AlertDialog(
      backgroundColor: AppColors.surface,
      title: Text(english ? 'Schedule $gameName' : '$gameName etkinliği aç'),
      content: SizedBox(
        width: 390,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _title,
              maxLength: 48,
              decoration: InputDecoration(
                labelText: english ? 'Event name' : 'Etkinlik adı',
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              value: _hoursAhead,
              decoration: InputDecoration(
                  labelText: english ? 'Start time' : 'Başlangıç zamanı'),
              items: [
                DropdownMenuItem(
                    value: 1,
                    child: Text(english ? 'In one hour' : '1 saat sonra')),
                DropdownMenuItem(
                    value: 2,
                    child: Text(english ? 'In two hours' : '2 saat sonra')),
                DropdownMenuItem(
                    value: 4,
                    child: Text(english ? 'In four hours' : '4 saat sonra')),
                DropdownMenuItem(
                    value: 24, child: Text(english ? 'Tomorrow' : 'Yarın')),
              ],
              onChanged: (value) => setState(() => _hoursAhead = value ?? 1),
            ),
            const SizedBox(height: 10),
            Text(
              '${widget.game.seats} ${english ? 'players per table' : 'kişilik masa'}',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(english ? 'Cancel' : 'Vazgeç'),
        ),
        FilledButton.icon(
          onPressed: () {
            final title = _title.text.trim();
            if (title.isEmpty) return;
            Navigator.pop(
              context,
              _NewGameEvent(
                title,
                DateTime.now().add(Duration(hours: _hoursAhead)),
              ),
            );
          },
          icon: const Icon(Icons.event_available_rounded, size: 18),
          label: Text(english ? 'Create event' : 'Etkinliği oluştur'),
        ),
      ],
    );
  }
}
