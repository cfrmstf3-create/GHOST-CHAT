import 'dart:convert';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;
import '../security/auth_token_manager.dart';
import '../security/pinned_http_client.dart';
import 'mssql_api_service.dart';

/// Saf Dart Firestore REST istemcisi.
///
/// `cloud_firestore` eklentisinin yerel desteği olmayan platformlarda (Linux)
/// Firestore'a doğrudan HTTPS üzerinden erişir. Sertifika sabitleme ve JWT
/// kimlik doğrulama başlığı içerir.
class FirestoreReadResult {
  final Map<String, dynamic>? doc;
  final bool confirmed;
  final bool missing;
  final bool transportFailed;

  const FirestoreReadResult({
    this.doc,
    this.confirmed = false,
    this.missing = false,
    this.transportFailed = false,
  });
}

class FirestoreRest {
  static const String apiKey = 'AIzaSyCck-ZZg8qWRthly8gs4JSQbF9M8_AYkIQ';
  static const String projectId = 'ghost-chat-ae9f9';
  static const String _root =
      'projects/$projectId/databases/(default)/documents';
  static const String _base = 'https://firestore.googleapis.com/v1/$_root';

  static http.Client get _client => SecureHttp.client;
  static const _timeout = Duration(seconds: 15);

  /// 429 Quota Exceeded koruması (circuit breaker + yerel sorgu önbelleği)
  static DateTime? _quotaCooldownUntil;
  static const Duration _queryCacheTtl = Duration(seconds: 15);
  static final Map<String, ({List<Map<String, dynamic>> rows, DateTime at})>
      _queryCache = {};

  static bool get isQuotaBlocked =>
      _quotaCooldownUntil != null &&
      DateTime.now().isBefore(_quotaCooldownUntil!);

  static void _handleResponseCode(int code, String action) {
    if (code == 429) {
      _quotaCooldownUntil = DateTime.now().add(const Duration(seconds: 180));
      debugPrint(
          'FirestoreRest: 429 Kota aşıldı ($action). 180 saniye soğuma başlatıldı (önbellek devrede).');
    }
  }

  static String _cacheKey(
    String collection,
    List<List<dynamic>> where,
    String? orderBy,
    bool descending,
    int? limit,
  ) =>
      '$collection|${jsonEncode(where)}|${orderBy ?? ''}|$descending|${limit ?? 0}';

  static Future<Map<String, String>> _headers() async {
    final token = await AuthTokenManager.instance.getValidIdToken();
    return SecureHttp.jsonHeaders(token);
  }

  // ───────────────────────── Değer dönüştürme ─────────────────────────

  static Map<String, dynamic> encodeValue(dynamic v) {
    if (v == null) return {'nullValue': null};
    if (v is bool) return {'booleanValue': v};
    if (v is int) return {'integerValue': v.toString()};
    if (v is double) return {'doubleValue': v};
    if (v is DateTime) {
      return {'timestampValue': v.toUtc().toIso8601String()};
    }
    if (v is String) return {'stringValue': v};
    if (v is List) {
      if (v.isEmpty) return {'arrayValue': <String, dynamic>{}};
      return {
        'arrayValue': {'values': v.map(encodeValue).toList()}
      };
    }
    if (v is Map) {
      return {
        'mapValue': {'fields': encodeFields(Map<String, dynamic>.from(v))}
      };
    }
    return {'stringValue': v.toString()};
  }

  static Map<String, dynamic> encodeFields(Map<String, dynamic> data) =>
      data.map((k, v) => MapEntry(k, encodeValue(v)));

  static dynamic decodeValue(Map<String, dynamic> v) {
    if (v.containsKey('stringValue')) return v['stringValue'];
    if (v.containsKey('integerValue')) {
      return int.tryParse('${v['integerValue']}') ?? 0;
    }
    if (v.containsKey('doubleValue')) {
      return (v['doubleValue'] as num).toDouble();
    }
    if (v.containsKey('booleanValue')) return v['booleanValue'] == true;
    if (v.containsKey('timestampValue')) {
      return DateTime.tryParse(v['timestampValue'] as String)?.toLocal();
    }
    if (v.containsKey('nullValue')) return null;
    if (v.containsKey('arrayValue')) {
      final vals = (v['arrayValue']['values'] as List?) ?? const [];
      return vals
          .map((e) => decodeValue(Map<String, dynamic>.from(e)))
          .toList();
    }
    if (v.containsKey('mapValue')) {
      final f = (v['mapValue']['fields'] as Map?) ?? const {};
      return decodeFields(Map<String, dynamic>.from(f));
    }
    if (v.containsKey('referenceValue')) return v['referenceValue'];
    return null;
  }

