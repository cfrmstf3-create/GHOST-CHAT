import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/security/e2ee_service.dart';
import 'package:ghost_chat/core/security/secure_storage_service.dart';
import 'package:ghost_chat/core/services/community_desk.dart';
import 'package:ghost_chat/core/services/group_dm_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final x25519 = X25519();
  late Map<String, String> backingStore;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    backingStore = <String, String>{};
    SecureStorageService.instance.setTestBackingStore(backingStore);
    E2EEService.instance.reset();
    GroupDmService.instance.resetForTesting();
    CommunityDesk.instance.resetForTesting();
  });

  tearDown(() {
    E2EEService.instance.reset();
    GroupDmService.instance.resetForTesting();
    CommunityDesk.instance.resetForTesting();
    SecureStorageService.instance.setTestBackingStore(null);
  });

  group('M4 E2EEService corruption recovery, notifications & TOFU', () {
    test('recovers from corrupted e2ee.x25519.<uid> storage and marks recoveredFromCorruption', () async {
      backingStore['e2ee.x25519.uid_bad_b64'] = '!!!corrupt_base64!!!';

      var notifications = 0;
      void listener() => notifications += 1;
      E2EEService.instance.addListener(listener);
      addTearDown(() => E2EEService.instance.removeListener(listener));

      await E2EEService.instance.init('uid_bad_b64');

      expect(E2EEService.instance.isReady, isTrue);
      expect(E2EEService.instance.recoveredFromCorruption, isTrue);
      expect(E2EEService.instance.publicKey, isNotNull);
      expect(notifications, greaterThanOrEqualTo(1));
      expect(
        base64Decode(backingStore['e2ee.x25519.uid_bad_b64']!).length,
        32,
      );

      // Wrong seed byte length (3 bytes instead of 32) also triggers safe recovery
      E2EEService.instance.reset();
      backingStore['e2ee.x25519.uid_short'] = base64Encode([1, 2, 3]);
      await E2EEService.instance.init('uid_short');

      expect(E2EEService.instance.isReady, isTrue);
      expect(E2EEService.instance.recoveredFromCorruption, isTrue);
      expect(
        base64Decode(backingStore['e2ee.x25519.uid_short']!).length,
        32,
      );
    });

    test('ChangeNotifier fires on initForTesting, acceptKeyChange, and restoreIdentityKey', () async {
      final aliceKp = await x25519.newKeyPair();
      final bobKp1 = await x25519.newKeyPair();
      final bobKp2 = await x25519.newKeyPair();
      final bobPub1 = base64Encode((await bobKp1.extractPublicKey()).bytes);
      final bobPub2 = base64Encode((await bobKp2.extractPublicKey()).bytes);

      var currentBobPub = bobPub1;
      var notifyCount = 0;
      void listener() => notifyCount += 1;
      E2EEService.instance.addListener(listener);
      addTearDown(() => E2EEService.instance.removeListener(listener));

      await E2EEService.instance.initForTesting(
        uid: 'alice',
        keyPair: aliceKp,
        peerKeyFetcher: (uid) async => uid == 'bob' ? currentBobPub : null,
      );
      expect(notifyCount, 1);

      // Registered peer encrypts with status isEncrypted=true
      final okEnc = await E2EEService.instance.encryptForWithStatus(
        'bob',
        'Merhaba Bob',
      );
      expect(okEnc.isEncrypted, isTrue);
      expect(E2EEService.isEncrypted(okEnc.payload), isTrue);

      // Unregistered peer with allowPlaintextIfPeerUnregistered returns isEncrypted=false
      final fallback = await E2EEService.instance.encryptForWithStatus(
        'charlie_missing',
        'Açık mesaj',
        allowPlaintextIfPeerUnregistered: true,
      );
      expect(fallback.isEncrypted, isFalse);
      expect(fallback.payload, 'Açık mesaj');

      // Rotate Bob's key -> TOFU exception & hasUnverifiedKeyChange becomes true
      currentBobPub = bobPub2;
      E2EEService.instance.expirePeerKeyCacheForTesting('bob');
      await expectLater(
        () => E2EEService.instance.encryptForWithStatus('bob', 'Yeni mesaj'),
        throwsA(isA<E2EETofuException>()),
      );
      expect(E2EEService.instance.hasUnverifiedKeyChange('bob'), isTrue);

      final beforeAccept = notifyCount;
      await E2EEService.instance.acceptKeyChange('bob');
      expect(notifyCount, greaterThan(beforeAccept));
      expect(E2EEService.instance.hasUnverifiedKeyChange('bob'), isFalse);

      // Encrypted backup + restoreIdentityKey also fires ChangeNotifier
      final backupSeed = await (await x25519.newKeyPair()).extractPrivateKeyBytes();
      final backupDoc = await E2EEService.instance.encryptSeedWithPassphrase(
        backupSeed,
        'kurtarma-parolasi-123',
      );
      E2EEService.instance.backupFetcherOverrideForTesting = (_) async => backupDoc;

      final beforeRestore = notifyCount;
      await E2EEService.instance.restoreIdentityKey('kurtarma-parolasi-123');
      expect(notifyCount, greaterThan(beforeRestore));
    });
  });

  group('M4 GroupDmService X25519 + AES-256-GCM roundtrip & compatibility', () {
    test('encrypts persisted/cloud payloads while keeping plaintext in memory and decrypts on peer', () async {
      final aliceKp = await x25519.newKeyPair();
      final bobKp = await x25519.newKeyPair();
      final alicePub = base64Encode((await aliceKp.extractPublicKey()).bytes);
      final bobPub = base64Encode((await bobKp.extractPublicKey()).bytes);

      Future<String?> keyFetcher(String uid) async {
        if (uid == 'alice') return alicePub;
        if (uid == 'bob') return bobPub;
        return null;
      }

      await E2EEService.instance.initForTesting(
        uid: 'alice',
        keyPair: aliceKp,
        peerKeyFetcher: keyFetcher,
      );

      final cloudDocs = <String, Map<String, dynamic>>{};
      GroupDmService.instance.setDocOverrideForTesting = (path, data) async {
        cloudDocs[path] = Map<String, dynamic>.from(jsonDecode(jsonEncode(data)) as Map);
      };

      final group = await GroupDmService.instance.createGroup(
        name: 'Gizli Ekip',
        memberUids: ['alice', 'bob'],
      );
      final sent = await GroupDmService.instance.sendMessage(
        groupId: group.id,
        senderUid: 'alice',
        senderName: 'Alice',
        text: 'Operasyon saat 22:00',
      );
      expect(sent, isTrue);

      // In-memory UI model keeps plaintext
      expect(
        GroupDmService.instance.groups.single.messages.single.text,
        'Operasyon saat 22:00',
      );

      // Cloud wire payload and SharedPreferences store encrypted e2ee:g1 payload & wrappedKeys
      final wireDoc = cloudDocs['group_dms/${group.id}'];
      expect(wireDoc, isNotNull);
      final wireMessages = (wireDoc!['messages'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      final wireText = wireMessages.single['text'] as String;
      expect(E2EEService.isGroupEncrypted(wireText), isTrue);
      expect(wireText.length, lessThanOrEqualTo(2000));
      expect((wireDoc['wrappedKeys'] as Map).keys, containsAll(['alice', 'bob']));

      final prefs = await SharedPreferences.getInstance();
      final rawPrefs = prefs.getString('ghost_group_dms_v1')!;
      expect(rawPrefs, isNot(contains('Operasyon saat 22:00')));
      expect(rawPrefs, contains(E2EEService.groupPrefix));

      // Bob syncs from cloud and decrypts using his X25519 private key
      GroupDmService.instance.resetForTesting();
      await E2EEService.instance.initForTesting(
        uid: 'bob',
        keyPair: bobKp,
        peerKeyFetcher: keyFetcher,
      );
      GroupDmService.instance.currentUidOverrideForTesting = 'bob';
      GroupDmService.instance.queryCollectionOverrideForTesting = (
        collection, {
        arrayContainsField,
        arrayContainsValue,
      }) async {
        return [wireDoc];
      };

      await GroupDmService.instance.syncFromCloud();
      expect(
        GroupDmService.instance.groups.single.messages.single.text,
        'Operasyon saat 22:00',
      );
    });

    test('remains compatible when E2EEService.isReady == false and with legacy plaintext messages', () async {
      expect(E2EEService.instance.isReady, isFalse);
      final g = await GroupDmService.instance.createGroup(
        name: 'Düz Grup',
        memberUids: ['u1', 'u2'],
      );
      final ok = await GroupDmService.instance.sendMessage(
        groupId: g.id,
        senderUid: 'u1',
        senderName: 'u1',
        text: 'Düz metin mesaj',
      );
      expect(ok, isTrue);
      expect(
        GroupDmService.instance.groups.single.messages.single.text,
        'Düz metin mesaj',
      );

      // Legacy plaintext message hydrates cleanly even when E2EE becomes ready
      final aliceKp = await x25519.newKeyPair();
      await E2EEService.instance.initForTesting(
        uid: 'u1',
        keyPair: aliceKp,
        peerKeyFetcher: (_) async => null,
      );
      GroupDmService.instance.resetForTesting();
      GroupDmService.instance.currentUidOverrideForTesting = 'u1';
      GroupDmService.instance.queryCollectionOverrideForTesting = (
        collection, {
        arrayContainsField,
        arrayContainsValue,
      }) async {
        return [
          {
            'id': 'legacy_grp_1',
            'name': 'Eski Grup',
            'memberUids': ['u1', 'u2'],
            'messages': [
              {
                'id': 'm_old',
                'senderUid': 'u2',
                'senderName': 'u2',
                'text': 'Eski şifresiz satır',
                'timestamp': DateTime(2026, 1, 1).toIso8601String(),
              },
            ],
          },
        ];
      };
      await GroupDmService.instance.syncFromCloud();
      expect(
        GroupDmService.instance.groups.single.messages.single.text,
        'Eski şifresiz satır',
      );
    });
  });

  group('M4 CommunityDesk X25519 + AES-256-GCM roundtrip & size bounds', () {
    test('encrypts lines within 2000-char rule limit, keeps memory plaintext, and decrypts for peer', () async {
      final aliceKp = await x25519.newKeyPair();
      final bobKp = await x25519.newKeyPair();
      final alicePub = base64Encode((await aliceKp.extractPublicKey()).bytes);
      final bobPub = base64Encode((await bobKp.extractPublicKey()).bytes);

      Future<String?> keyFetcher(String uid) async {
        if (uid == 'alice') return alicePub;
        if (uid == 'bob') return bobPub;
        return null;
      }

      await E2EEService.instance.initForTesting(
        uid: 'alice',
        keyPair: aliceKp,
        peerKeyFetcher: keyFetcher,
      );

      final threadDocs = <String, Map<String, dynamic>>{};
      final sentLines = <Map<String, dynamic>>[];

      CommunityDesk.instance.createGroupThreadOverrideForTesting = ({
        required String id,
        required String name,
        required List<String> members,
      }) async {
        threadDocs[id] = {
          'id': id,
          'name': name,
          'members': members,
        };
      };
      CommunityDesk.instance.groupThreadUpdaterForTesting = (groupId, fields) async {
        threadDocs[groupId] = {
          ...?threadDocs[groupId],
          ...fields,
        };
      };
      CommunityDesk.instance.groupThreadFetcherForTesting =
          (groupId) async => threadDocs[groupId];
      CommunityDesk.instance.sendGroupLineOverrideForTesting = ({
        required String groupId,
        required String senderUid,
        required String sender,
        required String text,
      }) async {
        sentLines.add({
          'groupId': groupId,
          'senderUid': senderUid,
          'sender': sender,
          'text': text,
          'at': DateTime.now().toIso8601String(),
        });
      };

      final groupId = await CommunityDesk.instance.createGroup(
        'Topluluk Grubu',
        ['alice', 'bob'],
      );
      await CommunityDesk.instance.sendGroup(
        groupId,
        'alice',
        'Gizli topluluk mesajı',
      );

      // Long message (> 2000 chars) chunks safely so every wire line stays <= 2000 chars
      final longPlain = 'G' * 2500;
      await CommunityDesk.instance.sendGroup(groupId, 'alice', longPlain);

      expect(sentLines.length, greaterThanOrEqualTo(3));
      for (final line in sentLines) {
        final wire = line['text'] as String;
        expect(E2EEService.isGroupEncrypted(wire), isTrue);
        expect(wire.length, lessThanOrEqualTo(2000));
      }

      final memMessages = (CommunityDesk.instance.groups().single['messages'] as List)
          .cast<Map<String, dynamic>>();
      expect(memMessages.first['text'], 'Gizli topluluk mesajı');

      // SharedPreferences does not store plaintext
      final prefs = await SharedPreferences.getInstance();
      final userDeskRaw = prefs.getString('community_user_desk')!;
      expect(userDeskRaw, isNot(contains('Gizli topluluk mesajı')));

      // Bob binds & loads lines and decrypts Alice's encrypted message + legacy plaintext line
      CommunityDesk.instance.resetForTesting();
      await E2EEService.instance.initForTesting(
        uid: 'bob',
        keyPair: bobKp,
        peerKeyFetcher: keyFetcher,
      );
      CommunityDesk.instance.fetchMyGroupsOverrideForTesting = (_) async {
        return [threadDocs[groupId]!];
      };
      CommunityDesk.instance.groupThreadFetcherForTesting =
          (id) async => threadDocs[id];
      CommunityDesk.instance.fetchGroupLinesOverrideForTesting = (id) async {
        return [
          sentLines.first,
          {
            'groupId': id,
            'senderUid': 'alice',
            'sender': 'alice',
            'text': 'Eski düz metin satırı',
            'at': DateTime.now().add(const Duration(seconds: 1)).toIso8601String(),
          },
        ];
      };

      await CommunityDesk.instance.bindUser('bob');
      await CommunityDesk.instance.loadGroupLines(groupId);

      final bobMessages = (CommunityDesk.instance.groups().single['messages'] as List)
          .cast<Map<String, dynamic>>();
      expect(
        bobMessages.any((m) => m['text'] == 'Gizli topluluk mesajı'),
        isTrue,
      );
      expect(
        bobMessages.any((m) => m['text'] == 'Eski düz metin satırı'),
        isTrue,
      );
    });

    test('CommunityDesk sends plaintext when E2EEService.isReady == false', () async {
      expect(E2EEService.instance.isReady, isFalse);
      final sent = <String>[];
      CommunityDesk.instance.createGroupThreadOverrideForTesting = ({
        required String id,
        required String name,
        required List<String> members,
      }) async {};
      CommunityDesk.instance.sendGroupLineOverrideForTesting = ({
        required String groupId,
        required String senderUid,
        required String sender,
        required String text,
      }) async {
        sent.add(text);
      };

      final id = await CommunityDesk.instance.createGroup('Açık', ['u1', 'u2']);
      await CommunityDesk.instance.sendGroup(id, 'u1', 'Düz selam');
      expect(
        (CommunityDesk.instance.groups().single['messages'] as List).single['text'],
        'Düz selam',
      );
    });
  });

  group('M4 Concurrency regressions', () {
    test('CommunityDesk.sendGroup preserves all 5 concurrent messages and single shared key for Bob', () async {
      final aliceKp = await x25519.newKeyPair();
      final bobKp = await x25519.newKeyPair();
      final alicePub = base64Encode((await aliceKp.extractPublicKey()).bytes);
      final bobPub = base64Encode((await bobKp.extractPublicKey()).bytes);

      Future<String?> keyFetcher(String uid) async {
        if (uid == 'alice') return alicePub;
        if (uid == 'bob') return bobPub;
        return null;
      }

      await E2EEService.instance.initForTesting(
        uid: 'alice',
        keyPair: aliceKp,
        peerKeyFetcher: keyFetcher,
      );

      final threadDocs = <String, Map<String, dynamic>>{};
      final sentLines = <Map<String, dynamic>>[];
      var seq = 0;

      CommunityDesk.instance.createGroupThreadOverrideForTesting = ({
        required String id,
        required String name,
        required List<String> members,
      }) async {
        threadDocs[id] = {
          'id': id,
          'name': name,
          'members': members,
        };
      };
      CommunityDesk.instance.groupThreadUpdaterForTesting =
          (groupId, fields) async {
        threadDocs[groupId] = {
          ...?threadDocs[groupId],
          ...fields,
        };
      };
      CommunityDesk.instance.groupThreadFetcherForTesting =
          (groupId) async => threadDocs[groupId];
      CommunityDesk.instance.sendGroupLineOverrideForTesting = ({
        required String groupId,
        required String senderUid,
        required String sender,
        required String text,
      }) async {
        seq += 1;
        sentLines.add({
          'groupId': groupId,
          'senderUid': senderUid,
          'sender': sender,
          'text': text,
          'at': DateTime.now().add(Duration(milliseconds: seq)).toIso8601String(),
        });
      };

      final gid = await CommunityDesk.instance.createGroup(
        'RaceGrp',
        ['alice', 'bob'],
      );

      await Future.wait([
        for (var i = 0; i < 5; i++)
          CommunityDesk.instance.sendGroup(gid, 'alice', 'msg_$i'),
      ]);

      final aliceMsgs =
          (CommunityDesk.instance.groups().single['messages'] as List)
              .cast<Map<String, dynamic>>()
              .map((m) => '${m['text']}')
              .toList();
      expect(aliceMsgs.length, 5);
      for (var i = 0; i < 5; i++) {
        expect(aliceMsgs, contains('msg_$i'));
      }
      expect(sentLines.length, 5);

      // Bob (separate device) decrypts all 5 concurrent lines with the single shared group key
      SharedPreferences.setMockInitialValues({});
      CommunityDesk.instance.resetForTesting();
      await E2EEService.instance.initForTesting(
        uid: 'bob',
        keyPair: bobKp,
        peerKeyFetcher: keyFetcher,
      );
      CommunityDesk.instance.fetchMyGroupsOverrideForTesting =
          (_) async => [threadDocs[gid]!];
      CommunityDesk.instance.groupThreadFetcherForTesting =
          (id) async => threadDocs[id];
      CommunityDesk.instance.fetchGroupLinesOverrideForTesting =
          (_) async => sentLines;

      await CommunityDesk.instance.bindUser('bob');
      await CommunityDesk.instance.loadGroupLines(gid);

      final bobMsgs =
          (CommunityDesk.instance.groups().single['messages'] as List)
              .cast<Map<String, dynamic>>()
              .map((m) => '${m['text']}')
              .toList();
      expect(bobMsgs.length, 5);
      for (var i = 0; i < 5; i++) {
        expect(bobMsgs, contains('msg_$i'));
      }
    });

    test('GroupDmService._ensureGroupKey coalesces concurrent first sends so Bob decrypts all 3 messages', () async {
      final aliceKp = await x25519.newKeyPair();
      final bobKp = await x25519.newKeyPair();
      final alicePub = base64Encode((await aliceKp.extractPublicKey()).bytes);
      final bobPub = base64Encode((await bobKp.extractPublicKey()).bytes);

      // Step 1: Create group before E2EE is ready (no cached group key yet)
      expect(E2EEService.instance.isReady, isFalse);
      final g = await GroupDmService.instance.createGroup(
        name: 'RaceDm',
        memberUids: ['alice', 'bob'],
      );

      // Step 2: Initialize Alice E2EE with async peerKeyFetcher delay
      await E2EEService.instance.initForTesting(
        uid: 'alice',
        keyPair: aliceKp,
        peerKeyFetcher: (uid) async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          if (uid == 'alice') return alicePub;
          if (uid == 'bob') return bobPub;
          return null;
        },
      );

      Map<String, dynamic>? latestCloudDoc;
      GroupDmService.instance.setDocOverrideForTesting = (path, data) async {
        if (path == 'group_dms/${g.id}') {
          latestCloudDoc =
              Map<String, dynamic>.from(jsonDecode(jsonEncode(data)) as Map);
        }
      };

      // Step 3: Fire 3 concurrent first messages
      final results = await Future.wait([
        for (var i = 0; i < 3; i++)
          GroupDmService.instance.sendMessage(
            groupId: g.id,
            senderUid: 'alice',
            senderName: 'Alice',
            text: 'concurrent_$i',
          ),
      ]);
      expect(results, everyElement(isTrue));
      expect(latestCloudDoc, isNotNull);

      // Step 4: Reset GroupDmService, switch to Bob, syncFromCloud and verify decryption
      GroupDmService.instance.resetForTesting();
      await E2EEService.instance.initForTesting(
        uid: 'bob',
        keyPair: bobKp,
        peerKeyFetcher: (uid) async {
          if (uid == 'alice') return alicePub;
          if (uid == 'bob') return bobPub;
          return null;
        },
      );
      GroupDmService.instance.currentUidOverrideForTesting = 'bob';
      GroupDmService.instance.queryCollectionOverrideForTesting = (
        collection, {
        arrayContainsField,
        arrayContainsValue,
      }) async {
        return [latestCloudDoc!];
      };

      await GroupDmService.instance.syncFromCloud();
      final bobTexts = GroupDmService.instance.groups.single.messages
          .map((m) => m.text)
          .toList();
      expect(bobTexts.length, 3);
      expect(bobTexts, isNot(contains(GroupDmService.lockedPlaceholder)));
      expect(
        bobTexts,
        containsAll(['concurrent_0', 'concurrent_1', 'concurrent_2']),
      );
    });
  });
}
