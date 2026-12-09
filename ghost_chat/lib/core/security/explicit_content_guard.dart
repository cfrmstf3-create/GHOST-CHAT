import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Müstehcen metin ve görsel kapısı.
///
/// Kelimeler cinsel içerik ve pornografik sitelerle sınırlı. Genel küfür
/// listesi yok; "unisex", "Sussex", "analysis" ve "cocktail" kelime
/// sınırından dolayı eşleşmez.
///
/// Görsel skor, nude.js cilt rengine ek olarak en büyük bitişik cilt
/// bölgesine bakar. Kadrajı kaplayan bir vücut engellenir; köşedeki küçük
/// bir ten parçası ve düz mavi kare geçilir.
class ExplicitContentException implements Exception {
  final String message;
  final String category;
  const ExplicitContentException([
    this.message = 'Ghost Guard uygunsuz/şiddet içeren medyayı engelledi.',
    this.category = 'NSFW / Şiddet',
  ]);

  @override
  String toString() => message;
}

class ExplicitScanResult {
  final bool blocked;
  final String category;
  final String reason;
  final double score;

  const ExplicitScanResult({
    required this.blocked,
    this.category = '',
    this.reason = '',
    this.score = 0,
  });

  static const safe = ExplicitScanResult(blocked: false);
}

class ExplicitContentGuard {
  ExplicitContentGuard._();

  static const List<String> terms = [
    'nsfw',
    'xxx',
    '+18',
    '18+',
    'porn',
    'porno',
    'pornografi',
    'pornhub',
    'xvideos',
    'xhamster',
    'xnxx',
    'redtube',
    'youporn',
    'onlyfans',
    'fansly',
    'chaturbate',
    'stripchat',
    'brazzers',
    'spankbang',
    'rule34',
    'nhentai',
    'hanime',
    'eporner',
    'nude',
    'nudes',
    'nudity',
    'naked',
    'ciplak',
    'ciplaklik',
    'sex',
    'seks',
    'sexting',
    'seksvideo',
    'sexvideo',
    'sexual',
    'blowjob',
    'handjob',
    'footjob',
    'deepthroat',
    'creampie',
    'cumshot',
    'orgasm',
    'orgazm',
    'masturbasyon',
    'masturbation',
    'hentai',
    'amcik',
    'yarrak',
    'yarak',
    'sikis',
    'sikisme',
    'vajina',
    'vagina',
    'penis',
    'ereksiyon',
    'anal',
    // Kanlı / infaz / vahşet (Gore & Graphic Violence)
    'gore',
    'bestgore',
    'seegore',
    'goregrish',
    'infaz',
    'kafakesme',
    'beheading',
    'decapitation',
    'execution',
    'vahset',
    'iskence',
    'torture',
    'ceset',
    'katliam',
    'kanliinfaz',
    'snuff',
    'watchpeopledie',
  ];

  static const List<String> domains = [
    'pornhub.com',
    'pornhub.net',
    'phncdn.com',
    'xvideos.com',
    'xhamster.com',
    'xnxx.com',
    'redtube.com',
    'youporn.com',
    'onlyfans.com',
    'fansly.com',
    'chaturbate.com',
    'stripchat.com',
    'spankbang.com',
    'rule34.xxx',
    'nhentai.net',
    'hanime.tv',
    'eporner.com',
    'brazzers.com',
    'bestgore.com',
    'kaotic.com',
    'theync.com',
    'seegore.com',
    'watchpeopledie.tv',
    'goregrish.com',
    'crazyshit.com',
    'liveleak.com',
  ];

  static final Set<String> _termSet = terms.toSet();

  static final RegExp _terms = RegExp(
    '(?:^|[^a-z0-9])(?:${terms.map(RegExp.escape).join('|')})(?:\$|[^a-z0-9])',
    caseSensitive: false,
  );

  static final RegExp _spaced = RegExp(
    r'(?:^|[^a-z0-9])((?:[a-z0-9][^a-z0-9]+){3,12}[a-z0-9])(?=$|[^a-z0-9])',
  );

  static bool textIsExplicit(String? text, [String? mediaUrl]) {
    final raw = '${text ?? ''}\n${mediaUrl ?? ''}';
    if (raw.trim().isEmpty) return false;
    final folded = _baseFold(raw);
    final leet = _collapseRuns(_leet(folded));
    if (_hits(folded) || _hits(leet)) return true;
    return _hasSpacedTerm(leet);
  }

  static bool _hits(String value) {
    if (_terms.hasMatch(value)) return true;
    for (final domain in domains) {
      if (value.contains(domain)) return true;
    }
    return false;
  }

  static bool _hasSpacedTerm(String value) {
    for (final match in _spaced.allMatches(value)) {
      final joined = match.group(1)!.replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (joined.length >= 4 && joined.length <= 18 && _termSet.contains(joined)) {
        return true;
      }
    }
    return false;
  }