  static Map<String, dynamic> decodeFields(Map<String, dynamic> fields) =>
      fields.map(
          (k, v) => MapEntry(k, decodeValue(Map<String, dynamic>.from(v))));

  static Map<String, dynamic> _decodeDoc(Map<String, dynamic> doc) {
    final name = doc['name'] as String? ?? '';
    final data = decodeFields(Map<String, dynamic>.from(doc['fields'] ?? {}));
    data['id'] ??= name.split('/').last;
    data['_docId'] = name.split('/').last;
    return data;
  }

  // ───────────────────────── CRUD ─────────────────────────

  static Future<Map<String, dynamic>?> getDoc(
    String collection,
    String id, {
    bool firestoreOnly = false,
  }) async {
    final result = await getDocResult(
      collection,
      id,
      firestoreOnly: firestoreOnly,
    );
    return result.doc;
  }

  /// Firestore okumasının sonucunu ayırır: doküman, bilinçli yokluk (404)
  /// veya taşıma hatası. E2EE anahtarı yokluğu ile ağ hatasını karıştırmamak
  /// için kullanılır.
  static Future<FirestoreReadResult> getDocResult(
    String collection,
    String id, {
    bool firestoreOnly = false,
  }) async {
    if (!firestoreOnly && MssqlApiService.handlesCollection(collection)) {
      final sqlDoc = await MssqlApiService.getDoc(collection, id);
      if (sqlDoc != null) {
        return FirestoreReadResult(doc: sqlDoc, confirmed: true);
      }
    }
    if (isQuotaBlocked) {
      return const FirestoreReadResult(transportFailed: true);
    }
    try {
      final headers = await _headers();
      final res = await _client
          .get(Uri.parse('$_base/$collection/$id?key=$apiKey'),
              headers: headers)
          .timeout(_timeout);
      _handleResponseCode(res.statusCode, 'getDoc $collection/$id');
      if (res.statusCode == 404) {
        return const FirestoreReadResult(confirmed: true, missing: true);
      }
      if (res.statusCode != 200) {
        return const FirestoreReadResult(transportFailed: true);
      }
      return FirestoreReadResult(
        doc: _decodeDoc(jsonDecode(res.body)),
        confirmed: true,
      );
    } catch (e) {
      debugPrint('FirestoreRest.getDoc $collection/$id: $e');
      return const FirestoreReadResult(transportFailed: true);
    }
  }

  /// Dokümanı yazar. [merge] true ise yalnızca verilen alanlar güncellenir.
  /// [firestoreOnly] true ise MSSQL katmanı atlanır; açık anahtar her iki
  /// depoya da yazılabilsin diye kullanılır.
  static Future<bool> setDoc(
      String collection, String id, Map<String, dynamic> data,
      {bool merge = false, bool firestoreOnly = false}) async {
    if (!firestoreOnly && MssqlApiService.handlesCollection(collection)) {
      final ok =
          await MssqlApiService.setDoc(collection, id, data, merge: merge);
      if (ok) return true;
    }
    if (isQuotaBlocked) return false;
    try {
      var url = '$_base/$collection/$id?key=$apiKey';
      if (merge) {
        url += data.keys
            .map((k) => '&updateMask.fieldPaths=${Uri.encodeQueryComponent(k)}')
            .join();
      }
      final headers = await _headers();
      final res = await _client
          .patch(Uri.parse(url),
              headers: headers,
              body: jsonEncode({'fields': encodeFields(data)}))
          .timeout(_timeout);
      _handleResponseCode(res.statusCode, 'setDoc $collection/$id');
      if (res.statusCode != 200) {
        debugPrint('FirestoreRest.setDoc ${res.statusCode}: ${res.body}');
      }
      return res.statusCode == 200;
    } catch (e) {
      debugPrint('FirestoreRest.setDoc $collection/$id: $e');
      return false;
    }
  }

