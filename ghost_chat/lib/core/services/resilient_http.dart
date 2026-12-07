import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

class _CacheEntry {
  final http.Response response;
  final DateTime expiresAt;
  const _CacheEntry(this.response, this.expiresAt);
}

/// Akıcı ve kopmalara dayanıklı HTTP istemcisi:
/// - Geçici ağ kopmalarında (SocketException / Timeout / 5xx) üstel bekleme ile otomatik yeniden dener.
/// - GET istekleri için kısa süreli bellek önbelleği + ağ kesilince bayat (stale) önbellek fallback'i sunar.
class ResilientHttp {
  ResilientHttp._();
  static final ResilientHttp instance = ResilientHttp._();

  final Map<String, _CacheEntry> _getCache = {};

  Future<http.Response> get(
    Uri uri, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 6),
    Duration cacheTtl = const Duration(seconds: 15),
    int maxRetries = 2,
  }) async {
    final key = uri.toString();
    final now = DateTime.now();
    final cached = _getCache[key];
    if (cached != null && now.isBefore(cached.expiresAt)) {
      return cached.response;
    }

    Object? lastError;
    for (var attempt = 0; attempt <= maxRetries; attempt++) {
      try {
        final resp = await http.get(uri, headers: headers).timeout(timeout);
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          if (_getCache.length > 100) _getCache.clear();
          _getCache[key] = _CacheEntry(resp, now.add(cacheTtl));
          return resp;
        }
        if (resp.statusCode < 500 || attempt == maxRetries) {
          return resp;
        }
      } on SocketException catch (e) {
        lastError = e;
      } on TimeoutException catch (e) {
        lastError = e;
      } catch (e) {
        lastError = e;
        if (attempt == maxRetries) break;
      }
      await Future<void>.delayed(Duration(milliseconds: 300 * (1 << attempt)));
    }

    // Ağ tamamen koptuysa bayat önbellek varsa onu döndür (boş ekran yerine)
    if (cached != null) return cached.response;
    throw lastError ?? Exception('ResilientHttp GET failed: $uri');
  }

  void clearCache() => _getCache.clear();
}
