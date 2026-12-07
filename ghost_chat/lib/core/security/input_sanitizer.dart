import 'dart:io';
import 'dart:typed_data';
import 'package:mime/mime.dart';
import 'url_security_service.dart';

/// Kullanıcı girdilerini temizleme ve dosya güvenliği yardımcıları.
class InputSanitizer {
  InputSanitizer._();

  /// Tek mesaj için üst sınır (sunucu kuralları da bunu zorlar).
  static const int maxMessageLength = 4000;

  static final RegExp _htmlTag = RegExp(r'<\/?[a-zA-Z!][^>]*>');
  static final RegExp _dangerousBlocks = RegExp(
    r'<(script|style|iframe|object|embed|svg|math)[\s\S]*?<\/\1\s*>',
    caseSensitive: false,
  );
  // C0/C1 kontrol karakterleri (\n ve \t hariç)
  static final RegExp controlChars =
      RegExp(r'[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F-\u009F]');
  // Bidi override (U+202A-U+202E, U+2066-U+2069) Trojan Source ve
  // dosya adı sahteciliği saldırılarını engeller.
  static final RegExp bidiChars =
      RegExp(r'[\u202A-\u202E\u2066-\u2069\u200E\u200F]');
  static final RegExp _controlChars = controlChars;
  static final RegExp _bidi = bidiChars;

  /// Mesaj gönderilmeden ve gösterilmeden önce uygulanır.
  static String sanitizeMessage(String input) {
    var s = input;
    s = s.replaceAll(_dangerousBlocks, '');
    s = s.replaceAll(_htmlTag, '');
    s = s.replaceAll(_controlChars, '');
    s = s.replaceAll(_bidi, '');
    // Markdown içinde ham HTML entity'leri ile gizlenen script denemeleri
    s = s.replaceAll(RegExp(r'&#x?[0-9a-fA-F]+;?'), '');
    if (s.length > maxMessageLength) s = s.substring(0, maxMessageLength);
    return s.trim();
  }

  /// Bağlantının açılmasına izin verilen güvenli şemalar.
  static const Set<String> _safeSchemes = {'https', 'http', 'mailto'};

  /// `javascript:`, `file:`, `data:`, `vbscript:`, özel URI şemaları
  /// (ör. `ms-msdt:`, `steam://`) engellenir.
  /// Ayrıca yerel blacklist kontrolü yapılır.
  static Uri? safeLink(String? href) {
    if (href == null) return null;
    final trimmed = href.trim().replaceAll(_controlChars, '').replaceAll(_bidi, '');
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme) return null;
    if (!_safeSchemes.contains(uri.scheme.toLowerCase())) return null;
    if ((uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isEmpty) {
      return null;
    }
    
    // Yerel blacklist kontrolü (senkron)
    if (UrlSecurityService.isBlacklisted(uri)) {
      return null;
    }
    
    return uri;
  }
}

/// Dosya yükleme / indirme güvenliği.
class FileSecurity {
  FileSecurity._();

  static const int maxImageBytes = 8 * 1024 * 1024; // 8 MB
  static const int maxVideoBytes = 50 * 1024 * 1024; // 50 MB
  static const int maxDocumentBytes = 10 * 1024 * 1024; // 10 MB

  static const Set<String> allowedImageExtensions = {
    'png', 'jpg', 'jpeg', 'gif', 'webp',
  };

  static const Set<String> allowedVideoExtensions = {
    'mp4', 'mkv', 'mov', 'webm', 'avi',
  };

  static const Set<String> allowedDocumentExtensions = {
    'pdf', 'doc', 'docx', 'txt', 'xls', 'xlsx', 'ppt', 'pptx',
    'zip', 'rar', '7z',
  };

  /// Açılmadan önce uyarı gösterilmesi gereken çalıştırılabilir uzantılar.
  static const Set<String> dangerousExtensions = {
    'exe', 'msi', 'bat', 'cmd', 'com', 'scr', 'pif', 'ps1', 'psm1', 'vbs',
    'vbe', 'js', 'jse', 'wsf', 'wsh', 'hta', 'cpl', 'msc', 'jar', 'lnk',
    'reg', 'dll', 'sys', 'sh', 'bash', 'zsh', 'run', 'bin', 'appimage',
    'deb', 'rpm', 'py', 'pl', 'rb', 'desktop', 'iso', 'img', 'apk',
  };