  /// Otomatik ID ile doküman ekler, yeni ID'yi döndürür.
  static Future<String?> addDoc(
      String collection, Map<String, dynamic> data) async {
    if (MssqlApiService.handlesCollection(collection)) {
      final id = await MssqlApiService.addDoc(collection, data);
      if (id != null && id.isNotEmpty) return id;
    }
    if (isQuotaBlocked) return null;
    try {
      final headers = await _headers();
      final res = await _client
          .post(Uri.parse('$_base/$collection?key=$apiKey'),
              headers: headers,
              body: jsonEncode({'fields': encodeFields(data)}))
          .timeout(_timeout);
      _handleResponseCode(res.statusCode, 'addDoc $collection');
      if (res.statusCode != 200) return null;
      return (jsonDecode(res.body)['name'] as String).split('/').last;
    } catch (e) {
      debugPrint('FirestoreRest.addDoc $collection: $e');
      return null;
    }
  }

  static Future<void> deleteDoc(String collection, String id) async {
    if (MssqlApiService.handlesCollection(collection) &&
        !MssqlApiService.isTemporarilyUnavailable) {
      await MssqlApiService.deleteDoc(collection, id);
      if (!MssqlApiService.isTemporarilyUnavailable) return;
    }
    if (isQuotaBlocked) return;
    try {
      final headers = await _headers();
      final res = await _client
          .delete(Uri.parse('$_base/$collection/$id?key=$apiKey'),
              headers: headers)
          .timeout(_timeout);
      _handleResponseCode(res.statusCode, 'deleteDoc $collection/$id');
    } catch (e) {
      debugPrint('FirestoreRest.deleteDoc $collection/$id: $e');
    }
  }

  /// Sayısal alanı atomik olarak artırır/azaltır.
  static Future<void> increment(
      String collection, String id, String field, int by) async {
    if (MssqlApiService.handlesCollection(collection) &&
        !MssqlApiService.isTemporarilyUnavailable) {
      await MssqlApiService.increment(collection, id, field, by);
      if (!MssqlApiService.isTemporarilyUnavailable) return;
    }
    if (isQuotaBlocked) return;
    try {
      final headers = await _headers();
      final res = await _client
          .post(
            Uri.parse('$_base:commit?key=$apiKey'),
            headers: headers,
            body: jsonEncode({
              'writes': [
                {
                  'transform': {
                    'document': '$_root/$collection/$id',
                    'fieldTransforms': [
                      {
                        'fieldPath': field,
                        'increment': {'integerValue': by.toString()}
                      }
                    ]
                  }
                }
              ]
            }),
          )
          .timeout(_timeout);
      _handleResponseCode(res.statusCode, 'increment $collection/$id');
    } catch (e) {
      debugPrint('FirestoreRest.increment: $e');
    }
  }

  // ───────────────────────── Sorgu ─────────────────────────

