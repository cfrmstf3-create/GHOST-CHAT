import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../security/auth_token_manager.dart';
import '../security/pinned_http_client.dart';

/// Birleşik MSSQL arama yanıtı (kullanıcılar, gönderiler, sunucular, mesajlar).
class MssqlSearchResult {
  final List<Map<String, dynamic>> users;
  final List<Map<String, dynamic>> posts;
  final List<Map<String, dynamic>> servers;
  final List<Map<String, dynamic>> messages;

  const MssqlSearchResult({
    this.users = const [],
    this.posts = const [],
    this.servers = const [],
    this.messages = const [],
  });

  bool get isEmpty =>
      users.isEmpty && posts.isEmpty && servers.isEmpty && messages.isEmpty;
}

/// Ghost Chat - Microsoft SQL Server (MSSQL) Backend REST İstemcisi.
///
/// Flutter istemcisi doğrudan SQL Server'a bağlanmaz (kimlik bilgilerini
/// istemcide saklamamak için). Tüm CRUD, sorgu ve arama işlemleri HTTPS +
/// Firebase ID Token doğrulaması ile Node.js backend'in `/api/db/*` uç
/// noktaları üzerinden MSSQL'de yürütülür.
///
/// Varsayılan veritabanı sağlayıcısı `mssql` olarak ayarlıdır.
/// İstenirse `--dart-define=GHOST_DB_PROVIDER=firestore` ile Firestore'a
/// dönülebilir veya `--dart-define=GHOST_BACKEND_URL=https://...` ile özel
/// sunucu adresi verilebilir.
class MssqlApiService {
  MssqlApiService._();

  static const String _dbProvider = String.fromEnvironment(
    'GHOST_DB_PROVIDER',
    defaultValue: 'mssql',
  );

  static const String _backendUrl = String.fromEnvironment(
    'GHOST_BACKEND_URL',
    defaultValue: 'https://ghost-chat-backend-voae.onrender.com',
  );

  // Render free instances may sleep after inactivity and take up to 60s
  // to cold-start. Shorter timeouts made the client mistake that delay for
  // an empty server/user list and fall back to an unrelated empty Firestore.
  static const Duration _timeout = Duration(seconds: 75);

  @visibleForTesting
  static String? providerOverrideForTesting;

  @visibleForTesting
  static String? backendUrlOverrideForTesting;

  @visibleForTesting
  static http.Client? httpClientOverrideForTesting;

  @visibleForTesting
  static Future<String?> Function()? authTokenResolverForTesting;

  static DateTime? _unavailableCooldownUntil;

  /// Firebase'de kalması gereken gerçek zamanlı mesaj, bildirim, push ve
  /// oturum/gizli veri koleksiyonları (Login/Auth zaten Firebase Auth'tadır).
  static const Set<String> firebaseOnlyRoots = {
    'messages',
    'channel_messages',
    'notifications',
    'push_queue',
    'group_dms',
    'group_threads',
    'chats',
    'channel_typing',
    'typing',
    // Yetki ve gerçek zamanlı arama verisi: LiveKit token worker'ı ve
    // firestore.rules üyelik/kanal/arama kayıtlarını Firestore'dan okur.
    // Bunlar MSSQL'e yazılırsa SFU token'ı reddedilir ve aramalar Mesh'e düşer.
    'servers',
    'server_members',
    'channels',
    'calls',
    'voice_rooms',
  };

  /// MSSQL aktif veritabanı sağlayıcısı mı?
  static bool get isEnabled =>
      (providerOverrideForTesting ?? _dbProvider).trim().toLowerCase() ==
      'mssql';

  /// Verilen koleksiyon yolu MSSQL üzerinden mi yürütülmeli?
  /// Mesajlar, bildirimler, push ve login/auth Firebase'de kalır; geri kalan
  /// tüm veriler MSSQL (Microsoft SQL Server)'e gider.
  static bool handlesCollection(String collectionPath) {
    if (!isEnabled) return false;
    final clean = collectionPath.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    if (clean.isEmpty) return false;
    if (clean.endsWith('/private') || clean.contains('/private/')) {
      return false;
    }
    return !firebaseOnlyRoots.contains(_rootCollection(clean));
  }

