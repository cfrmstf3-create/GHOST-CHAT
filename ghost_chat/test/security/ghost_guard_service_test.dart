import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/services/ghost_guard_service.dart';

void main() {
  group('GhostGuardService', () {
    final guard = GhostGuardService.instance;

    setUp(() {
      guard.toggleShield(true);
      guard.toggleAntiPhishing(true);
      guard.toggleAntiFlood(true);
      guard.toggleNsfwFilter(true);
      guard.setGuardMode(GuardMode.high);
    });

    test('detects phishing and IP logger links', () {
      final res = guard.scanTextForMaliciousLinks('Bak buraya: https://grabify.link/abc123');
      expect(res.isThreat, isTrue);
      expect(res.level, ThreatLevel.dangerous);
    });

    test('detects executable file downloads on path end only', () {
      final bad = guard.scanTextForMaliciousLinks('https://example.com/files/setup.exe');
      expect(bad.isThreat, isTrue);

      final safe = guard.scanTextForMaliciousLinks('https://example.com/shopping/topics');
      expect(safe.isThreat, isFalse);
    });

    test('detects suspicious TLD on host without false positives on paths', () {
      final bad = guard.scanTextForMaliciousLinks('https://free-prize.xyz/login');
      expect(bad.isThreat, isTrue);
      expect(bad.level, ThreatLevel.suspicious);

      final safe = guard.scanTextForMaliciousLinks('https://github.com/org/top-projects');
      expect(safe.isThreat, isFalse);
    });

    test('NSFW filter uses word boundaries (does not falsely block unisex/Sussex)', () {
      expect(guard.isPotentiallySensitiveContent('Bu unisex bir ceket', null), isFalse);
      expect(guard.isPotentiallySensitiveContent('Sussex universitesi', null), isFalse);
      expect(guard.isPotentiallySensitiveContent('Bu icerik +18 uyarili', null), isTrue);
      expect(guard.isPotentiallySensitiveContent('nsfw video linki', null), isTrue);
    });

    test('detects SQL/XSS injection payloads', () {
      expect(guard.checkInjectionPayload('<script>alert(1)</script>'), isTrue);
      expect(guard.checkInjectionPayload("admin' OR 1=1 -- -"), isTrue);
      expect(guard.checkInjectionPayload('Normal bir sohbet mesaji'), isFalse);
    });
  });
}
