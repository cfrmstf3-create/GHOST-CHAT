import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../security/auth_token_manager.dart';
import '../security/pinned_http_client.dart';
import 'cloud_sync_helper.dart';

enum ServerGameType { okeyClassic, okey101, tavla }

extension ServerGameTypeLabel on ServerGameType {
  String get id => switch (this) {
        ServerGameType.okeyClassic => 'okey_classic',
        ServerGameType.okey101 => 'okey_101',
        ServerGameType.tavla => 'tavla',
      };
  String label(bool english) => switch (this) {
        ServerGameType.okeyClassic => english ? 'Classic Okey' : 'Düz Okey',
        ServerGameType.okey101 => '101 Okey',
        ServerGameType.tavla => english ? 'Backgammon' : 'Tavla',
      };
  int get seats => this == ServerGameType.tavla ? 2 : 4;
}

class ServerGameEvent {
  final String id;
  final String serverId;
  final ServerGameType game;
  final String title;
  final String hostUid;
  final String hostName;
  final DateTime startsAt;
  final List<String> playerUids;
  final String status;
  final String? turnUid;
  final String? winnerUid;
  final String lastAction;

  const ServerGameEvent({
    required this.id,
    required this.serverId,
    required this.game,
    required this.title,
    required this.hostUid,
    required this.hostName,
    required this.startsAt,
    required this.playerUids,
    this.status = 'open',
    this.turnUid,
    this.winnerUid,
    this.lastAction = '',
  });

  int get maxPlayers => game.seats;
  bool get isFull => playerUids.length >= maxPlayers;

  Map<String, dynamic> toMap() => {
        'id': id,
        'serverId': serverId,
        'game': game.id,
        'title': title,
        'hostUid': hostUid,
        'hostName': hostName,
        'startsAt': startsAt.toUtc().toIso8601String(),
        'playerUids': playerUids,
        'status': status,
        'turnUid': turnUid,
        'winnerUid': winnerUid,
        'lastAction': lastAction,
      };

  factory ServerGameEvent.fromMap(Map<String, dynamic> map) {
    final gameId = '${map['game'] ?? ''}';
    return ServerGameEvent(
      id: '${map['id'] ?? ''}',
      serverId: '${map['serverId'] ?? ''}',
      game: switch (gameId) {
        'okey_101' => ServerGameType.okey101,
        'tavla' => ServerGameType.tavla,
        _ => ServerGameType.okeyClassic,
      },
      title: '${map['title'] ?? ''}',
      hostUid: '${map['hostUid'] ?? ''}',
      hostName: '${map['hostName'] ?? ''}',
      startsAt: DateTime.tryParse('${map['startsAt'] ?? ''}') ?? DateTime.now(),
      playerUids: List<String>.from(map['playerUids'] as List? ?? const []),
      status: '${map['status'] ?? 'open'}',
      turnUid: map['turnUid']?.toString(),
      winnerUid: map['winnerUid']?.toString(),
      lastAction: '${map['lastAction'] ?? ''}',
    );
  }
}

/// Server-scoped tabletop event lobbies. The server collection and Firestore
/// rules keep event discovery inside the server membership boundary.
class ServerGameEventService extends ChangeNotifier {
  ServerGameEventService._();
  static final ServerGameEventService instance = ServerGameEventService._();

  static const _prefsKey = 'ghost_server_game_events_v1';
  final Map<String, ServerGameEvent> _events = {};
  final Map<String, Timer> _pollers = {};
  bool _loaded = false;

  List<ServerGameEvent> eventsForServer(String serverId) => _events.values
      .where((event) =>
          event.serverId == serverId &&
          (event.status == 'open' || event.status == 'playing'))
      .toList()
    ..sort((a, b) => a.startsAt.compareTo(b.startsAt));

  ServerGameEvent? eventById(String eventId) => _events[eventId];