  static bool get isTemporarilyUnavailable =>
      _unavailableCooldownUntil != null &&
      DateTime.now().isBefore(_unavailableCooldownUntil!);

  static String get baseUrl {
    final raw = (backendUrlOverrideForTesting ?? _backendUrl).trim();
    return raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;
  }

  static http.Client get _client =>
      httpClientOverrideForTesting ?? SecureHttp.client;

  @visibleForTesting
  static void resetForTesting() {
    providerOverrideForTesting = null;
    backendUrlOverrideForTesting = null;
    httpClientOverrideForTesting = null;
    authTokenResolverForTesting = null;
    _unavailableCooldownUntil = null;
  }

  static void _pauseFor(Duration duration) {
    final until = DateTime.now().add(duration);
    final current = _unavailableCooldownUntil;
    if (current == null || current.isBefore(until)) {
      _unavailableCooldownUntil = until;
    }
  }

  /// Yanıt gövdesi API'nin JSON yanıtı değil de Express'in varsayılan HTML
  /// "Cannot GET /api/db/..." sayfası ise, sunucuda `/api/db` rotaları
  /// hiç yayınlanmamıştır (eski backend sürümü).
  static bool _looksLikeMissingRoute(String body) {
    final trimmed = body.trimLeft();
    if (trimmed.isEmpty) return true;
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) return false;
    return true;
  }

  static void _handleResponse(http.Response res, String action) {
    final statusCode = res.statusCode;
    if (statusCode == 503) {
      _pauseFor(const Duration(seconds: 8));
      debugPrint(
        'MssqlApiService: 503 MSSQL sunucusu hazır değil ($action). 8 sn sonra yeniden denenecek.',
      );
    } else if (statusCode == 502 || statusCode == 504) {
      _pauseFor(const Duration(seconds: 20));
      debugPrint(
        'MssqlApiService: $statusCode ağ geçidi hatası ($action). 20 sn Firebase kullanılacak.',
      );
    } else if (statusCode == 404 && _looksLikeMissingRoute(res.body)) {
      // Sunucu bu rotayı tanımıyor: her istekte boşuna beklememek için
      // bir süre doğrudan Firebase'e düş.
      _pauseFor(const Duration(minutes: 10));
      debugPrint(
        'MssqlApiService: /api/db rotaları sunucuda yok ($action). 10 dk Firebase kullanılacak.',
      );
    } else if (statusCode >= 200 && statusCode < 300) {
      _unavailableCooldownUntil = null;
    }
  }

  /// Zaman aşımı veya bağlantı hatasında kısa süre MSSQL'i atla.
  static void _noteTransportError(Object error) {
    if (error is TimeoutException || error is http.ClientException) {
      _pauseFor(const Duration(seconds: 30));
    }
  }

  static Future<String?> _resolveIdToken() async {
    final override = authTokenResolverForTesting;
    if (override != null) return override();
    try {
      if (Firebase.apps.isNotEmpty) {
        final token = await FirebaseAuth.instance.currentUser?.getIdToken();
        if (token != null && token.isNotEmpty) return token;
      }
    } catch (_) {}
    try {
      return await AuthTokenManager.instance.getValidIdToken();
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, String>?> _authHeaders() async {
    final token = await _resolveIdToken();
    if (token == null || token.isEmpty) return null;
    return SecureHttp.jsonHeaders(token);
  }

  /// DateTime gibi JSON'a doğrudan serileşmeyen değerleri ISO-8601'e çevirir.
  static dynamic sanitizeForJson(dynamic value) {
    if (value == null || value is bool || value is num || value is String) {
      return value;
    }
    if (value is DateTime) {
      return value.toUtc().toIso8601String();
    }
    if (value is List) {
      return value.map(sanitizeForJson).toList();
    }
    if (value is Map) {
      final out = <String, dynamic>{};
      value.forEach((k, v) {
        out['$k'] = sanitizeForJson(v);
      });
      return out;
    }
    return value.toString();
  }

  static String _rootCollection(String collectionPath) {
    final clean = collectionPath.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    final slash = clean.indexOf('/');
    return slash > 0 ? clean.substring(0, slash) : clean;
  }

  static Uri _docUri(String collectionPath, [String? id, String? suffix]) {
    final clean = collectionPath.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    final root = _rootCollection(clean);
    final isNested = clean.contains('/');
    final buffer =
        StringBuffer('$baseUrl/api/db/doc/${Uri.encodeComponent(root)}');
    if (id != null) {
      buffer.write('/${Uri.encodeComponent(id)}');
    }
    if (suffix != null) {
      buffer.write('/$suffix');
    }
    if (isNested) {
      buffer.write('?path=${Uri.encodeQueryComponent(clean)}');
    }
    return Uri.parse(buffer.toString());
  }

  static Uri _queryUri(String collectionPath) {
    final clean = collectionPath.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    final root = _rootCollection(clean);
    final isNested = clean.contains('/');
    final suffix = isNested ? '?path=${Uri.encodeQueryComponent(clean)}' : '';
    return Uri.parse(
      '$baseUrl/api/db/query/${Uri.encodeComponent(root)}$suffix',
    );
  }

  // ───────────────────────── CRUD ─────────────────────────

  static Future<Map<String, dynamic>?> getDoc(
    String collection,
    String id,
  ) async {
    if (isTemporarilyUnavailable) return null;
    final headers = await _authHeaders();
    if (headers == null) return null;
    try {
      final res = await _client
          .get(_docUri(collection, id), headers: headers)
          .timeout(_timeout);
      _handleResponse(res, 'getDoc $collection/$id');
      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(res.body);
      if (decoded is Map && decoded['data'] is Map) {
        return Map<String, dynamic>.from(decoded['data'] as Map);
      }
      return null;
    } catch (e) {
      _noteTransportError(e);
      debugPrint('MssqlApiService.getDoc $collection/$id: $e');
      return null;
    }
  }

  static Future<bool> setDoc(
    String collection,
    String id,
    Map<String, dynamic> data, {
    bool merge = false,
  }) async {
    if (isTemporarilyUnavailable) return false;
    final headers = await _authHeaders();
    if (headers == null) return false;
    try {
      final res = await _client
          .put(
            _docUri(collection, id),
            headers: headers,
            body: jsonEncode({
              'merge': merge,
              'data': sanitizeForJson(data),
            }),
          )
          .timeout(_timeout);
      _handleResponse(res, 'setDoc $collection/$id');
      return res.statusCode == 200;
    } catch (e) {
      _noteTransportError(e);
      debugPrint('MssqlApiService.setDoc $collection/$id: $e');
      return false;
    }
  }

  static Future<String?> addDoc(
    String collection,
    Map<String, dynamic> data,
  ) async {
    if (isTemporarilyUnavailable) return null;
    final headers = await _authHeaders();
    if (headers == null) return null;
    try {
      final res = await _client
          .post(
            _docUri(collection),
            headers: headers,
            body: jsonEncode({'data': sanitizeForJson(data)}),
          )
          .timeout(_timeout);
      _handleResponse(res, 'addDoc $collection');
      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(res.body);
      if (decoded is Map && decoded['id'] != null) {
        return '${decoded['id']}';
      }
      return null;
    } catch (e) {
      _noteTransportError(e);
      debugPrint('MssqlApiService.addDoc $collection: $e');
      return null;
    }
  }

  static Future<void> deleteDoc(String collection, String id) async {
    if (isTemporarilyUnavailable) return;
    final headers = await _authHeaders();
    if (headers == null) return;
    try {
      final res = await _client
          .delete(_docUri(collection, id), headers: headers)
          .timeout(_timeout);
      _handleResponse(res, 'deleteDoc $collection/$id');
    } catch (e) {
      _noteTransportError(e);
      debugPrint('MssqlApiService.deleteDoc $collection/$id: $e');
    }
  }

  static Future<void> increment(
    String collection,
    String id,
    String field,
    int by,
  ) async {
    if (isTemporarilyUnavailable) return;
    final headers = await _authHeaders();
    if (headers == null) return;
    try {
      final res = await _client
          .post(
            _docUri(collection, id, 'increment'),
            headers: headers,
            body: jsonEncode({'field': field, 'by': by}),
          )
          .timeout(_timeout);
      _handleResponse(res, 'increment $collection/$id');
    } catch (e) {
      _noteTransportError(e);
      debugPrint('MssqlApiService.increment $collection/$id: $e');
    }
  }

  // ───────────────────────── Sorgu & Arama ─────────────────────────

  static Future<List<Map<String, dynamic>>> query(
    String collection, {
    List<List<dynamic>> where = const [],
    String? orderBy,
    bool descending = false,
    int? limit,
  }) async {
    if (isTemporarilyUnavailable) return const [];
    final headers = await _authHeaders();
    if (headers == null) return const [];
    try {
      final res = await _client
          .post(
            _queryUri(collection),
            headers: headers,
            body: jsonEncode({
              'where': sanitizeForJson(where),
              if (orderBy != null) 'orderBy': orderBy,
              'descending': descending,
              if (limit != null) 'limit': limit,
            }),
          )
          .timeout(_timeout);
      _handleResponse(res, 'query $collection');
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(res.body);
      if (decoded is Map && decoded['docs'] is List) {
        return (decoded['docs'] as List)
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
      }
      return const [];
    } catch (e) {
      _noteTransportError(e);
      debugPrint('MssqlApiService.query $collection: $e');
      return const [];
    }
  }

  static Future<List<Map<String, dynamic>>> queryUnder(
    String parent,
    String collection, {
    int? limit,
  }) async {
    if (isTemporarilyUnavailable) return const [];
    final headers = await _authHeaders();
    if (headers == null) return const [];
    try {
      final res = await _client
          .post(
            Uri.parse('$baseUrl/api/db/subquery'),
            headers: headers,
            body: jsonEncode({
              'parent': parent,
              'collection': collection,
              if (limit != null) 'limit': limit,
            }),
          )
          .timeout(_timeout);
      _handleResponse(res, 'queryUnder $parent/$collection');
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(res.body);
      if (decoded is Map && decoded['docs'] is List) {
        return (decoded['docs'] as List)
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
      }
      return const [];
    } catch (e) {
      _noteTransportError(e);
      debugPrint('MssqlApiService.queryUnder $parent/$collection: $e');
      return const [];
    }
  }

  /// Sunucu tarafı MSSQL birleşik arama (`GET /api/db/search`).
  static Future<MssqlSearchResult> searchAll(
    String query, {
    String scope = 'all',
    int limit = 25,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty || isTemporarilyUnavailable) {
      return const MssqlSearchResult();
    }
    final headers = await _authHeaders();
    if (headers == null) return const MssqlSearchResult();
    try {
      final uri = Uri.parse(
        '$baseUrl/api/db/search'
        '?q=${Uri.encodeQueryComponent(trimmed)}'
        '&scope=${Uri.encodeQueryComponent(scope)}'
        '&limit=$limit',
      );
      final res = await _client.get(uri, headers: headers).timeout(
            const Duration(seconds: 6),
          );
      _handleResponse(res, 'searchAll');
      if (res.statusCode != 200) return const MssqlSearchResult();
      final decoded = jsonDecode(res.body);
      if (decoded is! Map) return const MssqlSearchResult();
      List<Map<String, dynamic>> mapList(dynamic raw) {
        if (raw is! List) return const [];
        return raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }

      return MssqlSearchResult(
        users: mapList(decoded['users']),
        posts: mapList(decoded['posts']),
        servers: mapList(decoded['servers']),
        messages: mapList(decoded['messages']),
      );
    } catch (e) {
      _noteTransportError(e);
      debugPrint('MssqlApiService.searchAll: $e');
      return const MssqlSearchResult();
    }
  }

  /// FCM push bildirim jetonunu MSSQL `dbo.push_tokens` tablosuna kaydeder.
  static Future<bool> registerPushToken(String token) async {
    if (token.trim().length < 20 || isTemporarilyUnavailable) return false;
    final headers = await _authHeaders();
    if (headers == null) return false;
    try {
      final res = await _client
          .post(
            Uri.parse('$baseUrl/api/db/push/register'),
            headers: headers,
            body: jsonEncode({'token': token.trim()}),
          )
          .timeout(_timeout);
      _handleResponse(res, 'registerPushToken');
      return res.statusCode == 200;
    } catch (e) {
      _noteTransportError(e);
      debugPrint('MssqlApiService.registerPushToken: $e');
      return false;
    }
  }
}