  /// Basit yapılandırılmış sorgu.
  ///
  /// [where]: `[alan, operatör, değer]` listesi. Operatörler:
  /// `==`, `<`, `<=`, `>`, `>=`, `array-contains`, `in`.
  /// Kompozit index gerektirmemek için sıralama istemci tarafında yapılmalı.
  static Future<List<Map<String, dynamic>>> query(
    String collection, {
    List<List<dynamic>> where = const [],
    String? orderBy,
    bool descending = false,
    int? limit,
    bool firestoreOnly = false,
  }) async {
    if (!firestoreOnly &&
        MssqlApiService.handlesCollection(collection) &&
        !MssqlApiService.isTemporarilyUnavailable) {
      final rows = await MssqlApiService.query(
        collection,
        where: where,
        orderBy: orderBy,
        descending: descending,
        limit: limit,
      );
      if (rows.isNotEmpty) return rows;
    }
    final key = _cacheKey(collection, where, orderBy, descending, limit);
    final cached = _queryCache[key];
    if (cached != null &&
        DateTime.now().difference(cached.at) < _queryCacheTtl) {
      return cached.rows;
    }
    if (isQuotaBlocked) return cached?.rows ?? [];
    const ops = {
      '==': 'EQUAL',
      '<': 'LESS_THAN',
      '<=': 'LESS_THAN_OR_EQUAL',
      '>': 'GREATER_THAN',
      '>=': 'GREATER_THAN_OR_EQUAL',
      'array-contains': 'ARRAY_CONTAINS',
      'in': 'IN',
    };
    final filters = where
        .map((w) => {
              'fieldFilter': {
                'field': {'fieldPath': w[0]},
                'op': ops[w[1]],
                'value': encodeValue(w[2]),
              }
            })
        .toList();

    final sq = <String, dynamic>{
      'from': [
        {'collectionId': collection}
      ],
      if (filters.length == 1) 'where': filters.first,
      if (filters.length > 1)
        'where': {
          'compositeFilter': {'op': 'AND', 'filters': filters}
        },
      if (orderBy != null)
        'orderBy': [
          {
            'field': {'fieldPath': orderBy},
            'direction': descending ? 'DESCENDING' : 'ASCENDING'
          }
        ],
      if (limit != null) 'limit': limit,
    };

    try {
      final headers = await _headers();
      final res = await _client
          .post(Uri.parse('$_base:runQuery?key=$apiKey'),
              headers: headers, body: jsonEncode({'structuredQuery': sq}))
          .timeout(_timeout);
      _handleResponseCode(res.statusCode, 'query $collection');
      if (res.statusCode != 200) {
        debugPrint(
            'FirestoreRest.query $collection ${res.statusCode}: ${res.body}');
        return cached?.rows ?? [];
      }
      final list = jsonDecode(res.body) as List;
      final rows = list
          .where((e) => e is Map && e['document'] != null)
          .map((e) => _decodeDoc(Map<String, dynamic>.from(e['document'])))
          .toList();
      if (_queryCache.length > 120) _queryCache.clear();
      _queryCache[key] = (rows: rows, at: DateTime.now());
      return rows;
    } catch (e) {
      debugPrint('FirestoreRest.query $collection: $e');
      return cached?.rows ?? [];
    }
  }

  /// Tüm eşleşen belgeleri sayfa sayfa çeker.
  ///
  /// İlk sayfa hata verirse `null` döner; boş sohbet ile ağ hatası karışmaz.
  /// Sonraki bir sayfa koparsa eldeki satırlar `complete: false` ile döner.
  static Future<({List<Map<String, dynamic>> rows, bool complete})?> queryAll(
    String collection, {
    List<List<dynamic>> where = const [],
    int pageSize = 250,
  }) async {
    final out = <Map<String, dynamic>>[];
    String? afterId;
    for (var page = 0; page < 40; page++) {
      final rows = await _queryPage(
        collection,
        where: where,
        limit: pageSize,
        startAfterId: afterId,
      );
      if (rows == null) {
        if (page == 0) return null;
        return (rows: out, complete: false);
      }
      out.addAll(rows);
      if (rows.length < pageSize) return (rows: out, complete: true);
      final next = '${rows.last['_docId'] ?? ''}';
      if (next.isEmpty || next == afterId) {
        return (rows: out, complete: false);
      }
      afterId = next;
    }
    return (rows: out, complete: false);
  }

