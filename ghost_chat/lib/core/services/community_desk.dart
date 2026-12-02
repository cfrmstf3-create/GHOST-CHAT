import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../security/e2ee_service.dart';
import 'cloud_sync_helper.dart';
import 'community_rules.dart';
import 'firestore_rest.dart';
import 'firestore_service.dart';

/// Discord'dan taşınan topluluk araçlarının yerel ve bulut hali.
class CommunityDesk extends ChangeNotifier {
  CommunityDesk._() {
    E2EEService.instance.addListener(_onE2eeChanged);
  }
  static final CommunityDesk instance = CommunityDesk._();

  static const String _lockedPlaceholder = '🔒 Şifreli mesaj';
  static const int _maxLinePlainUtf8Bytes = 1400;

  static const sounds = <(String, String)>[
    ('clap', 'Alkış'),
    ('bell', 'Zil'),
    ('drum', 'Davul'),
  ];

  Map<String, dynamic> _servers = {};
  Map<String, dynamic> _user = {};
  String? focusThreadId;
  bool _ready = false;
  String _uid = '';

  final Map<String, List<int>> _groupKeys = {};
  final Map<String, String> _groupCipherCache = {};
  final Map<String, Future<List<int>?>> _pendingGroupKeyFutures = {};
  final Map<String, Future<void>> _groupOpQueues = {};
  Future<void> _saveQueue = Future<void>.value();
  bool _redecrypting = false;
  int _lastAtMicros = 0;

  String _nextIsoTimestamp() {
    var now = DateTime.now().microsecondsSinceEpoch;
    if (now <= _lastAtMicros) {
      now = _lastAtMicros + 1;
    }
    _lastAtMicros = now;
    return DateTime.fromMicrosecondsSinceEpoch(now).toIso8601String();
  }

  String _nextGroupId() {
    var now = DateTime.now().microsecondsSinceEpoch;
    if (now <= _lastAtMicros) {
      now = _lastAtMicros + 1;
    }
    _lastAtMicros = now;
    return 'grp_$now';
  }

  Future<T> _runSerializedForGroup<T>(
    String groupId,
    Future<T> Function() action,
  ) {
    final prev = _groupOpQueues[groupId] ?? Future<void>.value();
    final completer = Completer<void>();
    late final Future<T> task;
    task = prev.catchError((_) {}).then((_) => action()).whenComplete(() {
      if (identical(_groupOpQueues[groupId], completer.future)) {
        _groupOpQueues.remove(groupId);
      }
      if (!completer.isCompleted) {
        completer.complete();
      }
    });
    _groupOpQueues[groupId] = completer.future;
    return task;
  }

  @visibleForTesting
  Future<void> Function(String groupId, Map<String, dynamic> fields)?
      groupThreadUpdaterForTesting;

  @visibleForTesting
  Future<Map<String, dynamic>?> Function(String groupId)?
      groupThreadFetcherForTesting;

  @visibleForTesting
  Future<void> Function({
    required String id,
    required String name,
    required List<String> members,
  })? createGroupThreadOverrideForTesting;

  @visibleForTesting
  Future<void> Function({
    required String groupId,
    required String senderUid,
    required String sender,
    required String text,
  })? sendGroupLineOverrideForTesting;

  @visibleForTesting
  Future<List<Map<String, dynamic>>> Function(String groupId)?
      fetchGroupLinesOverrideForTesting;

  @visibleForTesting
  Future<List<Map<String, dynamic>>> Function(String uid)?
      fetchMyGroupsOverrideForTesting;

  @visibleForTesting
  void resetForTesting() {
    _servers = {};
    _user = {};
    focusThreadId = null;
    _ready = false;
    _uid = '';
    _groupKeys.clear();
    _groupCipherCache.clear();
    _pendingGroupKeyFutures.clear();
    _groupOpQueues.clear();
    _saveQueue = Future<void>.value();
    _lastAtMicros = 0;
    groupThreadUpdaterForTesting = null;
    groupThreadFetcherForTesting = null;
    createGroupThreadOverrideForTesting = null;
    sendGroupLineOverrideForTesting = null;
    fetchGroupLinesOverrideForTesting = null;
    fetchMyGroupsOverrideForTesting = null;
    notifyListeners();
  }

  void _onE2eeChanged() {
    if (!E2EEService.instance.isReady || _groupCipherCache.isEmpty || _redecrypting) {
      return;
    }
    unawaited(_redecryptPendingGroups());
  }

  Future<void> _redecryptPendingGroups() async {
    _redecrypting = true;
    try {
      final changed = await _decryptGroupsInMemory();
      if (changed) notifyListeners();
    } finally {
      _redecrypting = false;
    }
  }

  String _msgCacheKey(String groupId, String at, String sender) =>
      '$groupId|$at|$sender';

  Future<List<int>?> _resolveGroupKeyForRow(Map<String, dynamic> row) async {
    final groupId = '${row['id'] ?? ''}';
    if (groupId.isEmpty) return null;
    final cached = _groupKeys[groupId];
    if (cached != null) return cached;
    if (!E2EEService.instance.isReady) return null;
    final wrapped = row['wrappedKeys'];
    if (wrapped is! Map || wrapped.isEmpty) return null;
    final key = await E2EEService.instance.unwrapGroupKey(
      groupId: groupId,
      wrappedKeys: Map<String, dynamic>.from(wrapped),
    );
    if (key != null) {
      _groupKeys[groupId] = key;
    }
    return key;
  }

