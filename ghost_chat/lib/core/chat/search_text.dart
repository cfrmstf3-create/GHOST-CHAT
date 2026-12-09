/// Uygulama genelinde kullanılan arama metni katlama ve eşleştirme yardımcıları.
///
/// Türkçe büyük/küçük harf (`İ/I/ı/i`) ve aksan farklarından bağımsız arama
/// yapar: `isik`, `IŞIK`, `Işık` ve `ışık` aynı sonucu verir. Çok kelimeli
/// sorgularda her kelimenin alanlardan en az birinde geçmesi yeterlidir;
/// kelime sırası önemli değildir.
class SearchText {
  SearchText._();

  static const Map<int, String> _foldMap = {
    0x0131: 'i', // ı
    0x0130: 'i', // İ
    0x0049: 'i', // I
    0x015F: 's', // ş
    0x015E: 's', // Ş
    0x011F: 'g', // ğ
    0x011E: 'g', // Ğ
    0x00E7: 'c', // ç
    0x00C7: 'c', // Ç
    0x00F6: 'o', // ö
    0x00D6: 'o', // Ö
    0x00FC: 'u', // ü
    0x00DC: 'u', // Ü
    0x00E2: 'a', // â
    0x00C2: 'a', // Â
    0x00E0: 'a', // à
    0x00E1: 'a', // á
    0x00E4: 'a', // ä
    0x00E3: 'a', // ã
    0x00E5: 'a', // å
    0x00EE: 'i', // î
    0x00CE: 'i', // Î
    0x00EC: 'i', // ì
    0x00ED: 'i', // í
    0x00EF: 'i', // ï
    0x00FB: 'u', // û
    0x00DB: 'u', // Û
    0x00F9: 'u', // ù
    0x00FA: 'u', // ú
    0x00E9: 'e', // é
    0x00E8: 'e', // è
    0x00EA: 'e', // ê
    0x00EB: 'e', // ë
    0x00F3: 'o', // ó
    0x00F2: 'o', // ò
    0x00F4: 'o', // ô
    0x00F5: 'o', // õ
    0x00F1: 'n', // ñ
    0x00DF: 'ss', // ß
  };

  static final Map<String, String> _cache = <String, String>{};
  static const int _cacheLimit = 6000;
  static const int _cacheableLength = 600;

  static bool _isCombiningMark(int rune) =>
      (rune >= 0x0300 && rune <= 0x036F) || rune == 0x200B || rune == 0xFEFF;

  static bool _isSpace(int rune) =>
      rune == 0x20 ||
      rune == 0x09 ||
      rune == 0x0A ||
      rune == 0x0D ||
      rune == 0xA0 ||
      rune == 0x2009 ||
      rune == 0x202F;

  /// Metni küçük harfe çevirir, Türkçe ve Latin aksanlarını temel harfe
  /// indirger ve boşlukları tek boşluğa daraltır.
  static String fold(String? input) {
    if (input == null || input.isEmpty) return '';
    final cacheable = input.length <= _cacheableLength;
    if (cacheable) {
      final hit = _cache[input];
      if (hit != null) return hit;
    }

    final out = StringBuffer();
    var pendingSpace = false;
    for (final rune in input.runes) {
      if (_isCombiningMark(rune)) continue;
      if (_isSpace(rune)) {
        pendingSpace = out.isNotEmpty;
        continue;
      }
      if (pendingSpace) {
        out.write(' ');
        pendingSpace = false;
      }
      final mapped = _foldMap[rune];
      if (mapped != null) {
        out.write(mapped);
        continue;
      }
      final lower = String.fromCharCode(rune).toLowerCase();
      for (final lr in lower.runes) {
        if (_isCombiningMark(lr)) continue;
        out.write(_foldMap[lr] ?? String.fromCharCode(lr));
      }
    }
    final result = out.toString();

    if (cacheable) {
      if (_cache.length >= _cacheLimit) _cache.clear();
      _cache[input] = result;
    }
    return result;
  }

  /// Sorguyu katlanmış anahtar kelimelere böler. Kelime başındaki `@` ve `#`
  /// işaretleri atılır; böylece `@ali` ve `#genel` de doğal biçimde eşleşir.
  static List<String> tokens(String? query) {
    final folded = fold(query);
    if (folded.isEmpty) return const [];
    final out = <String>[];
    for (final raw in folded.split(' ')) {
      var t = raw;
      while (t.startsWith('@') || t.startsWith('#')) {
        t = t.substring(1);
      }
      if (t.isNotEmpty && !out.contains(t)) out.add(t);
    }
    return out;
  }

