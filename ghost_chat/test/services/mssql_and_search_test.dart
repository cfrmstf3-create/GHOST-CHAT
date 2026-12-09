import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/chat/message_search_filter.dart';
import 'package:ghost_chat/core/services/app_data_service.dart';
import 'package:ghost_chat/core/services/firestore_service.dart';
import 'package:ghost_chat/core/services/mssql_api_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    MssqlApiService.resetForTesting();
  });

  tearDown(() {
    MssqlApiService.resetForTesting();
  });

  group('MssqlApiService', () {
    test('defaults to Firestore and does not route collections to MSSQL', () {
      expect(MssqlApiService.isEnabled, isFalse);
      expect(FirestoreService.useMssql, isFalse);
      expect(MssqlApiService.handlesCollection('users'), isFalse);
      expect(MssqlApiService.handlesCollection('posts'), isFalse);
      expect(MssqlApiService.handlesCollection('messages'), isFalse);
      expect(MssqlApiService.handlesCollection('calls'), isFalse);
    });

    test('MSSQL override keeps messages, calls and private data on Firebase', () {
      MssqlApiService.providerOverrideForTesting = 'mssql';
      expect(MssqlApiService.isEnabled, isTrue);
      expect(FirestoreService.useMssql, isTrue);

      // MSSQL'e yönlenen koleksiyonlar
      expect(MssqlApiService.handlesCollection('users'), isTrue);
      expect(MssqlApiService.handlesCollection('posts'), isTrue);
      expect(MssqlApiService.handlesCollection('users/u1/inventory'), isTrue);

      // Yetki ve gerçek zamanlı arama verisi Firebase'de kalır: LiveKit token
      // worker'ı ve Firestore kuralları üyelik/kanal/arama kayıtlarını
      // Firestore'dan okur. MSSQL'e gitselerdi herkes SFU'dan düşerdi.
      expect(MssqlApiService.handlesCollection('servers'), isFalse);
      expect(MssqlApiService.handlesCollection('server_members'), isFalse);
      expect(MssqlApiService.handlesCollection('channels'), isFalse);
      expect(MssqlApiService.handlesCollection('calls'), isFalse);
      expect(MssqlApiService.handlesCollection('calls/c1/candidates'), isFalse);
      expect(MssqlApiService.handlesCollection('voice_rooms/ch1/participants'), isFalse);
      expect(MssqlApiService.handlesCollection('voice_rooms/ch1/signals'), isFalse);

      // Firebase'de kalan koleksiyonlar (mesajlar, bildirimler, push)
      expect(MssqlApiService.handlesCollection('messages'), isFalse);
      expect(MssqlApiService.handlesCollection('channel_messages'), isFalse);
      expect(MssqlApiService.handlesCollection('notifications'), isFalse);
      expect(MssqlApiService.handlesCollection('push_queue'), isFalse);
      expect(MssqlApiService.handlesCollection('group_dms'), isFalse);
      expect(MssqlApiService.handlesCollection('group_threads/g1/lines'), isFalse);
      expect(MssqlApiService.handlesCollection('users/u1/private'), isFalse);
    });

    test('setDoc, getDoc and searchAll route to /api/db/* with Bearer token',
        () async {
      MssqlApiService.backendUrlOverrideForTesting = 'https://api.example.com';
      MssqlApiService.authTokenResolverForTesting = () async => 'test_jwt_123';

      final requests = <http.Request>[];
      MssqlApiService.httpClientOverrideForTesting = MockClient((req) async {
        requests.add(req);
        expect(req.headers['Authorization'], 'Bearer test_jwt_123');
        if (req.method == 'PUT' && req.url.path == '/api/db/doc/users/u1') {
          return http.Response(jsonEncode({'success': true, 'id': 'u1'}), 200);
        }
        if (req.method == 'GET' && req.url.path == '/api/db/doc/users/u1') {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {'uid': 'u1', 'username': 'ghost'},
            }),
            200,
          );
        }
        if (req.method == 'GET' && req.url.path == '/api/db/search') {
          expect(req.url.queryParameters['q'], 'istanbul');
          return http.Response(
            jsonEncode({
              'success': true,
              'users': [
                {'uid': 'u2', 'username': 'istanbul_dev'}
              ],
              'posts': [
                {'id': 'p1', 'authorUid': 'u2', 'content': 'İstanbul buluşması'}
              ],
              'servers': [],
              'messages': [],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{"error":"not found"}', 404);
      });

      final saved = await MssqlApiService.setDoc(
        'users',
        'u1',
        {'username': 'ghost', 'createdAt': DateTime.utc(2026, 12, 3)},
        merge: true,
      );
      expect(saved, isTrue);

      final doc = await MssqlApiService.getDoc('users', 'u1');
      expect(doc?['username'], 'ghost');

      final search = await MssqlApiService.searchAll('istanbul');
      expect(search.users.length, 1);
      expect(search.posts.length, 1);
      expect(requests.length, 3);
    });

    test('503 triggers temporary cooldown circuit breaker', () async {
      MssqlApiService.backendUrlOverrideForTesting = 'https://api.example.com';
      MssqlApiService.authTokenResolverForTesting = () async => 'test_jwt';
      MssqlApiService.httpClientOverrideForTesting = MockClient(
        (_) async => http.Response('{"error":"not configured"}', 503),
      );

      final res = await MssqlApiService.getDoc('users', 'u1');
      expect(res, isNull);
      expect(MssqlApiService.isTemporarilyUnavailable, isTrue);
    });
  });

  group('MessageSearchFilter fixes', () {
    test('handles Turkish İ/ı, jpeg/gif images, inclusive before date and mention boundaries', () {
      expect(MessageSearchFilter.normalize('İSTANBUL Işık'), 'istanbul ışık');

      final qImg = MessageSearchFilter.parse('has:image before:2026-12-03 istanbul');
      expect(
        MessageSearchFilter.matches(
          query: qImg,
          senderUsername: 'ali',
          text: 'İstanbul fotoğrafı https://cdn.example.com/a.jpeg?token=1',
          timestamp: DateTime(2026, 12, 3, 18, 30),
        ),
        isTrue,
      );
      expect(
        MessageSearchFilter.matches(
          query: qImg,
          senderUsername: 'ali',
          text: 'İstanbul https://cdn.example.com/a.gif',
          timestamp: DateTime(2026, 12, 4, 0, 1),
        ),
        isFalse,
      );

      expect(MessageSearchFilter.mentionsUser('selam @ali!', 'ali'), isTrue);
      expect(MessageSearchFilter.mentionsUser('selam @alican', 'ali'), isFalse);
    });
  });

  group('AppDataService search navigation handoff', () {
    test('stores and consumes pending chat peer and server targets once', () {
      final data = AppDataService.instance;
      data.requestOpenChatWith('peer_42');
      expect(data.takePendingChatPeerUid(), 'peer_42');
      expect(data.takePendingChatPeerUid(), isNull);

      data.requestOpenServer('srv_99');
      expect(data.takePendingServerId(), 'srv_99');
      expect(data.takePendingServerId(), isNull);
    });
  });
}
