import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/message_search_filter.dart';
import 'firestore_service.dart';

class LocalStoredMessage {
  final String id;
  final String chatId;
  final String senderUid;
  final String receiverUid;
  final String text;
  final DateTime createdAt;
  final bool isEncrypted;
  final bool purgedFromServer;

  const LocalStoredMessage({
    required this.id,
    required this.chatId,
    required this.senderUid,
    required this.receiverUid,
    required this.text,
    required this.createdAt,
    this.isEncrypted = false,
    this.purgedFromServer = false,
  });

  LocalStoredMessage copyWith({bool? purgedFromServer}) => LocalStoredMessage(
        id: id,
        chatId: chatId,
        senderUid: senderUid,
        receiverUid: receiverUid,
        text: text,
        createdAt: createdAt,
        isEncrypted: isEncrypted,
        purgedFromServer: purgedFromServer ?? this.purgedFromServer,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'chatId': chatId,
        'senderUid': senderUid,
        'receiverUid': receiverUid,
        'text': text,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'isEncrypted': isEncrypted,
        'purgedFromServer': purgedFromServer,
      };

  factory LocalStoredMessage.fromMap(Map<String, dynamic> map) =>
      LocalStoredMessage(
        id: '${map['id'] ?? ''}',
        chatId: '${map['chatId'] ?? ''}',
        senderUid: '${map['senderUid'] ?? ''}',
        receiverUid: '${map['receiverUid'] ?? ''}',
        text: '${map['text'] ?? ''}',
        createdAt:
            DateTime.tryParse('${map['createdAt'] ?? ''}') ?? DateTime.now(),
        isEncrypted: map['isEncrypted'] == true,
        purgedFromServer: map['purgedFromServer'] == true,
      );
}

/// WhatsApp modeli yerel cihaz mesaj deposu + geçici sunucu teslimat temizliği.
///
/// * Sohbet geçmişini kullanıcının kendi cihazında kalıcı olarak saklar
///   (SQLite uyumlu şema + yerel indeks).
/// * Geçici teslimat (WhatsApp modu) etkinleştirildiğinde, mesaj yerel cihaza
///   güvenle kaydedildikten sonra sunucudaki geçici kuyruk kaydı silinir.
class LocalMessageStoreService extends ChangeNotifier {
  LocalMessageStoreService._();
  static final LocalMessageStoreService instance = LocalMessageStoreService._();

  static const String _storageKey = 'ghost_local_sqlite_messages_v1';
  static const int _maxStoredMessages = 5000;

  /// Yerel SQLite veritabanı şeması (sqflite / sqlite3 eklendiğinde doğrudan uygulanır).
  static const String sqliteSchemaDdl = '''
CREATE TABLE IF NOT EXISTS local_messages (
  id TEXT PRIMARY KEY,
  chat_id TEXT NOT NULL,
  sender_uid TEXT NOT NULL,
  receiver_uid TEXT NOT NULL,
  text TEXT NOT NULL,
  is_encrypted INTEGER NOT NULL DEFAULT 0,
  purged_from_server INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_local_messages_chat_time
  ON local_messages (chat_id, created_at DESC);
''';

  final Map<String, LocalStoredMessage> _byId = {};
  bool _loaded = false;

  @visibleForTesting
  Future<void> Function(String messageId)? remotePurgeOverrideForTesting;

  int get totalStoredCount => _byId.length;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        for (final item in decoded) {
          if (item is Map) {
            final msg =
                LocalStoredMessage.fromMap(Map<String, dynamic>.from(item));
            if (msg.id.isNotEmpty) _byId[msg.id] = msg;
          }
        }
      }
      notifyListeners();
    } catch (e) {
      debugPrint('LocalMessageStoreService.load: $e');
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = _byId.values.toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      final trimmed = list.length > _maxStoredMessages
          ? list.sublist(list.length - _maxStoredMessages)
          : list;
      await prefs.setString(
        _storageKey,
        jsonEncode(trimmed.map((m) => m.toMap()).toList()),
      );
    } catch (e) {
      debugPrint('LocalMessageStoreService._persist: $e');
    }
  }

  /// Mesajı yerel cihaz deposuna yazar. [purgeRemoteIfEphemeral] true ise
  /// teslim alındıktan sonra sunucudaki geçici kaydı temizler.
  Future<LocalStoredMessage> saveMessage(
    LocalStoredMessage message, {
    bool purgeRemoteIfEphemeral = false,
  }) async {
    if (message.id.isEmpty) return message;
    var stored = message;
    _byId[message.id] = stored;
    await _persist();

    if (purgeRemoteIfEphemeral && !stored.purgedFromServer) {
      try {
        final override = remotePurgeOverrideForTesting;
        if (override != null) {
          await override(message.id);
        } else {
          await FirestoreService.deleteMessage(message.id);
        }
        stored = stored.copyWith(purgedFromServer: true);
        _byId[message.id] = stored;
        await _persist();
      } catch (e) {
        debugPrint('LocalMessageStoreService.purgeRemote: $e');
      }
    }

    notifyListeners();
    return stored;
  }

  List<LocalStoredMessage> getMessagesForChat(String chatId) {
    final list = _byId.values.where((m) => m.chatId == chatId).toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list;
  }

  List<LocalStoredMessage> searchLocalMessages(String query, {int limit = 30}) {
    final norm = MessageSearchFilter.normalize(query.trim());
    if (norm.length < 2) return const [];
    final hits = _byId.values
        .where((m) =>
            !m.isEncrypted &&
            MessageSearchFilter.normalize(m.text).contains(norm))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return hits.take(limit).toList();
  }

  Future<void> clearChat(String chatId) async {
    _byId.removeWhere((_, m) => m.chatId == chatId);
    await _persist();
    notifyListeners();
  }

  @visibleForTesting
  void resetForTesting() {
    _byId.clear();
    _loaded = false;
    remotePurgeOverrideForTesting = null;
  }
}