  Future<ServerGameEvent?> refreshEvent(String eventId) async {
    final cached = _events[eventId];
    if (cached == null) return null;
    await refreshServer(cached.serverId);
    return _events[eventId] ?? cached;
  }

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return;
      final values = jsonDecode(raw) as List;
      for (final value in values) {
        final event =
            ServerGameEvent.fromMap(Map<String, dynamic>.from(value as Map));
        if (event.id.isNotEmpty) _events[event.id] = event;
      }
      notifyListeners();
    } catch (_) {}
  }

  void watchServer(String serverId) {
    if (serverId.isEmpty || _pollers.containsKey(serverId)) return;
    unawaited(refreshServer(serverId));
    _pollers[serverId] = Timer.periodic(
      const Duration(seconds: 12),
      (_) => unawaited(refreshServer(serverId)),
    );
  }

  void stopWatchingServer(String serverId) =>
      _pollers.remove(serverId)?.cancel();

  Future<void> refreshServer(String serverId) async {
    await load();
    final result = await _requestGameAction(serverId: serverId, action: 'list');
    final rows = result['events'] as List? ?? const [];
    final liveIds = <String>{};
    for (final row in rows) {
      final event = ServerGameEvent.fromMap(Map<String, dynamic>.from(row as Map));
      if (event.id.isNotEmpty) {
        liveIds.add(event.id);
        _events[event.id] = event;
      }
    }
    _events.removeWhere((id, event) => event.serverId == serverId && !liveIds.contains(id));
    notifyListeners();
    await _persist();
  }

  Future<ServerGameEvent> create({
    required String serverId,
    required ServerGameType game,
    required String title,
    required String hostUid,
    required String hostName,
    required DateTime startsAt,
  }) async {
    if (!CloudSyncHelper.isAvailable) {
      throw StateError(
          'Oyun etkinliği için sunucu hesabıyla çevrimiçi olmalısın.');
    }
    await load();
    final event = ServerGameEvent(
      id: 'game_${DateTime.now().microsecondsSinceEpoch}',
      serverId: serverId,
      game: game,
      title: title.trim(),
      hostUid: hostUid,
      hostName: hostName.trim(),
      startsAt: startsAt,
      playerUids: [hostUid],
    );
    final result = await _requestGameAction(
      serverId: serverId,
      action: 'create',
      eventId: event.id,
      game: game.id,
      title: event.title,
      hostName: event.hostName,
      startsAt: startsAt.toUtc().toIso8601String(),
    );
    final saved = ServerGameEvent.fromMap(Map<String, dynamic>.from(result['event'] as Map));
    _events[saved.id] = saved;
    notifyListeners();
    await _persist();
    return saved;
  }

  Future<bool> toggleSeat(String eventId, String uid) async {
    if (!CloudSyncHelper.isAvailable) {
      throw StateError('Masaya katılmak için çevrimiçi olmalısın.');
    }
    final event = _events[eventId];
    if (event == null || uid.isEmpty || event.status != 'open') return false;
    final result = await _callGameAction(
      event,
      event.playerUids.contains(uid) ? 'leave' : 'join',
    );
    final remoteEvent = ServerGameEvent.fromMap(
        Map<String, dynamic>.from(result['event'] as Map));
    final players = remoteEvent.playerUids;
    final updated = _copyEvent(event, playerUids: players);
    _events[eventId] = updated;
    notifyListeners();
    await _persist();
    return players.contains(uid) == event.playerUids.contains(uid)
        ? false
        : true;
  }

  Future<Map<String, dynamic>> startGame(String eventId, String uid) async {
    final event = _events[eventId];
    if (event == null || event.hostUid != uid || !event.isFull) {
      throw StateError('Ev sahibi olmalı ve masa dolu olmalı.');
    }
    final view = await _callGameAction(event, 'start');
    _events[eventId] = _copyEvent(
      event,
      status: 'playing',
      turnUid: view['turnUid'] as String?,
      lastAction: '${view['lastAction'] ?? ''}',
    );
    notifyListeners();
    await _persist();
    return view;
  }

  Future<Map<String, dynamic>> getGameView(String eventId) async {
    final event = _events[eventId];
    if (event == null) throw StateError('Oyun masası bulunamadı.');
    return _callGameAction(event, 'get');
  }

  Future<Map<String, dynamic>> makeMove(
    String eventId,
    Map<String, dynamic> move,
  ) async {
    final event = _events[eventId];
    if (event == null) throw StateError('Oyun masası bulunamadı.');
    final view = await _callGameAction(event, 'move', move: move);
    final status = '${view['status'] ?? event.status}';
    _events[eventId] = _copyEvent(
      event,
      status: status,
      turnUid: view['turnUid'] as String?,
      winnerUid: view['winnerUid'] as String?,
      lastAction: '${view['lastAction'] ?? ''}',
    );
    notifyListeners();
    await _persist();
    return view;
  }

  Future<Map<String, dynamic>> _callGameAction(
    ServerGameEvent event,
    String action, {
    Map<String, dynamic>? move,
  }) async {
    final result = await _requestGameAction(
        serverId: event.serverId,
        action: action,
        eventId: event.id,
        move: move,
      );
    final remote = result['event'];
    if (remote is Map) {
      final updated = ServerGameEvent.fromMap(Map<String, dynamic>.from(remote));
      _events[updated.id] = updated;
      notifyListeners();
      await _persist();
    }
    return result;
  }

  Future<Map<String, dynamic>> _requestGameAction({
    required String serverId,
    required String action,
    String? eventId,
    String? game,
    String? title,
    String? hostName,
    String? startsAt,
    Map<String, dynamic>? move,
  }) async {
    final token = await AuthTokenManager.instance.getValidIdToken();
    if (token == null || token.isEmpty) {
      throw StateError('Oyun için geçerli oturum bulunamadı.');
    }
    final response = await SecureHttp.client
        .post(
          Uri.parse(const String.fromEnvironment(
            'GHOST_GAME_API_ENDPOINT',
            defaultValue: 'https://ghost-chat-livekit-token.cfrmstf.workers.dev/games',
          )),
          headers: SecureHttp.jsonHeaders(token),
          body: jsonEncode({
            'serverId': serverId,
            'action': action,
            if (eventId != null) 'eventId': eventId,
            if (game != null) 'game': game,
            if (title != null) 'title': title,
            if (hostName != null) 'hostName': hostName,
            if (startsAt != null) 'startsAt': startsAt,
            if (move != null) 'move': move,
          }),
        )
        .timeout(const Duration(seconds: 15));
    Map<String, dynamic> body;
    try {
      body = Map<String, dynamic>.from(jsonDecode(response.body) as Map);
    } catch (_) {
      throw StateError(
          'Oyun sunucusundan yanıt alınamadı (${response.statusCode}).');
    }
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        body['error'] != null) {
      final error = body['error'];
      final message = error is String ? _friendlyError(error) : 'Hamle reddedildi.';
      throw StateError(message);
    }
    return body;
  }

  String _friendlyError(String code) => switch (code) {
        'unauthenticated' => 'Oturum süren dolmuş. Yeniden giriş yap.',
        'permission-denied' => 'Bu sunucuda oyun oynama yetkin yok.',
        'not-found' => 'Oyun etkinliği bulunamadı.',
        'already-exists' => 'Bu etkinlik kimliği zaten kullanılıyor.',
        'resource-exhausted' => 'Masa dolu.',
        'failed-precondition' => 'Bu işlem için masa veya oyun durumu uygun değil.',
        _ => code,
      };

  Future<void> cancel(String eventId, String uid) async {
    if (!CloudSyncHelper.isAvailable) {
      throw StateError('Etkinliği iptal etmek için çevrimiçi olmalısın.');
    }
    final event = _events[eventId];
    if (event == null || event.hostUid != uid) return;
    await _callGameAction(event, 'cancel');
    _events.remove(eventId);
    notifyListeners();
    await _persist();
  }

  ServerGameEvent _copyEvent(
    ServerGameEvent event, {
    List<String>? playerUids,
    String? status,
    String? turnUid,
    String? winnerUid,
    String? lastAction,
  }) =>
      ServerGameEvent(
        id: event.id,
        serverId: event.serverId,
        game: event.game,
        title: event.title,
        hostUid: event.hostUid,
        hostName: event.hostName,
        startsAt: event.startsAt,
        playerUids: playerUids ?? event.playerUids,
        status: status ?? event.status,
        turnUid: turnUid ?? event.turnUid,
        winnerUid: winnerUid ?? event.winnerUid,
        lastAction: lastAction ?? event.lastAction,
      );

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode(_events.values.map((event) => event.toMap()).toList()),
      );
    } catch (_) {}
  }

  @override
  void dispose() {
    for (final timer in _pollers.values) {
      timer.cancel();
    }
    _pollers.clear();
    super.dispose();
  }
}
