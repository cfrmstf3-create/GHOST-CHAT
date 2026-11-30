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
}

/// Discord tarzı gelişmiş mesaj arama filtresi:
/// `from:ali has:image has:link has:file after:2026-11-01 before:2026-12-01 kelime`
class MessageSearchFilter {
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
      final lower = part.toLowerCase();
      if (lower.startsWith('from:')) {
        fromUser = part.substring(5).replaceFirst('@', '').trim().toLowerCase();
      } else if (lower == 'has:image' || lower == 'has:görsel') {
        hasImage = true;
      } else if (lower == 'has:link') {
        hasLink = true;
      } else if (lower == 'has:file' || lower == 'has:dosya') {
        hasFile = true;
      } else if (lower.startsWith('after:')) {
        after = DateTime.tryParse(part.substring(6));
      } else if (lower.startsWith('before:')) {
        before = DateTime.tryParse(part.substring(7));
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
  }) {
    if (query.fromUser != null &&
        !senderUsername.toLowerCase().contains(query.fromUser!)) {
      return false;
    }
    final lowerText = text.toLowerCase();
    if (query.hasImage &&
        !lowerText.contains('![') &&
        !lowerText.contains('.png') &&
        !lowerText.contains('.jpg') &&
        !lowerText.contains('.webp')) {
      return false;
    }
    if (query.hasLink &&
        !lowerText.contains('https://') &&
        !lowerText.contains('http://')) {
      return false;
    }
    if (query.hasFile && !lowerText.startsWith('[dosya:')) {
      return false;
    }
    if (query.after != null && timestamp.isBefore(query.after!)) {
      return false;
    }
    if (query.before != null && timestamp.isAfter(query.before!)) {
      return false;
    }
    if (query.freeText.isNotEmpty && !lowerText.contains(query.freeText)) {
      return false;
    }
    return true;
  }

  /// Mesajın belirli bir kullanıcıyı (`@username`, `@everyone`, `@herkes`)
  /// etiketleyip etiketlemediğini denetler.
  static bool mentionsUser(String text, String username) {
    final lower = text.toLowerCase();
    if (lower.contains('@everyone') || lower.contains('@herkes')) return true;
    final clean = username.trim().toLowerCase();
    if (clean.isEmpty) return false;
    return lower.contains('@$clean');
  }
}
