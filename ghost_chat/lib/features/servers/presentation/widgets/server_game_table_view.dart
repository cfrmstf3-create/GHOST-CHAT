import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/server_game_event_service.dart';

class ServerGameTableView extends StatefulWidget {
  final ServerGameEvent event;
  final String uid;
  final String username;

  const ServerGameTableView({
    super.key,
    required this.event,
    required this.uid,
    required this.username,
  });

  @override
  State<ServerGameTableView> createState() => _ServerGameTableViewState();
}

class _ServerGameTableViewState extends State<ServerGameTableView> {
  Map<String, dynamic>? _view;
  late ServerGameEvent _event = widget.event;
  Timer? _poller;
  bool _busy = false;
  bool _loading = true;
  String? _selectedTileId;
  final Set<String> _selectedTileIds = {};
  final List<List<String>> _pendingMelds = [];
  final List<List<String>> _pendingPairs = [];
  int? _selectedPoint;
  bool _selectedBar = false;
  String? _error;

  bool get _isOkey => _event.game != ServerGameType.tavla;
  bool get _isHost => _event.hostUid == widget.uid;

  @override
  void initState() {
    super.initState();
    _refresh();
    // Turn based games do not need voice-chat latency; a five second refresh
    // keeps tables responsive while staying within Cloudflare's free request quota.
    _poller = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
  }

