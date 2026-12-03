import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../security/auth_token_manager.dart';
import '../security/pinned_http_client.dart';
import 'app_data_service.dart';
import 'firestore_service.dart';
import 'local_message_store.dart';
import 'mssql_api_service.dart';

enum KvkkRequestType {
  access,
  rectification,
  erasure,
  objection,
  withdrawConsent,
}

class KvkkConsentRecord {
  final String key;
  final bool granted;
  final String version;
  final DateTime updatedAt;

  const KvkkConsentRecord({
    required this.key,
    required this.granted,
    required this.version,
    required this.updatedAt,
  });

  Map<String, dynamic> toMap() => {
        'key': key,
        'granted': granted,
        'version': version,
        'updatedAt': updatedAt.toUtc().toIso8601String(),
      };

  factory KvkkConsentRecord.fromMap(Map<String, dynamic> map) =>
      KvkkConsentRecord(
        key: '${map['key'] ?? ''}',
        granted: map['granted'] == true,
        version: '${map['version'] ?? KvkkService.disclosureVersion}',
        updatedAt:
            DateTime.tryParse('${map['updatedAt'] ?? ''}') ?? DateTime.now(),
      );
}

class KvkkDataRequest {
  final String id;
  final KvkkRequestType type;
  final String details;
  final DateTime createdAt;
  final String status;

  const KvkkDataRequest({
    required this.id,
    required this.type,
    required this.details,
    required this.createdAt,
    this.status = 'received',
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'type': type.name,
        'details': details,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'status': status,
      };
}

/// 6698 Sayılı KVKK Uyumluluk Servisi.
///
/// * Aydınlatma Metni ve veri envanteri
/// * Varsayılan olarak işaretsiz, ayrı açık rıza yönetimi (pazarlama, analitik,
///   yurt dışı aktarım)
/// * Tek tıkla açık rıza geri alma ve zaman damgalı onay geçmişi
/// * KVKK Madde 11 başvuru/talep kanalı, veri dışa aktarma (JSON) ve hesap/veri
///   silme orkestrasyonu
class KvkkService extends ChangeNotifier {
  KvkkService._();
  static final KvkkService instance = KvkkService._();

  static const String disclosureVersion = '2026.1';
  static const String dataControllerName = 'GHOSTECH (Ghost Chat)';
  static const String dataControllerEmail = 'kvkk@ghostchat.im';
  static const String _prefsKey = 'ghost_kvkk_consents_v1';
  static const String _requestsKey = 'ghost_kvkk_requests_v1';

  // Varsayılan olarak tüm isteğe bağlı açık rızalar İŞARETSİZ (false) başlar.
  bool _disclosureAcknowledged = false;
  bool _marketingConsent = false;
  bool _analyticsConsent = false;
  bool _crossBorderConsent = false;
  bool _loaded = false;

  final List<KvkkConsentRecord> _history = [];
  final List<KvkkDataRequest> _requests = [];

  @visibleForTesting
  http.Client? httpClientForTest;

  bool get disclosureAcknowledged => _disclosureAcknowledged;
  bool get marketingConsent => _marketingConsent;
  bool get analyticsConsent => _analyticsConsent;
  bool get crossBorderConsent => _crossBorderConsent;
  List<KvkkConsentRecord> get history => List.unmodifiable(_history);
  List<KvkkDataRequest> get requests => List.unmodifiable(_requests);

