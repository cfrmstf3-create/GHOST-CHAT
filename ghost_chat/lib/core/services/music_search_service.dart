import 'dart:convert';

import 'package:flutter/foundation.dart';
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
    required this.openUrl,
  });

  bool get hasPreview => previewUrl.startsWith('https://');

  Map<String, dynamic> toMap() => {
        'trackId': trackId,
        'title': title,
        'artist': artist,
        'previewUrl': previewUrl,
        'artworkUrl': artworkUrl,
        'openUrl': openUrl,
      };

  static String spotifySearchUrl(String title, String artist) {
    final q = Uri.encodeComponent('$title $artist'.trim());
    return 'https://open.spotify.com/search/$q';
  }

  static StoryMusic? fromMap(dynamic raw) {
    if (raw is! Map) return null;
    final title = '${raw['title'] ?? ''}'.trim();
    if (title.isEmpty) return null;
    final artist = '${raw['artist'] ?? ''}'.trim();
    final preview = _https('${raw['previewUrl'] ?? ''}');
    final open = _https('${raw['openUrl'] ?? ''}');
    return StoryMusic(
      trackId: '${raw['trackId'] ?? ''}',
      title: title,
      artist: artist,
      previewUrl: preview,
      artworkUrl: _https('${raw['artworkUrl'] ?? ''}'),
      openUrl: open.isNotEmpty ? open : spotifySearchUrl(title, artist),
    );
  }

  static String _https(String raw) {
    final value = raw.trim();
    if (value.startsWith('http://')) {
      return value.replaceFirst('http://', 'https://');
    }
    return value.startsWith('https://') ? value : '';
  }
}

/// Deezer ve iTunes araması. Anahtar gerekmez.
/// 30 saniyelik önizleme varsa uygulamada çalar; tam parça Spotify aramasında açılır.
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

    try {
      final batches = await Future.wait([
        _getJson(Uri.https('api.deezer.com', '/search', {
          'q': q,
          'limit': '50',
        })),
        _getJson(Uri.https('itunes.apple.com', '/search', {
          'term': q,
          'media': 'music',
          'entity': 'song',
          'limit': '40',
          'country': country,
        })),
        if (country.toUpperCase() != 'US')
          _getJson(Uri.https('itunes.apple.com', '/search', {
            'term': q,
            'media': 'music',
            'entity': 'song',
            'limit': '40',
            'country': 'US',
          })),
      ]);
      final merged = mergeTracks([
        tracksFromDeezer(batches[0]),
        tracksFromItunes(batches[1]),
        if (batches.length > 2) tracksFromItunes(batches[2]),
      ]);
      if (_cache.length > 40) _cache.clear();
      _cache[key] = merged;
      return merged;
    } catch (_) {
      return const [];
    }
  }

  Future<dynamic> _getJson(Uri uri) async {
    final resp = await http.get(
      uri,
      headers: const {
        'User-Agent': 'GhostChat/4.4 (https://ghost-chat-ae9f9.web.app)',
        'Accept': 'application/json',
      },
    ).timeout(const Duration(seconds: 8));
    if (resp.statusCode != 200) return null;
    return jsonDecode(utf8.decode(resp.bodyBytes));
  }

  @visibleForTesting
  static List<StoryMusic> tracksFromDeezer(dynamic body) {
    final rows = body is Map ? body['data'] : null;
    if (rows is! List) return const [];
    final out = <StoryMusic>[];
    for (final row in rows) {
      if (row is! Map) continue;
      final title = '${row['title'] ?? ''}'.trim();
      if (title.isEmpty) continue;
      final artistMap = row['artist'];
      final album = row['album'];
      final artist = artistMap is Map ? '${artistMap['name'] ?? ''}'.trim() : '';
      final art = album is Map
          ? '${album['cover_xl'] ?? album['cover_big'] ?? album['cover_medium'] ?? ''}'
          : '';
      out.add(StoryMusic(
        trackId: 'dz_${row['id'] ?? title}',
        title: title,
        artist: artist,
        previewUrl: StoryMusic._https('${row['preview'] ?? ''}'),
        artworkUrl: StoryMusic._https(art),
        openUrl: StoryMusic.spotifySearchUrl(title, artist),
      ));
    }
    return out;
  }

  @visibleForTesting
  static List<StoryMusic> tracksFromItunes(dynamic body) {
    final rows = body is Map ? body['results'] : null;
    if (rows is! List) return const [];
    final out = <StoryMusic>[];
    for (final row in rows) {
      if (row is! Map) continue;
      final title = '${row['trackName'] ?? ''}'.trim();
      if (title.isEmpty) continue;
      final artist = '${row['artistName'] ?? ''}'.trim();
      final art = '${row['artworkUrl100'] ?? row['artworkUrl60'] ?? ''}'
          .replaceAll('100x100bb', '600x600bb')
          .replaceAll('60x60bb', '600x600bb');
      out.add(StoryMusic(
        trackId: 'it_${row['trackId'] ?? title}',
        title: title,
        artist: artist,
        previewUrl: StoryMusic._https('${row['previewUrl'] ?? ''}'),
        artworkUrl: StoryMusic._https(art),
        openUrl: StoryMusic.spotifySearchUrl(title, artist),
      ));
    }
    return out;
  }

  @visibleForTesting
  static List<StoryMusic> mergeTracks(List<List<StoryMusic>> groups) {
    final merged = <String, StoryMusic>{};
    for (final group in groups) {
      for (final item in group) {
        final key =
            '${item.title.toLowerCase()}|${item.artist.toLowerCase()}';
        final existing = merged[key];
        if (existing == null ||
            (!existing.hasPreview && item.hasPreview)) {
          merged[key] = item;
        }
      }
    }
    return merged.values.toList();
  }
}
