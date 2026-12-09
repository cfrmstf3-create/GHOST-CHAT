import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/security/explicit_content_guard.dart';
import 'package:ghost_chat/core/services/ai_moderation_service.dart';
import 'package:image/image.dart' as img;

void main() {
  group('ExplicitContentGuard', () {
    test('kelime sınırı normal kelimeleri geçirir', () {
      expect(ExplicitContentGuard.textIsExplicit('Bu unisex bir ceket'), isFalse);
      expect(ExplicitContentGuard.textIsExplicit('Sussex universitesi'), isFalse);
      expect(ExplicitContentGuard.textIsExplicit('analysis complete'), isFalse);
      expect(ExplicitContentGuard.textIsExplicit('cocktail party'), isFalse);
    });

    test('açık cinsel ifade ve pornografik alan adını yakalar', () {
      expect(ExplicitContentGuard.textIsExplicit('bu porno video'), isTrue);
      expect(ExplicitContentGuard.textIsExplicit('bak https://pornhub.com/view'), isTrue);
      expect(ExplicitContentGuard.textIsExplicit('çıplak fotoğraf'), isTrue);
    });

    test('mavi kareyi geçirir, cilt rengi kaplı kareyi engeller', () {
      expect(
        ExplicitContentGuard.imageIsExplicit(_solid(20, 40, 180)),
        isFalse,
      );
      expect(
        ExplicitContentGuard.imageIsExplicit(_solid(220, 170, 140)),
        isTrue,
      );
    });
  });

  test('moderasyon müstehcen metni bloklar', () {
    final verdict = AiModerationService.instance.analyzeContent('porno linki');
    expect(verdict.categories, contains(ModerationCategory.explicit));
    expect(verdict.shouldBlock, isTrue);
  });
}

Uint8List _solid(int r, int g, int b) {
  final picture = img.Image(width: 48, height: 48);
  for (var y = 0; y < picture.height; y++) {
    for (var x = 0; x < picture.width; x++) {
      picture.setPixelRgb(x, y, r, g, b);
    }
  }
  return Uint8List.fromList(img.encodePng(picture));
}
