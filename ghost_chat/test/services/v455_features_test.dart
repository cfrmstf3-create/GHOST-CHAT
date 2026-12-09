import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/security/explicit_content_guard.dart';
import 'package:ghost_chat/core/security/self_destruct_service.dart';
import 'package:ghost_chat/core/services/music_search_service.dart';
import 'package:ghost_chat/core/services/process_presence_service.dart';

void main() {
  group('v4.5.5 GHOST GUARD, Rich Presence, Music & Self-Destruct tests', () {
    test('ExplicitContentGuard blocks NSFW & gore/execution terms while allowing safe text', () {
      expect(ExplicitContentGuard.textIsExplicit('bestgore infaz videosu'), isTrue);
      expect(ExplicitContentGuard.textIsExplicit('pornhub.com/watch'), isTrue);
      expect(ExplicitContentGuard.textIsExplicit('Bu akşam Valorant oynayalım mı?'), isFalse);
      expect(ExplicitContentGuard.textIsExplicit('Sussex analysis cocktail'), isFalse);
    });

    test('ProcessPresenceService detects VALORANT, LoL (client), Spotify and ignores unknown', () {
      final val = ProcessPresenceService.matchProcessList('"VALORANT-Win64-Shipping.exe","1234"');
      expect(val?.name, 'VALORANT');
      expect(val?.activity, 'Oynuyor');

      final lol = ProcessPresenceService.matchProcessList('"LeagueClient.exe","5678"');
      expect(lol?.name, 'League of Legends');

      final sp = ProcessPresenceService.matchProcessList('"Spotify.exe","9999"');
      expect(sp?.name, 'Spotify');
      expect(sp?.activity, 'Dinliyor');

      expect(ProcessPresenceService.matchProcessList('"notepad.exe","1111"'), isNull);
    });

    test('StoryMusic serializes and validates previewUrl / openUrl', () {
      const m = StoryMusic(
        trackId: 'it_123',
        title: 'Midnight City',
        artist: 'M83',
        previewUrl: 'https://audio-ssl.itunes.apple.com/sample.m4a',
        artworkUrl: 'https://is1-ssl.mzstatic.com/cover600x600bb.jpg',
        openUrl: 'https://music.apple.com/tr/album/midnight-city',
      );
      expect(m.hasPreview, isTrue);
      final roundTrip = StoryMusic.fromMap(m.toMap());
      expect(roundTrip, isNotNull);
      expect(roundTrip!.title, 'Midnight City');
      expect(roundTrip.openUrl, m.openUrl);
      expect(StoryMusic.fromMap({'title': 'Broken'}), isNull);
    });

    test('SelfDestructService enables timer and expires callback', () async {
      final svc = SelfDestructService.instance;
      svc.setTimerSeconds(10);
      expect(svc.isEnabled, isTrue);
      expect(svc.selectedSeconds, 10);

      var expired = false;
      svc.startCountdown(
        messageId: 'msg_test_1',
        durationSeconds: 1,
        onExpire: () => expired = true,
      );
      expect(svc.remainingSeconds('msg_test_1'), greaterThanOrEqualTo(0));
      await Future<void>.delayed(const Duration(milliseconds: 1150));
      expect(expired, isTrue);
      svc.setTimerSeconds(0);
    });
  });
}
