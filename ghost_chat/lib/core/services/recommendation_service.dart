import 'dart:convert';
import 'package:http/http.dart' as http;

/// GHOST CHAT Öneri Motoru İstemcisi (Gorse + pgvector + Redis + Qdrant).
///
/// Sinyal ağırlıkları:
/// - `skip` / `not_interested` (-1)
/// - `click` / `open` (+1)
/// - `watch_75` / `dwell_4s` (+3)
/// - `like` / `comment` / `save` / `share` (+5)
class RecommendationService {
  RecommendationService._();
  static final RecommendationService instance = RecommendationService._();

  static const String _backendBase = String.fromEnvironment(
    'GHOST_BACKEND_URL',
    defaultValue: 'https://ghost-chat-backend.onrender.com',
  );

  String get _baseUrl => '$_backendBase/api/recommendations';

  Future<void> sendFeedback({
    required String userId,
    required String itemId,
    required String signalType,
    String category = 'general',
  }) async {
    try {
      await http
          .post(
            Uri.parse('$_baseUrl/feedback'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'userId': userId,
              'itemId': itemId,
              'signalType': signalType,
              'category': category,
            }),
          )
          .timeout(const Duration(seconds: 4));
    } catch (_) {
      // Best-effort telemetry; never block UI
    }
  }

  Future<List<Map<String, dynamic>>> fetchFeed(
    String userId, {
    int limit = 20,
  }) async {
    try {
      final resp = await http
          .get(Uri.parse('$_baseUrl/feed/$userId?limit=$limit'))
          .timeout(const Duration(seconds: 5));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final raw = data['items'] as List<dynamic>? ?? const [];
        return raw.whereType<Map<String, dynamic>>().toList();
      }
    } catch (_) {}
    return const [];
  }
}