  static String _baseFold(String input) {
    var s = input.toLowerCase().replaceAll('i̇', 'i');
    s = s.replaceAll(RegExp(r'[\u200b-\u200d\ufeff]'), '');
    return s
        .replaceAll('ı', 'i')
        .replaceAll('ş', 's')
        .replaceAll('ğ', 'g')
        .replaceAll('ü', 'u')
        .replaceAll('ö', 'o')
        .replaceAll('ç', 'c')
        .replaceAll('â', 'a')
        .replaceAll('î', 'i')
        .replaceAll('û', 'u');
  }

  static String _leet(String value) {
    return value
        .replaceAll('@', 'a')
        .replaceAll('\$', 's')
        .replaceAll('0', 'o')
        .replaceAll('1', 'i')
        .replaceAll('3', 'e')
        .replaceAll('4', 'a')
        .replaceAll('5', 's')
        .replaceAll('7', 't');
  }

  static String _collapseRuns(String value) {
    return value.replaceAllMapped(RegExp(r'(.)\1{2,}'), (m) => m[1]!);
  }

  /// [bytes] çözülemezse false döner. Yüklemeyi bozuk bir dosya yüzünden kesmez.
  static bool imageIsExplicit(Uint8List bytes) => analyzeImage(bytes).blocked;