  Future<List<int>?> _ensureGroupKeyForRow(Map<String, dynamic> row) {
    final groupId = '${row['id'] ?? ''}';
    if (groupId.isEmpty) return Future<List<int>?>.value(null);
    final cached = _groupKeys[groupId];
    if (cached != null) return Future<List<int>?>.value(cached);
    final inFlight = _pendingGroupKeyFutures[groupId];
    if (inFlight != null) return inFlight;

    final future = () async {
      try {
        final existing = await _resolveGroupKeyForRow(row);
        if (existing != null) return existing;
        if (!E2EEService.instance.isReady) return null;

        final rawMembers = row['members'] is List
            ? (row['members'] as List).map((e) => '$e').toList()
            : <String>[];
        final wrapTargets = <String>{
          ...rawMembers,
          if (_uid.isNotEmpty) _uid,
          if (E2EEService.instance.currentUid != null)
            E2EEService.instance.currentUid!,
        }.where((e) => e.trim().isNotEmpty).toList();

        final key = E2EEService.instance.generateGroupKey();
        final wrapped = await E2EEService.instance.wrapGroupKeyForMembers(
          groupId: groupId,
          groupKeyBytes: key,
          memberUids: wrapTargets,
        );
        _groupKeys[groupId] = key;
        if (wrapped.isNotEmpty) {
          final liveRows = _userList('groups');
          final liveIdx = liveRows.indexWhere((e) => e['id'] == groupId);
          final targetRow = liveIdx >= 0 ? liveRows[liveIdx] : row;
          final existingWrapped = targetRow['wrappedKeys'] is Map
              ? Map<String, String>.from(
                  (targetRow['wrappedKeys'] as Map)
                      .map((k, v) => MapEntry('$k', '$v')),
                )
              : <String, String>{};
          existingWrapped.addAll(wrapped);
          targetRow['wrappedKeys'] = existingWrapped;
          if (liveIdx >= 0) {
            _user['groups'] = liveRows;
          } else {
            row['wrappedKeys'] = existingWrapped;
          }
          await _pushGroupWrappedKeys(groupId, existingWrapped);
        }
        return key;
      } finally {
        _pendingGroupKeyFutures.remove(groupId);
      }
    }();
    _pendingGroupKeyFutures[groupId] = future;
    return future;
  }

  Future<void> _pushGroupWrappedKeys(
    String groupId,
    Map<String, String> wrappedKeys,
  ) async {
    if (wrappedKeys.isEmpty) return;
    final updater = groupThreadUpdaterForTesting;
    if (updater != null) {
      await updater(groupId, {'wrappedKeys': wrappedKeys});
      return;
    }
    if (CloudSyncHelper.isAvailable) {
      await CloudSyncHelper.setDoc(
        'group_threads/$groupId',
        {'wrappedKeys': wrappedKeys},
        merge: true,
      );
      return;
    }
    if (FirestoreService.restUid != null &&
        FirestoreService.restUid!.isNotEmpty) {
      await FirestoreRest.setDoc(
        'group_threads',
        groupId,
        {'wrappedKeys': wrappedKeys},
        merge: true,
      );
    }
  }

  Future<Map<String, dynamic>?> _fetchGroupThreadDoc(String groupId) async {
    final fetcher = groupThreadFetcherForTesting;
    if (fetcher != null) return fetcher(groupId);
    if (CloudSyncHelper.isAvailable) {
      return CloudSyncHelper.getDoc('group_threads/$groupId');
    }
    if (FirestoreService.restUid != null &&
        FirestoreService.restUid!.isNotEmpty) {
      return FirestoreRest.getDoc('group_threads', groupId);
    }
    return null;
  }

  Future<bool> _decryptGroupsInMemory() async {
    final groups = _userList('groups');
    if (groups.isEmpty) return false;
    var changed = false;
    for (final g in groups) {
      final groupId = '${g['id'] ?? ''}';
      if (groupId.isEmpty) continue;
      final msgs = g['messages'];
      if (msgs is! List) continue;
      final key = await _resolveGroupKeyForRow(g);
      final updatedMsgs = <Map<String, dynamic>>[];
      for (final raw in msgs.whereType<Map>()) {
        final m = Map<String, dynamic>.from(raw);
        final sender = '${m['sender'] ?? ''}';
        final at = '${m['at'] ?? ''}';
        final text = '${m['text'] ?? ''}';
        final cacheKey = _msgCacheKey(groupId, at, sender);

        if (E2EEService.isGroupEncrypted(text)) {
          _groupCipherCache[cacheKey] = text;
          if (key != null) {
            final clear = await E2EEService.instance.decryptGroupText(
              groupId: groupId,
              groupKeyBytes: key,
              payload: text,
            );
            m['text'] = clear ?? _lockedPlaceholder;
          } else {
            m['text'] = _lockedPlaceholder;
          }
          changed = true;
        } else if (text == _lockedPlaceholder &&
            _groupCipherCache.containsKey(cacheKey) &&
            key != null) {
          final clear = await E2EEService.instance.decryptGroupText(
            groupId: groupId,
            groupKeyBytes: key,
            payload: _groupCipherCache[cacheKey]!,
          );
          if (clear != null) {
            m['text'] = clear;
            changed = true;
          }
        }
        updatedMsgs.add(m);
      }
      g['messages'] = updatedMsgs;
    }
    _user['groups'] = groups;
    return changed;
  }

  Future<Map<String, dynamic>> _buildPersistedUserMap() async {
    final copy = Map<String, dynamic>.from(_user);
    final groups = _userList('groups');
    if (groups.isEmpty) return copy;

    final persistedGroups = <Map<String, dynamic>>[];
    for (final g in groups) {
      final gCopy = Map<String, dynamic>.from(g);
      final groupId = '${gCopy['id'] ?? ''}';
      final key = _groupKeys[groupId] ?? await _resolveGroupKeyForRow(gCopy);
      final rawMsgs = gCopy['messages'];
      if (rawMsgs is List) {
        final outMsgs = <Map<String, dynamic>>[];
        for (final raw in rawMsgs.whereType<Map>()) {
          final m = Map<String, dynamic>.from(raw);
          final sender = '${m['sender'] ?? ''}';
          final at = '${m['at'] ?? ''}';
          final text = '${m['text'] ?? ''}';
          final cacheKey = _msgCacheKey(groupId, at, sender);
          var wireText = _groupCipherCache[cacheKey];
          if (wireText == null &&
              E2EEService.instance.isReady &&
              key != null &&
              text.isNotEmpty &&
              text != _lockedPlaceholder &&
              !E2EEService.isGroupEncrypted(text)) {
            wireText = await E2EEService.instance.encryptGroupText(
              groupId: groupId,
              groupKeyBytes: key,
              plaintext: text,
            );
            _groupCipherCache[cacheKey] = wireText;
          }
          if (wireText != null) {
            m['text'] = wireText;
          }
          outMsgs.add(m);
        }
        gCopy['messages'] = outMsgs;
      }
      persistedGroups.add(gCopy);
    }
    copy['groups'] = persistedGroups;
    return copy;
  }

