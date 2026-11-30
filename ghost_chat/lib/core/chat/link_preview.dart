/// Mesajdaki ilk güvenli https bağlantısı ve sayfa başlığı.
class LinkPreview {
  final String url;
  final String title;
  final String description;

  const LinkPreview({
    required this.url,
    required this.title,
    this.description = '',
  });
}

class LinkPreviewParser {
  static final _url = RegExp(r'https://[^\s<>)\]]+');
  static final _title = RegExp(
    '''<meta[^>]+property=["']og:title["'][^>]+content=["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final _titleAlt = RegExp(
    '''<meta[^>]+content=["']([^"']+)["'][^>]+property=["']og:title["']''',
    caseSensitive: false,
  );
  static final _desc = RegExp(
    '''<meta[^>]+property=["']og:description["'][^>]+content=["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final _descAlt = RegExp(
    '''<meta[^>]+content=["']([^"']+)["'][^>]+property=["']og:description["']''',
    caseSensitive: false,
  );
  static final _htmlTitle = RegExp(
    r'<title[^>]*>([^<]{1,140})</title>',
    caseSensitive: false,
  );

  static String? firstUrl(String text) {
    final match = _url.firstMatch(text);
    if (match == null) return null;
    final raw = match.group(0)!;
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.host.isEmpty || !isPublicHost(uri.host)) return null;
    return uri.toString();
  }

  static bool isPublicHost(String host) {
    final name = host.toLowerCase();
    if (name == 'localhost' ||
        name.endsWith('.local') ||
        name.endsWith('.internal') ||
        name == 'metadata.google.internal') {
      return false;
    }
    final ip = InternetAddressTry.parse(name);
    if (ip == null) return true;
    return !ip.isPrivate;
  }

  static LinkPreview? fromHtml(String url, String html) {
    String pick(RegExp a, RegExp b) {
      final first = a.firstMatch(html)?.group(1) ?? b.firstMatch(html)?.group(1) ?? '';
      return _decode(first).trim();
    }

    var title = pick(_title, _titleAlt);
    if (title.isEmpty) title = _decode(_htmlTitle.firstMatch(html)?.group(1) ?? '').trim();
    if (title.isEmpty) return null;
    final description = pick(_desc, _descAlt);
    return LinkPreview(
      url: url,
      title: title.length > 140 ? title.substring(0, 140) : title,
      description: description.length > 180 ? description.substring(0, 180) : description,
    );
  }

  static String _decode(String raw) {
    return raw
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }
}

class InternetAddressTry {
  final List<int> bytes;
  InternetAddressTry(this.bytes);

  bool get isPrivate {
    if (bytes.length == 4) {
      final a = bytes[0];
      final b = bytes[1];
      if (a == 10 || a == 127 || a == 0) return true;
      if (a == 169 && b == 254) return true;
      if (a == 172 && b >= 16 && b <= 31) return true;
      if (a == 192 && b == 168) return true;
      if (a == 100 && b >= 64 && b <= 127) return true;
    }
    return false;
  }

  static InternetAddressTry? parse(String host) {
    final parts = host.split('.');
    if (parts.length != 4) return null;
    final bytes = <int>[];
    for (final part in parts) {
      final n = int.tryParse(part);
      if (n == null || n < 0 || n > 255) return null;
      bytes.add(n);
    }
    return InternetAddressTry(bytes);
  }
}
