import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/security/input_sanitizer.dart';

void main() {
  group('InputSanitizer & FileSecurity', () {
    test('strips script tags, HTML tags, and bidi overrides', () {
      final cleaned = InputSanitizer.sanitizeMessage(
        'Merhaba <script>alert(1)</script><b>dunya</b>\u202E!',
      );
      expect(cleaned, 'Merhaba dunya!');
    });

    test('safeLink allows https/mailto and blocks javascript/file/data', () {
      expect(InputSanitizer.safeLink('https://example.com/docs'), isNotNull);
      expect(InputSanitizer.safeLink('mailto:info@example.com'), isNotNull);
      expect(InputSanitizer.safeLink('javascript:alert(1)'), isNull);
      expect(InputSanitizer.safeLink('file:///etc/passwd'), isNull);
      expect(InputSanitizer.safeLink('data:text/html,<script>'), isNull);
    });

    test('detectImageMime verifies magic bytes for PNG and JPEG', () {
      final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      final jpg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);
      final fake = Uint8List.fromList([0x4D, 0x5A, 0x90, 0x00, 0x03, 0x00, 0x00, 0x00]); // MZ exe

      expect(FileSecurity.detectImageMime(png), 'image/png');
      expect(FileSecurity.detectImageMime(jpg), 'image/jpeg');
      expect(FileSecurity.detectImageMime(fake), isNull);
    });

    test('RateLimiter enforces token bucket capacity', () {
      final limiter = RateLimiter(capacity: 2, refillEvery: const Duration(minutes: 1));
      expect(limiter.tryAcquire(), isTrue);
      expect(limiter.tryAcquire(), isTrue);
      expect(limiter.tryAcquire(), isFalse);
    });
  });
}