  @override
  void dispose() {
    _poller?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_busy || !mounted) return;
    try {
      if (_event.status == 'open') {
        final latest =
            await ServerGameEventService.instance.refreshEvent(_event.id);
        if (!mounted) return;
        if (latest != null) _event = latest;
      }
      if (_event.status == 'open') {
        setState(() {
          _view = null;
          _loading = false;
          _error = null;
        });
        return;
      }
      if (_event.status == 'cancelled') {
        setState(() {
          _view = null;
          _loading = false;
          _error = null;
        });
        return;
      }
      final view = await ServerGameEventService.instance.getGameView(_event.id);
      if (!mounted) return;
      setState(() {
        _view = view;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      final text = error.toString();
      if (!text.contains('henüz başlamadı')) {
        setState(() => _error = text.replaceFirst('Bad state: ', ''));
      }
    }
  }

  Future<void> _start() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final view = await ServerGameEventService.instance
          .startGame(widget.event.id, widget.uid);
      if (mounted) {
        setState(() {
          _view = view;
          _error = null;
        });
      }
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _move(Map<String, dynamic> action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final view = await ServerGameEventService.instance
          .makeMove(widget.event.id, action);
      if (mounted) {
        setState(() {
          _view = view;
          _selectedTileId = null;
          _selectedTileIds.clear();
          _pendingMelds.clear();
          _pendingPairs.clear();
          _selectedPoint = null;
          _selectedBar = false;
        });
      }
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showError(Object error) {
    if (!mounted) return;
    final message = error.toString().replaceFirst('Bad state: ', '');
    setState(() => _error = message);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  String _playerName(String uid) {
    if (uid == _event.hostUid) return _event.hostName;
    for (final member in AppDataService.instance.getMembers(_event.serverId)) {
      if (member.userId == uid && member.nickname.isNotEmpty) {
        return member.nickname;
      }
    }
    return uid;
  }

  @override
  Widget build(BuildContext context) {
    final english = AppL10n.instance.isEnglish;
    final title = _event.game.label(english);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        titleSpacing: 20,
        title: Row(children: [
          Icon(_isOkey ? Icons.grid_view_rounded : Icons.casino_rounded,
              color: AppColors.accent),
          const SizedBox(width: 10),
          Flexible(child: Text(_event.title, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 12),
          _StatusPill(
            label: _view?['status'] == 'finished'
                ? (english ? 'Finished' : 'Bitti')
                : _view == null
                    ? (english ? 'Lobby' : 'Lobi')
                    : (english ? 'Live table' : 'Canlı masa'),
          ),
        ]),
        actions: [
          IconButton(
            tooltip: english ? 'Close table' : 'Masadan çık',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _event.status == 'cancelled'
              ? Center(
                  child: Text(
                    english
                        ? 'The host cancelled this table.'
                        : 'Ev sahibi bu masayı iptal etti.',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                )
              : _view == null
                  ? _buildLobby(english, title)
                  : _isOkey
                      ? _buildOkeyTable(english)
                      : _buildBackgammonTable(english),
    );
  }

  Widget _buildLobby(bool english, String title) {
    final players = _event.playerUids;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 78,
                height: 78,
                decoration: BoxDecoration(
                  color: AppColors.accent.withOpacity(.14),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Icon(
                    _isOkey ? Icons.grid_view_rounded : Icons.casino_rounded,
                    color: AppColors.accent,
                    size: 38),
              ),
              const SizedBox(height: 18),
              Text(title,
                  style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 27,
                      fontWeight: FontWeight.w800)),
              const SizedBox(height: 7),
              Text(_event.title,
                  style:
                      TextStyle(color: AppColors.textSecondary, fontSize: 15)),
              const SizedBox(height: 26),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                alignment: WrapAlignment.center,
                children: [
                  for (var seat = 0; seat < _event.maxPlayers; seat++)
                    _SeatCard(
                      number: seat + 1,
                      name: seat < players.length
                          ? _playerName(players[seat])
                          : null,
                      isMe:
                          seat < players.length && players[seat] == widget.uid,
                    ),
                ],
              ),
              const SizedBox(height: 22),
              Text(
                _isHost && players.length < _event.maxPlayers
                    ? (english
                        ? 'Waiting for ${_event.maxPlayers - players.length} more player(s)'
                        : '${_event.maxPlayers - players.length} oyuncu daha bekleniyor')
                    : (english
                        ? 'The host can start once every seat is filled.'
                        : 'Tüm koltuklar dolunca ev sahibi oyunu başlatabilir.'),
                style: TextStyle(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 16),
              if (_isHost)
                FilledButton.icon(
                  onPressed: _event.isFull && !_busy ? _start : null,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(english ? 'Start game' : 'Oyunu başlat'),
                ),
              if (_error != null) ...[
                const SizedBox(height: 14),
                Text(_error!, style: const TextStyle(color: Colors.redAccent)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOkeyTable(bool english) {
    final view = _view!;
    final players = List<String>.from(view['players'] as List? ?? const []);
    final hand = List<Map<String, dynamic>>.from(
      (view['ownHand'] as List? ?? const [])
          .map((tile) => Map<String, dynamic>.from(tile as Map)),
    );
    final myTurn = view['turnUid'] == widget.uid;
    final phase = '${view['phase'] ?? ''}';
    final is101 = view['game'] == 'okey_101';
    final opened = (view['opened'] as Map? ?? const {})[widget.uid] == true;
    final tableMelds = List<Map<String, dynamic>>.from(
      (view['tableMelds'] as List? ?? const [])
          .map((meld) => Map<String, dynamic>.from(meld as Map)),
    );
    final indicator = view['indicator'] == null
        ? null
        : Map<String, dynamic>.from(view['indicator'] as Map);
    final discard = view['discardTop'] == null
        ? null
        : Map<String, dynamic>.from(view['discardTop'] as Map);
    return Column(
      children: [
        _TurnBanner(
          title: view['status'] == 'finished'
              ? (view['winnerUid'] == widget.uid
                  ? (english ? 'You won!' : 'Kazandın!')
                  : (english ? 'Game finished' : 'Oyun bitti'))
              : myTurn
                  ? (english ? 'Your turn' : 'Sıra sende')
                  : (english
                      ? '${_playerName('${view['turnUid']}')} is playing'
                      : 'Sıra ${_playerName('${view['turnUid']}')} kişisinde'),
          subtitle: '${view['lastAction'] ?? ''}',
          isActive: myTurn,
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 12),
            child: Column(
              children: [
                Wrap(
                  spacing: 9,
                  runSpacing: 9,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final uid
                        in players.where((player) => player != widget.uid))
                      _OpponentSeat(
                          name: _playerName(uid),
                          count: (view['handCounts'] as Map? ?? const {})[uid]
                                  as int? ??
                              (is101 ? 21 : 14),
                          active: view['turnUid'] == uid),
                  ],
                ),
                if (is101 && tableMelds.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 118),
                    child: SingleChildScrollView(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          for (var index = 0;
                              index < tableMelds.length;
                              index++)
                            _TableMeldCard(
                              meld: tableMelds[index],
                              canReplace: opened &&
                                  myTurn &&
                                  phase == 'discard' &&
                                  !_busy &&
                                  _selectedTileIds.length == 1,
                              onReplace: (wildTileId) => _move({
                                'type': 'replace_wild',
                                'meldIndex': index,
                                'wildTileId': wildTileId,
                                'replacementTileId': _selectedTileIds.first,
                              }),
                              canAdd: (tableMelds[index]['tiles'] as List? ??
                                              const [])
                                          .length >=
                                      3 &&
                                  opened &&
                                  myTurn &&
                                  phase == 'discard' &&
                                  !_busy &&
                                  _selectedTileIds.length == 1,
                              onAdd: () => _move({
                                'type': 'add_to_meld',
                                'meldIndex': index,
                                'tileId': _selectedTileIds.first,
                              }),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _OkeyPile(
                      label: english ? 'Draw pile' : 'Kapalı deste',
                      count: view['stockCount'] as int? ?? 0,
                      tile: null,
                      enabled: myTurn && phase == 'draw' && _busy == false,
                      onTap: () => _move({'type': 'draw_stock'}),
                    ),
                    const SizedBox(width: 28),
                    _OkeyPile(
                      label: english ? 'Discard' : 'Atılan taş',
                      count: (view['discardTop'] == null) ? 0 : 1,
                      tile: discard,
                      enabled: myTurn &&
                          phase == 'draw' &&
                          discard != null &&
                          !_busy,
                      onTap: () => _move({'type': 'draw_discard'}),
                    ),
                    const SizedBox(width: 28),
                    Column(children: [
                      Text(english ? 'Indicator' : 'Gösterge',
                          style: TextStyle(
                              color: AppColors.textMuted, fontSize: 12)),
                      const SizedBox(height: 6),
                      if (indicator != null)
                        _TileView(tile: indicator, compact: true),
                    ]),
                  ],
                ),
                const Spacer(),
                Wrap(
                  spacing: 4,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final tile in hand)
                      GestureDetector(
                        onTap: () => setState(() {
                          final id = '${tile['id']}';
                          if (is101) {
                            if (!_selectedTileIds.add(id)) {
                              _selectedTileIds.remove(id);
                            }
                            _selectedTileId = _selectedTileIds.length == 1
                                ? _selectedTileIds.first
                                : null;
                          } else {
                            _selectedTileId = _selectedTileId == id ? null : id;
                          }
                        }),
                        child: _TileView(
                          tile: tile,
                          selected: is101
                              ? _selectedTileIds.contains('${tile['id']}')
                              : _selectedTileId == '${tile['id']}',
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                        '${english ? 'Your hand' : 'Elindeki taş'} · ${hand.length}',
                        style: TextStyle(color: AppColors.textSecondary)),
                    const SizedBox(width: 16),
                    FilledButton.icon(
                      onPressed: myTurn &&
                              phase == 'discard' &&
                              (is101
                                  ? _selectedTileIds.length == 1
                                  : _selectedTileId != null) &&
                              !_busy
                          ? () => _move(
                              {'type': 'discard', 'tileId': _selectedTileId})
                          : null,
                      icon: const Icon(Icons.south_rounded, size: 17),
                      label: Text(english ? 'Discard tile' : 'Taşı at'),
                    ),
                  ],
                ),
                if (is101 && myTurn && phase == 'discard') ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      if (!opened) ...[
                        OutlinedButton.icon(
                          onPressed: !_busy &&
                                  _selectedTileIds.length >= 3 &&
                                  _selectedTileIds.length <= 13
                              ? () => setState(() {
                                    _pendingMelds
                                        .add(_selectedTileIds.toList());
                                    _selectedTileIds.clear();
                                    _selectedTileId = null;
                                  })
                              : null,
                          icon: const Icon(Icons.add_rounded),
                          label:
                              Text(english ? 'Queue meld' : 'Seriyi sıraya al'),
                        ),
                        if (_selectedTileIds.length == 2)
                          OutlinedButton.icon(
                            onPressed: !_busy
                                ? () => setState(() {
                                      _pendingPairs
                                          .add(_selectedTileIds.toList());
                                      _selectedTileIds.clear();
                                      _selectedTileId = null;
                                    })
                                : null,
                            icon: const Icon(Icons.filter_2_rounded),
                            label: Text(
                                english ? 'Queue pair' : 'Çifti sıraya al'),
                          ),
                        if (_pendingMelds.isNotEmpty ||
                            _selectedTileIds.length >= 3)
                          FilledButton(
                            onPressed: !_busy
                                ? () {
                                    final melds = [
                                      ..._pendingMelds,
                                      if (_selectedTileIds.length >= 3)
                                        _selectedTileIds.toList(),
                                    ];
                                    _move({
                                      'type': 'open_melds',
                                      'melds': melds,
                                    });
                                  }
                                : null,
                            child: Text(english ? 'Open 101' : '101 aç'),
                          ),
                        if (_pendingPairs.length +
                                (_selectedTileIds.length == 2 ? 1 : 0) >=
                            5)
                          FilledButton.tonal(
                            onPressed: !_busy
                                ? () {
                                    final pairs = [
                                      ..._pendingPairs,
                                      if (_selectedTileIds.length == 2)
                                        _selectedTileIds.toList(),
                                    ];
                                    _move({
                                      'type': 'open_pairs',
                                      'pairs': pairs,
                                    });
                                  }
                                : null,
                            child: Text(english ? 'Open pairs' : 'Çift aç'),
                          ),
                        if (_pendingMelds.isNotEmpty ||
                            _pendingPairs.isNotEmpty)
                          TextButton(
                            onPressed: () => setState(() {
                              _pendingMelds.clear();
                              _pendingPairs.clear();
                            }),
                            child: Text(
                                english ? 'Clear groups' : 'Sırayı temizle'),
                          ),
                      ] else if (_selectedTileIds.length >= 3)
                        FilledButton.tonal(
                          onPressed: !_busy
                              ? () => _move({
                                    'type': 'lay_meld',
                                    'tileIds': _selectedTileIds.toList(),
                                  })
                              : null,
                          child:
                              Text(english ? 'Lay meld' : 'Seriyi masaya koy'),
                        ),
                      if (_pendingMelds.isNotEmpty || _pendingPairs.isNotEmpty)
                        Text(
                          '${english ? 'Queued' : 'Sırada'}: ${_pendingMelds.length} ${english ? 'meld(s)' : 'seri'}, ${_pendingPairs.length} ${english ? 'pair(s)' : 'çift'}',
                          style: TextStyle(
                              color: AppColors.textMuted, fontSize: 11),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBackgammonTable(bool english) {
    final view = _view!;
    final points =
        List<int>.from(view['points'] as List? ?? List.filled(24, 0));
    final bars = List<int>.from(view['bars'] as List? ?? [0, 0]);
    final off = List<int>.from(view['borneOff'] as List? ?? [0, 0]);
    final turn = view['turnUid'] == widget.uid;
    final myIndex = List<String>.from(view['players'] as List? ?? const [])
        .indexOf(widget.uid);
    final dice = List<int>.from(view['dice'] as List? ?? const []);
    return Column(
      children: [
        _TurnBanner(
          title: view['status'] == 'finished'
              ? (view['winnerUid'] == widget.uid
                  ? (english ? 'You won!' : 'Kazandın!')
                  : (english ? 'Game finished' : 'Oyun bitti'))
              : turn
                  ? (english ? 'Your turn' : 'Sıra sende')
                  : (english ? 'Opponent turn' : 'Rakibin oynuyor'),
          subtitle: '${view['lastAction'] ?? ''}',
          isActive: turn,
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                _CheckersBoard(
                  points: points,
                  ownSign: myIndex == 0 ? 1 : -1,
                  selectedPoint: _selectedPoint,
                  onSelect: (point) => setState(() {
                    _selectedPoint = _selectedPoint == point ? null : point;
                    _selectedBar = false;
                  }),
                ),
                const SizedBox(height: 13),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    _SmallStat(
                        label: english ? 'Bar' : 'Bar',
                        value: '${bars[myIndex]}'),
                    _SmallStat(
                        label: english ? 'Off' : 'Toplanan',
                        value: '${off[myIndex]}/15'),
                    if (turn && view['phase'] == 'roll')
                      FilledButton.icon(
                        onPressed: _busy ? null : () => _move({'type': 'roll'}),
                        icon: const Icon(Icons.casino_rounded),
                        label: Text(english ? 'Roll dice' : 'Zar at'),
                      ),
                    if (turn && bars[myIndex] > 0 && dice.isNotEmpty)
                      FilledButton.tonal(
                        onPressed: () => setState(() {
                          _selectedBar = true;
                          _selectedPoint = null;
                        }),
                        child: Text(english
                            ? 'Enter from bar (${bars[myIndex]})'
                            : 'Bardan gir (${bars[myIndex]})'),
                      ),
                    for (final die in dice)
                      _DieButton(
                        value: die,
                        selected: _selectedPoint != null || _selectedBar,
                        enabled: turn &&
                            (_selectedPoint != null || _selectedBar) &&
                            !_busy,
                        onPressed: () => _move({
                          'type': 'move',
                          'from': _selectedBar ? 'bar' : _selectedPoint,
                          'die': die,
                        }),
                      ),
                    if (turn && view['phase'] == 'move' && dice.isEmpty)
                      OutlinedButton(
                        onPressed:
                            _busy ? null : () => _move({'type': 'end_turn'}),
                        child: Text(english ? 'End turn' : 'Turu bitir'),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                    english
                        ? 'Select one of your points, then choose a matching die.'
                        : 'Önce kendi taşının olduğu noktayı, sonra kullanacağın zarı seç.',
                    style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _StatusPill extends StatelessWidget {
  final String label;
  const _StatusPill({required this.label});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
            color: AppColors.accent.withOpacity(.13),
            borderRadius: BorderRadius.circular(20)),
        child: Text(label,
            style: TextStyle(
                color: AppColors.accent,
                fontSize: 11,
                fontWeight: FontWeight.w700)),
      );
}

class _TurnBanner extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool isActive;
  const _TurnBanner(
      {required this.title, required this.subtitle, required this.isActive});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        color:
            isActive ? AppColors.accent.withOpacity(.10) : AppColors.surfaceAlt,
        child: Row(children: [
          Icon(
              isActive
                  ? Icons.radio_button_checked_rounded
                  : Icons.hourglass_top_rounded,
              color: isActive ? AppColors.accent : AppColors.textMuted,
              size: 19),
          const SizedBox(width: 10),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(title,
                    style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700)),
                Text(subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: AppColors.textSecondary, fontSize: 12)),
              ])),
        ]),
      );
}

class _SeatCard extends StatelessWidget {
  final int number;
  final String? name;
  final bool isMe;
  const _SeatCard(
      {required this.number, required this.name, required this.isMe});
  @override
  Widget build(BuildContext context) => Container(
        width: 150,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(15),
            border:
                Border.all(color: isMe ? AppColors.accent : AppColors.border)),
        child: Column(children: [
          Icon(
              name == null
                  ? Icons.person_add_alt_1_rounded
                  : Icons.person_rounded,
              color: name == null ? AppColors.textMuted : AppColors.accent),
          const SizedBox(height: 7),
          Text(name ?? 'Koltuk $number',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  color: AppColors.textPrimary, fontWeight: FontWeight.w700)),
          Text(name == null ? 'Bekleniyor' : (isMe ? 'Sen' : 'Oyuncu'),
              style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
        ]),
      );
}

class _OpponentSeat extends StatelessWidget {
  final String name;
  final int count;
  final bool active;
  const _OpponentSeat(
      {required this.name, required this.count, required this.active});
  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: active ? AppColors.accent : AppColors.border)),
        child: Row(children: [
          Icon(active ? Icons.record_voice_over_rounded : Icons.person_rounded,
              size: 18, color: active ? AppColors.accent : AppColors.textMuted),
          const SizedBox(width: 8),
          Text(name,
              style: TextStyle(
                  color: AppColors.textPrimary, fontWeight: FontWeight.w600)),
          const Spacer(),
          Text('$count taş',
              style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
        ]),
      );
}

class _TileView extends StatelessWidget {
  final Map<String, dynamic> tile;
  final bool compact;
  final bool selected;
  const _TileView(
      {required this.tile, this.compact = false, this.selected = false});
  @override
  Widget build(BuildContext context) {
    final colors = [
      const Color(0xFFD94F55),
      const Color(0xFF3F8FD2),
      const Color(0xFF47A773),
      const Color(0xFFE5A52E)
    ];
    final isFake = tile['fake'] == true;
    final isWild = tile['wild'] == true;
    final colorIndex =
        (tile['displayColor'] as num? ?? tile['color'] as num?)?.toInt() ?? -1;
    final displayValue = tile['displayValue'] ?? tile['value'] ?? '?';
    final ink = colorIndex >= 0 && colorIndex < 4
        ? colors[colorIndex]
        : AppColors.textPrimary;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      width: compact ? 43 : 52,
      height: compact ? 59 : 72,
      transform: Matrix4.translationValues(0, selected ? -8 : 0, 0),
      decoration: BoxDecoration(
          color: const Color(0xFFFFFDF7),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
              color: selected ? AppColors.accent : const Color(0xFFD7D4CC),
              width: selected ? 2 : 1),
          boxShadow: const [
            BoxShadow(
                color: Color(0x22000000), blurRadius: 4, offset: Offset(0, 2))
          ]),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Text(isFake && tile['displayValue'] == null ? '★' : '$displayValue',
            style: TextStyle(
                color: isWild ? const Color(0xFF8E54CC) : ink,
                fontSize: compact ? 17 : 21,
                fontWeight: FontWeight.w900)),
        if (isWild)
          const Text('JOKER',
              style: TextStyle(
                  color: Color(0xFF8E54CC),
                  fontSize: 7,
                  fontWeight: FontWeight.w800)),
      ]),
    );
  }
}

class _TableMeldCard extends StatelessWidget {
  final Map<String, dynamic> meld;
  final bool canReplace;
  final ValueChanged<String> onReplace;
  final bool canAdd;
  final VoidCallback onAdd;

