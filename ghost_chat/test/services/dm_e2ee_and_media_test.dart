import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/models/market_item_model.dart';
import 'package:ghost_chat/core/security/e2ee_service.dart';
import 'package:ghost_chat/core/services/app_data_service.dart';
import 'package:ghost_chat/core/services/firestore_service.dart';
import 'package:ghost_chat/core/services/market_service.dart';
import 'package:ghost_chat/core/services/media_service.dart';
import 'package:ghost_chat/core/services/payment_service.dart';
import 'package:ghost_chat/features/chat/presentation/pages/chat_page.dart';
import 'package:ghost_chat/firebase_options.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final x25519 = X25519();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppDataService.instance.clearAllData();
    AppDataService.instance.clearDirectMessageError();
    E2EEService.instance.reset();
    FirestoreService.sendMessageOverrideForTesting = null;
    FirestoreService.editMessageOverrideForTesting = null;
    PaymentService.httpClientOverrideForTesting = null;
    PaymentService.backendUrlOverrideForTesting = null;
    PaymentService.paymentEnabledOverrideForTesting = null;
    PaymentService.idTokenProviderForTesting = null;
    PaymentService.urlLauncherOverrideForTesting = null;
    MarketService.instance.resetForTesting();
  });

  tearDown(() {
    E2EEService.instance.reset();
    FirestoreService.sendMessageOverrideForTesting = null;
    FirestoreService.editMessageOverrideForTesting = null;
    PaymentService.httpClientOverrideForTesting = null;
    PaymentService.backendUrlOverrideForTesting = null;
    PaymentService.paymentEnabledOverrideForTesting = null;
    PaymentService.idTokenProviderForTesting = null;
    PaymentService.urlLauncherOverrideForTesting = null;
    MarketService.instance.resetForTesting();
  });

  group('DM E2EE Send, Edit & Cache Privacy', () {
    test('sendDirectMessage rolls back phantom message and emits error on E2EEException',
        () async {
      final aliceKp = await x25519.newKeyPair();
      await E2EEService.instance.initForTesting(
        uid: 'alice',
        keyPair: aliceKp,
        peerKeyFetcher: (_) async =>
            throw const E2EEException('TOFU key mismatch'),
      );

      AppDataService.instance.setCurrentUserForTesting(
        const GhostUserModel(
          uid: 'alice',
          username: 'alice',
          fullName: 'Alice',
          email: 'alice@example.com',
        ),
      );

      var sendCalled = false;
      FirestoreService.sendMessageOverrideForTesting = (_) async {
        sendCalled = true;
        return 'never';
      };

      final msgId = AppDataService.instance.sendDirectMessage(
        'bob',
        'Gizli mesaj',
        messageIdOverride: 'msg_rollback_1',
      );
      expect(msgId, 'msg_rollback_1');

      await AppDataService.instance.lastSendFuture;

      expect(sendCalled, isFalse);
      expect(AppDataService.instance.getMessagesForUser('bob'), isEmpty);
      expect(
        AppDataService.instance.lastDirectMessageError.value,
        contains('TOFU key mismatch'),
      );
    });

    test('sendDirectMessage redacts replyToText when wireText is E2EE-encrypted',
        () async {
      final aliceKp = await x25519.newKeyPair();
      final bobKp = await x25519.newKeyPair();
      final bobPub = base64Encode((await bobKp.extractPublicKey()).bytes);

      await E2EEService.instance.initForTesting(
        uid: 'alice',
        keyPair: aliceKp,
        peerKeyFetcher: (uid) async => uid == 'bob' ? bobPub : null,
      );

      AppDataService.instance.setCurrentUserForTesting(
        const GhostUserModel(
          uid: 'alice',
          username: 'alice',
          fullName: 'Alice',
          email: 'alice@example.com',
        ),
      );

      Map<String, dynamic>? capturedPayload;
      FirestoreService.sendMessageOverrideForTesting = (payload) async {
        capturedPayload = payload;
        return payload['id'] as String;
      };

      AppDataService.instance.sendDirectMessage(
        'bob',
        'Yeni şifreli yanıt',
        replyToId: 'msg_orig',
        replyToText: 'Çok gizli önceki mesaj',
        replyToSender: 'Bob',
        messageIdOverride: 'msg_reply_1',
      );

      await AppDataService.instance.lastSendFuture;

      expect(capturedPayload, isNotNull);
      expect(
        E2EEService.isEncrypted(capturedPayload!['messageText'] as String),
        isTrue,
      );
      expect(capturedPayload!['replyToText'], isNot('Çok gizli önceki mesaj'));
      expect(capturedPayload!['replyToText'], '🔒 Şifreli mesaj');
    });

    test('editDirectMessage does not downgrade to plaintext on E2EEException',
        () async {
      final aliceKp = await x25519.newKeyPair();
      await E2EEService.instance.initForTesting(
        uid: 'alice',
        keyPair: aliceKp,
        peerKeyFetcher: (_) async =>
            throw const E2EEException('TOFU key changed on edit'),
      );

      AppDataService.instance.setCurrentUserForTesting(
        const GhostUserModel(
          uid: 'alice',
          username: 'alice',
          fullName: 'Alice',
          email: 'alice@example.com',
        ),
      );

      AppDataService.instance.injectDirectMessage(
        conversationWithUid: 'bob',
        message: GhostChatMessage(
          id: 'msg_edit_1',
          senderUid: 'alice',
          receiverUid: 'bob',
          text: 'Eski metin',
          timestamp: DateTime(2026, 1, 1),
        ),
      );

      var editCalled = false;
      FirestoreService.editMessageOverrideForTesting = (_, __) async {
        editCalled = true;
      };

      await AppDataService.instance.editDirectMessage(
        'bob',
        'msg_edit_1',
        'Yeni düz metin',
      );

      expect(editCalled, isFalse);
      final local = AppDataService.instance.getMessagesForUser('bob').single;
      expect(local.text, 'Eski metin');
      expect(local.isEdited, isFalse);
      expect(
        AppDataService.instance.lastDirectMessageError.value,
        contains('TOFU key changed on edit'),
      );
    });

    test('SharedPreferences user_chats never persists plaintext DM message text',
        () async {
      AppDataService.instance.setCurrentUserForTesting(
        const GhostUserModel(
          uid: 'alice',
          username: 'alice',
          fullName: 'Alice',
          email: 'alice@example.com',
        ),
      );

      AppDataService.instance.injectDirectMessage(
        conversationWithUid: 'bob',
        message: GhostChatMessage(
          id: 'msg_plain_secret',
          senderUid: 'alice',
          receiverUid: 'bob',
          text: 'ULTRA_SECRET_DM_BODY_123',
          replyToText: 'ULTRA_SECRET_REPLY_456',
          timestamp: DateTime(2026, 1, 1),
        ),
      );

      AppDataService.instance.injectDirectMessage(
        conversationWithUid: 'bob',
        message: GhostChatMessage(
          id: 'msg_cipher_env',
          senderUid: 'alice',
          receiverUid: 'bob',
          text: 'e2ee:v1:ciphertext_envelope',
          timestamp: DateTime(2026, 1, 2),
        ),
      );

      await AppDataService.instance.saveToStorageForTesting();

      final prefs = await SharedPreferences.getInstance();
      final rawChats = prefs.getString('user_chats') ?? '';
      expect(rawChats, isNotEmpty);
      expect(rawChats.contains('ULTRA_SECRET_DM_BODY_123'), isFalse);
      expect(rawChats.contains('ULTRA_SECRET_REPLY_456'), isFalse);
      expect(rawChats.contains('e2ee:v1:ciphertext_envelope'), isTrue);
    });

    test('ChatPage notification body redacts DM plaintext when E2EE is ready',
        () {
      final redacted = ChatPage.buildMessageNotificationBody(
        currentUsername: 'alice',
        text: 'Gizli içerik',
        hasGhostLife: false,
        isE2eeReady: true,
      );
      expect(redacted, 'alice: 🔒 Yeni şifreli mesaj');
      expect(redacted.contains('Gizli içerik'), isFalse);

      final plain = ChatPage.buildMessageNotificationBody(
        currentUsername: 'alice',
        text: 'Açık içerik',
        hasGhostLife: false,
        isE2eeReady: false,
      );
      expect(plain, 'alice: Açık içerik');
    });

    test('media-only and voice-only replies redact replyToText when E2EE is ready',
        () async {
      final aliceKp = await x25519.newKeyPair();
      final bobKp = await x25519.newKeyPair();
      final bobPub = base64Encode((await bobKp.extractPublicKey()).bytes);

      await E2EEService.instance.initForTesting(
        uid: 'alice',
        keyPair: aliceKp,
        peerKeyFetcher: (uid) async => uid == 'bob' ? bobPub : null,
      );

      AppDataService.instance.setCurrentUserForTesting(
        const GhostUserModel(
          uid: 'alice',
          username: 'alice',
          fullName: 'Alice',
          email: 'alice@example.com',
        ),
      );

      final payloads = <Map<String, dynamic>>[];
      FirestoreService.sendMessageOverrideForTesting = (payload) async {
        payloads.add(payload);
        return payload['id'] as String;
      };

      // 1) Image-only reply with empty text
      AppDataService.instance.sendDirectMessage(
        'bob',
        '',
        imageUrl: 'https://example.com/photo.png',
        replyToId: 'm_prev',
        replyToText: 'SECRET_QUOTED_TEXT_IMAGE',
        replyToSender: 'Bob',
        messageIdOverride: 'msg_img_reply',
      );
      final imgOk = await AppDataService.instance.lastSendFuture;
      expect(imgOk, isTrue);

      // 2) Voice-only reply with empty text
      AppDataService.instance.sendDirectMessage(
        'bob',
        '',
        audioDataUri: 'data:audio/aac;base64,AAAA',
        audioDurationSec: 4,
        replyToId: 'm_prev',
        replyToText: 'SECRET_QUOTED_TEXT_VOICE',
        replyToSender: 'Bob',
        messageIdOverride: 'msg_voice_reply',
      );
      final voiceOk = await AppDataService.instance.lastSendFuture;
      expect(voiceOk, isTrue);

      expect(payloads.length, 2);
      expect(payloads[0]['replyToText'], '🔒 Şifreli mesaj');
      expect(payloads[1]['replyToText'], '🔒 Şifreli mesaj');
    });

    test('non-E2EEException encryption errors roll back sendDirectMessage and abort editDirectMessage',
        () async {
      final aliceKp = await x25519.newKeyPair();
      await E2EEService.instance.initForTesting(
        uid: 'alice',
        keyPair: aliceKp,
        peerKeyFetcher: (_) async => throw const FormatException('Corrupt peer key'),
      );

      AppDataService.instance.setCurrentUserForTesting(
        const GhostUserModel(
          uid: 'alice',
          username: 'alice',
          fullName: 'Alice',
          email: 'alice@example.com',
        ),
      );

      var sendCalled = false;
      FirestoreService.sendMessageOverrideForTesting = (_) async {
        sendCalled = true;
        return 'never';
      };

      AppDataService.instance.sendDirectMessage(
        'bob',
        'Gizli mesaj',
        messageIdOverride: 'msg_fmt_err',
      );
      final sendOk = await AppDataService.instance.lastSendFuture;

      expect(sendOk, isFalse);
      expect(sendCalled, isFalse);
      expect(AppDataService.instance.getMessagesForUser('bob'), isEmpty);
      expect(
        AppDataService.instance.lastDirectMessageError.value,
        contains('Corrupt peer key'),
      );

      // Edit path should also abort without plaintext downgrade on non-E2EEException
      AppDataService.instance.clearDirectMessageError();
      AppDataService.instance.injectDirectMessage(
        conversationWithUid: 'bob',
        message: GhostChatMessage(
          id: 'msg_edit_fmt',
          senderUid: 'alice',
          receiverUid: 'bob',
          text: 'Orijinal metin',
          timestamp: DateTime(2026, 1, 1),
        ),
      );

      var editCalled = false;
      FirestoreService.editMessageOverrideForTesting = (_, __) async {
        editCalled = true;
      };

      await AppDataService.instance.editDirectMessage(
        'bob',
        'msg_edit_fmt',
        'Düzenlenmiş metin',
      );

      expect(editCalled, isFalse);
      expect(
        AppDataService.instance.getMessagesForUser('bob').single.text,
        'Orijinal metin',
      );
      expect(
        AppDataService.instance.lastDirectMessageError.value,
        contains('Corrupt peer key'),
      );
    });

    test('ChatPage.decryptRemotePayload decrypts valid E2EE ciphertext and never leaks raw ciphertext',
        () async {
      final aliceKp = await x25519.newKeyPair();
      final bobKp = await x25519.newKeyPair();
      final alicePub = base64Encode((await aliceKp.extractPublicKey()).bytes);
      final bobPub = base64Encode((await bobKp.extractPublicKey()).bytes);
      final dir = {'alice': alicePub, 'bob': bobPub};

      await E2EEService.instance.initForTesting(
        uid: 'alice',
        keyPair: aliceKp,
        peerKeyFetcher: (uid) async => dir[uid],
      );
      final cipher =
          await E2EEService.instance.encryptFor('bob', 'Merhaba Mobil');

      await E2EEService.instance.initForTesting(
        uid: 'bob',
        keyPair: bobKp,
        peerKeyFetcher: (uid) async => dir[uid],
      );

      final decrypted = await ChatPage.decryptRemotePayload(
        payload: cipher,
        senderUid: 'alice',
        receiverUid: 'bob',
      );
      expect(decrypted, 'Merhaba Mobil');

      // When E2EE is not ready, raw e2ee:v1:... must not be returned
      E2EEService.instance.reset();
      final fallback = await ChatPage.decryptRemotePayload(
        payload: cipher,
        senderUid: 'alice',
        receiverUid: 'bob',
      );
      expect(fallback.startsWith(E2EEService.prefix), isFalse);
      expect(fallback, isNot(contains(cipher)));

      // chatPreviewText must never expose raw e2ee:v1:... ciphertext
      final preview = chatPreviewText(
        GhostChatMessage(
          id: 'p1',
          senderUid: 'alice',
          receiverUid: 'bob',
          text: cipher,
          timestamp: DateTime(2026, 1, 1),
        ),
        'bob',
      );
      expect(preview, '🔒 Şifreli mesaj');
    });
  });

  group('FirestoreService.createUser Payload', () {
    test('omits badge when null and includes badge when explicitly provided',
        () {
      final withoutBadge = FirestoreService.buildCreateUserPayload(
        uid: 'u1',
        username: 'ali',
        email: 'ali@example.com',
      );
      expect(withoutBadge.containsKey('badge'), isFalse);
      expect(withoutBadge['uid'], 'u1');

      final withBadge = FirestoreService.buildCreateUserPayload(
        uid: 'u1',
        username: 'ali',
        email: 'ali@example.com',
        badge: 'SUPPORTER',
      );
      expect(withBadge['badge'], 'SUPPORTER');
    });
  });

  group('MediaService Bucket, Tokens & Pathing', () {
    test('storageBucket matches DefaultFirebaseOptions', () {
      expect(
        MediaService.storageBucket,
        DefaultFirebaseOptions.currentPlatform.storageBucket,
      );
      expect(MediaService.storageBucket, 'ghost-chat-ae9f9.firebasestorage.app');
    });

    test('extractDownloadToken and buildDownloadUrl handle multi-token and empty tokens',
        () {
      expect(MediaService.extractDownloadToken('tok1, tok2'), 'tok1');
      expect(MediaService.extractDownloadToken(' , tok2 , '), 'tok2');
      expect(MediaService.extractDownloadToken(''), isNull);
      expect(MediaService.extractDownloadToken(null), isNull);

      final withToken =
          MediaService.buildDownloadUrl('uploads%2Fu1%2Fa.png', 'tok1,tok2');
      expect(
        withToken,
        'https://firebasestorage.googleapis.com/v0/b/ghost-chat-ae9f9.firebasestorage.app/o/uploads%2Fu1%2Fa.png?alt=media&token=tok1',
      );

      final withoutToken =
          MediaService.buildDownloadUrl('uploads%2Fu1%2Fa.png', '');
      expect(
        withoutToken,
        'https://firebasestorage.googleapis.com/v0/b/ghost-chat-ae9f9.firebasestorage.app/o/uploads%2Fu1%2Fa.png?alt=media',
      );
      expect(withoutToken.contains('token='), isFalse);
    });

    test('buildUploadObjectPath requires non-empty authenticated uid', () {
      expect(
        () => MediaService.buildUploadObjectPath('', 'a.png'),
        throwsStateError,
      );
      expect(
        () => MediaService.buildUploadObjectPath('   ', 'a.png'),
        throwsStateError,
      );
      expect(
        () => MediaService.buildUploadObjectPath(null, 'a.png'),
        throwsStateError,
      );
      expect(
        MediaService.buildUploadObjectPath('uid_42', 'photo.png'),
        'uploads/uid_42/photo.png',
      );
    });
  });

  group('PaymentService Callable vs Custom REST Envelopes', () {
    test('detects cloudfunctions.net vs Render REST and builds matching URIs',
        () {
      const cfBase = 'https://us-central1-ghost-chat-ae9f9.cloudfunctions.net';
      const restBase = 'https://ghost-chat-backend-voae.onrender.com';

      expect(PaymentService.isCloudFunctionsBackend(cfBase), isTrue);
      expect(PaymentService.isCloudFunctionsBackend(restBase), isFalse);

      expect(
        PaymentService.buildEndpointUri('createPayment', cfBase).toString(),
        '$cfBase/createIyzicoPayment',
      );
      expect(
        PaymentService.buildEndpointUri('checkSupporter', cfBase).toString(),
        '$cfBase/checkSupporterStatus',
      );
      expect(
        PaymentService.buildEndpointUri('marketPurchase', cfBase).toString(),
        '$cfBase/createMarketPayment',
      );

      expect(
        PaymentService.buildEndpointUri('createPayment', restBase).toString(),
        '$restBase/create-payment',
      );
      expect(
        PaymentService.buildEndpointUri('checkSupporter', restBase).toString(),
        '$restBase/check-supporter',
      );
      expect(
        PaymentService.buildEndpointUri('marketPurchase', restBase).toString(),
        '$restBase/api/payment/market-purchase',
      );
    });

    test('wraps/unwraps callable envelope on cloudfunctions.net', () async {
      PaymentService.paymentEnabledOverrideForTesting = true;
      PaymentService.backendUrlOverrideForTesting =
          'https://us-central1-ghost-chat-ae9f9.cloudfunctions.net';
      PaymentService.idTokenProviderForTesting = () async => 'fake_id_token';
      String? launchedUrl;
      PaymentService.urlLauncherOverrideForTesting = (url) async {
        launchedUrl = url;
        return true;
      };

      final capturedBodies = <Map<String, dynamic>>[];
      final capturedPaths = <String>[];
      PaymentService.httpClientOverrideForTesting = MockClient((req) async {
        capturedPaths.add(req.url.path);
        capturedBodies
            .add(Map<String, dynamic>.from(jsonDecode(req.body) as Map));
        if (req.url.path == '/createIyzicoPayment') {
          return http.Response(
            jsonEncode({
              'result': {
                'success': true,
                'checkoutFormUrl': 'https://sandbox-iyzico.example/pay/1',
              },
            }),
            200,
          );
        }
        if (req.url.path == '/checkSupporterStatus') {
          return http.Response(
            jsonEncode({
              'result': {'isSupporter': true},
            }),
            200,
          );
        }
        if (req.url.path == '/createMarketPayment') {
          return http.Response(
            jsonEncode({
              'result': {
                'success': true,
                'checkoutFormUrl': 'https://sandbox-iyzico.example/market/9',
              },
            }),
            200,
          );
        }
        return http.Response('Not found', 404);
      });

      final payOk = await PaymentService.initiatePayment(
        planId: 'monthly',
        userId: 'u1',
        userEmail: 'u1@example.com',
        userName: 'User One',
      );
      expect(payOk, isTrue);
      expect(launchedUrl, 'https://sandbox-iyzico.example/pay/1');
      expect(capturedBodies[0]['data'], isA<Map<String, dynamic>>());
      expect(capturedBodies[0]['data']['planId'], 'monthly');

      final supOk = await PaymentService.checkSupporterStatus('u1');
      expect(supOk, isTrue);
      expect(capturedBodies[1]['data']['userId'], 'u1');

      final marketOk = await PaymentService.purchaseMarketItem(
        userId: 'u1',
        userEmail: 'u1@example.com',
        userName: 'User One',
        itemId: 'bg_neon',
        itemName: 'Neon BG',
        price: 25,
      );
      expect(marketOk, isTrue);
      expect(launchedUrl, 'https://sandbox-iyzico.example/market/9');
      expect(capturedBodies[2]['data']['itemId'], 'bg_neon');
      expect(capturedPaths, [
        '/createIyzicoPayment',
        '/checkSupporterStatus',
        '/createMarketPayment',
      ]);
    });

    test('uses flat JSON on Render/custom REST backend', () async {
      PaymentService.paymentEnabledOverrideForTesting = true;
      PaymentService.backendUrlOverrideForTesting =
          'https://ghost-chat-backend-voae.onrender.com';
      PaymentService.idTokenProviderForTesting = () async => 'fake_id_token';
      PaymentService.urlLauncherOverrideForTesting = (_) async => true;

      Map<String, dynamic>? lastBody;
      PaymentService.httpClientOverrideForTesting = MockClient((req) async {
        lastBody = Map<String, dynamic>.from(jsonDecode(req.body) as Map);
        return http.Response(
          jsonEncode({
            'success': true,
            'checkoutFormUrl': 'https://sandbox-iyzico.example/rest/1',
          }),
          200,
        );
      });

      final ok = await PaymentService.initiatePayment(
        planId: 'yearly',
        userId: 'u2',
        userEmail: 'u2@example.com',
        userName: 'User Two',
      );
      expect(ok, isTrue);
      expect(lastBody!.containsKey('data'), isFalse);
      expect(lastBody!['planId'], 'yearly');
    });

    test('surfaces Cloud Functions callable error envelope message', () async {
      PaymentService.paymentEnabledOverrideForTesting = true;
      PaymentService.backendUrlOverrideForTesting =
          'https://us-central1-ghost-chat-ae9f9.cloudfunctions.net';
      PaymentService.idTokenProviderForTesting = () async => 'fake_id_token';

      PaymentService.httpClientOverrideForTesting = MockClient((req) async {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'error': {
              'status': 'PERMISSION_DENIED',
              'message':
                  'Yalnızca kendi hesabınız için ödeme oluşturabilirsiniz.',
            },
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      await expectLater(
        () => PaymentService.initiatePayment(
          planId: 'monthly',
          userId: 'other_user',
          userEmail: 'o@example.com',
          userName: 'Other User',
        ),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            'Exception: Yalnızca kendi hesabınız için ödeme oluşturabilirsiniz.',
          ),
        ),
      );
    });

    test('extracts Cloud Functions HttpsError message on HTTP 403 responses',
        () async {
      PaymentService.paymentEnabledOverrideForTesting = true;
      PaymentService.backendUrlOverrideForTesting =
          'https://us-central1-ghost-chat-ae9f9.cloudfunctions.net';
      PaymentService.idTokenProviderForTesting = () async => 'fake_id_token';

      PaymentService.httpClientOverrideForTesting = MockClient((req) async {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'error': {
              'status': 'PERMISSION_DENIED',
              'message':
                  'Yalnızca kendi hesabınız için market ödemesi oluşturabilirsiniz.',
            },
          })),
          403,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      await expectLater(
        () => PaymentService.initiatePayment(
          planId: 'monthly',
          userId: 'other_user',
          userEmail: 'o@example.com',
          userName: 'Other User',
        ),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            'Exception: Yalnızca kendi hesabınız için market ödemesi oluşturabilirsiniz.',
          ),
        ),
      );

      await expectLater(
        () => PaymentService.purchaseMarketItem(
          userId: 'other_user',
          userEmail: 'o@example.com',
          userName: 'Other User',
          itemId: 'bg_vip',
          itemName: 'VIP BG',
          price: 50,
        ),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            'Exception: Yalnızca kendi hesabınız için market ödemesi oluşturabilirsiniz.',
          ),
        ),
      );
    });
  });

  group('MarketService Inventory Rules Alignment', () {
    test('purchaseFreeItem rejects paid items and writes rules-compliant payload for free items',
        () async {
      const paidItem = MarketItemModel(
        id: 'bg_paid',
        name: 'Paid BG',
        description: 'Premium',
        type: MarketItemType.profileBackground,
        rarity: MarketItemRarity.rare,
        price: 25,
        assetPath: 'assets/images/backgrounds/bg.png',
        isFree: false,
      );

      await expectLater(
        () => MarketService.instance.purchaseFreeItem('u1', paidItem),
        throwsA(anyOf(isA<AssertionError>(), isA<ArgumentError>())),
      );
      expect(MarketService.instance.isOwned('u1', 'bg_paid'), isFalse);

      const freeItem = MarketItemModel(
        id: 'flag_tr',
        name: 'Türkiye',
        description: 'Bayrak',
        type: MarketItemType.countryFlag,
        rarity: MarketItemRarity.free,
        price: 0,
        assetPath: 'tr',
        isFree: true,
      );

      Map<String, dynamic>? writtenPayload;
      MarketService.instance.freeInventoryWriterOverrideForTesting =
          (uid, itemId, payload) async {
        writtenPayload = payload;
      };

      await MarketService.instance.purchaseFreeItem('u1', freeItem);

      expect(MarketService.instance.isOwned('u1', 'flag_tr'), isTrue);
      expect(writtenPayload, isNotNull);
      expect(writtenPayload!['userId'], 'u1');
      expect(writtenPayload!['itemId'], 'flag_tr');
      expect(writtenPayload!['equipped'], isFalse);
      expect(writtenPayload!['isFree'], isTrue);
      expect(writtenPayload!['price'], 0);
      expect(
        writtenPayload!.keys.toSet().difference({
          'itemId',
          'userId',
          'purchasedAt',
          'equipped',
          'itemType',
          'isFree',
          'price',
        }),
        isEmpty,
      );
    });

    test('verifyAndGrantItem queries server-granted inventory doc instead of client write',
        () async {
      MarketService.instance.setItemsForTesting(const [
        MarketItemModel(
          id: 'bg_vip',
          name: 'VIP BG',
          description: 'Paid',
          type: MarketItemType.profileBackground,
          rarity: MarketItemRarity.epic,
          price: 50,
          assetPath: 'assets/images/backgrounds/vip.png',
          isFree: false,
        ),
      ]);

      // Server doc not yet created by iyzicoWebhook
      MarketService.instance.inventoryDocFetcherOverrideForTesting =
          (_, __) async => null;

      await expectLater(
        () => MarketService.instance.verifyAndGrantItem('bg_vip', 'u1'),
        throwsStateError,
      );
      expect(MarketService.instance.isOwned('u1', 'bg_vip'), isFalse);

      // Server Admin SDK creates inventory doc after payment verification
      MarketService.instance.inventoryDocFetcherOverrideForTesting =
          (uid, itemId) async => {
                'itemId': itemId,
                'userId': uid,
                'equipped': false,
                'itemType': 'profileBackground',
                'isFree': false,
                'price': 50,
                'purchasedAt': DateTime.utc(2026, 12, 1).toIso8601String(),
              };

      await MarketService.instance.verifyAndGrantItem('bg_vip', 'u1');

      expect(MarketService.instance.isOwned('u1', 'bg_vip'), isTrue);
      expect(MarketService.instance.isEquipped('bg_vip'), isFalse);
    });
  });
}
