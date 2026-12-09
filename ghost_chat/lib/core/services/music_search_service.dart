import 'dart:convert';

import 'package:http/http.dart' as http;

/// Durum (hikaye) için seçilen şarkı.
class StoryMusic {
  final String trackId;
  final String title;
  final String artist;
  final String previewUrl;
  final String artworkUrl;

  const StoryMusic({
    required this.trackId,
    required this.title,
    required this.artist,
    required this.previewUrl,
    required this.artworkUrl,
  });

  Map<String, dynamic> toMap() => {
        'trackId': trackId,
        'title': title,
        'artist': artist,
        'previewUrl': previewUrl,
        'artworkUrl': artworkUrl,
      };

  static StoryMusic? fromMap(dynamic raw) {
    if (raw is! Map) return null;
    final preview = '${raw['previewUrl'] ?? ''}'.trim();
    if (!preview.startsWith('https://')) return null;
    return StoryMusic(
      trackId: '${raw['trackId'] ?? ''}',
      title: '${raw['title'] ?? ''}',
      artist: '${raw['artist'] ?? ''}',
      previewUrl: preview,
      artworkUrl: '${raw['artworkUrl'] ?? ''}',
    );
  }
}

/// Apple iTunes Search API ile şarkı arar (anahtarsız, ücretsiz).
/// Önizlemeler ~30 sn, yüksek kaliteli AAC (.m4a); kapaklar 600x600'e yükseltilir.
class MusicSearchService {
  MusicSearchService._();
  static final MusicSearchService instance = MusicSearchService._();

  final Map<String, List<StoryMusic>> _cache = {};

  Future<List<StoryMusic>> search(String query, {String country = 'TR'}) async {
    final q = query.trim();
    if (q.length < 2) return const [];
    final key = '${country.toLowerCase()}|${q.toLowerCase()}';
    final cached = _cache[key];
    if (cached != null) return cached;

    final uri = Uri.https('itunes.apple.com', '/search', {
      'term': q,
      'media': 'music',
      'entity': 'song',
      'limit': '30',
      'country': country,
    });
    try {
      final resp = await http.get(uri).timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return const [];
      final data = jsonDecode(utf8.decode(resp.bodyBytes));
      final results = (data is Map ? data['results'] : null);
      if (results is! List) return const [];
      final out = <StoryMusic>[];
      for (final r in results) {
        if (r is! Map) continue;
        final preview = '${r['previewUrl'] ?? ''}';
        if (!preview.startsWith('http')) continue;
        final art = '${r['artworkUrl100'] ?? r['artworkUrl60'] ?? ''}'
            .replaceAll('100x100bb', '600x600bb')
            .replaceAll('60x60bb', '600x600bb');
        out.add(StoryMusic(
          trackId: '${r['trackId'] ?? ''}',
          title: '${r['trackName'] ?? ''}',
          artist: '${r['artistName'] ?? ''}',
          previewUrl: preview.replaceFirst('http://', 'https://'),
          artworkUrl: art.replaceFirst('http://', 'https://'),
        ));
      }
      if (_cache.length > 50) _cache.clear();
      _cache[key] = out;
      return out;
    } catch (_) {
      return const [];
    }
  }
}