  const _TableMeldCard({
    required this.meld,
    required this.canReplace,
    required this.onReplace,
    required this.canAdd,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    final assignments = Map<String, dynamic>.from(
      meld['wildAssignments'] as Map? ?? const {},
    );
    final tiles = List<Map<String, dynamic>>.from(
      (meld['tiles'] as List? ?? const []).map((tile) {
        final result = Map<String, dynamic>.from(tile as Map);
        final assignment = assignments['${result['id']}'];
        if (assignment is Map) {
          result['displayColor'] = assignment['color'];
          result['displayValue'] = assignment['value'];
        }
        return result;
      }),
    );
    return Container(
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final tile in tiles) ...[
          _TileView(tile: tile, compact: true),
          if (canReplace && assignments.containsKey('${tile['id']}'))
            IconButton(
              tooltip: 'Eşleşen taşı koyup jokeri al',
              visualDensity: VisualDensity.compact,
              onPressed: () => onReplace('${tile['id']}'),
              icon: const Icon(Icons.swap_horiz_rounded),
              color: AppColors.accent,
            ),
          const SizedBox(width: 3),
        ],
        if (canAdd)
          IconButton(
            tooltip: 'Bu gruba taş işle',
            visualDensity: VisualDensity.compact,
            onPressed: onAdd,
            icon: const Icon(Icons.add_circle_outline_rounded),
            color: AppColors.accent,
          ),
      ]),
    );
  }
}

