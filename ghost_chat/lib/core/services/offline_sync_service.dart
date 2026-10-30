import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_data_service.dart';
import 'firestore_service.dart';

/// Çevrimdışı Mod (Offline Support), Bekleyen Mesaj Kuyruğu (Pending Sync)
/// ve Mesaj Taslakları (Drafts) Yönetim Servisi.
class OfflineSyncService extends ChangeNotifier {
  OfflineSyncService._();
  static final OfflineSyncService instance = OfflineSyncService._();

  static const String _draftsPrefix = 'ghost_chat_draft_';
  static const String _pendingMessagesKey = 'ghost_chat_pending_messages';

  final Map<String, String> _draftsCache = {};
  final List<GhostChatMessage> _pendingQueue = [];
  bool _isOnline = true;
  Timer? _connectivityTimer;

  bool get isOnline => _isOnline;
  int get pendingCount => _pendingQueue.length;

  Future<void> init() async {
    await _loadPendingQueue();
    // Periyodik bağlantı ve bekleyen mesaj senkronizasyon kontrolü (5 saniyede bir)
    _connectivityTimer = Timer.periodic(const Duration(seconds: 5), (_) => checkAndSync());
  }

  @override
  void dispose() {
    _connectivityTimer?.cancel();
    super.dispose();
  }

  // ==========================================
  // 1. MESAJ TASLAKLARI (DRAFTS) YÖNETİMİ
  // ==========================================

  /// Belirli bir sohbet/kanal için taslak mesaj kaydeder
  Future<void> saveDraft(String chatId, String text) async {
    if (chatId.isEmpty) return;
    if (text.trim().isEmpty) {
      await clearDraft(chatId);
      return;
    }
    _draftsCache[chatId] = text;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_draftsPrefix$chatId', text);
    } catch (_) {}
  }

  /// Sohbet/kanal için kaydedilmiş taslak mesajı getirir
  String getDraft(String chatId) {
    if (_draftsCache.containsKey(chatId)) {
      return _draftsCache[chatId] ?? '';
    }
    // Asenkron önbelleğe yükle
    _loadDraftFromStorage(chatId);
    return '';
  }

  Future<void> _loadDraftFromStorage(String chatId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final val = prefs.getString('$_draftsPrefix$chatId');
      if (val != null && val.isNotEmpty) {
        _draftsCache[chatId] = val;
        notifyListeners();
      }
    } catch (_) {}
  }

  /// Taslağı temizler (mesaj gönderildiğinde)
  Future<void> clearDraft(String chatId) async {
    _draftsCache.remove(chatId);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('$_draftsPrefix$chatId');
    } catch (_) {}
  }

  // ==========================================
  // 2. ÇEVRİMDISI MESAJ KUYRUĞU (OFFLINE QUEUE)
  // ==========================================

  /// İnternet yokken gönderilmeye çalışılan mesajı yerel kuyruğa ekler
  Future<void> enqueueOfflineMessage(GhostChatMessage message) async {
    _pendingQueue.add(message);
    notifyListeners();
    await _persistPendingQueue();
    debugPrint('📦 Mesaj çevrimdışı kuyruğuna eklendi (Toplam: ${_pendingQueue.length})');
  }

  Future<void> _persistPendingQueue() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = _pendingQueue.map((m) => m.toJson()).toList();
      await prefs.setString(_pendingMessagesKey, jsonEncode(list));
    } catch (e) {
      debugPrint('Kuyruk kaydetme hatası: $e');
    }
  }

  Future<void> _loadPendingQueue() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_pendingMessagesKey);
      if (raw != null && raw.isNotEmpty) {
        final List<dynamic> list = jsonDecode(raw);
        _pendingQueue.clear();
        for (final item in list) {
          _pendingQueue.add(GhostChatMessage.fromJson(Map<String, dynamic>.from(item)));
        }
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Kuyruk yükleme hatası: $e');
    }
  }

  /// Bağlantı geldiğinde bekleyen tüm mesajları arka planda otomatik senkronize eder
  Future<void> checkAndSync() async {
    if (_pendingQueue.isEmpty) return;

    try {
      final List<GhostChatMessage> successfullySent = [];
      for (final msg in List<GhostChatMessage>.from(_pendingQueue)) {
        try {
          FirestoreService.sendMessage(
            id: msg.id,
            receiverUid: msg.receiverUid,
            messageText: msg.text,
            mediaUrl: msg.imageUrl,
            senderUid: msg.senderUid,
            senderUsername: 'Ben',
          );
          successfullySent.add(msg);
        } catch (_) {
          // Hala çevrimdışı, sonraki periyotta tekrar dene
          break;
        }
      }

      if (successfullySent.isNotEmpty) {
        _pendingQueue.removeWhere((m) => successfullySent.contains(m));
        await _persistPendingQueue();
        _isOnline = true;
        notifyListeners();
        debugPrint('✅ ${successfullySent.length} bekleyen çevrimdışı mesaj senkronize edildi.');
      }
    } catch (e) {
      debugPrint('Senkronizasyon hatası: $e');
    }
  }
}
