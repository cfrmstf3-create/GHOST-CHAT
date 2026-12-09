import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Müstehcen metin ve görsel kapısı.
///
/// Kelimeler, LDNOOBW listesinin cinsel maddelerinden ve Türkçe karşılıklarından
/// seçildi (https://github.com/LDNOOBW/List-of-Dirty-Naughty-Obscene-and-Otherwise-Bad-Words).
/// Küfür listesinin tamamı alınmadı; "unisex" veya "Sussex" gibi kelimeler
/// kelime sınırından dolayı eşleşmez.
///
/// Görsel skor, nude.js'in kullandığı cilt rengi kuralıdır
/// (https://github.com/pa7/nude.js). Yalnızca kadrajın büyük bölümü ciltse
/// engellenir. Portre ve manzara bu eşiğin altında kalır.
class ExplicitContentException implements Exception {
  final String message;
  const ExplicitContentException([
    this.message = 'Ghost Guard müstehcen içeriği engelledi.',
  ]);

  @override
  String toString() => message;
}

class ExplicitContentGuard {
  ExplicitContentGuard._();

  static const List<String> terms = [
    'nsfw',
    '+18',
    'xxx',
    'porn',
    'porno',
    'adult',
    'nude',
    'nudity',
    'hentai',
    'sex',
    'seks',
    'sexual',
    'blowjob',
    'handjob',
    'orgasm',
    'cumshot',
    'onlyfans',
    'xvideos',
    'xhamster',
    'pornhub',
    'xnxx',
    'çıplak',
    'ciplak',
    'amcık',
    'amcik',
    'yarrak',
    'sikiş',
    'sikis',
    'masturbasyon',
  ];

  static const List<String> domains = [
    'pornhub.com',
    'xvideos.com',
    'xhamster.com',
    'xnxx.com',
    'redtube.com',
    'youporn.com',
    'onlyfans.com',
  ];

  static final RegExp _terms = RegExp(
    '(?:^|\\W)(?:${terms.map(RegExp.escape).join('|')})(?:\$|\\W)',
    caseSensitive: false,
  );

  static bool textIsExplicit(String? text, [String? mediaUrl]) {
    final combined = '${text ?? ''} ${mediaUrl ?? ''}'.toLowerCase();
    if (combined.trim().isEmpty) return false;
    if (_terms.hasMatch(combined)) return true;
    for (final domain in domains) {
      if (combined.contains(domain)) return true;
    }
    return false;
  }

  /// [bytes] çözülemezse false döner. Yüklemeyi bir çözülemeyen dosya yüzünden kesmez.
  static bool imageIsExplicit(Uint8List bytes) {
    if (bytes.length < 32) return false;
    final decoded = img.decodeImage(bytes);
    if (decoded == null || decoded.width < 32 || decoded.height < 32) {
      return false;
    }
    final small = decoded.width > 96
        ? img.copyResize(decoded, width: 96)
        : decoded;
    var skin = 0;
    var seen = 0;
    final stepX = math.max(1, small.width ~/ 48);
    final stepY = math.max(1, small.height ~/ 48);
    for (var y = 0; y < small.height; y += stepY) {
      for (var x = 0; x < small.width; x += stepX) {
        final pixel = small.getPixel(x, y);
        seen++;
        if (_isSkin(pixel.r.toInt(), pixel.g.toInt(), pixel.b.toInt())) {
          skin++;
        }
      }
    }
    if (seen == 0) return false;
    return skin / seen >= 0.70;
  }

  /// Kovac / nude.js RGB cilt kuralı.
  static bool _isSkin(int r, int g, int b) {
    final maxC = math.max(r, math.max(g, b));
    final minC = math.min(r, math.min(g, b));
    return r > 95 &&
        g > 40 &&
        b > 20 &&
        (maxC - minC) > 15 &&
        (r - g).abs() > 15 &&
        r > g &&
        r > b;
  }
}

/// Isolate sınırı için üst düzey giriş. [compute] kapalı fonksiyon kabul etmez.
bool explicitImageScan(Uint8List bytes) {
  return ExplicitContentGuard.imageIsExplicit(bytes);
}
