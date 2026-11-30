import 'input_sanitizer.dart';

/// Sunucu ayarı, rol ve bot işlemlerinin ortak kuralları.
class ServerAdminPolicy {
  ServerAdminPolicy._();

  static const int maxRoles = 12;
  static const int maxBots = 5;
  static const int maxNameLength = 32;

  static bool isOwner(String ownerId, String uid) =>
      ownerId.isNotEmpty && ownerId == uid;

  /// Görünen ad. Boş veya tehlikeli karakter varsa null.
  static String? cleanName(String raw) {
    var s = raw.trim();
    s = s.replaceAll(InputSanitizer.controlChars, '');
    s = s.replaceAll(InputSanitizer.bidiChars, '');
    s = s.replaceAll(RegExp(r'[<>`]'), '');
    if (s.length > maxNameLength) s = s.substring(0, maxNameLength);
    if (s.length < 2) return null;
    return s;
  }
}