  Future<void> ensureLoaded() async {
    if (_ready) return;
    final prefs = await SharedPreferences.getInstance();
    _servers = _decodeMap(prefs.getString('community_server_desk'));
    _user = _decodeMap(prefs.getString('community_user_desk'));
    await _decryptGroupsInMemory();
    _ready = true;
  }

  Map<String, dynamic> _decodeMap(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return {};
  }

  Future<void> _save() {
    final next = _saveQueue.catchError((_) {}).then((_) async {
      _user['savedAt'] = DateTime.now().toIso8601String();
      final persistedUser = await _buildPersistedUserMap();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('community_server_desk', jsonEncode(_servers));
      await prefs.setString('community_user_desk', jsonEncode(persistedUser));
      notifyListeners();
      if (_uid.isNotEmpty) {
        try {
          await FirestoreService.saveUserDesk(_uid, persistedUser);
        } catch (e) {
          debugPrint('user desk: $e');
        }
      }
    });
    _saveQueue = next;
    return next;
  }

  Future<void> bindUser(String uid) async {
    if (uid.isEmpty) return;
    await ensureLoaded();
    _uid = uid;
    final remote = await FirestoreService.fetchUserDesk(uid);
    if (remote != null) {
      _user = DeskSync.preferNewer(_user, remote);
      await _decryptGroupsInMemory();
    }
    final myGroupsFetcher = fetchMyGroupsOverrideForTesting;
    final groups = myGroupsFetcher != null
        ? await myGroupsFetcher(uid)
        : await FirestoreService.fetchMyGroups(uid);
    if (groups.isNotEmpty) {
      final local = _userList('groups');
      for (final row in groups) {
        final id = '${row['id'] ?? ''}';
        if (id.isEmpty) continue;
        final remoteWrapped = row['wrappedKeys'] is Map
            ? Map<String, String>.from(
                (row['wrappedKeys'] as Map)
                    .map((k, v) => MapEntry('$k', '$v')),
              )
            : null;
        final existingIdx = local.indexWhere((g) => g['id'] == id);
        if (existingIdx >= 0) {
          if (remoteWrapped != null && remoteWrapped.isNotEmpty) {
            final curWrapped = local[existingIdx]['wrappedKeys'] is Map
                ? Map<String, String>.from(
                    (local[existingIdx]['wrappedKeys'] as Map)
                        .map((k, v) => MapEntry('$k', '$v')),
                  )
                : <String, String>{};
            curWrapped.addAll(remoteWrapped);
            local[existingIdx]['wrappedKeys'] = curWrapped;
          }
          continue;
        }
        local.add({
          'id': id,
          'name': '${row['name'] ?? 'Grup'}',
          'members': row['members'] is List ? row['members'] : <String>[],
          'messages': <Map<String, dynamic>>[],
          if (remoteWrapped != null && remoteWrapped.isNotEmpty)
            'wrappedKeys': remoteWrapped,
        });
      }
      _user['groups'] = local;
      await _decryptGroupsInMemory();
    }
    await _save();
  }

  Map<String, dynamic> _srv(String serverId) {
    final raw = _servers[serverId];
    if (raw is Map) return Map<String, dynamic>.from(raw);
    final fresh = <String, dynamic>{};
    _servers[serverId] = fresh;
    return fresh;
  }