  /// Sorgu, anlamlı bir arama terimi içeriyor mu?
  static bool hasQuery(String? query) => tokens(query).isNotEmpty;

  /// Firestore'da `username_lower` / `fullName_lower` nasıl yazıldıysa öyle
  /// ön ek. `toLowerCase` Türkçe harfi korur (`Işık` → `ışık`). Katlanmış
  /// jeton (`isik`) bu alana yazılmaz.
  static String? storedLowerPrefix(String? query) {
    if (query == null) return null;
    final parts = query.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) return null;
    var word = parts.first;
    while (word.startsWith('@') || word.startsWith('#')) {
      if (word.length == 1) return null;
      word = word.substring(1);
    }
    if (word.isEmpty) return null;
    return word.toLowerCase();
  }

  /// Firestore `array-contains` araması için katlanmış kelimeler ve kısa
  /// ön ekleri. `ışık` yazan biri `isik` ve `isi` ile de bulunur.
  static List<String> indexTokens(Iterable<String?> fields, {int max = 40}) {
    final out = <String>[];
    void add(String token) {
      if (token.length < 2 || out.length >= max || out.contains(token)) return;
      out.add(token);
    }

    for (final field in fields) {
      for (final raw in fold(field).split(' ')) {
        var word = raw;
        while (word.startsWith('@') || word.startsWith('#')) {
          word = word.substring(1);
        }
        if (word.length < 2) continue;
        add(word);
        final cap = word.length < 8 ? word.length : 8;
        for (var i = 2; i < cap; i++) {
          add(word.substring(0, i));
        }
      }
    }
    return out;
  }

  /// Her anahtar kelime [fields] alanlarından en az birinde geçiyorsa `true`.
  /// Kelime listesi boşsa her şey eşleşir.
  static bool matchesAll(List<String> queryTokens, Iterable<String?> fields) {
    if (queryTokens.isEmpty) return true;
    final haystack = <String>[];
    for (final f in fields) {
      if (f == null || f.isEmpty) continue;
      final folded = fold(f);
      if (folded.isNotEmpty) haystack.add(folded);
    }
    if (haystack.isEmpty) return false;
    for (final t in queryTokens) {
      var found = false;
      for (final h in haystack) {
        if (h.contains(t)) {
          found = true;
          break;
        }
      }
      if (!found) return false;
    }
    return true;
  }

  /// [query] metnini ayrıştırıp [fields] ile eşleştirir.
  static bool matches(String? query, Iterable<String?> fields) =>
      matchesAll(tokens(query), fields);

  /// Sonuç sıralaması için alaka puanı. Tam eşleşme, baştan eşleşme ve
  /// kelime başı eşleşmesi düz "içerir" eşleşmesinden önce gelir.
  /// [primary] alanlar (ör. kullanıcı adı) ikincil alanlardan ağır basar.
  static int score(
    List<String> queryTokens, {
    Iterable<String?> primary = const [],
    Iterable<String?> secondary = const [],
  }) {
    if (queryTokens.isEmpty) return 0;
    final whole = queryTokens.join(' ');
    var total = 0;

    int fieldScore(String folded, int weight) {
      if (folded.isEmpty) return 0;
      var s = 0;
      if (folded == whole) {
        s += 120;
      } else if (folded.startsWith(whole)) {
        s += 70;
      }
      for (final t in queryTokens) {
        if (folded == t) {
          s += 40;
        } else if (folded.startsWith(t)) {
          s += 25;
        } else if (_wordStart(folded, t)) {
          s += 15;
        } else if (folded.contains(t)) {
          s += 5;
        }
      }
      return s * weight;
    }

    for (final f in primary) {
      total += fieldScore(fold(f), 2);
    }
    for (final f in secondary) {
      total += fieldScore(fold(f), 1);
    }
    return total;
  }

  static bool _wordStart(String haystack, String token) {
    var index = haystack.indexOf(token);
    while (index > 0) {
      final prev = haystack.codeUnitAt(index - 1);
      // boşluk, _, ., -, @, #
      if (prev == 0x20 ||
          prev == 0x5F ||
          prev == 0x2E ||
          prev == 0x2D ||
          prev == 0x40 ||
          prev == 0x23) {
        return true;
      }
      index = haystack.indexOf(token, index + 1);
    }
    return index == 0;
  }
}
