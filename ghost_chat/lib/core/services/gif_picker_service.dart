import 'dart:convert';

import 'package:http/http.dart' as http;

import '../chat/search_text.dart';

class GifItem {
  final String title;
  final String url;
  final String tag;

  const GifItem({
    required this.title,
    required this.url,
    required this.tag,
  });
}

/// Tenor / Giphy API + yerleşik hızlı tepki GIF kataloğu.
class GifPickerService {
  static const String _tenorKey =
      String.fromEnvironment('GHOST_TENOR_API_KEY', defaultValue: '');

  static const List<GifItem> builtInGifs = [
    GifItem(
      title: 'Alkış / Bravo',
      tag: 'alkış bravo tebrik clap',
      url: 'https://media.giphy.com/media/l3q2XhfQ8oCkm1Ts4/giphy.gif',
    ),
    GifItem(
      title: 'GG / Kazandık',
      tag: 'gg oyun win zafer victory',
      url: 'https://media.giphy.com/media/3o7abKhOpu0NwenH3O/giphy.gif',
    ),
    GifItem(
      title: 'Kahkaha / LOL',
      tag: 'komik gülme lol haha',
      url: 'https://media.giphy.com/media/10JhviFuU2gWD6/giphy.gif',
    ),
    GifItem(
      title: 'Şok / Vay be',
      tag: 'şok wow amazed surprised',
      url: 'https://media.giphy.com/media/5VKbvrjxpVJCM/giphy.gif',
    ),
    GifItem(
      title: 'Ateş / Efsane',
      tag: 'ateş fire efsane lit',
      url: 'https://media.giphy.com/media/l0MYt5jPR6QX5pnqM/giphy.gif',
    ),
    GifItem(
      title: 'Selam / Merhaba',
      tag: 'selam merhaba hello wave',
      url: 'https://media.giphy.com/media/ASd0Ukj0y3qMM/giphy.gif',
    ),
    GifItem(
      title: 'Kodluyor / Hacker',
      tag: 'kod yazılım coding hacker',
      url: 'https://media.giphy.com/media/13HgwGsXF0aiGY/giphy.gif',
    ),
    GifItem(
      title: 'Parti / Kutlama',
      tag: 'parti kutlama party celebrate',
      url: 'https://media.giphy.com/media/26tOZ42Mg6pbTUPHW/giphy.gif',
    ),
  ];

  static Future<List<GifItem>> search(String query) async {
    final q = query.trim();
    if (q.isEmpty) return builtInGifs;
    if (_tenorKey.isNotEmpty) {
      try {
        final uri = Uri.https('tenor.googleapis.com', '/v2/search', {
          'q': q,
          'key': _tenorKey,
          'limit': '12',
          'media_filter': 'tinygif',
        });
        final res = await http.get(uri).timeout(const Duration(seconds: 4));
        if (res.statusCode == 200) {
          final body = jsonDecode(res.body) as Map<String, dynamic>;
          final results = body['results'] as List? ?? const [];
          final parsed = <GifItem>[];
          for (final row in results) {
            final map = row as Map<String, dynamic>;
            final media = map['media_formats'] as Map<String, dynamic>?;
            final tiny = media?['tinygif'] as Map<String, dynamic>?;
            final url = '${tiny?['url'] ?? ''}';
            if (url.isNotEmpty) {
              parsed.add(GifItem(
                title: '${map['content_description'] ?? q}',
                url: url,
                tag: q,
              ));
            }
          }
          if (parsed.isNotEmpty) return parsed;
        }
      } catch (_) {}
    }

    final local = searchBuiltIn(q);
    if (local.isNotEmpty) return local;
    final commons = await _searchCommons(q);
    if (commons.isNotEmpty) return commons;
    return const [];
  }

  static Future<List<GifItem>> _searchCommons(String query) async {
    try {
      final uri = Uri.https('commons.wikimedia.org', '/w/api.php', {
        'action': 'query',
        'format': 'json',
        'generator': 'search',
        'gsrsearch': '$query filemime:image/gif',
        'gsrnamespace': '6',
        'gsrlimit': '12',
        'prop': 'imageinfo',
        'iiprop': 'url|mime',
        'origin': '*',
      });
      final res = await http.get(
        uri,
        headers: const {
          'User-Agent': 'GhostChat/4.4 (https://ghost-chat-ae9f9.web.app)',
          'Accept': 'application/json',
        },
      ).timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) return const [];
      final body = jsonDecode(res.body);
      final queryNode = body is Map ? body['query'] : null;
      final pages = queryNode is Map ? queryNode['pages'] : null;
      if (pages is! Map) return const [];
      final parsed = <GifItem>[];
      for (final row in pages.values) {
        if (row is! Map) continue;
        final info = row['imageinfo'];
        if (info is! List || info.isEmpty || info.first is! Map) continue;
        final first = info.first as Map;
        final mime = '${first['mime'] ?? ''}';
        final url = '${first['url'] ?? ''}';
        if (url.isEmpty) continue;
        if (mime != 'image/gif' && !url.toLowerCase().endsWith('.gif')) {
          continue;
        }
        final title = '${row['title'] ?? query}'.replaceFirst('File:', '');
        parsed.add(GifItem(title: title, url: url, tag: query));
      }
      return parsed;
    } catch (_) {
      return const [];
    }
  }

  /// Yerleşik katalogda Türkçe/aksan duyarsız arama (ör. "alkis" → "Alkış").
  static List<GifItem> searchBuiltIn(String query) {
    final tokens = SearchText.tokens(query);
    if (tokens.isEmpty) return builtInGifs;
    return builtInGifs
        .where((g) => SearchText.matchesAll(tokens, [g.title, g.tag]))
        .toList();
  }
}
