import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/chat/binary_message_codec.dart';
import 'package:ghost_chat/core/services/ai_moderation_service.dart';
import 'package:ghost_chat/core/services/app_data_service.dart';
import 'package:ghost_chat/core/services/bot_api_service.dart';
import 'package:ghost_chat/core/services/kvkk_service.dart';
import 'package:ghost_chat/core/services/local_message_store.dart';
import 'package:ghost_chat/core/services/realtime_ws_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AiModerationService.instance.resetForTesting();
    LocalMessageStoreService.instance.resetForTesting();
    KvkkService.instance.resetForTesting();
  });

  group('AI Content Moderation & Bot Safety', () {
    test('detects crypto scam, phishing verification bots, violence and report escalation', () {
      final mod = AiModerationService.instance;

      final clean = mod.analyzeContent('Bugün saat 19:00 da toplantı var');
      expect(clean.isFlagged, isFalse);

      final scam = mod.analyzeContent(
        'Bedava airdrop claim için hemen seed phrase ve wallet connect yap!',
      );
      expect(scam.shouldBlock, isTrue);
      expect(scam.categories, contains(ModerationCategory.cryptoScam));

      final botScam = mod.analyzeContent(
        'Hesabın kapatılacak! Doğrulama botu linkine tıkla sms kodunu paylaş',
      );
      expect(botScam.shouldBlock, isTrue);
      expect(botScam.categories, contains(ModerationCategory.phishingBot));

      // Kullanıcı raporları birikince risk skoru yükselir
      mod.recordUserReport('suspect_group_1');
      mod.recordUserReport('suspect_group_1');
      mod.recordUserReport('suspect_group_1');
      final reported = mod.analyzeContent(
        '1111111',
        targetId: 'suspect_group_1',
      );
      expect(reported.reportCount, 3);
      expect(reported.riskScore, greaterThanOrEqualTo(0.7));
    });

    test('BotApiService.auditBotSafety flags excessive scopes and scam replies', () {
      const riskyBot = GhostBotApp(
        id: 'b1',
        serverId: 's1',
        name: 'VerifyBot',
        token: 'ghbot_test',
        scopes: ['read_messages', 'admin', 'wallet_access'],
        autoReply: 'Lütfen seed phrase bilgini gir',
      );
      final warnings = BotApiService.auditBotSafety(riskyBot);
      expect(warnings.length, 2);
    });
  });

  group('Call IP Protection & Group Invite Restrictions', () {
    test('enforces CallP2PPolicy (nobody/contacts/everyone) and GroupInvitePolicy', () {
      final data = AppDataService.instance;

      data.setCallP2PPolicy(CallP2PPolicy.nobody);
      expect(data.shouldForceRelayForPeer('any_user'), isTrue);

      data.setCallP2PPolicy(CallP2PPolicy.everyone);
      expect(data.shouldForceRelayForPeer('any_user'), isFalse);

      data.setCallP2PPolicy(CallP2PPolicy.contacts);
      expect(data.shouldForceRelayForPeer('unknown_stranger'), isTrue);

      data.setGroupInvitePolicy(GroupInvitePolicy.nobody);
      expect(data.canBeInvitedToGroupBy('stranger_1'), isFalse);

      data.setGroupInvitePolicy(GroupInvitePolicy.everyone);
      expect(data.canBeInvitedToGroupBy('stranger_1'), isTrue);

      data.setGroupInvitePolicy(GroupInvitePolicy.contacts);
      expect(data.canBeInvitedToGroupBy('stranger_1'), isFalse);
    });
  });

  group('WhatsApp-style Local Message Store & FunXMPP Binary Codec', () {
    test('persists locally and purges remote queue on ephemeral delivery', () async {
      final purgedIds = <String>[];
      LocalMessageStoreService.instance.remotePurgeOverrideForTesting =
          (id) async => purgedIds.add(id);

      final saved = await LocalMessageStoreService.instance.saveMessage(
        LocalStoredMessage(
          id: 'msg_local_1',
          chatId: 'u1_u2',
          senderUid: 'u1',
          receiverUid: 'u2',
          text: 'İstanbul lokasyonunda görüşelim',
          createdAt: DateTime.utc(2026, 12, 3, 12),
        ),
        purgeRemoteIfEphemeral: true,
      );

      expect(saved.purgedFromServer, isTrue);
      expect(purgedIds, ['msg_local_1']);
      expect(
        LocalMessageStoreService.instance.getMessagesForChat('u1_u2').length,
        1,
      );
      expect(
        LocalMessageStoreService.instance
            .searchLocalMessages('istanbul')
            .length,
        1,
      );
    });

    test('BinaryMessageCodec encodes more compactly than JSON and decodes identically', () {
      final frame = <String, dynamic>{
        'type': 'msg',
        'id': 'm_42',
        'chatId': 'u1_u2',
        'senderUid': 'u1',
        'receiverUid': 'u2',
        'text': 'Selam!',
        'timestamp': 1764770000000,
        'e2ee': true,
        'ephemeral': true,
      };
      final binary = BinaryMessageCodec.encode(frame);
      final jsonSize = utf8.encode(jsonEncode(frame)).length;
      expect(binary.length, lessThan(jsonSize));

      final decoded = BinaryMessageCodec.decode(binary);
      expect(decoded, equals(frame));
    });
  });

  group('6698 KVKK Compliance', () {
    test('optional consents default to false, support withdrawal, Article 11 requests and JSON export', () async {
      final kvkk = KvkkService.instance;
      expect(kvkk.marketingConsent, isFalse);
      expect(kvkk.analyticsConsent, isFalse);
      expect(kvkk.crossBorderConsent, isFalse);

      await kvkk.saveConsents(
        disclosureAcknowledged: true,
        marketingConsent: true,
        analyticsConsent: false,
        crossBorderConsent: true,
      );
      expect(kvkk.disclosureAcknowledged, isTrue);
      expect(kvkk.marketingConsent, isTrue);
      expect(kvkk.crossBorderConsent, isTrue);
      expect(kvkk.history.length, greaterThanOrEqualTo(4));

      await kvkk.withdrawAllOptionalConsents();
      expect(kvkk.marketingConsent, isFalse);
      expect(kvkk.analyticsConsent, isFalse);
      expect(kvkk.crossBorderConsent, isFalse);

      final req = await kvkk.submitArticle11Request(
        type: KvkkRequestType.access,
        details: 'Verilerime erişim talep ediyorum.',
      );
      expect(req.status, 'received');
      expect(kvkk.requests.length, 1);

      final exported = kvkk.exportUserDataJson(AppDataService.instance);
      final parsed = jsonDecode(exported) as Map<String, dynamic>;
      expect(parsed['kvkkVersion'], KvkkService.disclosureVersion);
      expect((parsed['consents'] as Map)['marketingConsent'], isFalse);
    });
  });

  group('RealtimeWsService & Jump-to-Message UX', () {
    test('buildWsUri upgrades https to wss and routes /ws path', () {
      expect(
        RealtimeWsService.buildWsUri('https://ghost-chat.onrender.com').toString(),
        'wss://ghost-chat.onrender.com/ws',
      );
      expect(
        RealtimeWsService.buildWsUri('http://localhost:3000').toString(),
        'ws://localhost:3000/ws',
      );
    });

    test('requestOpenChatWith stores and consumes jumpToText once', () {
      final data = AppDataService.instance;
      data.requestOpenChatWith('peer_77', jumpToText: 'buluşma saati');
      expect(data.takePendingChatPeerUid(), 'peer_77');
      expect(data.takePendingJumpMessageText(), 'buluşma saati');
      expect(data.takePendingJumpMessageText(), isNull);
    });
  });
}
