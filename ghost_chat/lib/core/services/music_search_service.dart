import 'dart:convert';

import 'package:http/http.dart' as http;

/// Durum (hikaye) için seçilen şarkı.
class StoryMusic {
  final String trackId;
  final String title;
  final String artist;
  final String previewUrl;
  final String artworkUrl;
  final String openUrl;

  const StoryMusic({
    required this.trackId,
    required this.title,
    required this.artist,
    required this.previewUrl,
    required this.artworkUrl,
    this.openUrl = '',
  });

  bool get hasPreview => previewUrl.isNotEmpty;

  Map<String, dynamic> toMap() => {
        'trackId': trackId,
        'title': title,
        'artist': artist,
        'previewUrl': previewUrl,
        'artworkUrl': artworkUrl,
        if (openUrl.isNotEmpty) 'openUrl': openUrl,
      };

  static StoryMusic? fromMap(dynamic raw) {
    if (raw is! Map) return null;
    final preview = '${raw['previewUrl'] ?? ''}'.trim();
    final open = '${raw['openUrl'] ?? ''}'.trim();
    if (!preview.startsWith('https://') && !open.startsWith('https://')) {
      return null;
    }
    return StoryMusic(
      trackId: '${raw['trackId'] ?? ''}',
      title: '${raw['title'] ?? ''}',
      artist: '${raw['artist'] ?? ''}',
      previewUrl: preview,
      artworkUrl: '${raw['artworkUrl'] ?? ''}',
      openUrl: open,
    );
  }
}

/// Çift motorlu global müzik arama servisi (anahtarsız, %100 ücretsiz):
/// - Deezer Public API (120M+ parça · global + Türkçe · HD kapak · 30sn MP3)
/// - Apple iTunes Search API (TR + US Global · 100M+ parça · 600x600 kapak · AAC)
/// İki kaynak paralel aranır ve tekrarlar akıllıca temizlenir.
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

    final results = await Future.wait<List<StoryMusic>>([
      _searchItunes(q, country: country),
      if (country.toUpperCase() != 'US') _searchItunes(q, country: 'US'),
      _searchDeezer(q),
    ]);

    final seen = <String>{};
    final merged = <StoryMusic>[];
    for (final list in results) {
      for (final m in list) {
        final sig =
            '${m.title.toLowerCase().trim()}|${m.artist.toLowerCase().trim()}';
        if (m.title.isEmpty || m.previewUrl.isEmpty || !seen.add(sig)) {
          continue;
        }
        merged.add(m);
        if (merged.length >= 45) break;
      }
      if (merged.length >= 45) break;
    }

    if (_cache.length > 80) _cache.clear();
    if (merged.isNotEmpty) _cache[key] = merged;
    return merged;
  }

  Future<List<StoryMusic>> _searchDeezer(String q) async {
    final uri = Uri.https('api.deezer.com', '/search', {
      'q': q,
      'limit': '25',
    });
    try {
      final resp = await http.get(uri).timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return const [];
      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      final items = decoded is Map ? decoded['data'] : null;
      if (items is! List) return const [];
      final out = <StoryMusic>[];
      for (final item in items) {
        if (item is! Map) continue;
        final preview = '${item['preview'] ?? ''}'.trim();
        if (!preview.startsWith('http')) continue;
        final artistMap = item['artist'];
        final albumMap = item['album'];
        final artistName =
            artistMap is Map ? '${artistMap['name'] ?? ''}' : '';
        final cover = albumMap is Map
            ? '${albumMap['cover_big'] ?? albumMap['cover_medium'] ?? albumMap['cover'] ?? ''}'
            : '';
        out.add(StoryMusic(
          trackId: 'dz_${item['id'] ?? ''}',
          title: '${item['title'] ?? ''}',
          artist: artistName,
          previewUrl: preview.replaceFirst('http://', 'https://'),
          artworkUrl: cover.replaceFirst('http://', 'https://'),
          openUrl: '${item['link'] ?? ''}'.replaceFirst('http://', 'https://'),
        ));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<List<StoryMusic>> _searchItunes(
    String q, {
    required String country,
  }) async {
    final uri = Uri.https('itunes.apple.com', '/search', {
      'term': q,
      'media': 'music',
      'entity': 'song',
      'limit': '25',
      'country': country,
    });
    try {
      final resp = await http.get(uri).timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return const [];
      final data = jsonDecode(utf8.decode(resp.bodyBytes));
      final results = data is Map ? data['results'] : null;
      if (results is! List) return const [];
      final out = <StoryMusic>[];
      for (final r in results) {
        if (r is! Map) continue;
        final preview = '${r['previewUrl'] ?? ''}'.trim();
        if (!preview.startsWith('http')) continue;
        final art = '${r['artworkUrl100'] ?? r['artworkUrl60'] ?? ''}'
            .replaceAll('100x100bb', '600x600bb')
            .replaceAll('60x60bb', '600x600bb');
        out.add(StoryMusic(
          trackId: 'it_${r['trackId'] ?? ''}',
          title: '${r['trackName'] ?? ''}',
          artist: '${r['artistName'] ?? ''}',
          previewUrl: preview.replaceFirst('http://', 'https://'),
          artworkUrl: art.replaceFirst('http://', 'https://'),
          openUrl:
              '${r['trackViewUrl'] ?? ''}'.replaceFirst('http://', 'https://'),
        ));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }
}
