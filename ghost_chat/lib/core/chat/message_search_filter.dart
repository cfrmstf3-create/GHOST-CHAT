import 'search_text.dart';

class ParsedSearchQuery {
  final String? fromUser;
  final bool hasImage;
  final bool hasLink;
  final bool hasFile;
  final DateTime? after;
  final DateTime? before;
  final String freeText;

  const ParsedSearchQuery({
    this.fromUser,
    this.hasImage = false,
    this.hasLink = false,
    this.hasFile = false,
    this.after,
    this.before,
    this.freeText = '',
  });

  /// Hiçbir filtre veya serbest metin içermeyen boş sorgu mu?
  bool get isEmpty =>
      fromUser == null &&
      !hasImage &&
      !hasLink &&
      !hasFile &&
      after == null &&
      before == null &&
      SearchText.tokens(freeText).isEmpty;
}

/// Discord tarzı gelişmiş mesaj arama filtresi:
/// `from:ali has:image has:link has:file after:2026-11-01 before:2026-12-01 kelime`
class MessageSearchFilter {
  /// Türkçe büyük/küçük harf (`İ`/`I`) uyumlu normalleştirme.
  static String normalize(String input) {
    return input
        .replaceAll('İ', 'i')
        .replaceAll('I', 'ı')
        .toLowerCase()
        .replaceAll('\u0307', '');
  }

  static final RegExp _imageUrlPattern = RegExp(
    r'(\!\[|data:image/|\.(png|jpe?g|webp|gif|bmp|avif)(\?|$|[\s\)\]]))',
    caseSensitive: false,
  );

  static ParsedSearchQuery parse(String raw) {
    String? fromUser;
    var hasImage = false;
    var hasLink = false;
    var hasFile = false;
    DateTime? after;
    DateTime? before;
    final free = <String>[];

    for (final part in raw.trim().split(RegExp(r'\s+'))) {
      if (part.isEmpty) continue;
      final lower = normalize(part);
      if (lower.startsWith('from:')) {
        fromUser = normalize(part.substring(5).replaceFirst('@', '').trim());
      } else if (lower == 'has:image' ||
          lower == 'has:görsel' ||
          lower == 'has:gorsel' ||
          lower == 'has:resim' ||
          lower == 'has:foto') {
        hasImage = true;
      } else if (lower == 'has:link' ||
          lower == 'has:url' ||
          lower == 'has:bağlantı' ||
          lower == 'has:baglanti') {
        hasLink = true;
      } else if (lower == 'has:file' || lower == 'has:dosya') {
        hasFile = true;
      } else if (lower.startsWith('after:')) {
        after = DateTime.tryParse(part.substring(6).trim());
      } else if (lower.startsWith('before:')) {
        final rawDate = part.substring(7).trim();
        final parsed = DateTime.tryParse(rawDate);
        if (parsed != null) {
          // Yalnızca tarih (YYYY-MM-DD) verilmişse o günün tamamını dahil et.
          before = rawDate.length == 10
              ? DateTime(
                  parsed.year, parsed.month, parsed.day, 23, 59, 59, 999)
              : parsed;
        }
      } else {
        free.add(lower);
      }
    }

    return ParsedSearchQuery(
      fromUser: (fromUser != null && fromUser.isNotEmpty) ? fromUser : null,
      hasImage: hasImage,
      hasLink: hasLink,
      hasFile: hasFile,
      after: after,
      before: before,
      freeText: free.join(' '),
    );
  }

  static bool matches({
    required ParsedSearchQuery query,
    required String senderUsername,
    required String text,
    required DateTime timestamp,
    String senderDisplayName = '',
  }) {
    if (query.fromUser != null &&
        !SearchText.matchesAll(
          SearchText.tokens(query.fromUser),
          [senderUsername, senderDisplayName],
        )) {
      return false;
    }
    final lowerText = normalize(text);
    if (query.hasImage && !_imageUrlPattern.hasMatch(lowerText)) {
      return false;
    }
    if (query.hasLink &&
        !lowerText.contains('https://') &&
        !lowerText.contains('http://')) {
      return false;
    }
    if (query.hasFile &&
        !lowerText.startsWith('[dosya:') &&
        !lowerText.contains('[dosya:')) {
      return false;
    }
    if (query.after != null && timestamp.isBefore(query.after!)) {
      return false;
    }
    if (query.before != null && timestamp.isAfter(query.before!)) {
      return false;
    }
    if (query.freeText.isNotEmpty &&
        !SearchText.matchesAll(SearchText.tokens(query.freeText), [text])) {
      return false;
    }
    return true;
  }

  /// Mesajın belirli bir kullanıcıyı (`@username`, `@everyone`, `@herkes`)
  /// etiketleyip etiketlemediğini denetler.
  static bool mentionsUser(String text, String username) {
    final lower = normalize(text);
    if (lower.contains('@everyone') || lower.contains('@herkes')) return true;
    final clean = normalize(username.trim());
    if (clean.isEmpty) return false;
    final pattern = RegExp(
      '(^|[^\\w.])@${RegExp.escape(clean)}(?=\\s|\$|[^\\w.])',
    );
    return pattern.hasMatch(lower);
  }
}