  static Future<List<Map<String, dynamic>>?> _queryPage(
    String collection, {
    required List<List<dynamic>> where,
    required int limit,
    String? startAfterId,
  }) async {
    if (isQuotaBlocked) return null;
    const ops = {
      '==': 'EQUAL',
      '<': 'LESS_THAN',
      '<=': 'LESS_THAN_OR_EQUAL',
      '>': 'GREATER_THAN',
      '>=': 'GREATER_THAN_OR_EQUAL',
      'array-contains': 'ARRAY_CONTAINS',
      'in': 'IN',
    };
    final filters = where
        .map((w) => {
              'fieldFilter': {
                'field': {'fieldPath': w[0]},
                'op': ops[w[1]],
                'value': encodeValue(w[2]),
              }
            })
        .toList();
    final sq = <String, dynamic>{
      'from': [
        {'collectionId': collection}
      ],
      if (filters.length == 1) 'where': filters.first,
      if (filters.length > 1)
        'where': {
          'compositeFilter': {'op': 'AND', 'filters': filters}
        },
      'orderBy': [
        {
          'field': {'fieldPath': '__name__'},
          'direction': 'ASCENDING'
        }
      ],
      'limit': limit,
      if (startAfterId != null && startAfterId.isNotEmpty)
        'startAt': {
          'values': [
            {
              'referenceValue':
                  'projects/$projectId/databases/(default)/documents/$collection/$startAfterId'
            }
          ],
          'before': false,
        },
    };
    try {
      final headers = await _headers();
      final res = await _client
          .post(Uri.parse('$_base:runQuery?key=$apiKey'),
              headers: headers, body: jsonEncode({'structuredQuery': sq}))
          .timeout(_timeout);
      _handleResponseCode(res.statusCode, 'queryAll $collection');
      if (res.statusCode != 200) {
        debugPrint(
            'FirestoreRest.queryAll $collection ${res.statusCode}: ${res.body}');
        return null;
      }
      final list = jsonDecode(res.body) as List;
      return list
          .where((e) => e is Map && e['document'] != null)
          .map((e) => _decodeDoc(Map<String, dynamic>.from(e['document'])))
          .toList();
    } catch (e) {
      debugPrint('FirestoreRest.queryAll $collection: $e');
      return null;
    }
  }

  /// `in` sorgusunu 30'arlık parçalara bölerek çalıştırır.
  static Future<List<Map<String, dynamic>>> queryIn(
      String collection, String field, List<String> values) async {
    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < values.length; i += 30) {
      final chunk =
          values.sublist(i, i + 30 > values.length ? values.length : i + 30);
      out.addAll(await query(collection, where: [
        [field, 'in', chunk]
      ]));
    }
    return out;
  }

  /// Alt koleksiyon sorgusu. [parent] örnek: `group_threads/abc`.
  static Future<List<Map<String, dynamic>>> queryUnder(
    String parent,
    String collection, {
    int? limit,
  }) async {
    if (MssqlApiService.handlesCollection('$parent/$collection') &&
        !MssqlApiService.isTemporarilyUnavailable) {
      final rows =
          await MssqlApiService.queryUnder(parent, collection, limit: limit);
      if (rows.isNotEmpty) return rows;
    }
    final key = _cacheKey('$parent/$collection', const [], null, false, limit);
    final cached = _queryCache[key];
    if (cached != null &&
        DateTime.now().difference(cached.at) < _queryCacheTtl) {
      return cached.rows;
    }
    if (isQuotaBlocked) return cached?.rows ?? [];
    final sq = <String, dynamic>{
      'from': [
        {'collectionId': collection}
      ],
      if (limit != null) 'limit': limit,
    };
    try {
      final headers = await _headers();
      final res = await _client
          .post(Uri.parse('$_base/$parent:runQuery?key=$apiKey'),
              headers: headers, body: jsonEncode({'structuredQuery': sq}))
          .timeout(_timeout);
      if (res.statusCode != 200) return [];
      final list = jsonDecode(res.body) as List;
      return list
          .where((e) => e is Map && e['document'] != null)
          .map((e) => _decodeDoc(Map<String, dynamic>.from(e['document'])))
          .toList();
    } catch (e) {
      debugPrint('FirestoreRest.queryUnder $parent/$collection: $e');
      return [];
    }
  }

  // ───────────────────────── Wrapper methods for compatibility ─────────────────────────

  /// Wrapper for getDoc() - provides getDocument() alias for callers expecting this signature
  static Future<Map<String, dynamic>?> getDocument(
      String collection, String id) async {
    return getDoc(collection, id);
  }

  /// Wrapper for setDoc() - provides setDocument() alias for callers expecting this signature
  static Future<bool> setDocument(
      String collection, String id, Map<String, dynamic> data,
      {bool merge = false}) async {
    return setDoc(collection, id, data, merge: merge);
  }

  /// Wrapper for setDoc() with merge - provides updateDocument() alias for callers expecting this signature
  static Future<bool> updateDocument(
      String collection, String id, Map<String, dynamic> data) async {
    return setDoc(collection, id, data, merge: true);
  }
}