  static String extensionOf(String path) {
    final name = path.split(RegExp(r'[\\/]')).last.toLowerCase();
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot + 1);
  }

  static bool isDangerous(String path) =>
      dangerousExtensions.contains(extensionOf(path));

  static bool archiveHeaderOk(String ext, List<int> header) {
    if (ext == 'zip') {
      return header.length >= 4 &&
          header[0] == 0x50 &&
          header[1] == 0x4B &&
          (header[2] == 0x03 || header[2] == 0x05 || header[2] == 0x07);
    }
    if (ext == 'rar') {
      return header.length >= 4 &&
          header[0] == 0x52 &&
          header[1] == 0x61 &&
          header[2] == 0x72 &&
          header[3] == 0x21;
    }
    if (ext == '7z') {
      return header.length >= 6 &&
          header[0] == 0x37 &&
          header[1] == 0x7A &&
          header[2] == 0xBC &&
          header[3] == 0xAF &&
          header[4] == 0x27 &&
          header[5] == 0x1C;
    }
    return false;
  }

  /// Gerçek dosya türünü "magic bytes" ile tespit eder (uzantıya güvenmez).
  static String? detectImageMime(Uint8List b) {
    if (b.length >= 8 &&
        b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) {
      return 'image/png';
    }
    if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (b.length >= 6 && b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46) {
      return 'image/gif';
    }
    if (b.length >= 12 &&
        b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46 &&
        b[8] == 0x57 && b[9] == 0x45 && b[10] == 0x42 && b[11] == 0x50) {
      return 'image/webp';
    }
    return null;
  }

  /// Yüklenecek görseli doğrular. Hata varsa açıklama döner, yoksa null.
  static Future<String?> validateImageUpload(File file) async {
    final ext = extensionOf(file.path);
    if (!allowedImageExtensions.contains(ext)) {
      return 'Desteklenmeyen dosya türü (.$ext). Sadece PNG, JPG, GIF, WEBP.';
    }
    final size = await file.length();
    if (size > maxImageBytes) {
      return 'Dosya çok büyük (${(size / 1048576).toStringAsFixed(1)} MB). '
          'Sınır: 8 MB.';
    }
    final raf = await file.open();
    try {
      final header = await raf.read(16);
      if (detectImageMime(header) == null) {
        return 'Dosya içeriği bir görsel değil (uzantı sahte olabilir).';
      }
    } finally {
      await raf.close();
    }
    return null;
  }

  /// Kapsamlı dosya doğrulama: uzantı, MIME type, magic bytes ve boyut kontrolü.
  /// Resimler, videolar ve dokümanlar için çalışır.
  /// Hata varsa açıklama döner, yoksa null.
  static Future<String?> validateFileUpload(File file) async {
    final ext = extensionOf(file.path);
    final size = await file.length();

    // Tehlikeli uzantıları reddet
    if (dangerousExtensions.contains(ext)) {
      return 'Çalıştırılabilir dosyalar yüklenemez (.$ext).';
    }

    // Dosya tipini belirle ve ilgili kontrolleri uygula
    if (allowedImageExtensions.contains(ext)) {
      // Görsel doğrulama
      if (size > maxImageBytes) {
        return 'Görsel çok büyük (${(size / 1048576).toStringAsFixed(1)} MB). '
            'Sınır: 8 MB.';
      }

      // Magic bytes kontrolü
      final raf = await file.open();
      try {
        final header = await raf.read(16);
        final detectedMime = detectImageMime(header);
        if (detectedMime == null) {
          return 'Dosya içeriği bir görsel değil (uzantı sahte olabilir).';
        }

        // MIME type ve uzantı uyumu kontrolü
        final expectedMime = lookupMimeType(file.path);
        if (expectedMime != null && !_mimeMatches(detectedMime, expectedMime)) {
          return 'Dosya uzantısı ve içeriği uyuşmuyor.';
        }
      } finally {
        await raf.close();
      }
      return null;
    } else if (allowedVideoExtensions.contains(ext)) {
      // Video doğrulama
      if (size > maxVideoBytes) {
        return 'Video çok büyük (${(size / 1048576).toStringAsFixed(1)} MB). '
            'Sınır: 50 MB.';
      }

      // MIME type kontrolü (video için magic bytes karmaşık, MIME yeterli)
      final mimeType = lookupMimeType(file.path);
      if (mimeType == null || !mimeType.startsWith('video/')) {
        return 'Dosya geçerli bir video formatında değil.';
      }
      return null;
    } else if (allowedDocumentExtensions.contains(ext)) {
      if (size > maxDocumentBytes) {
        return 'Doküman çok büyük (${(size / 1048576).toStringAsFixed(1)} MB). '
            'Sınır: 10 MB.';
      }
      if (ext == 'zip' || ext == 'rar' || ext == '7z') {
        final raf = await file.open();
        try {
          final header = await raf.read(8);
          if (!archiveHeaderOk(ext, header)) {
            return 'Arşiv içeriği uzantıyla uyuşmuyor.';
          }
        } finally {
          await raf.close();
        }
        return null;
      }
      final mimeType = lookupMimeType(file.path);
      if (mimeType == null) {
        return 'Doküman formatı belirlenemedi.';
      }
      return null;
    } else {
      return 'Desteklenmeyen dosya türü (.$ext).';
    }
  }

  /// MIME type'ların eşleşip eşleşmediğini kontrol eder (image/jpeg == image/jpg gibi).
  static bool _mimeMatches(String detected, String expected) {
    // Normalize MIME types
    final detectedNorm = detected.toLowerCase().replaceAll('image/jpg', 'image/jpeg');
    final expectedNorm = expected.toLowerCase().replaceAll('image/jpg', 'image/jpeg');
    return detectedNorm == expectedNorm;
  }
}

/// İstemci tarafı oran sınırlayıcı (token bucket). Sunucu kuralları asıl
/// korumadır; bu katman yanlışlıkla/otomatik spam'i erkenden keser.
class RateLimiter {
  final int capacity;
  final Duration refillEvery;
  double _tokens;
  DateTime _last = DateTime.now();

  RateLimiter({required this.capacity, required this.refillEvery})
      : _tokens = capacity.toDouble();

  bool tryAcquire() {
    final now = DateTime.now();
    final elapsed = now.difference(_last).inMicroseconds /
        refillEvery.inMicroseconds;
    _tokens = (_tokens + elapsed).clamp(0, capacity.toDouble());
    _last = now;
    if (_tokens >= 1) {
      _tokens -= 1;
      return true;
    }
    return false;
  }
}
