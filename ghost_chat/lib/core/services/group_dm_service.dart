import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud_sync_helper.dart';

class GroupDmMessage {
  final String id;
  final String senderUid;
  final String senderName;
  final String text;
  final DateTime timestamp;

  const GroupDmMessage({
    required this.id,
    required this.senderUid,
    required this.senderName,
    required this.text,
    required this.timestamp,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'senderUid': senderUid,
        'senderName': senderName,
        'text': text,
        'timestamp': timestamp.toIso8601String(),
      };

  factory GroupDmMessage.fromMap(Map<String, dynamic> map) => GroupDmMessage(
        id: '${map['id'] ?? ''}',
        senderUid: '${map['senderUid'] ?? ''}',
        senderName: '${map['senderName'] ?? ''}',
        text: '${map['text'] ?? ''}',
        timestamp: DateTime.tryParse('${map['timestamp'] ?? ''}') ??
            DateTime.now(),
      );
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
  GroupDmService._();
  static final GroupDmService instance = GroupDmService._();

  static const int maxMembers = 10;
  static const _prefsKey = 'ghost_group_dms_v1';

  final List<GroupDm> _groups = [];
  List<GroupDm> get groups => List.unmodifiable(_groups);

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw) as List;
        _groups
          ..clear()
          ..addAll(list.map(
              (e) => GroupDm.fromMap(Map<String, dynamic>.from(e as Map))));
        notifyListeners();
      }
    } catch (_) {}
    await syncFromCloud();
  }

  /// Kullanıcının üyesi olduğu Grup DM'leri Firestore'dan çeker ve birleştirir.
  Future<void> syncFromCloud() async {
    final uid = CloudSyncHelper.currentUid;
    if (uid == null) return;
    final docs = await CloudSyncHelper.queryCollection(
      'group_dms',
      arrayContainsField: 'memberUids',
      arrayContainsValue: uid,
    );
    if (docs.isEmpty) return;
    for (final map in docs) {
      final remote = GroupDm.fromMap(map);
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
    _groups.insert(0, group);
    notifyListeners();
    await _persist();
    await CloudSyncHelper.setDoc('group_dms/${group.id}', group.toMap());
    return group;
  }

  Future<bool> sendMessage({
    required String groupId,
    required String senderUid,
    required String senderName,
    required String text,
  }) async {
    final clean = text.trim();
    if (clean.isEmpty) return false;
    final idx = _groups.indexWhere((g) => g.id == groupId);
    if (idx < 0) return false;
    _groups[idx].messages.add(GroupDmMessage(
          id: '${DateTime.now().microsecondsSinceEpoch}',
          senderUid: senderUid,
          senderName: senderName,
          text: clean,
          timestamp: DateTime.now(),
        ));
    notifyListeners();
    await _persist();
    await CloudSyncHelper.setDoc(
      'group_dms/${_groups[idx].id}',
      _groups[idx].toMap(),
    );
    return true;
  }

  Future<void> deleteGroup(String groupId) async {
    _groups.removeWhere((g) => g.id == groupId);
    notifyListeners();
    await _persist();
    await CloudSyncHelper.deleteDoc('group_dms/$groupId');
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode(_groups.map((g) => g.toMap()).toList()),
      );
    } catch (_) {}
  }
}