  /// 6698 sayılı KVKK Madde 10 kapsamında uygulama içi Aydınlatma Metni.
  static const String disclosureText = '''
6698 SAYILI KİŞİSEL VERİLERİN KORUNMASI KANUNU (KVKK) AYDINLATMA METNİ
Sürüm: 2026.1 · Veri Sorumlusu: GHOSTECH (Ghost Chat)

1. İŞLENEN KİŞİSEL VERİLER VE VERİ MİNİMİZASYONU
Uygulamanın çalışması için yalnızca zorunlu veriler işlenir:
• Kimlik & Hesap: Kullanıcı adı, e-posta adresi, benzersiz hesap kimliği (UID), isteğe bağlı profil fotoğrafı ve biyografi.
• İletişim & Güvenlik: Uçtan uca şifreli (E2EE) mesaj içerikleri (sunucu düz metni okuyamaz), cihaz oturum kimlikleri, 2FA/TOTP güvenlik verileri.
• Cihaz İzinleri (Özellik Bazlı): Mikrofon, kamera ve bildirim izinleri uygulama ilk açıldığında değil, yalnızca ilgili arama/medya özelliğini başlattığınızda gerekçesi açıklanarak talep edilir.

2. İŞLEME AMAÇLARI VE HUKUKİ SEBEPLER (KVKK m.5)
• Sözleşmenin kurulması ve ifası (m.5/2-c): Hesap oluşturma, mesajlaşma, sesli/görüntülü arama ve sunucu hizmetlerinin sunulması.
• Hukuki yükümlülük ve meşru menfaat (m.5/2-ç, f): Spam/dolandırıcılık engelleme, bilgi güvenliği ve aktif oturum koruması.
• Açık Rıza (m.5/1): Ürün duyuru/pazarlama bildirimleri, hata/performans analitiği ve yurt dışı bulut aktarımı yalnızca ayrı, özgür iradeli ve varsayılan olarak işaretsiz onayınızla işlenir; rızanızı Ayarlar > Gizlilik ve Güvenlik > KVKK Merkezi'nden dilediğiniz an geri çekebilirsiniz.

3. ÜÇÜNCÜ PARTİ SDK'LAR VE YURT DIŞI AKTARIM (KVKK m.9)
• Kimlik doğrulama, anlık mesajlaşma ve push bildirimleri için Google Firebase (Auth, Firestore, FCM); sesli/görüntülü röle aramaları için LiveKit Cloud; ödeme işlemleri için İyzico kullanılır.
• Temel hesap, profil, gönderi ve sunucu kayıtları Microsoft SQL Server (MSSQL) veritabanında şifreli bağlantıyla saklanır.

4. SAKLAMA VE İMHA SÜRELERİ
• Hesap verileri hesabınız aktif olduğu sürece saklanır; hesap silme talebinizle derhal silinir veya anonimleştirilir.
• WhatsApp geçici kuyruk modu açıkken teslim edilen mesajlar cihazınızda yerel olarak saklanır ve sunucudaki geçici kuyruktan silinir.
• Güvenlik ve ödeme kayıtları yasal zamanaşımı süreleri boyunca korunup periyodik imha politikasına göre silinir.

5. İLGİLİ KİŞİ HAKLARI VE BAŞVURU KANALI (KVKK m.11)
Verilerinize erişme, düzeltme, silme, aktarımı öğrenme, işlenmesine itiraz etme ve verdiğiniz açık rızayı geri çekme haklarına sahipsiniz.
• Uygulama içi: Ayarlar > Gizlilik ve Güvenlik > KVKK Hakları & Başvuru Merkezi
• E-posta: kvkk@ghostchat.im
''';

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final map = jsonDecode(raw);
        if (map is Map) {
          _disclosureAcknowledged = map['disclosureAcknowledged'] == true;
          _marketingConsent = map['marketingConsent'] == true;
          _analyticsConsent = map['analyticsConsent'] == true;
          _crossBorderConsent = map['crossBorderConsent'] == true;
          if (map['history'] is List) {
            _history
              ..clear()
              ..addAll(
                (map['history'] as List)
                    .whereType<Map>()
                    .map((e) => KvkkConsentRecord.fromMap(
                        Map<String, dynamic>.from(e))),
              );
          }
        }
      }
      final rawReq = prefs.getString(_requestsKey);
      if (rawReq != null && rawReq.isNotEmpty) {
        final list = jsonDecode(rawReq);
        if (list is List) {
          _requests
            ..clear()
            ..addAll(list.whereType<Map>().map((e) => KvkkDataRequest(
                  id: '${e['id'] ?? ''}',
                  type: KvkkRequestType.values.firstWhere(
                    (t) => t.name == '${e['type'] ?? ''}',
                    orElse: () => KvkkRequestType.access,
                  ),
                  details: '${e['details'] ?? ''}',
                  createdAt: DateTime.tryParse('${e['createdAt'] ?? ''}') ??
                      DateTime.now(),
                  status: '${e['status'] ?? 'received'}',
                )));
        }
      }
      notifyListeners();
    } catch (e) {
      debugPrint('KvkkService.load: $e');
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode({
          'disclosureAcknowledged': _disclosureAcknowledged,
          'marketingConsent': _marketingConsent,
          'analyticsConsent': _analyticsConsent,
          'crossBorderConsent': _crossBorderConsent,
          'version': disclosureVersion,
          'history': _history.take(100).map((e) => e.toMap()).toList(),
        }),
      );
      await prefs.setString(
        _requestsKey,
        jsonEncode(_requests.take(50).map((e) => e.toMap()).toList()),
      );
    } catch (e) {
      debugPrint('KvkkService._persist: $e');
    }
  }

  /// Kayıt veya ayarlar ekranından ayrı açık rıza tercihlerini kaydeder.
  Future<void> saveConsents({
    required bool disclosureAcknowledged,
    required bool marketingConsent,
    required bool analyticsConsent,
    required bool crossBorderConsent,
  }) async {
    final now = DateTime.now().toUtc();
    void logChange(String key, bool prev, bool next) {
      if (prev != next || _history.every((h) => h.key != key)) {
        _history.insert(
          0,
          KvkkConsentRecord(
            key: key,
            granted: next,
            version: disclosureVersion,
            updatedAt: now,
          ),
        );
      }
    }

    logChange('disclosure', _disclosureAcknowledged, disclosureAcknowledged);
    logChange('marketing', _marketingConsent, marketingConsent);
    logChange('analytics', _analyticsConsent, analyticsConsent);
    logChange('cross_border', _crossBorderConsent, crossBorderConsent);

    _disclosureAcknowledged = disclosureAcknowledged;
    _marketingConsent = marketingConsent;
    _analyticsConsent = analyticsConsent;
    _crossBorderConsent = crossBorderConsent;

    await _persist();
    await _syncConsentToBackend();
    notifyListeners();
  }

  /// Tek bir açık rızayı anında günceller veya geri çeker (KVKK rızayı geri alma hakkı).
  Future<void> setSingleConsent(String key, bool granted) async {
    await saveConsents(
      disclosureAcknowledged:
          key == 'disclosure' ? granted : _disclosureAcknowledged,
      marketingConsent: key == 'marketing' ? granted : _marketingConsent,
      analyticsConsent: key == 'analytics' ? granted : _analyticsConsent,
      crossBorderConsent:
          key == 'cross_border' ? granted : _crossBorderConsent,
    );
  }

  /// Tüm isteğe bağlı açık rızaları tek tıkla geri çeker.
  Future<void> withdrawAllOptionalConsents() async {
    await saveConsents(
      disclosureAcknowledged: _disclosureAcknowledged,
      marketingConsent: false,
      analyticsConsent: false,
      crossBorderConsent: false,
    );
  }

  /// KVKK Madde 11 başvuru talebi oluşturur ve backend/MSSQL'e iletir.
  Future<KvkkDataRequest> submitArticle11Request({
    required KvkkRequestType type,
    required String details,
  }) async {
    final req = KvkkDataRequest(
      id: 'kvkk_${DateTime.now().millisecondsSinceEpoch}',
      type: type,
      details: details.trim(),
      createdAt: DateTime.now().toUtc(),
    );
    _requests.insert(0, req);
    await _persist();
    await _postBackend('/api/kvkk/request', req.toMap());
    notifyListeners();
    return req;
  }

  /// KVKK Madde 11 erişim hakkı: Kullanıcının tüm verilerini JSON olarak dışa aktarır.
  String exportUserDataJson(AppDataService data) {
    final u = data.currentUser;
    final payload = {
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'kvkkVersion': disclosureVersion,
      'dataController': dataControllerName,
      'profile': {
        'uid': u.uid,
        'username': u.username,
        'fullName': u.fullName,
        'email': u.email,
        'bio': u.bio,
      },
      'consents': {
        'disclosureAcknowledged': _disclosureAcknowledged,
        'marketingConsent': _marketingConsent,
        'analyticsConsent': _analyticsConsent,
        'crossBorderConsent': _crossBorderConsent,
        'history': _history.map((e) => e.toMap()).toList(),
      },
      'privacyPolicies': {
        'callP2PPolicy': data.callP2PPolicy.name,
        'groupInvitePolicy': data.groupInvitePolicy.name,
        'aiModerationEnabled': data.aiModerationEnabled,
        'ephemeralDeliveryEnabled': data.ephemeralDeliveryEnabled,
      },
      'postsCount': data.posts.where((p) => p.authorUid == u.uid).length,
      'localStoredMessagesCount':
          LocalMessageStoreService.instance.totalStoredCount,
      'article11Requests': _requests.map((r) => r.toMap()).toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// KVKK hesap ve kişisel verilerin kalıcı silinmesi / imhası.
  Future<void> deleteAccountAndPersonalData(String uid) async {
    await submitArticle11Request(
      type: KvkkRequestType.erasure,
      details: 'Kullanıcı uygulama içi hesap ve tüm kişisel verilerin silinmesi talebi.',
    );
    if (uid.isNotEmpty) {
      await FirestoreService.deleteUserData(uid);
      await _postBackend('/api/kvkk/delete-account', {'uid': uid});
    }
    _disclosureAcknowledged = false;
    _marketingConsent = false;
    _analyticsConsent = false;
    _crossBorderConsent = false;
    _history.clear();
    _requests.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsKey);
    await prefs.remove(_requestsKey);
    notifyListeners();
  }

  Future<void> _syncConsentToBackend() async {
    await _postBackend('/api/kvkk/consent', {
      'version': disclosureVersion,
      'disclosureAcknowledged': _disclosureAcknowledged,
      'marketingConsent': _marketingConsent,
      'analyticsConsent': _analyticsConsent,
      'crossBorderConsent': _crossBorderConsent,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<void> _postBackend(String path, Map<String, dynamic> body) async {
    try {
      String? token;
      try {
        if (Firebase.apps.isNotEmpty) {
          token = await FirebaseAuth.instance.currentUser?.getIdToken();
        }
      } catch (_) {}
      token ??= await AuthTokenManager.instance.getValidIdToken();
      if (token == null || token.isEmpty) return;

      final client = httpClientForTest ?? SecureHttp.client;
      await client
          .post(
            Uri.parse('${MssqlApiService.baseUrl}$path'),
            headers: SecureHttp.jsonHeaders(token),
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 6));
    } catch (e) {
      debugPrint('KvkkService._postBackend $path: $e');
    }
  }

  @visibleForTesting
  void resetForTesting() {
    _disclosureAcknowledged = false;
    _marketingConsent = false;
    _analyticsConsent = false;
    _crossBorderConsent = false;
    _loaded = false;
    _history.clear();
    _requests.clear();
    httpClientForTest = null;
  }
}
