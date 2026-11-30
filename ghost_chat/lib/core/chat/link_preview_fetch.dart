import 'dart:convert';

import '../security/pinned_http_client.dart';
import 'link_preview.dart';

class LinkPreviewFetch {
  static final _cache = <String, LinkPreview?>{};

  static Future<LinkPreview?> load(String text) async {
    final url = LinkPreviewParser.firstUrl(text);
    if (url == null) return null;
    if (_cache.containsKey(url)) return _cache[url];
    try {
      final res = await SecureHttp.client
          .get(Uri.parse(url), headers: {'Accept': 'text/html'})
          .timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) {
        _cache[url] = null;
        return null;
      }
      final body = utf8.decode(res.bodyBytes.take(80000).toList(), allowMalformed: true);
      final preview = LinkPreviewParser.fromHtml(url, body);
      _cache[url] = preview;
      return preview;
    } catch (_) {
      _cache[url] = null;
      return null;
    }
  }
}
