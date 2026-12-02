import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/security/auth_token_manager.dart';
import 'package:ghost_chat/core/security/secure_storage_service.dart';
import 'package:ghost_chat/core/services/bot_api_service.dart';
import 'package:ghost_chat/core/services/cloud_sync_helper.dart';
import 'package:ghost_chat/core/services/firestore_service.dart';
import 'package:ghost_chat/core/services/market_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    SecureStorageService.instance.setTestBackingStore(<String, String>{});
    await AuthTokenManager.instance.clear();
    FirestoreService.restUid = null;
    MarketService.instance.resetForTesting();
  });

  tearDown(() async {
    FirestoreService.restUid = null;
    MarketService.instance.resetForTesting();
    await AuthTokenManager.instance.clear();
    SecureStorageService.instance.setTestBackingStore(null);
  });

  group('M2 Comment payload & normalization contract', () {
    test('buildCommentPayload produces canonical authorUid and content fields', () {
      final payload = FirestoreService.buildCommentPayload(
        authorUid: 'user_42',
        postId: 'post_9',
        content: 'Harika gönderi!',
        username: 'ada',
        createdAt: '2026-12-02T09:00:00Z',
      );

      expect(payload['authorUid'], 'user_42');
      expect(payload['content'], 'Harika gönderi!');
      expect(payload['postId'], 'post_9');
      expect(payload['username'], 'ada');
      expect(payload['createdAt'], '2026-12-02T09:00:00Z');
      expect(payload.containsKey('userUid'), isFalse);
      expect(payload.containsKey('text'), isFalse);
    });

    test('normalizeCommentDoc reads both legacy (userUid/text) and canonical (authorUid/content) docs', () {
      final legacy = FirestoreService.normalizeCommentDoc(
        {
          'userUid': 'u_legacy',
          'text': 'Eski yorum',
          'postId': 'p1',
        },
        'doc_legacy',
      );
      expect(legacy['id'], 'doc_legacy');
      expect(legacy['_docId'], 'doc_legacy');
      expect(legacy['authorUid'], 'u_legacy');
      expect(legacy['userUid'], 'u_legacy');
      expect(legacy['content'], 'Eski yorum');
      expect(legacy['text'], 'Eski yorum');

      final canonical = FirestoreService.normalizeCommentDoc(
        {
          '_docId': 'doc_canon',
          'authorUid': 'u_new',
          'content': 'Yeni yorum',
          'postId': 'p1',
        },
      );
      expect(canonical['id'], 'doc_canon');
      expect(canonical['authorUid'], 'u_new');
      expect(canonical['userUid'], 'u_new');
      expect(canonical['content'], 'Yeni yorum');
      expect(canonical['text'], 'Yeni yorum');
    });
  });

  group('M2 BotApiService token secrecy contract', () {
    test('toPublicMap excludes plaintext token while keeping tokenHash, and createBot keeps token in memory', () async {
      final bot = await BotApiService.instance.createBot(
        serverId: 'srv_bot_test',
        name: 'SecBot',
        triggerPrefix: '!ping',
        autoReply: 'pong',
      );
      addTearDown(() => BotApiService.instance.deleteBot(bot.id));

      expect(bot.token, startsWith('ghbot_'));
      expect(bot.tokenHash, BotApiService.hashToken(bot.token));

      final publicMap = bot.toPublicMap();
      expect(publicMap.containsKey('token'), isFalse);
      expect(publicMap['tokenHash'], bot.tokenHash);
      expect(publicMap['serverId'], 'srv_bot_test');
      expect(publicMap['triggerPrefix'], '!ping');
      expect(publicMap['autoReply'], 'pong');

      final inMemory = BotApiService.instance.botsForServer('srv_bot_test');
      expect(inMemory.any((b) => b.id == bot.id && b.token == bot.token), isTrue);
    });
  });

  group('M2 Offline/REST guards for contacts, calls, CloudSyncHelper & MarketService', () {
    test('CloudSyncHelper reflects restUid availability and guards offline calls cleanly', () async {
      expect(CloudSyncHelper.isAvailable, isFalse);
      expect(CloudSyncHelper.currentUid, isNull);

      expect(await CloudSyncHelper.getDoc('group_dms/g1'), isNull);
      expect(await CloudSyncHelper.queryCollection('group_dms'), isEmpty);
      await CloudSyncHelper.setDoc('group_dms/g1', {'name': 'x'});
      await CloudSyncHelper.deleteDoc('group_dms/g1');

      FirestoreService.restUid = 'rest_u1';
      expect(CloudSyncHelper.isAvailable, isTrue);
      expect(CloudSyncHelper.currentUid, 'rest_u1');
    });

    test('MarketService.loadMarketItems loads static catalog safely without Firebase', () async {
      await MarketService.instance.loadMarketItems();
      expect(MarketService.instance.allItems, isNotEmpty);
      expect(MarketService.instance.isLoading, isFalse);
      expect(MarketService.instance.error, isNull);
    });

    test('user_contacts and cancelOldRingingCalls guard missing auth/empty uid safely', () async {
      await FirestoreService.saveUserContact('other_uid');
      await FirestoreService.saveUserContact('same_uid', currentUid: 'same_uid');
      expect(await FirestoreService.fetchUserContacts(''), isEmpty);
      await FirestoreService.cancelOldRingingCalls(
        callerUid: '',
        receiverUid: 'r1',
      );
    });
  });

  group('M2 Firestore rules, Storage rules & composite indexes contract', () {
    test('firestore.rules enforces comments, user_contacts, bot_secrets, inventory delete, and admin-only world channels', () {
      final rules = File('firestore.rules').readAsStringSync();

      // Comments canonical authorUid/content
      expect(
        rules,
        contains('request.resource.data.authorUid == request.auth.uid'),
      );
      expect(
        rules,
        contains('request.resource.data.content is string'),
      );

      // user_contacts doc ID & ownerUid contract
      expect(rules, contains('match /user_contacts/{contactId}'));
      expect(
        rules,
        contains('resource.data.ownerUid == request.auth.uid'),
      );
      expect(
        rules,
        contains("contactId == request.auth.uid + '_' + request.resource.data.contactUid"),
      );

      // bot_secrets & bots no-plaintext-token rule
      expect(
        rules,
        contains('match /servers/{serverId}/bots/{botId}'),
      );
      expect(
        rules,
        contains("!request.resource.data.keys().hasAny(['token'])"),
      );
      expect(
        rules,
        contains('match /servers/{serverId}/bot_secrets/{botId}'),
      );

      // self-service inventory delete
      expect(
        rules,
        contains('allow delete: if isOwner(userId) || isAdmin();'),
      );

      // world != '' admin-only channel gate
      expect(rules, contains('function hasNonEmptyWorldField()'));
      expect(
        rules,
        contains('(!hasNonEmptyWorldField() || isAdmin())'),
      );

      // messages update allows isEncrypted
      expect(rules, contains("'isEncrypted'"));
    });

    test('storage.rules allows server banner.jpg and logo.png with image validation', () {
      final storage = File('storage.rules').readAsStringSync();
      expect(storage, contains('match /servers/{serverId}/{fileName}'));
      expect(storage, contains("fileName in ['banner.jpg', 'logo.png']"));
      expect(storage, contains('isAllowedImage()'));
      expect(
        storage,
        contains('request.resource.metadata.uploadedBy == request.auth.uid'),
      );
    });

    test('firestore.indexes.json contains all required composite indexes', () {
      final raw = File('firestore.indexes.json').readAsStringSync();
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final indexes = (decoded['indexes'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      bool hasIndex(String collectionGroup, List<String> fieldPaths) {
        return indexes.any((idx) {
          if (idx['collectionGroup'] != collectionGroup) return false;
          final fields = (idx['fields'] as List)
              .map((f) => (f as Map)['fieldPath'] as String)
              .toList();
          if (fields.length != fieldPaths.length) return false;
          for (var i = 0; i < fields.length; i++) {
            if (fields[i] != fieldPaths[i]) return false;
          }
          return true;
        });
      }

      expect(hasIndex('calls', ['callerUid', 'status']), isTrue);
      expect(hasIndex('calls', ['receiverUid', 'status', 'createdAt']), isTrue);
      expect(hasIndex('messages', ['chatId', 'isRead']), isTrue);
      expect(
        hasIndex('messages', ['senderUid', 'receiverUid', 'isRead']),
        isTrue,
      );
      expect(
        hasIndex('notifications', ['userUid', 'createdAt']),
        isTrue,
      );
      expect(hasIndex('notifications', ['userUid', 'isRead']), isTrue);
    });
  });
}