  List<Map<String, dynamic>> _list(Map<String, dynamic> blob, String key) {
    final raw = blob[key];
    if (raw is! List) return [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  ChannelPolicy policy(String serverId, String channelId) {
    final raw = _srv(serverId)['channels'];
    if (raw is! Map) return const ChannelPolicy();
    final item = raw[channelId];
    if (item is! Map) return const ChannelPolicy();
    final overs = item['overwrites'];
    return ChannelPolicy(
      kind: '${item['kind'] ?? 'text'}',
      categoryId: '${item['categoryId'] ?? ''}',
      slowSeconds: int.tryParse('${item['slow'] ?? 0}') ?? 0,
      overwrites: overs is List
          ? overs.whereType<Map>().map((e) {
              return DeskOverwrite(
                target: '${e['target'] ?? ''}',
                view: int.tryParse('${e['view'] ?? 0}') ?? 0,
                send: int.tryParse('${e['send'] ?? 0}') ?? 0,
              );
            }).toList()
          : const [],
    );
  }

  String kindOf(String serverId, String channelId) =>
      policy(serverId, channelId).kind;

  bool canView({
    required String serverId,
    required String channelId,
    required String uid,
    required List<String> roleIds,
    required bool isOwner,
  }) {
    if (isOwner) return true;
    return SendGate.allows(policy(serverId, channelId), roleIds, uid, send: false);
  }

  bool canSpeakOnStage(String serverId, String channelId, String uid, bool isOwner) {
    if (kindOf(serverId, channelId) != 'stage') return true;
    if (isOwner) return true;
    final speakers = _srv(serverId)['speakers'];
    if (speakers is! Map) return false;
    final list = speakers[channelId];
    return list is List && list.map((e) => '$e').contains(uid);
  }

  String? gateSend({
    required String serverId,
    required String channelId,
    required String uid,
    required bool isOwner,
    required List<String> roleIds,
    required DateTime? joinedAt,
    required String text,
    DateTime? now,
  }) {
    final blob = _srv(serverId);
    final clock = now ?? DateTime.now();
    DateTime? timeout;
    for (final row in _list(blob, 'timeouts')) {
      if ('${row['uid']}' != uid) continue;
      timeout = DateTime.tryParse('${row['until']}');
    }
    final banned = _list(blob, 'bans').any((b) => '${b['uid']}' == uid);
    final last = DateTime.tryParse('${(blob['lastSend'] is Map ? blob['lastSend'][channelId + uid] : '')}');
    return SendGate.check(
      banned: banned,
      timeoutUntil: timeout,
      verification: '${blob['verification'] ?? 'none'}',
      joinedAt: joinedAt,
      isOwner: isOwner,
      roleIds: roleIds,
      uid: uid,
      policy: policy(serverId, channelId),
      words: _list(blob, 'words').map((e) => '${e['w']}').toList(),
      lastSent: last,
      text: text,
      now: clock,
    );
  }

  void noteSent(String serverId, String channelId, String uid) {
    final blob = _srv(serverId);
    final last = blob['lastSend'] is Map
        ? Map<String, dynamic>.from(blob['lastSend'] as Map)
        : <String, dynamic>{};
    last['$channelId$uid'] = DateTime.now().toIso8601String();
    blob['lastSend'] = last;
    _servers[serverId] = blob;
    _save();
  }

  bool isBanned(String serverId, String uid) =>
      _list(_srv(serverId), 'bans').any((b) => '${b['uid']}' == uid);

  void _audit(Map<String, dynamic> blob, String actor, String action, String target) {
    final rows = _list(blob, 'audit');
    rows.insert(0, {
      'at': DateTime.now().toIso8601String(),
      'actor': actor,
      'action': action,
      'target': target,
    });
    blob['audit'] = rows.take(80).toList();
  }

  Future<void> setVerification(String serverId, String level, String actor, bool asOwner) async {
    final blob = _srv(serverId);
    blob['verification'] = level == 'day' ? 'day' : 'none';
    _audit(blob, actor, 'doğrulama', blob['verification'] as String);
    _servers[serverId] = blob;
    await _save();
    await _push(serverId, asOwner);
  }

  Future<void> setWords(String serverId, List<String> words, String actor, bool asOwner) async {
    final blob = _srv(serverId);
    final clean = words.map((w) => w.trim().toLowerCase()).where((w) => w.length >= 2).take(40).toList();
    blob['words'] = clean.map((w) => {'w': w}).toList();
    _audit(blob, actor, 'kelime filtresi', '${(blob['words'] as List).length}');
    _servers[serverId] = blob;
    await _save();
    await _push(serverId, asOwner);
    if (asOwner) {
      await FirestoreService.patchServer(serverId, {'blockedWords': DeskSync.safeWords(clean)});
    }
  }

  List<String> words(String serverId) =>
      _list(_srv(serverId), 'words').map((e) => '${e['w']}').toList();

  String verification(String serverId) =>
      '${_srv(serverId)['verification'] ?? 'none'}';

  Future<void> addCategory(String serverId, String name, String actor, bool asOwner) async {
    final clean = name.trim();
    if (clean.length < 2) return;
    final blob = _srv(serverId);
    final rows = _list(blob, 'categories');
    rows.add({'id': 'cat_${DateTime.now().microsecondsSinceEpoch}', 'name': clean});
    blob['categories'] = rows;
    _audit(blob, actor, 'kategori', clean);
    _servers[serverId] = blob;
    await _save();
    await _push(serverId, asOwner);
  }

  List<({String id, String name})> categories(String serverId) {
    return _list(_srv(serverId), 'categories')
        .map((e) => (id: '${e['id']}', name: '${e['name']}'))
        .toList();
  }

  Future<void> setChannelRule({
    required String serverId,
    required String channelId,
    String? kind,
    String? categoryId,
    int? slowSeconds,
    DeskOverwrite? overwrite,
    required String actor,
    required bool asOwner,
  }) async {
    final blob = _srv(serverId);
    final channels = blob['channels'] is Map
        ? Map<String, dynamic>.from(blob['channels'] as Map)
        : <String, dynamic>{};
    final current = channels[channelId] is Map
        ? Map<String, dynamic>.from(channels[channelId] as Map)
        : <String, dynamic>{};
    if (kind != null) current['kind'] = kind;
    if (categoryId != null) current['categoryId'] = categoryId;
    if (slowSeconds != null) current['slow'] = slowSeconds.clamp(0, 21600);
    if (overwrite != null && overwrite.target.isNotEmpty) {
      final overs = current['overwrites'] is List
          ? List<Map<String, dynamic>>.from(
              (current['overwrites'] as List).whereType<Map>().map(
                    (e) => Map<String, dynamic>.from(e),
                  ),
            )
          : <Map<String, dynamic>>[];
      overs.removeWhere((e) => e['target'] == overwrite.target);
      overs.add({
        'target': overwrite.target,
        'view': overwrite.view,
        'send': overwrite.send,
      });
      current['overwrites'] = overs;
    }
    channels[channelId] = current;
    blob['channels'] = channels;
    _audit(blob, actor, 'kanal kuralı', channelId);
    _servers[serverId] = blob;
    await _save();
    await _push(serverId, asOwner);
    if (asOwner) {
      final overs = current['overwrites'];
      final deny = <String>[];
      if (overs is List) {
        for (final row in overs.whereType<Map>()) {
          final target = '${row['target']}';
          final send = int.tryParse('${row['send']}') ?? 0;
          if (send < 0 && target.startsWith('role:')) deny.add(target.substring(5));
        }
      }
      await FirestoreService.patchChannel(channelId, {
        'slowSeconds': int.tryParse('${current['slow'] ?? 0}') ?? 0,
        'denySendRoleIds': deny,
      });
    }
  }

  Future<void> ban({
    required String serverId,
    required String uid,
    required String reason,
    required String actor,
    required bool asOwner,
  }) async {
    final blob = _srv(serverId);
    final rows = _list(blob, 'bans');
    rows.removeWhere((e) => e['uid'] == uid);
    rows.add({'uid': uid, 'reason': reason, 'at': DateTime.now().toIso8601String()});
    blob['bans'] = rows;
    _audit(blob, actor, 'yasak', uid);
    _servers[serverId] = blob;
    await _save();
    await _push(serverId, asOwner);
    if (asOwner) {
      await FirestoreService.patchServer(serverId, {
        'bannedIds': rows.map((e) => '${e['uid']}').toList(),
      });
    }
  }

  Future<void> unban(String serverId, String uid, String actor, bool asOwner) async {
    final blob = _srv(serverId);
    final rows = _list(blob, 'bans')..removeWhere((e) => e['uid'] == uid);
    blob['bans'] = rows;
    _audit(blob, actor, 'yasağı kaldır', uid);
    _servers[serverId] = blob;
    await _save();
    await _push(serverId, asOwner);
    if (asOwner) {
      await FirestoreService.patchServer(serverId, {
        'bannedIds': rows.map((e) => '${e['uid']}').toList(),
      });
    }
  }

  List<Map<String, dynamic>> bans(String serverId) => _list(_srv(serverId), 'bans');

  Future<void> timeout({
    required String serverId,
    required String uid,
    required Duration length,
    required String actor,
    required bool asOwner,
  }) async {
    final blob = _srv(serverId);
    final rows = _list(blob, 'timeouts')..removeWhere((e) => e['uid'] == uid);
    final until = DateTime.now().add(length);
    rows.add({'uid': uid, 'until': until.toIso8601String()});
    blob['timeouts'] = rows;
    _audit(blob, actor, 'sustur', uid);
    _servers[serverId] = blob;
    await _save();
    await _push(serverId, asOwner);
    if (asOwner) {
      final stamps = <String, int>{};
      for (final row in rows) {
        final at = DateTime.tryParse('${row['until']}');
        if (at != null) stamps['${row['uid']}'] = at.millisecondsSinceEpoch;
      }
      await FirestoreService.patchServer(serverId, {'timeoutUntil': stamps});
    }
  }

  Future<void> syncModerators(String serverId, List<String> uids) async {
    await FirestoreService.patchServer(serverId, {'moderatorIds': uids});
  }

  List<Map<String, dynamic>> auditOf(String serverId) => _list(_srv(serverId), 'audit');

  Future<void> addEmoji(String serverId, String name, String glyph, String actor, bool asOwner) async {
    final clean = name.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '');
    if (clean.length < 2 || glyph.trim().isEmpty) return;
    final blob = _srv(serverId);
    final rows = _list(blob, 'emoji')..removeWhere((e) => e['name'] == clean);
    rows.add({'name': clean, 'glyph': glyph.trim()});
    blob['emoji'] = rows.take(50).toList();
    _servers[serverId] = blob;
    await _save();
    await _push(serverId, asOwner);
  }

  Future<void> addSticker(String serverId, String name, String glyph, String actor, bool asOwner) async {
    final clean = name.trim();
    if (clean.length < 2 || glyph.trim().isEmpty) return;
    final blob = _srv(serverId);
    final rows = _list(blob, 'stickers');
    rows.add({'name': clean, 'glyph': glyph.trim()});
    blob['stickers'] = rows.take(40).toList();
    _servers[serverId] = blob;
    await _save();
    await _push(serverId, asOwner);
  }

  List<({String name, String glyph})> emoji(String serverId) => _list(_srv(serverId), 'emoji')
      .map((e) => (name: '${e['name']}', glyph: '${e['glyph']}'))
      .toList();

  List<({String name, String glyph})> stickers(String serverId) =>
      _list(_srv(serverId), 'stickers')
          .map((e) => (name: '${e['name']}', glyph: '${e['glyph']}'))
          .toList();

  String expandEmoji(String serverId, String text) {
    var out = text;
    for (final item in emoji(serverId)) {
      out = out.replaceAll(':${item.name}:', item.glyph);
    }
    return out;
  }

  Future<void> addEvent({
    required String serverId,
    required String title,
    required DateTime at,
    required String channelId,
    required String description,
    required String actor,
    required bool asOwner,
  }) async {
    if (title.trim().length < 2) return;
    final blob = _srv(serverId);
    final rows = _list(blob, 'events');
    rows.add({
      'id': 'evt_${DateTime.now().microsecondsSinceEpoch}',
      'title': title.trim(),
      'at': at.toIso8601String(),
      'channelId': channelId,
      'description': description.trim(),
    });
    blob['events'] = rows;
    _audit(blob, actor, 'etkinlik', title.trim());
    _servers[serverId] = blob;
    await _save();
    await _push(serverId, asOwner);
  }

  List<Map<String, dynamic>> events(String serverId) => _list(_srv(serverId), 'events');

  Future<DeskInvite> createInvite({
    required String serverId,
    required String channelId,
    required int maxUses,
    required Duration? expiresIn,
    required String actor,
    required bool asOwner,
  }) async {
    final code = _code();
    final invite = DeskInvite(
      code: code,
      serverId: serverId,
      channelId: channelId,
      maxUses: maxUses,
      expiresAt: expiresIn == null ? null : DateTime.now().add(expiresIn),
    );
    final blob = _srv(serverId);
    final rows = _list(blob, 'invites');
    rows.add({
      'code': invite.code,
      'serverId': serverId,
      'channelId': channelId,
      'maxUses': maxUses,
      'uses': 0,
      'expiresAt': invite.expiresAt?.toIso8601String() ?? '',
    });
    blob['invites'] = rows;
    _audit(blob, actor, 'davet', code);
    _servers[serverId] = blob;
    await _save();
    await _push(serverId, asOwner);
    return invite;
  }

  List<DeskInvite> invites(String serverId) => _list(_srv(serverId), 'invites').map(_invite).toList();

  DeskInvite _invite(Map<String, dynamic> row) => DeskInvite(
        code: '${row['code']}',
        serverId: '${row['serverId']}',
        channelId: '${row['channelId'] ?? ''}',
        maxUses: int.tryParse('${row['maxUses'] ?? 0}') ?? 0,
        uses: int.tryParse('${row['uses'] ?? 0}') ?? 0,
        expiresAt: DateTime.tryParse('${row['expiresAt'] ?? ''}'),
      );

  /// Süresi veya hakkı bitmiş daveti yok sayar. Tutan davetin kullanımını bir artırır.
  DeskInvite? takeInvite(String raw, DateTime now) {
    final code = raw.trim().toUpperCase();
    if (code.isEmpty) return null;
    for (final entry in _servers.entries) {
      final blob = entry.value is Map
          ? Map<String, dynamic>.from(entry.value as Map)
          : null;
      if (blob == null) continue;
      final rows = _list(blob, 'invites');
      final idx = rows.indexWhere((e) => '${e['code']}'.toUpperCase() == code);
      if (idx < 0) continue;
      final invite = _invite(rows[idx]);
      if (!invite.alive(now)) return null;
      rows[idx]['uses'] = invite.uses + 1;
      blob['invites'] = rows;
      _servers[entry.key] = blob;
      _save();
      return DeskInvite(
        code: invite.code,
        serverId: invite.serverId,
        channelId: invite.channelId,
        maxUses: invite.maxUses,
        uses: invite.uses + 1,
        expiresAt: invite.expiresAt,
      );
    }
    return null;
  }

  Future<void> saveTemplate(String name, Map<String, dynamic> body) async {
    final rows = _user['templates'] is List
        ? List<Map<String, dynamic>>.from(
            (_user['templates'] as List).whereType<Map>().map(
                  (e) => Map<String, dynamic>.from(e),
                ),
          )
        : <Map<String, dynamic>>[];
    rows.add({'name': name.trim(), 'body': body, 'at': DateTime.now().toIso8601String()});
    _user['templates'] = rows.take(12).toList();
    await _save();
  }

  List<Map<String, dynamic>> templates() {
    final raw = _user['templates'];
    if (raw is! List) return [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> addCommand(
      String serverId, String name, String response, String actor, bool asOwner) async {
    final clean = name.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '');
    if (clean.length < 2 || response.trim().isEmpty) return;
    final blob = _srv(serverId);
    final rows = _list(blob, 'commands')..removeWhere((e) => e['name'] == clean);
    rows.add({'name': clean, 'response': response.trim()});
    blob['commands'] = rows.take(30).toList();
    _audit(blob, actor, 'komut', '/$clean');
    _servers[serverId] = blob;
    await _save();
    await _push(serverId, asOwner);
  }

  String? commandReply(String serverId, String text) {
    final trimmed = text.trim();
    if (!trimmed.startsWith('/')) return null;
    final name = trimmed.substring(1).split(' ').first.toLowerCase();
    for (final row in _list(_srv(serverId), 'commands')) {
      if ('${row['name']}' == name) return '${row['response']}';
    }
    return null;
  }

  List<Map<String, dynamic>> commands(String serverId) => _list(_srv(serverId), 'commands');

  Future<String?> createWebhook({
    required String serverId,
    required String channelId,
    required String name,
    required String ownerUid,
    required bool asOwner,
  }) async {
    final clean = name.trim();
    if (clean.length < 2) return null;
    final token = _token();
    final hash = sha256.convert(utf8.encode(token)).toString();
    final id = 'hook_${DateTime.now().microsecondsSinceEpoch}';
    final blob = _srv(serverId);
    final rows = _list(blob, 'webhooks');
    rows.add({
      'id': id,
      'name': clean,
      'channelId': channelId,
      'tokenHash': hash,
    });
    blob['webhooks'] = rows;
    _audit(blob, ownerUid, 'webhook', clean);
    _servers[serverId] = blob;
    await _save();
    await _push(serverId, asOwner);
    if (asOwner) {
      await FirestoreService.createChannelWebhook(
        id: id,
        serverId: serverId,
        channelId: channelId,
        name: clean,
        ownerUid: ownerUid,
        tokenHash: hash,
      );
    }
    return token;
  }

  List<Map<String, dynamic>> webhooks(String serverId) => _list(_srv(serverId), 'webhooks');

  Future<String> addThread({
    required String serverId,
    required String channelId,
    required String title,
    required String author,
  }) async {
    final blob = _srv(serverId);
    final rows = _list(blob, 'threads');
    final id = 'thr_${DateTime.now().microsecondsSinceEpoch}';
    rows.add({
      'id': id,
      'channelId': channelId,
      'title': title.trim(),
      'author': author,
    });
    blob['threads'] = rows;
    _servers[serverId] = blob;
    focusThreadId = id;
    await _save();
    return id;
  }

  List<Map<String, dynamic>> threads(String serverId, String channelId) =>
      _list(_srv(serverId), 'threads').where((t) => t['channelId'] == channelId).toList();

  void setFocusThread(String? id) {
    focusThreadId = id;
    notifyListeners();
  }

  Future<void> addPoll({
    required String serverId,
    required String messageId,
    required String question,
    required List<String> options,
  }) async {
    final blob = _srv(serverId);
    final rows = _list(blob, 'polls');
    rows.add({
      'messageId': messageId,
      'question': question.trim(),
      'options': options.map((e) => e.trim()).where((e) => e.isNotEmpty).take(6).toList(),
      'votes': <String, int>{},
    });
    blob['polls'] = rows;
    _servers[serverId] = blob;
    await _save();
  }

  Map<String, dynamic>? pollFor(String serverId, String messageId) {
    for (final row in _list(_srv(serverId), 'polls')) {
      if ('${row['messageId']}' == messageId) return row;
    }
    return null;
  }

  Future<void> vote(String serverId, String messageId, String uid, int option) async {
    final blob = _srv(serverId);
    final rows = _list(blob, 'polls');
    final idx = rows.indexWhere((e) => e['messageId'] == messageId);
    if (idx < 0) return;
    final votes = rows[idx]['votes'] is Map
        ? Map<String, dynamic>.from(rows[idx]['votes'] as Map)
        : <String, dynamic>{};
    votes[uid] = option;
    rows[idx]['votes'] = votes;
    blob['polls'] = rows;
    _servers[serverId] = blob;
    await _save();
    await FirestoreService.savePollVote(
      serverId: serverId,
      messageId: messageId,
      uid: uid,
      option: option,
    );
  }

  Future<void> saveMessage(Map<String, dynamic> row) async {
    final rows = _userList('saved');
    rows.removeWhere((e) => e['id'] == row['id']);
    rows.insert(0, row);
    _user['saved'] = rows.take(100).toList();
    await _save();
  }

  List<Map<String, dynamic>> saved() => _userList('saved');

  List<Map<String, dynamic>> _userList(String key) {
    final raw = _user[key];
    if (raw is! List) return [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> publishAnnouncement({
    required String serverId,
    required String serverName,
    required String text,
    required String authorUid,
  }) async {
    await FirestoreService.publishServerAnnouncement(
      serverId: serverId,
      serverName: serverName,
      text: text,
      authorUid: authorUid,
    );
  }

  Future<void> refreshInbox(List<String> serverIds) async {
    final rows = await FirestoreService.fetchServerAnnouncements(serverIds);
    _user['inbox'] = rows;
    await _save();
  }

  List<Map<String, dynamic>> inbox() => _userList('inbox');

  Future<void> setNote(String uid, String note) async {
    final notes = _user['notes'] is Map
        ? Map<String, dynamic>.from(_user['notes'] as Map)
        : <String, dynamic>{};
    if (note.trim().isEmpty) {
      notes.remove(uid);
    } else {
      notes[uid] = note.trim();
    }
    _user['notes'] = notes;
    await _save();
  }

  String noteFor(String uid) => '${(_user['notes'] is Map ? (_user['notes'] as Map)[uid] : '') ?? ''}';

  Future<String> createGroup(String name, List<String> memberUids) async {
    final id = _nextGroupId();
    Map<String, String> wrappedKeys = const {};
    if (E2EEService.instance.isReady) {
      final key = E2EEService.instance.generateGroupKey();
      _groupKeys[id] = key;
      final wrapTargets = <String>{
        ...memberUids,
        if (_uid.isNotEmpty) _uid,
        if (E2EEService.instance.currentUid != null)
          E2EEService.instance.currentUid!,
      }.where((e) => e.trim().isNotEmpty).toList();
      wrappedKeys = await E2EEService.instance.wrapGroupKeyForMembers(
        groupId: id,
        groupKeyBytes: key,
        memberUids: wrapTargets,
      );
    }
    final rows = _userList('groups');
    rows.add({
      'id': id,
      'name': name.trim(),
      'members': memberUids,
      'messages': <Map<String, dynamic>>[],
      if (wrappedKeys.isNotEmpty) 'wrappedKeys': wrappedKeys,
    });
    _user['groups'] = rows;
    await _save();
    final creator = createGroupThreadOverrideForTesting;
    if (creator != null) {
      await creator(id: id, name: name.trim(), members: memberUids);
    } else {
      await FirestoreService.createGroupThread(
        id: id,
        name: name.trim(),
        members: memberUids,
      );
    }
    if (wrappedKeys.isNotEmpty) {
      await _pushGroupWrappedKeys(id, wrappedKeys);
    }
    return id;
  }

  List<Map<String, dynamic>> groups() => _userList('groups');

  List<String> _splitUtf8ByMaxBytes(String input, int maxBytes) {
    final chunks = <String>[];
    final buf = StringBuffer();
    var byteLen = 0;
    for (final rune in input.runes) {
      final ch = String.fromCharCode(rune);
      final chBytes = utf8.encode(ch).length;
      if (byteLen + chBytes > maxBytes && buf.isNotEmpty) {
        chunks.add(buf.toString());
        buf.clear();
        byteLen = 0;
      }
      buf.write(ch);
      byteLen += chBytes;
    }
    if (buf.isNotEmpty) chunks.add(buf.toString());
    return chunks;
  }

  Future<void> sendGroup(String groupId, String sender, String text) {
    final clean = text.trim();
    if (clean.isEmpty) return Future<void>.value();
    return _runSerializedForGroup(groupId, () async {
      final initialRows = _userList('groups');
      final initialIdx = initialRows.indexWhere((e) => e['id'] == groupId);
      if (initialIdx < 0) return;

      final at = _nextIsoTimestamp();
      List<int>? groupKey;
      if (E2EEService.instance.isReady) {
        groupKey = await _ensureGroupKeyForRow(initialRows[initialIdx]);
        if (groupKey != null) {
          final localCipher = await E2EEService.instance.encryptGroupText(
            groupId: groupId,
            groupKeyBytes: groupKey,
            plaintext: clean,
          );
          _groupCipherCache[_msgCacheKey(groupId, at, sender)] = localCipher;
        }
      }

      // Re-read live groups list after awaits to avoid overwriting concurrent updates.
      final liveRows = _userList('groups');
      final liveIdx = liveRows.indexWhere((e) => e['id'] == groupId);
      if (liveIdx < 0) return;
      final messages = liveRows[liveIdx]['messages'] is List
          ? List<Map<String, dynamic>>.from(
              (liveRows[liveIdx]['messages'] as List).whereType<Map>().map(
                    (e) => Map<String, dynamic>.from(e),
                  ),
            )
          : <Map<String, dynamic>>[];
      messages.add({
        'sender': sender,
        'text': clean,
        'at': at,
      });
      liveRows[liveIdx]['messages'] = messages.length > 200
          ? messages.sublist(messages.length - 200)
          : messages;
      _user['groups'] = liveRows;
      await _save();

      final lineSender = sendGroupLineOverrideForTesting;
      if (_uid.isNotEmpty || lineSender != null) {
        final effectiveUid =
            _uid.isNotEmpty ? _uid : (E2EEService.instance.currentUid ?? '');
        if (effectiveUid.isEmpty) return;
        Future<void> emitLine(String wireText) {
          if (lineSender != null) {
            return lineSender(
              groupId: groupId,
              senderUid: effectiveUid,
              sender: sender,
              text: wireText,
            );
          }
          return FirestoreService.sendGroupLine(
            groupId: groupId,
            senderUid: effectiveUid,
            sender: sender,
            text: wireText,
          );
        }

        if (E2EEService.instance.isReady && groupKey != null) {
          final fullCipher = _groupCipherCache[_msgCacheKey(groupId, at, sender)]!;
          if (fullCipher.length <= 2000) {
            await emitLine(fullCipher);
          } else {
            for (final part in _splitUtf8ByMaxBytes(clean, _maxLinePlainUtf8Bytes)) {
              final partCipher = await E2EEService.instance.encryptGroupText(
                groupId: groupId,
                groupKeyBytes: groupKey,
                plaintext: part,
              );
              await emitLine(partCipher);
            }
          }
        } else {
          await emitLine(clean);
        }
      }
    });
  }

  Future<void> loadGroupLines(String groupId) {
    return _runSerializedForGroup(groupId, () async {
      final fetcher = fetchGroupLinesOverrideForTesting;
      final remote = fetcher != null
          ? await fetcher(groupId)
          : await FirestoreService.fetchGroupLines(groupId);
      if (remote.isEmpty) return;

      final preRows = _userList('groups');
      final preIdx = preRows.indexWhere((e) => e['id'] == groupId);
      if (preIdx < 0) return;

      List<int>? groupKey;
      Map<String, String>? fetchedWrappedKeys;
      if (E2EEService.instance.isReady) {
        groupKey = await _resolveGroupKeyForRow(preRows[preIdx]);
        if (groupKey == null) {
          final threadDoc = await _fetchGroupThreadDoc(groupId);
          if (threadDoc != null && threadDoc['wrappedKeys'] is Map) {
            fetchedWrappedKeys = Map<String, String>.from(
              (threadDoc['wrappedKeys'] as Map)
                  .map((k, v) => MapEntry('$k', '$v')),
            );
            preRows[preIdx]['wrappedKeys'] = fetchedWrappedKeys;
            groupKey = await _resolveGroupKeyForRow(preRows[preIdx]);
          }
        }
      }

      final decryptedLines = <({String at, String rawText, String who, String displayText})>[];
      for (final line in remote) {
        final at = '${line['at']}';
        final rawText = '${line['text']}';
        final who = '${line['sender']}';
        var displayText = rawText;
        if (E2EEService.isGroupEncrypted(rawText)) {
          _groupCipherCache[_msgCacheKey(groupId, at, who)] = rawText;
          if (groupKey != null) {
            displayText = await E2EEService.instance.decryptGroupText(
                  groupId: groupId,
                  groupKeyBytes: groupKey,
                  payload: rawText,
                ) ??
                _lockedPlaceholder;
          } else {
            displayText = _lockedPlaceholder;
          }
        }
        decryptedLines.add((
          at: at,
          rawText: rawText,
          who: who,
          displayText: displayText,
        ));
      }

      // Re-read live groups list after awaits before merging messages.
      final rows = _userList('groups');
      final idx = rows.indexWhere((e) => e['id'] == groupId);
      if (idx < 0) return;
      if (fetchedWrappedKeys != null) {
        final curWrapped = rows[idx]['wrappedKeys'] is Map
            ? Map<String, String>.from(
                (rows[idx]['wrappedKeys'] as Map)
                    .map((k, v) => MapEntry('$k', '$v')),
              )
            : <String, String>{};
        curWrapped.addAll(fetchedWrappedKeys);
        rows[idx]['wrappedKeys'] = curWrapped;
      }

      final messages = rows[idx]['messages'] is List
          ? List<Map<String, dynamic>>.from(
              (rows[idx]['messages'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)),
            )
          : <Map<String, dynamic>>[];
      for (final item in decryptedLines) {
        final existingIdx = messages.indexWhere((m) =>
            m['at'] == item.at &&
            m['sender'] == item.who &&
            (m['text'] == item.displayText ||
                m['text'] == item.rawText ||
                m['text'] == _lockedPlaceholder));
        if (existingIdx >= 0) {
          if (messages[existingIdx]['text'] == _lockedPlaceholder &&
              item.displayText != _lockedPlaceholder) {
            messages[existingIdx]['text'] = item.displayText;
          }
        } else {
          messages.add({
            'sender': item.who,
            'text': item.displayText,
            'at': item.at,
          });
        }
      }
      messages.sort((a, b) => '${a['at']}'.compareTo('${b['at']}'));
      rows[idx]['messages'] = messages.length > 200 ? messages.sublist(messages.length - 200) : messages;
      _user['groups'] = rows;
      await _save();
    });
  }

  Future<void> requestStage(String serverId, String channelId, String uid) async {
    final blob = _srv(serverId);
    final asks = blob['asks'] is Map
        ? Map<String, dynamic>.from(blob['asks'] as Map)
        : <String, dynamic>{};
    final list = asks[channelId] is List
        ? List<String>.from((asks[channelId] as List).map((e) => '$e'))
        : <String>[];
    if (!list.contains(uid)) list.add(uid);
    asks[channelId] = list;
    blob['asks'] = asks;
    _servers[serverId] = blob;
    await _save();
  }

  Future<void> grantStage(String serverId, String channelId, String uid, bool grant) async {
    final blob = _srv(serverId);
    final speakers = blob['speakers'] is Map
        ? Map<String, dynamic>.from(blob['speakers'] as Map)
        : <String, dynamic>{};
    final list = speakers[channelId] is List
        ? List<String>.from((speakers[channelId] as List).map((e) => '$e'))
        : <String>[];
    if (grant) {
      if (!list.contains(uid)) list.add(uid);
    } else {
      list.remove(uid);
    }
    speakers[channelId] = list;
    blob['speakers'] = speakers;
    final asks = blob['asks'] is Map
        ? Map<String, dynamic>.from(blob['asks'] as Map)
        : <String, dynamic>{};
    if (asks[channelId] is List) {
      asks[channelId] = (asks[channelId] as List).where((e) => '$e' != uid).toList();
    }
    blob['asks'] = asks;
    _servers[serverId] = blob;
    await _save();
  }

  List<String> stageAsks(String serverId, String channelId) {
    final asks = _srv(serverId)['asks'];
    if (asks is! Map || asks[channelId] is! List) return [];
    return (asks[channelId] as List).map((e) => '$e').toList();
  }

  Future<void> pull(String serverId) async {
    final remote = await FirestoreService.fetchServerDesk(serverId);
    if (remote != null && remote.isNotEmpty) {
      _servers[serverId] = remote;
    }
    final votes = await FirestoreService.fetchPollVotes(serverId);
    if (votes.isNotEmpty) {
      final blob = _srv(serverId);
      final polls = _list(blob, 'polls');
      for (final vote in votes) {
        final messageId = '${vote['messageId']}';
        final uid = '${vote['uid']}';
        final option = int.tryParse('${vote['option']}');
        if (messageId.isEmpty || uid.isEmpty || option == null) continue;
        final idx = polls.indexWhere((p) => p['messageId'] == messageId);
        if (idx < 0) continue;
        final map = polls[idx]['votes'] is Map
            ? Map<String, dynamic>.from(polls[idx]['votes'] as Map)
            : <String, dynamic>{};
        map[uid] = option;
        polls[idx]['votes'] = map;
      }
      blob['polls'] = polls;
      _servers[serverId] = blob;
    }
    await _save();
  }

  Future<void> _push(String serverId, bool asOwner) async {
    if (!asOwner) return;
    try {
      await FirestoreService.saveServerDesk(serverId, _srv(serverId));
    } catch (e) {
      debugPrint('desk push: $e');
    }
  }

  String _code() {
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rand = Random.secure();
    return List.generate(8, (_) => alphabet[rand.nextInt(alphabet.length)]).join();
  }

  String _token() {
    final bytes = List<int>.generate(24, (_) => Random.secure().nextInt(256));
    return base64Url.encode(bytes);
  }
}