class _OkeyPile extends StatelessWidget {
  final String label;
  final int count;
  final Map<String, dynamic>? tile;
  final bool enabled;
  final VoidCallback onTap;
  const _OkeyPile(
      {required this.label,
      required this.count,
      required this.tile,
      required this.enabled,
      required this.onTap});
  @override
  Widget build(BuildContext context) => Column(children: [
        Text(label, style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
        const SizedBox(height: 6),
        InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: 58,
            height: 78,
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: tile == null ? AppColors.surfaceAlt : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                    color: enabled ? AppColors.accent : AppColors.border,
                    width: enabled ? 2 : 1)),
            child: tile == null
                ? Icon(Icons.layers_rounded, color: AppColors.textMuted)
                : _TileView(tile: tile!, compact: true),
          ),
        ),
        const SizedBox(height: 3),
        Text('$count',
            style: TextStyle(color: AppColors.textMuted, fontSize: 10)),
      ]);
}

class _CheckersBoard extends StatelessWidget {
  final List<int> points;
  final int ownSign;
  final int? selectedPoint;
  final ValueChanged<int> onSelect;
  const _CheckersBoard(
      {required this.points,
      required this.ownSign,
      required this.selectedPoint,
      required this.onSelect});
  @override
  Widget build(BuildContext context) {
    Widget cell(int point) {
      final count = points[point];
      final filled = count != 0;
      final canSelect = count * ownSign > 0;
      return Expanded(
        child: InkWell(
          onTap: canSelect ? () => onSelect(point) : null,
          child: Container(
            margin: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: selectedPoint == point
                  ? AppColors.accent.withOpacity(.22)
                  : (point.isEven
                      ? const Color(0xFF4F372C)
                      : const Color(0xFF8F684C)),
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                  color: selectedPoint == point
                      ? AppColors.accent
                      : Colors.transparent,
                  width: 2),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('${point + 1}',
                    style:
                        const TextStyle(color: Colors.white70, fontSize: 10)),
                if (filled)
                  Stack(alignment: Alignment.center, children: [
                    Column(mainAxisSize: MainAxisSize.min, children: [
                      for (var chip = 0; chip < count.abs().clamp(1, 5); chip++)
                        Container(
                          width: 25,
                          height: 9,
                          margin: const EdgeInsets.symmetric(vertical: 1),
                          decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: count > 0
                                  ? const Color(0xFFF4E5CA)
                                  : const Color(0xFF242124),
                              border: Border.all(color: Colors.white24)),
                        ),
                    ]),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                          color: const Color(0xCC141414),
                          borderRadius: BorderRadius.circular(5)),
                      child: Text('${count.abs()}',
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 10)),
                    ),
                  ])
                else
                  const SizedBox(height: 27),
                const SizedBox(height: 2),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      constraints: const BoxConstraints(maxWidth: 1040),
      height: 260,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
          color: const Color(0xFF2B1D19),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFF9E7847), width: 3)),
      child: Column(children: [
        Expanded(
            child: Row(children: [
          for (var point = 23; point >= 12; point--) cell(point)
        ])),
        Container(height: 3, color: const Color(0xFFC69C5B)),
        Expanded(
            child: Row(children: [
          for (var point = 0; point < 12; point++) cell(point)
        ])),
      ]),
    );
  }
}

class _DieButton extends StatelessWidget {
  final int value;
  final bool selected;
  final bool enabled;
  final VoidCallback onPressed;
  const _DieButton(
      {required this.value,
      required this.selected,
      required this.enabled,
      required this.onPressed});
  @override
  Widget build(BuildContext context) => OutlinedButton(
        onPressed: enabled ? onPressed : null,
        style: OutlinedButton.styleFrom(
            minimumSize: const Size(44, 44),
            padding: EdgeInsets.zero,
            backgroundColor:
                enabled ? AppColors.accent.withOpacity(.15) : null),
        child: Text('$value',
            style: TextStyle(
                color: selected ? AppColors.accent : AppColors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w800)),
      );
}

class _SmallStat extends StatelessWidget {
  final String label;
  final String value;
  const _SmallStat({required this.label, required this.value});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border)),
        child: Text('$label · $value',
            style: TextStyle(
                color: AppColors.textSecondary, fontWeight: FontWeight.w700)),
      );
}
