import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/security/auth_token_manager.dart';
import 'package:ghost_chat/core/security/e2ee_service.dart';
import 'package:ghost_chat/core/security/pinned_http_client.dart';
import 'package:ghost_chat/core/security/secure_storage_service.dart';
import 'package:ghost_chat/core/services/app_data_service.dart';
import 'package:ghost_chat/core/services/firestore_service.dart';
import 'package:ghost_chat/core/services/scheduled_event_service.dart';
import 'package:ghost_chat/core/services/session_service.dart';
import 'package:ghost_chat/core/services/token_service.dart';
import 'package:ghost_chat/features/admin/presentation/pages/admin_panel_view.dart';
import 'package:ghost_chat/features/home/presentation/pages/settings_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Map<String, String> backingStore;
  final x25519 = X25519();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    backingStore = <String, String>{};
    SecureStorageService.instance.setTestBackingStore(backingStore);
    await AuthTokenManager.instance.clear();
    TokenService.instance.resetForTesting(clearSecret: true);
    E2EEService.instance.reset();
    FirestoreService.sendMessageOverrideForTesting = null;
    FirestoreService.editMessageOverrideForTesting = null;
    await AppDataService.instance.clearAllData();
    AppDataService.instance.clearDirectMessageError();
  });

  tearDown(() async {
    E2EEService.instance.reset();
    FirestoreService.sendMessageOverrideForTesting = null;
    FirestoreService.editMessageOverrideForTesting = null;
    await AuthTokenManager.instance.clear();
    SecureStorageService.instance.setTestBackingStore(null);
  });

  group('M1 Auth REST Bearer & Token/Session parity', () {
    test('AuthTokenManager resolves stored Bearer token and SecureHttp attaches Authorization header', () async {
      await AuthTokenManager.instance.saveFromAuthResponse({
        'idToken': 'header.payload.sig',
        'refreshToken': 'refresh_abc_123',
        'localId': 'uid_rest_1',
        'expiresIn': '3600',
      });

      final token = await AuthTokenManager.instance.getValidIdToken();
      expect(token, 'header.payload.sig');
      expect(AuthTokenManager.instance.uid, 'uid_rest_1');
      expect(AuthTokenManager.instance.hasSession, isTrue);

      final headers = SecureHttp.jsonHeaders(token);
      expect(headers['Content-Type'], 'application/json');
      expect(headers['Authorization'], 'Bearer header.payload.sig');

      final anonHeaders = SecureHttp.jsonHeaders(null);
      expect(anonHeaders.containsKey('Authorization'), isFalse);
    });

    test('TokenService and SessionService share matching refresh token and hash, preserving 1-arg createSession', () async {
      await TokenService.instance.init();
      final access = TokenService.instance.generateAccessToken('uid_parity');
      final refresh = TokenService.instance.generateRefreshToken();

      await TokenService.instance.storeTokens(
        access,
        refresh,
        uid: 'uid_parity',
      );
      expect(await TokenService.instance.getStoredUid(), 'uid_parity');
      expect(await TokenService.instance.getRefreshToken(), refresh);

      final sessionIdWithToken = await SessionService.instance.createSession(
        'uid_parity',
        refreshToken: refresh,
      );
      expect(sessionIdWithToken, startsWith('sess_'));
      expect(await TokenService.instance.getStoredSessionId(), sessionIdWithToken);
      expect(
        TokenService.instance.hashRefreshToken(refresh),
        TokenService.instance.hashRefreshToken(
          (await TokenService.instance.getRefreshToken())!,
        ),
      );

      // Backward compatibility for 1-argument callers
      final legacySessionId =
          await SessionService.instance.createSession('uid_legacy');
      expect(legacySessionId, startsWith('sess_'));
    });
  });

  group('M1 Server Sync & ScheduledEventService', () {
    test('updateServerDetails updates server metadata and notifies listeners', () async {
      AppDataService.instance.setCurrentUserForTesting(
        const GhostUserModel(
          uid: 'owner_1',
          username: 'owner',
          fullName: 'Owner',
          email: 'owner@example.com',
        ),
      );

      AppDataService.instance.createServer(
        'Eski Ad',
        '👻',
        'Eski açıklama',
        category: 'Sohbet',
      );
      final server = AppDataService.instance.getServers().first;

      var notified = 0;
      void listener() => notified += 1;
      AppDataService.instance.addListener(listener);
      addTearDown(() => AppDataService.instance.removeListener(listener));

      AppDataService.instance.updateServerDetails(
        server.id,
        name: 'Yeni Ad',
        description: 'Yeni açıklama',
        category: 'Oyun',
        iconEmoji: '🎮',
      );

      final updated = AppDataService.instance
          .getServers()
          .firstWhere((s) => s.id == server.id);
      expect(updated.name, 'Yeni Ad');
      expect(updated.description, 'Yeni açıklama');
      expect(updated.category, 'Oyun');
      expect(updated.iconEmoji, '🎮');
      expect(notified, greaterThanOrEqualTo(1));

      // syncServersFromCloud handles offline/unpinned environment safely without throwing
      await AppDataService.instance.syncServersFromCloud();
    });

    test('ScheduledEventService.deleteEvent removes event locally and persists deletion', () async {
      final ev = await ScheduledEventService.instance.createEvent(
        serverId: 'srv_ev_1',
        title: 'Haftalık Toplantı',
        startsAt: DateTime.now().add(const Duration(hours: 2)),
        creatorUid: 'u1',
      );
      expect(
        ScheduledEventService.instance.eventsForServer('srv_ev_1').map((e) => e.id),
        contains(ev.id),
      );

      await ScheduledEventService.instance.deleteEvent(ev.id);
      expect(
        ScheduledEventService.instance.eventsForServer('srv_ev_1').map((e) => e.id),
        isNot(contains(ev.id)),
      );

      await ScheduledEventService.instance.load();
      expect(
        ScheduledEventService.instance.eventsForServer('srv_ev_1').map((e) => e.id),
        isNot(contains(ev.id)),
      );
    });
  });

  group('M1 GhostChatMessage.isEncrypted & DM E2EE metadata', () {
    test('GhostChatMessage serializes isEncrypted and defaults missing field to true', () {
      final plainMsg = GhostChatMessage(
        id: 'm1',
        senderUid: 'u1',
        receiverUid: 'u2',
        text: 'selam',
        timestamp: DateTime(2026, 12, 2, 10, 0),
        isEncrypted: false,
      );
      final encoded = plainMsg.toJson();
      expect(encoded['isEncrypted'], isFalse);

      final roundtrip = GhostChatMessage.fromJson(encoded);
      expect(roundtrip.isEncrypted, isFalse);

      final legacy = GhostChatMessage.fromJson({
        'id': 'm2',
        'senderUid': 'u1',
        'receiverUid': 'u2',
        'text': 'eski mesaj',
        'timestamp': DateTime(2026, 12, 2, 10, 0).toIso8601String(),
      });
      expect(legacy.isEncrypted, isTrue);
    });

    test('sendDirectMessage and editDirectMessage propagate isEncrypted based on E2EE outcome', () async {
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
        return '${payload['id']}';
      };

      // Registered peer -> encrypted
      AppDataService.instance.sendDirectMessage(
        'bob',
        'Şifreli selam',
        messageIdOverride: 'msg_enc_1',
      );
      await AppDataService.instance.lastSendFuture;
      expect(payloads.last['isEncrypted'], isTrue);
      expect(
        E2EEService.isEncrypted('${payloads.last['messageText']}'),
        isTrue,
      );
      expect(
        AppDataService.instance.getMessagesForUser('bob').single.isEncrypted,
        isTrue,
      );

      // Unregistered peer -> explicit plaintext fallback marks isEncrypted=false
      AppDataService.instance.sendDirectMessage(
        'charlie_no_key',
        'Şifresiz mesaj',
        messageIdOverride: 'msg_plain_1',
      );
      await AppDataService.instance.lastSendFuture;
      expect(payloads.last['isEncrypted'], isFalse);
      expect(payloads.last['messageText'], 'Şifresiz mesaj');
      expect(
        AppDataService.instance
            .getMessagesForUser('charlie_no_key')
            .single
            .isEncrypted,
        isFalse,
      );

      // Edit against unregistered peer updates isEncrypted to false cleanly
      String? editedWire;
      FirestoreService.editMessageOverrideForTesting = (id, wire) async {
        editedWire = wire;
      };
      await AppDataService.instance.editDirectMessage(
        'charlie_no_key',
        'msg_plain_1',
        'Düzenlenmiş düz mesaj',
      );
      expect(editedWire, 'Düzenlenmiş düz mesaj');
      expect(
        AppDataService.instance
            .getMessagesForUser('charlie_no_key')
            .single
            .isEncrypted,
        isFalse,
      );
    });
  });

  group('M1 Spoofed badge admin rejection', () {
    testWidgets('SettingsView hides Yönetici Paneli when user.badge is spoofed to ADMIN without valid admin claim', (tester) async {
      AppDataService.instance.setCurrentUserForTesting(
        const GhostUserModel(
          uid: 'spoof_uid',
          username: 'spoof',
          fullName: 'Spoof User',
          email: 'spoof@example.com',
          badge: 'ADMIN',
        ),
      );

      expect(await AdminPanelView.isCurrentUserAdmin(), isFalse);
      expect(AdminPanelView.isAdminClaims({'badge': 'ADMIN'}), isFalse);

      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: SettingsView()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Yönetici Paneli'), findsNothing);
    });
  });
}
