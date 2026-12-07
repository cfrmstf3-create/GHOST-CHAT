import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud_sync_helper.dart';

class ServerFolder {
  final String id;
  final String name;
  final int colorValue;
  final List<String> serverIds;
  bool collapsed;

  ServerFolder({
    required this.id,
    required this.name,
    required this.colorValue,
    List<String>? serverIds,
    this.collapsed = false,
  }) : serverIds = serverIds ?? [];

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'colorValue': colorValue,
        'serverIds': serverIds,
        'collapsed': collapsed,
      };

  factory ServerFolder.fromMap(Map<String, dynamic> map) => ServerFolder(
        id: '${map['id'] ?? ''}',
        name: '${map['name'] ?? 'Klasör'}',
        colorValue: (map['colorValue'] as num?)?.toInt() ?? 0xFF7C3AED,
        serverIds: List<String>.from(map['serverIds'] as List? ?? const []),
        collapsed: map['collapsed'] == true,
      );
}

/// Sol sunucu çubuğundaki sunucuları renkli klasörler altında gruplar.
class ServerFolderService extends ChangeNotifier {
  ServerFolderService._();
  static final ServerFolderService instance = ServerFolderService._();

  static const _prefsKey = 'ghost_server_folders_v1';

  final List<ServerFolder> _folders = [];
  List<ServerFolder> get folders => List.unmodifiable(_folders);

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw) as List;
        _folders
          ..clear()
          ..addAll(list.map((e) =>
              ServerFolder.fromMap(Map<String, dynamic>.from(e as Map))));
        notifyListeners();
      }
    } catch (_) {}
    await syncFromCloud();
  }

  Future<void> syncFromCloud() async {
    final uid = CloudSyncHelper.currentUid;
    if (uid == null) return;
    final data = await CloudSyncHelper.getDoc('users/$uid/private/server_folders');
    final list = data?['folders'] as List?;
    if (list == null || list.isEmpty) return;
    _folders
      ..clear()
      ..addAll(
          list.map((e) => ServerFolder.fromMap(Map<String, dynamic>.from(e as Map))));
    notifyListeners();
    await _persist(pushCloud: false);
  }

  Future<ServerFolder> createFolder({
    required String name,
    int colorValue = 0xFF7C3AED,
    List<String> serverIds = const [],
  }) async {
    final folder = ServerFolder(
      id: 'fld_${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim().isEmpty ? 'Klasör' : name.trim(),
      colorValue: colorValue,
      serverIds: List<String>.from(serverIds),
    );
    _folders.add(folder);
    notifyListeners();
    await _persist();
    return folder;
  }

  Future<void> toggleCollapsed(String folderId) async {
    final f = _folders.where((e) => e.id == folderId).firstOrNull;
    if (f == null) return;
    f.collapsed = !f.collapsed;
    notifyListeners();
    await _persist();
  }

  Future<void> toggleServerInFolder(String folderId, String serverId) async {
    final f = _folders.where((e) => e.id == folderId).firstOrNull;
    if (f == null) return;
    if (f.serverIds.contains(serverId)) {
      f.serverIds.remove(serverId);
    } else {
      f.serverIds.add(serverId);
    }
    notifyListeners();
    await _persist();
  }

  Future<void> deleteFolder(String folderId) async {
    _folders.removeWhere((e) => e.id == folderId);
    notifyListeners();
    await _persist();
  }

  Future<void> _persist({bool pushCloud = true}) async {
    final serialized = _folders.map((f) => f.toMap()).toList();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(serialized));
    } catch (_) {}
    if (pushCloud) {
      final uid = CloudSyncHelper.currentUid;
      if (uid != null) {
        await CloudSyncHelper.setDoc(
          'users/$uid/private/server_folders',
          {'folders': serialized},
        );
      }
    }
  }
}
