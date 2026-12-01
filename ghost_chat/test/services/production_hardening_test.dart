import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/security/input_sanitizer.dart';
import 'package:ghost_chat/core/security/url_security_service.dart';
import 'package:ghost_chat/core/services/server_governance_service.dart';
import 'package:ghost_chat/core/services/voice_fx_service.dart';
import 'package:ghost_chat/core/services/voice_room_policy.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('VoiceFxService & VoiceRoomPolicy production invariants', () {
    late String initialSfuUrl;

    setUp(() {
      initialSfuUrl = VoiceFxService.instance.sfuServerUrl;
    });

    tearDown(() {
      VoiceFxService.instance.configureSfuUrl(initialSfuUrl);
    });

    test('reports active P2P Mesh capacity and SFU media unavailability', () {
      final fx = VoiceFxService.instance;

      expect(fx.isSfuMediaAvailable, isFalse);
      expect(fx.activeTransportCapacity, VoiceRoomPolicy.maxParticipants);
      expect(fx.activeTransportCapacity, 20);

      fx.configureSfuUrl('wss://ghost-chat-9ek9qk4e.livekit.cloud');
      expect(fx.isSfuEnabled, isTrue);
      expect(fx.effectiveRoomCapacity, 500);
      expect(fx.isSfuMediaAvailable, isFalse);
      expect(fx.activeTransportCapacity, 20);

      fx.configureSfuUrl('');
      expect(fx.isSfuEnabled, isFalse);
      expect(fx.effectiveRoomCapacity, 20);
      expect(fx.isSfuMediaAvailable, isFalse);
      expect(fx.activeTransportCapacity, 20);
    });

    test('VoiceRoomPolicy enforces mesh participant and video boundaries', () {
      expect(VoiceRoomPolicy.maxRemotePeers, 19);
      expect(VoiceRoomPolicy.maxParticipants, 20);
      expect(VoiceRoomPolicy.videoParticipantLimit, 6);

      expect(VoiceRoomPolicy.canJoin(0), isTrue);
      expect(VoiceRoomPolicy.canJoin(18), isTrue);
      expect(VoiceRoomPolicy.canJoin(19), isFalse);
      expect(VoiceRoomPolicy.canJoin(20), isFalse);

      expect(VoiceRoomPolicy.allowVideo(1), isTrue);
      expect(VoiceRoomPolicy.allowVideo(6), isTrue);
      expect(VoiceRoomPolicy.allowVideo(7), isFalse);

      const err = VoiceRoomFullException(20);
      expect(err.toString(), contains('20'));
    });
  });

  group('InputSanitizer & UrlSecurityService production invariants', () {
    setUp(() {
      UrlSecurityService.setSafeBrowsingApiKey(null);
      UrlSecurityService.clearSessionWhitelist();
      UrlSecurityService.clearCache();
    });

    tearDown(() {
      UrlSecurityService.setSafeBrowsingApiKey(null);
      UrlSecurityService.clearSessionWhitelist();
      UrlSecurityService.clearCache();
    });

    test('InputSanitizer strips dangerous HTML blocks, entities, control and bidi chars', () {
      final input =
          'Selam\u0007 <iframe src="x">bad</iframe><svg onload="x">y</svg>'
          '&#60;script&#x3E;\u202Edunya\n\tok';
      final cleaned = InputSanitizer.sanitizeMessage(input);
      expect(cleaned, 'Selam scriptdunya\n\tok');

      final overlong = 'a' * (InputSanitizer.maxMessageLength + 250);
      expect(
        InputSanitizer.sanitizeMessage(overlong).length,
        InputSanitizer.maxMessageLength,
      );
    });

    test('InputSanitizer.safeLink rejects unsafe schemes, empty hosts and blacklisted hosts', () {
      expect(InputSanitizer.safeLink(null), isNull);
      expect(InputSanitizer.safeLink('   '), isNull);
      expect(InputSanitizer.safeLink('example.com/no-scheme'), isNull);
      expect(InputSanitizer.safeLink('https:///missing-host'), isNull);
      expect(InputSanitizer.safeLink('javascript:alert(1)'), isNull);
      expect(InputSanitizer.safeLink('vbscript:msgbox(1)'), isNull);
      expect(InputSanitizer.safeLink('steam://run/123'), isNull);

      expect(InputSanitizer.safeLink('https://evil.com/login'), isNull);
      expect(InputSanitizer.safeLink('https://sub.evil.com/a'), isNull);
      expect(InputSanitizer.safeLink('http://127.0.0.1:8080/admin'), isNull);
      expect(InputSanitizer.safeLink('http://localhost/api'), isNull);
      expect(InputSanitizer.safeLink('http://192.168.1.1/'), isNull);

      final valid = InputSanitizer.safeLink(' \u202Ehttps://ghostchat.app/docs ');
      expect(valid, isNotNull);
      expect(valid!.scheme, 'https');
      expect(valid.host, 'ghostchat.app');
    });

    test('UrlSecurityService detects blacklisted hosts and honors session whitelist', () async {
      expect(UrlSecurityService.isBlacklisted(Uri.parse('https://evil.com')), isTrue);
      expect(UrlSecurityService.isBlacklisted(Uri.parse('https://auth.malware-site.net')), isTrue);
      expect(UrlSecurityService.isBlacklisted(Uri.parse('http://10.0.0.5/panel')), isTrue);
      expect(UrlSecurityService.isBlacklisted(Uri.parse('http://172.16.0.1/')), isTrue);
      expect(UrlSecurityService.isBlacklisted(Uri.parse('https://flutter.dev')), isFalse);

      final invalidResult = await UrlSecurityService.checkUrlSafety('not a valid url');
      expect(invalidResult.status, UrlSafetyStatus.error);
      expect(invalidResult.isSafe, isFalse);

      const blockedUrl = 'https://phishing-example.com/verify';
      final blockedResult = await UrlSecurityService.checkUrlSafety(blockedUrl);
      expect(blockedResult.status, UrlSafetyStatus.blacklisted);
      expect(blockedResult.requiresWarning, isTrue);

      UrlSecurityService.addToSessionWhitelist(blockedUrl);
      expect(UrlSecurityService.isWhitelisted(blockedUrl), isTrue);
      final whitelistedResult = await UrlSecurityService.checkUrlSafety(blockedUrl);
      expect(whitelistedResult.isSafe, isTrue);

      final safeResult = await UrlSecurityService.checkUrlSafety('https://flutter.dev/docs');
      expect(safeResult.status, UrlSafetyStatus.safe);
      expect(safeResult.isSafe, isTrue);
    });
  });

  group('ServerGovernanceService member-scoped sync invariants', () {
    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
    });

    test('setNickname and completeOnboarding persist locally and build member-scoped cloud payload', () async {
      final gov = ServerGovernanceService.instance;
      const serverId = 'srv_gov_test';
      const uid = 'uid_member_1';

      await gov.setNickname(serverId, uid, '  Hayalet  ');
      await gov.completeOnboarding(serverId, uid);

      expect(gov.nicknameOf(serverId, uid), 'Hayalet');
      expect(gov.hasCompletedOnboarding(serverId, uid), isTrue);

      final payload = gov.buildMemberCloudPayload(serverId, uid);
      expect(payload.keys.toSet(), {'uid', 'nickname', 'onboardingDone'});
      expect(payload.containsKey('timeouts'), isFalse);
      expect(payload.containsKey('onboarding'), isFalse);
      expect(payload, {
        'uid': uid,
        'nickname': 'Hayalet',
        'onboardingDone': true,
      });

      // Reload from SharedPreferences to verify local persistence
      await gov.load();
      expect(gov.nicknameOf(serverId, uid), 'Hayalet');
      expect(gov.hasCompletedOnboarding(serverId, uid), isTrue);

      // Clearing nickname removes local entry and sets empty nickname in member payload
      await gov.setNickname(serverId, uid, '   ');
      expect(gov.nicknameOf(serverId, uid), isNull);
      final clearedPayload = gov.buildMemberCloudPayload(serverId, uid);
      expect(clearedPayload.keys.toSet(), {'uid', 'nickname', 'onboardingDone'});
      expect(clearedPayload['nickname'], '');
      expect(clearedPayload['onboardingDone'], isTrue);
    });

    test('applyCloudGovernance merges legacy config and per-member docs without clobbering', () {
      final gov = ServerGovernanceService.instance;
      const serverId = 'srv_gov_merge';

      gov.applyCloudGovernance(
        serverId,
        configDoc: {
          'nicknames': {'$serverId:u_legacy': 'EskiUye', '$serverId:u2': 'EskiAd'},
          'onboardingDone': ['$serverId:u_legacy'],
        },
        governanceDocs: [
          {'uid': 'u2', 'nickname': 'YeniAd', 'onboardingDone': true},
          {'uid': 'u3', 'nickname': 'Ucuncu', 'onboardingDone': false},
        ],
      );

      expect(gov.nicknameOf(serverId, 'u_legacy'), 'EskiUye');
      expect(gov.hasCompletedOnboarding(serverId, 'u_legacy'), isTrue);
      expect(gov.nicknameOf(serverId, 'u2'), 'YeniAd');
      expect(gov.hasCompletedOnboarding(serverId, 'u2'), isTrue);
      expect(gov.nicknameOf(serverId, 'u3'), 'Ucuncu');
      expect(gov.hasCompletedOnboarding(serverId, 'u3'), isFalse);

      // Member clearing their nickname overrides legacy config entry
      gov.applyCloudGovernance(
        serverId,
        governanceDocs: [
          {'uid': 'u2', 'nickname': '', 'onboardingDone': true},
        ],
      );
      expect(gov.nicknameOf(serverId, 'u2'), isNull);
      expect(gov.hasCompletedOnboarding(serverId, 'u2'), isTrue);
    });
  });
}
