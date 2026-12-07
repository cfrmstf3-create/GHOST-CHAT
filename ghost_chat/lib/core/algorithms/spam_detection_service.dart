import '../../core/services/app_data_service.dart';

/// Spam ve bot içerik tespiti için algoritmalar.
///
/// Bu servis, feed ve keşfet sayfalarında şüpheli içerikleri filtrelemek için
/// kullanılır. Yalnızca sayılardan oluşan gönderiler, çok kısa içerikler,
/// tekrarlayan karakterler ve sıralı desenler tespit edilir.
class SpamDetectionService {
  SpamDetectionService._();

  /// İçeriğin spam olup olmadığını kontrol eder.
  ///
  /// Şu durumları kontrol eder:
  /// - Yalnızca rakamlardan oluşan içerik (örn: "12345", "999")
  /// - Çok kısa içerik (boşluklar hariç <3 karakter)
  /// - Tekrarlayan karakterler (3+ aynı karakter, örn: "aaa", "!!!")
  /// - Sıralı desenler (123, abc gibi)
  /// - Aşırı özel karakter kullanımı (içeriğin >50%'si)
  static bool isSpamContent(String content) {
    if (content.isEmpty) return false;

    // Boşlukları kaldır ve temizle
    final trimmed = content.trim();
    final noSpaces = trimmed.replaceAll(RegExp(r'\s+'), '');

    // Çok kısa içerik kontrolü (<3 karakter)
    if (noSpaces.length < 3) {
      return true;
    }

    // Yalnızca rakamlardan oluşuyor mu?
    if (RegExp(r'^\d+$').hasMatch(noSpaces)) {
      return true;
    }

    // Tekrarlayan karakterler (3+ aynı karakter)
    // Örn: "aaa", "!!!", "...", "😂😂😂"
    if (RegExp(r'(.)\1{2,}').hasMatch(noSpaces)) {
      return true;
    }

    // Sıralı sayı desenleri (123, 234, 345, vb.)
    if (_hasSequentialNumbers(noSpaces)) {
      return true;
    }

    // Sıralı harf desenleri (abc, bcd, xyz, vb.)
    if (_hasSequentialLetters(noSpaces.toLowerCase())) {
      return true;
    }

    // Aşırı özel karakter kullanımı (>50% özel karakter)
    final specialCharCount =
        noSpaces.replaceAll(RegExp(r'[a-zA-Z0-9\s]'), '').length;
    final ratio = noSpaces.isNotEmpty ? specialCharCount / noSpaces.length : 0;
    if (ratio > 0.5 && noSpaces.length > 3) {
      return true;
    }

    return false;
  }

  /// Kullanıcının bot olup olmadığını tahmin eder (sezgisel).
  ///
  /// Şu özellikleri kontrol eder:
  /// - Kullanıcı adı tamamen rakamlardan oluşuyor mu
  /// - Hesap 24 saatten yeni ve >50 gönderi paylaşmış mı
  /// - Dakikada >1 gönderi ortalaması var mı
  ///
  /// Not: GhostUserModel'de createdAt alanı yoksa sadece username kontrolü yapılır.
  static bool isBotAccount(GhostUserModel user) {
    // Kullanıcı adı tamamen sayılardan oluşuyor mu?
    if (RegExp(r'^\d+$').hasMatch(user.username)) {
      return true;
    }

    // GhostUserModel'de createdAt alanı yok, bu yüzden sadece username ve
    // gönderi sayısına bakabiliriz
    
    // Çok fazla gönderi var mı? (>100 gönderi şüpheli olabilir)
    if (user.postsCount > 100) {
      return true;
    }

    // Doğrulanmamış kullanıcılar için daha katı kontrol
    if (!user.isVerified && user.postsCount > 50) {
      return true;
    }

    return false;
  }

  /// Sıralı sayı desenleri tespit eder (örn: 123, 234, 12345)
  static bool _hasSequentialNumbers(String text) {
    for (int i = 0; i < text.length - 2; i++) {
      final char1 = text.codeUnitAt(i);
      final char2 = text.codeUnitAt(i + 1);
      final char3 = text.codeUnitAt(i + 2);

      // Ardışık sayılar mı? (0-9)
      if (char1 >= 48 && char1 <= 57 && // 0-9
          char2 >= 48 && char2 <= 57 &&
          char3 >= 48 && char3 <= 57) {
        if (char2 == char1 + 1 && char3 == char2 + 1) {
          return true; // 123, 234, 345 gibi
        }
        if (char2 == char1 - 1 && char3 == char2 - 1) {
          return true; // 321, 210 gibi
        }
      }
    }
    return false;
  }

  /// Sıralı harf desenleri tespit eder (örn: abc, bcd, xyz)
  static bool _hasSequentialLetters(String text) {
    for (int i = 0; i < text.length - 2; i++) {
      final char1 = text.codeUnitAt(i);
      final char2 = text.codeUnitAt(i + 1);
      final char3 = text.codeUnitAt(i + 2);

      // Ardışık harfler mi? (a-z)
      if (char1 >= 97 && char1 <= 122 && // a-z
          char2 >= 97 && char2 <= 122 &&
          char3 >= 97 && char3 <= 122) {
        if (char2 == char1 + 1 && char3 == char2 + 1) {
          return true; // abc, bcd, xyz gibi
        }
        if (char2 == char1 - 1 && char3 == char2 - 1) {
          return true; // cba, zyx gibi
        }
      }
    }
    return false;
  }
}
