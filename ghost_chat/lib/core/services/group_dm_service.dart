import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../security/e2ee_service.dart';
import '../security/explicit_content_guard.dart';
import 'cloud_sync_helper.dart';

class GroupDmMessage {
  final String id;
  final String senderUid;
  final String senderName;
  final String text;
  final DateTime timestamp;
  final Map<String, String> votes;
  final bool pinned;

  const GroupDmMessage({
    required this.id,
    required this.senderUid,
    required this.senderName,
    required this.text,
    required this.timestamp,
    this.votes = const {},
    this.pinned = false,
  });

  GroupDmMessage copyWith({
    Map<String, String>? votes,
    bool? pinned,
  }) {
    return GroupDmMessage(
      id: id,
      senderUid: senderUid,
      senderName: senderName,
      text: text,
      timestamp: timestamp,
      votes: votes ?? this.votes,
      pinned: pinned ?? this.pinned,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'senderUid': senderUid,
        'senderName': senderName,
        'text': text,
        'timestamp': timestamp.toIso8601String(),
        if (votes.isNotEmpty) 'votes': votes,
        if (pinned) 'pinned': true,
      };

  factory GroupDmMessage.fromMap(Map<String, dynamic> map) {
    final rawVotes = map['votes'];
    final votes = <String, String>{};
    if (rawVotes is Map) {
      rawVotes.forEach((key, value) => votes['$key'] = '$value');
    }
    return GroupDmMessage(
      id: '${map['id'] ?? ''}',
      senderUid: '${map['senderUid'] ?? ''}',
      senderName: '${map['senderName'] ?? ''}',
      text: '${map['text'] ?? ''}',
      timestamp:
          DateTime.tryParse('${map['timestamp'] ?? ''}') ?? DateTime.now(),
      votes: votes,
      pinned: map['pinned'] == true,
    );
  }
}

class GroupDm {
  final String id;
  final String name;
  final List<String> memberUids;
  final List<GroupDmMessage> messages;
  final DateTime createdAt;

  GroupDm({
    required this.id,
    required this.name,
    required this.memberUids,
    List<GroupDmMessage>? messages,
    DateTime? createdAt,
  })  : messages = messages ?? [],
        createdAt = createdAt ?? DateTime.now();

  /// Grup sesli/görüntülü araması için benzersiz WebRTC oda kimliği.
  String get voiceChannelId => 'gdm_$id';

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'memberUids': memberUids,
        'createdAt': createdAt.toIso8601String(),
        'messages': messages.map((m) => m.toMap()).toList(),
      };