  /// Görseli hem NSFW (müstehcen/çıplaklık — koyu arka planlı merkez kadraj dahil)
  /// hem de Kanlı / İnfaz / Vahşet (Gore) açısından analiz eder.
  static ExplicitScanResult analyzeImage(Uint8List bytes) {
    if (bytes.length < 32) return ExplicitScanResult.safe;
    final decoded = img.decodeImage(bytes);
    if (decoded == null || decoded.width < 24 || decoded.height < 24) {
      return ExplicitScanResult.safe;
    }
    final small = decoded.width > 96
        ? img.copyResize(decoded, width: 96)
        : decoded;
    final width = small.width;
    final height = small.height;
    final total = width * height;
    if (total == 0) return ExplicitScanResult.safe;

    final skin = List<bool>.filled(total, false);
    final blood = List<bool>.filled(total, false);
    var skinCount = 0;
    var bloodCount = 0;

    // Merkez kadraj (koyu stüdyo/arka plan kenarlarını dışlar)
    final cx0 = (width * 0.14).floor();
    final cx1 = (width * 0.86).ceil();
    final cy0 = (height * 0.14).floor();
    final cy1 = (height * 0.86).ceil();
    var centerTotal = 0;
    var centerSkin = 0;
    var centerBlood = 0;
    var nonDarkTotal = 0;

    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final pixel = small.getPixel(x, y);
        final r = pixel.r.toInt();
        final g = pixel.g.toInt();
        final b = pixel.b.toInt();
        final idx = y * width + x;
        final inCenter = x >= cx0 && x < cx1 && y >= cy0 && y < cy1;
        if (inCenter) centerTotal++;
        final luma = 0.299 * r + 0.587 * g + 0.114 * b;
        if (luma > 34) nonDarkTotal++;

        if (_isSkin(r, g, b)) {
          skin[idx] = true;
          skinCount++;
          if (inCenter) centerSkin++;
        } else if (_isBloodGore(r, g, b)) {
          blood[idx] = true;
          bloodCount++;
          if (inCenter) centerBlood++;
        }
      }
    }

    // 1. Kanlı / İnfaz / Vahşet (Gore) Kontrolü
    if (bloodCount > 0) {
      final bloodRatio = bloodCount / total;
      final centerBloodRatio =
          centerTotal > 0 ? centerBlood / centerTotal : 0.0;
      final largestBlood = _largestRegion(blood, width, height) / total;
      final skinRatioAll = skinCount / total;
      // Yoğun kan kümesi + ten/doku birlikteliği veya çok yüksek koyu kırmızı alan
      final goreWithSkin = bloodRatio >= 0.08 &&
          largestBlood >= 0.04 &&
          skinRatioAll >= 0.07;
      final extremeBlood =
          (bloodRatio >= 0.22 && largestBlood >= 0.11) ||
          (centerBloodRatio >= 0.26 && largestBlood >= 0.09);
      if (goreWithSkin || extremeBlood) {
        return ExplicitScanResult(
          blocked: true,
          category: 'Kanlı / Şiddet / İnfaz (Gore)',
          reason:
              'Ghost Guard kanlı/şiddet içeren (gore) görseli tespit edip engelledi.',
          score: math.max(bloodRatio, centerBloodRatio),
        );
      }
    }

    // 2. Müstehcen / Çıplaklık (NSFW) Kontrolü
    if (skinCount == 0) return ExplicitScanResult.safe;
    final ratio = skinCount / total;
    final centerRatio = centerTotal > 0 ? centerSkin / centerTotal : 0.0;
    final fgSkinRatio = nonDarkTotal > 0 ? skinCount / nonDarkTotal : 0.0;
    final largest = _largestRegion(skin, width, height) / total;

    final isFullFrameNsfw =
        ratio >= 0.44 || (largest >= 0.22 && ratio >= 0.18);
    // Koyu arka plan önünde geniş çıplak vücut (ör. stüdyo/loş ışık sahneleri)
    final isDarkBackdropNsfw =
        centerRatio >= 0.26 && fgSkinRatio >= 0.42 && largest >= 0.14;

    if (isFullFrameNsfw || isDarkBackdropNsfw) {
      return ExplicitScanResult(
        blocked: true,
        category: 'Müstehcen / NSFW',
        reason: 'Ghost Guard müstehcen (NSFW) görseli tespit edip engelledi.',
        score: math.max(ratio, centerRatio),
      );
    }

    return ExplicitScanResult.safe;
  }

  /// Videonun içine gömülü JPEG önizleme veya kare varsa onu da tarar.
  static bool embeddedFramesAreExplicit(Uint8List bytes) {
    for (final frame in _jpegSlices(bytes)) {
      if (imageIsExplicit(frame)) return true;
    }
    return false;
  }

  static int _largestRegion(List<bool> skin, int width, int height) {
    final seen = List<bool>.filled(skin.length, false);
    final stack = <int>[];
    var largest = 0;
    for (var i = 0; i < skin.length; i++) {
      if (!skin[i] || seen[i]) continue;
      var size = 0;
      seen[i] = true;
      stack.add(i);
      while (stack.isNotEmpty) {
        final cur = stack.removeLast();
        size++;
        final x = cur % width;
        final y = cur ~/ width;
        void push(int nx, int ny) {
          if (nx < 0 || ny < 0 || nx >= width || ny >= height) return;
          final next = ny * width + nx;
          if (seen[next] || !skin[next]) return;
          seen[next] = true;
          stack.add(next);
        }

        push(x - 1, y);
        push(x + 1, y);
        push(x, y - 1);
        push(x, y + 1);
      }
      if (size > largest) largest = size;
    }
    return largest;
  }

  /// Kovac / nude.js RGB kuralı + YCbCr + loş ışık ten aralığı.
  static bool _isSkin(int r, int g, int b) {
    final maxC = math.max(r, math.max(g, b));
    final minC = math.min(r, math.min(g, b));
    final kovac = r > 95 &&
        g > 40 &&
        b > 20 &&
        (maxC - minC) > 15 &&
        (r - g).abs() > 15 &&
        r > g &&
        r > b;
    if (kovac) return true;
    final y = 0.299 * r + 0.587 * g + 0.114 * b;
    final cb = 128 - 0.168736 * r - 0.331264 * g + 0.5 * b;
    final cr = 128 + 0.5 * r - 0.418688 * g - 0.081312 * b;
    return y > 62 && cb > 82 && cb < 136 && cr > 133 && cr < 180;
  }

  /// Arteriyel / koyu pıhtılaşmış kan tonlarını tespit eder (normal parlak kırmızılardan ayırır).
  static bool _isBloodGore(int r, int g, int b) {
    final freshBlood = r >= 95 && r <= 215 && g <= 42 && b <= 42 && r > g * 2.4 && r > b * 2.4;
    final darkBlood = r >= 55 && r < 115 && g <= 22 && b <= 22 && (r - g) >= 38;
    return freshBlood || darkBlood;
  }

  static List<Uint8List> _jpegSlices(Uint8List bytes) {
    final slices = <Uint8List>[];
    final limit = math.min(bytes.length, 8000000);
    var i = 0;
    while (i < limit - 4 && slices.length < 4) {
      final marker = bytes[i + 2];
      final looksLikeJpeg = bytes[i] == 0xFF &&
          bytes[i + 1] == 0xD8 &&
          bytes[i + 2] == 0xFF &&
          (marker == 0xE0 ||
              marker == 0xE1 ||
              marker == 0xDB ||
              marker == 0xC0 ||
              marker == 0xC2 ||
              marker == 0xC4);
      if (!looksLikeJpeg) {
        i++;
        continue;
      }
      var end = -1;
      final searchEnd = math.min(bytes.length - 1, i + 1500000);
      for (var j = i + 3; j < searchEnd; j++) {
        if (bytes[j] == 0xFF && bytes[j + 1] == 0xD9) {
          end = j + 2;
          break;
        }
      }
      if (end <= i) break;
      final slice = Uint8List.sublistView(bytes, i, end);
      if (slice.length > 800) slices.add(slice);
      i = end;
    }
    return slices;
  }
}

/// Isolate sınırı için üst düzey giriş. [compute] kapalı fonksiyon kabul etmez.
ExplicitScanResult explicitImageAnalyze(Uint8List bytes) {
  return ExplicitContentGuard.analyzeImage(bytes);
}

bool explicitImageScan(Uint8List bytes) {
  return ExplicitContentGuard.imageIsExplicit(bytes);
}

bool explicitVideoFrameScan(Uint8List bytes) {
  return ExplicitContentGuard.embeddedFramesAreExplicit(bytes);
}
