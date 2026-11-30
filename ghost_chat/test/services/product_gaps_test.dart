import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/services/hardware_key_crypto.dart';
import 'package:ghost_chat/core/services/story_policy.dart';
import 'package:ghost_chat/core/services/story_service.dart';
import 'package:ghost_chat/core/services/voice_room_policy.dart';
import 'package:ghost_chat/core/l10n/app_l10n.dart';
import 'package:ghost_chat/core/security/pinned_http_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('hikaye', () {
    test('24 saat sonra düşer, izleyici bir kez eklenir', () {
      final created = DateTime.utc(2026, 1, 1, 12);
      expect(StoryPolicy.isLive(created, created.add(const Duration(hours: 23))), isTrue);
      expect(StoryPolicy.isLive(created, created.add(const Duration(hours: 24))), isFalse);

      final viewers = StoryPolicy.addViewer(const ['a'], 'b');
      expect(viewers, ['a', 'b']);
      expect(StoryPolicy.addViewer(viewers, 'b'), viewers);
      expect(StoryPolicy.addViewer(viewers, ''), viewers);
    });

    test('haritadan hikaye okunur', () {
      final story = GhostStory.fromMap('s1', {
        'authorUid': 'u1',
        'authorName': 'Ada',
        'text': 'merhaba',
        'createdAt': DateTime.utc(2026, 1, 1),
        'viewerUids': ['u2'],
      });
      expect(story.authorName, 'Ada');
      expect(story.seenBy('u2'), isTrue);
      expect(story.seenBy('u3'), isFalse);
    });
  });

  group('ses odası', () {
    test('20. kişiden sonra oda doludur, video 6 kişide kapanır', () {
      expect(VoiceRoomPolicy.canJoin(18), isTrue);
      expect(VoiceRoomPolicy.canJoin(19), isFalse);
      expect(VoiceRoomPolicy.allowVideo(6), isTrue);
      expect(VoiceRoomPolicy.allowVideo(7), isFalse);
      expect(VoiceRoomPolicy.maxParticipants, 20);
      expect(const VoiceRoomFullException(20).maxParticipants, 20);
    });
  });

  group('donanım anahtarı', () {
    test('imza doğrulanır ve yanlış PIN özeti tutmaz', () async {
      final material = await HardwareKeyCrypto.generate();
      final challenge = HardwareKeyCrypto.freshChallenge();
      final signature = await HardwareKeyCrypto.sign(challenge, material.privateB64);
      expect(
        await HardwareKeyCrypto.verify(challenge, material.publicB64, signature),
        isTrue,
      );
      final tampered = List<int>.from(challenge)..[0] = (challenge[0] + 1) % 256;
      expect(
        await HardwareKeyCrypto.verify(tampered, material.publicB64, signature),
        isFalse,
      );
      expect(
        HardwareKeyCrypto.pinHash('123456', material.publicB64) ==
            HardwareKeyCrypto.pinHash('000000', material.publicB64),
        isFalse,
      );
    });
  });

  group('dil ve sertifika', () {
    test('ayarlar ve giriş metinleri İngilizceye döner', () async {
      SharedPreferences.setMockInitialValues({});
      await AppL10n.instance.setLanguage('en');
      expect(AppL10n.instance.s('Hesabım'), 'My account');
      expect(AppL10n.instance.s('Tekrar hoş geldin'), 'Welcome back');
      expect(AppL10n.instance.s('Genel Bakış'), 'Overview');
      expect(AppL10n.instance.s('Bu sunucuda henüz kanal yok'), 'This server has no channels yet');
      await AppL10n.instance.setLanguage('tr');
      expect(AppL10n.instance.s('Hesabım'), 'Hesabım');
    });

    test('ödeme sunucusu sağlayıcı sabitlemesine girer', () {
      expect(
        PinningPolicy.hostIsPinned('ghost-chat-backend-voae.onrender.com'),
        isTrue,
      );
      expect(PinningPolicy.hostIsPinned('evil.example'), isFalse);
    });
  });
}