  factory GroupDm.fromMap(Map<String, dynamic> map) => GroupDm(
        id: '${map['id'] ?? ''}',
        name: '${map['name'] ?? 'Grup Sohbeti'}',
        memberUids: List<String>.from(map['memberUids'] as List? ?? const []),
        createdAt: DateTime.tryParse('${map['createdAt'] ?? ''}') ??
            DateTime.now(),
        messages: (map['messages'] as List? ?? const [])
            .map((e) =>
                GroupDmMessage.fromMap(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}

/// Sunucu kurmadan 2–10 kişilik özel Grup DM ve Grup Araması yöneticisi.
class GroupDmService extends ChangeNotifier {
  GroupDmService._() {
    E2EEService.instance.addListener(_onE2eeChanged);
  }
  static final GroupDmService instance = GroupDmService._();

  static const int maxMembers = 10;
  static const _prefsKey = 'ghost_group_dms_v1';
  static const String lockedPlaceholder = '🔒 Şifreli mesaj';

  final List<GroupDm> _groups = [];
  List<GroupDm> get groups => List.unmodifiable(_groups);

  final Map<String, List<int>> _groupKeys = {};
  final Map<String, Map<String, String>> _wrappedKeys = {};
  final Map<String, String> _rawCipherByMsg = {};
  final Map<String, Future<List<int>?>> _pendingGroupKeyFutures = {};
  final Map<String, Future<void>> _groupSendQueues = {};
  Future<void> _persistQueue = Future<void>.value();
  bool _redecrypting = false;
  int _lastMsgMicros = 0;

  String _nextMsgId() {
    var now = DateTime.now().microsecondsSinceEpoch;
    if (now <= _lastMsgMicros) {
      now = _lastMsgMicros + 1;
    }
    _lastMsgMicros = now;
    return '$now';
  }

  Future<T> _runSerializedForGroup<T>(
    String groupId,
    Future<T> Function() action,
  ) {
    final prev = _groupSendQueues[groupId] ?? Future<void>.value();
    final completer = Completer<void>();
    late final Future<T> task;
    task = prev.catchError((_) {}).then((_) => action()).whenComplete(() {
      if (identical(_groupSendQueues[groupId], completer.future)) {
        _groupSendQueues.remove(groupId);
      }
      if (!completer.isCompleted) {
        completer.complete();
      }
    });
    _groupSendQueues[groupId] = completer.future;
    return task;
  }

  @visibleForTesting
  Future<void> Function(String path, Map<String, dynamic> data)?
      setDocOverrideForTesting;

  @visibleForTesting
  Future<List<Map<String, dynamic>>> Function(
    String collection, {
    String? arrayContainsField,
    Object? arrayContainsValue,
  })? queryCollectionOverrideForTesting;

  @visibleForTesting
  String? currentUidOverrideForTesting;

  @visibleForTesting
  void resetForTesting() {
    _groups.clear();
    _groupKeys.clear();
    _wrappedKeys.clear();
    _rawCipherByMsg.clear();
    _pendingGroupKeyFutures.clear();
    _groupSendQueues.clear();
    _persistQueue = Future<void>.value();
    _lastMsgMicros = 0;
    setDocOverrideForTesting = null;
    queryCollectionOverrideForTesting = null;
    currentUidOverrideForTesting = null;
    notifyListeners();
  }

  void _onE2eeChanged() {
    if (!E2EEService.instance.isReady || _rawCipherByMsg.isEmpty || _redecrypting) {
      return;
    }
    unawaited(_redecryptPending());
  }

  Future<void> _redecryptPending() async {
    _redecrypting = true;
    try {
      var changed = false;
      for (var i = 0; i < _groups.length; i++) {
        final g = _groups[i];
        final key = await _resolveGroupKey(g.id);
        if (key == null) continue;
        final updated = <GroupDmMessage>[];
        var groupChanged = false;
        for (final m in g.messages) {
          final rawCipher = _rawCipherByMsg['${g.id}|${m.id}'];
          if (m.text == lockedPlaceholder &&
              rawCipher != null &&
              E2EEService.isGroupEncrypted(rawCipher)) {
            final clear = await E2EEService.instance.decryptGroupText(
              groupId: g.id,
              groupKeyBytes: key,
              payload: rawCipher,
            );
            if (clear != null) {
              updated.add(GroupDmMessage(
                id: m.id,
                senderUid: m.senderUid,
                senderName: m.senderName,
                text: clear,
                timestamp: m.timestamp,
              ));
              groupChanged = true;
              continue;
            }
          }
          updated.add(m);
        }
        if (groupChanged) {
          _groups[i] = GroupDm(
            id: g.id,
            name: g.name,
            memberUids: g.memberUids,
            messages: updated,
            createdAt: g.createdAt,
          );
          changed = true;
        }
      }
      if (changed) notifyListeners();
    } finally {
      _redecrypting = false;
    }
  }

  Future<List<int>?> _resolveGroupKey(String groupId) async {
    final cached = _groupKeys[groupId];
    if (cached != null) return cached;
    if (!E2EEService.instance.isReady) return null;
    final wrapped = _wrappedKeys[groupId];
    if (wrapped == null || wrapped.isEmpty) return null;
    final key = await E2EEService.instance.unwrapGroupKey(
      groupId: groupId,
      wrappedKeys: wrapped,
    );
    if (key != null) {
      _groupKeys[groupId] = key;
    }
    return key;
  }

  Future<List<int>?> _ensureGroupKey(GroupDm group) {
    final cached = _groupKeys[group.id];
    if (cached != null) return Future<List<int>?>.value(cached);
    final inFlight = _pendingGroupKeyFutures[group.id];
    if (inFlight != null) return inFlight;

    final future = () async {
      try {
        final existing = await _resolveGroupKey(group.id);
        if (existing != null) return existing;
        if (!E2EEService.instance.isReady) return null;
        final key = E2EEService.instance.generateGroupKey();
        final wrapped = await E2EEService.instance.wrapGroupKeyForMembers(
          groupId: group.id,
          groupKeyBytes: key,
          memberUids: group.memberUids,
        );
        _groupKeys[group.id] = key;
        if (wrapped.isNotEmpty) {
          _wrappedKeys[group.id] = {
            ...?_wrappedKeys[group.id],
            ...wrapped,
          };
        }
        return key;
      } finally {
        _pendingGroupKeyFutures.remove(group.id);
      }
    }();
    _pendingGroupKeyFutures[group.id] = future;
    return future;
  }

  Future<GroupDm> _hydrateGroupFromMap(Map<String, dynamic> map) async {
    final raw = GroupDm.fromMap(map);
    final rawWrapped = map['wrappedKeys'];
    if (rawWrapped is Map && raw.id.isNotEmpty) {
      final merged = <String, String>{...?_wrappedKeys[raw.id]};
      for (final entry in rawWrapped.entries) {
        if (entry.value != null) {
          merged['${entry.key}'] = '${entry.value}';
        }
      }
      if (merged.isNotEmpty) {
        _wrappedKeys[raw.id] = merged;
      }
    }

    final key = await _resolveGroupKey(raw.id);
    final decryptedMsgs = <GroupDmMessage>[];
    for (final m in raw.messages) {
      if (E2EEService.isGroupEncrypted(m.text)) {
        _rawCipherByMsg['${raw.id}|${m.id}'] = m.text;
        String display = lockedPlaceholder;
        if (key != null) {
          final clear = await E2EEService.instance.decryptGroupText(
            groupId: raw.id,
            groupKeyBytes: key,
            payload: m.text,
          );
          if (clear != null) display = clear;
        }
        decryptedMsgs.add(GroupDmMessage(
          id: m.id,
          senderUid: m.senderUid,
          senderName: m.senderName,
          text: display,
          timestamp: m.timestamp,
        ));
      } else {
        decryptedMsgs.add(m);
      }
    }

    return GroupDm(
      id: raw.id,
      name: raw.name,
      memberUids: raw.memberUids,
      messages: decryptedMsgs,
      createdAt: raw.createdAt,
    );
  }

  Future<Map<String, dynamic>> _toPersistedGroupMap(GroupDm group) async {
    final persistedMsgs = <Map<String, dynamic>>[];
    final key = _groupKeys[group.id];
    for (final m in group.messages) {
      final cacheKey = '${group.id}|${m.id}';
      var wireText = _rawCipherByMsg[cacheKey];
      if (wireText == null &&
          E2EEService.instance.isReady &&
          key != null &&
          m.text.isNotEmpty &&
          m.text != lockedPlaceholder &&
          !E2EEService.isGroupEncrypted(m.text)) {
        wireText = await E2EEService.instance.encryptGroupText(
          groupId: group.id,
          groupKeyBytes: key,
          plaintext: m.text,
        );
        _rawCipherByMsg[cacheKey] = wireText;
      }
      final msgMap = m.toMap();
      if (wireText != null) {
        msgMap['text'] = wireText;
      }
      persistedMsgs.add(msgMap);
    }

    final map = group.toMap();
    map['messages'] = persistedMsgs;
    final wrapped = _wrappedKeys[group.id];
    if (wrapped != null && wrapped.isNotEmpty) {
      map['wrappedKeys'] = Map<String, String>.from(wrapped);
    }
    return map;
  }

  Future<void> _writeCloudDoc(String groupId, Map<String, dynamic> data) async {
    final path = 'group_dms/$groupId';
    final override = setDocOverrideForTesting;
    if (override != null) {
      await override(path, data);
      return;
    }
    await CloudSyncHelper.setDoc(path, data);
  }

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw) as List;
        final hydrated = <GroupDm>[];
        for (final e in list) {
          if (e is Map) {
            hydrated.add(
              await _hydrateGroupFromMap(Map<String, dynamic>.from(e)),
            );
          }
        }
        _groups
          ..clear()
          ..addAll(hydrated);
        notifyListeners();
      }
    } catch (_) {}
    await syncFromCloud();
  }

  /// Kullanıcının üyesi olduğu Grup DM'leri Firestore'dan çeker ve birleştirir.
  Future<void> syncFromCloud() async {
    final uid = currentUidOverrideForTesting ?? CloudSyncHelper.currentUid;
    if (uid == null) return;
    final queryOverride = queryCollectionOverrideForTesting;
    final docs = queryOverride != null
        ? await queryOverride(
            'group_dms',
            arrayContainsField: 'memberUids',
            arrayContainsValue: uid,
          )
        : await CloudSyncHelper.queryCollection(
            'group_dms',
            arrayContainsField: 'memberUids',
            arrayContainsValue: uid,
          );
    if (docs.isEmpty) return;
    for (final map in docs) {
      final remote = await _hydrateGroupFromMap(map);
      if (remote.id.isEmpty) continue;
      final idx = _groups.indexWhere((g) => g.id == remote.id);
      if (idx >= 0) {
        if (remote.messages.length >= _groups[idx].messages.length) {
          _groups[idx] = remote;
        }
      } else {
        _groups.add(remote);
      }
    }
    notifyListeners();
    await _persist();
  }

  Future<GroupDm> createGroup({
    required String name,
    required List<String> memberUids,
  }) async {
    final unique = memberUids.toSet().take(maxMembers).toList();
    final id =
        '${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9999)}';
    final group = GroupDm(
      id: id,
      name: name.trim().isEmpty ? 'Grup Sohbeti' : name.trim(),
      memberUids: unique,
    );
    if (E2EEService.instance.isReady) {
      await _ensureGroupKey(group);
    }
    _groups.insert(0, group);
    notifyListeners();
    await _persist();
    await _writeCloudDoc(group.id, await _toPersistedGroupMap(group));
    return group;
  }

  Future<bool> sendMessage({
    required String groupId,
    required String senderUid,
    required String senderName,
    required String text,
  }) {
    final clean = text.trim();
    if (clean.isEmpty) return Future<bool>.value(false);
    if (ExplicitContentGuard.textIsExplicit(clean)) {
      return Future<bool>.value(false);
    }
    return _runSerializedForGroup(groupId, () async {
      final idx = _groups.indexWhere((g) => g.id == groupId);
      if (idx < 0) return false;
      final msg = GroupDmMessage(
        id: _nextMsgId(),
        senderUid: senderUid,
        senderName: senderName,
        text: clean,
        timestamp: DateTime.now(),
      );
      if (E2EEService.instance.isReady) {
        final key = await _ensureGroupKey(_groups[idx]);
        if (key != null) {
          final cipher = await E2EEService.instance.encryptGroupText(
            groupId: groupId,
            groupKeyBytes: key,
            plaintext: clean,
          );
          _rawCipherByMsg['$groupId|${msg.id}'] = cipher;
        }
      }
      final liveIdx = _groups.indexWhere((g) => g.id == groupId);
      if (liveIdx < 0) return false;
      _groups[liveIdx].messages.add(msg);
      notifyListeners();
      await _persist();
      final cloudIdx = _groups.indexWhere((g) => g.id == groupId);
      if (cloudIdx >= 0) {
        await _writeCloudDoc(
          _groups[cloudIdx].id,
          await _toPersistedGroupMap(_groups[cloudIdx]),
        );
      }
      return true;
    });
  }

  Future<void> deleteGroup(String groupId) async {
    _groups.removeWhere((g) => g.id == groupId);
    _groupKeys.remove(groupId);
    _wrappedKeys.remove(groupId);
    _pendingGroupKeyFutures.remove(groupId);
    _rawCipherByMsg.removeWhere((k, _) => k.startsWith('$groupId|'));
    notifyListeners();
    await _persist();
    await CloudSyncHelper.deleteDoc('group_dms/$groupId');
  }

  Future<bool> vote({
    required String groupId,
    required String messageId,
    required String uid,
    required int option,
  }) {
    return _runSerializedForGroup(groupId, () async {
      final idx = _groups.indexWhere((g) => g.id == groupId);
      if (idx < 0 || uid.isEmpty) return false;
      final messages = _groups[idx].messages;
      final messageIndex = messages.indexWhere((m) => m.id == messageId);
      if (messageIndex < 0) return false;
      final current = messages[messageIndex];
      final next = Map<String, String>.from(current.votes);
      final token = '§$option';
      if (next[uid] == token) {
        next.remove(uid);
      } else {
        next[uid] = token;
      }
      messages[messageIndex] = current.copyWith(votes: next);
      notifyListeners();
      await _persist();
      await _writeCloudDoc(groupId, await _toPersistedGroupMap(_groups[idx]));
      return true;
    });
  }

  Future<bool> togglePin(String groupId, String messageId) {
    return _runSerializedForGroup(groupId, () async {
      final idx = _groups.indexWhere((g) => g.id == groupId);
      if (idx < 0) return false;
      final messages = _groups[idx].messages;
      final messageIndex = messages.indexWhere((m) => m.id == messageId);
      if (messageIndex < 0) return false;
      final current = messages[messageIndex];
      messages[messageIndex] = current.copyWith(pinned: !current.pinned);
      notifyListeners();
      await _persist();
      await _writeCloudDoc(groupId, await _toPersistedGroupMap(_groups[idx]));
      return true;
    });
  }

  Future<void> _persist() {
    final next = _persistQueue.catchError((_) {}).then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final snapshot = List<GroupDm>.from(_groups);
        final serialized = <Map<String, dynamic>>[];
        for (final g in snapshot) {
          serialized.add(await _toPersistedGroupMap(g));
        }
        await prefs.setString(_prefsKey, jsonEncode(serialized));
      } catch (_) {}
    });
    _persistQueue = next;
    return next;
  }
}
