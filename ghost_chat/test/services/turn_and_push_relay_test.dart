import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/services/push_notification_service.dart';
import 'package:ghost_chat/core/services/webrtc_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('WebRTCService dynamic TURN credentials', () {
    tearDown(() {
      WebRTCService.resetRuntimeTurn();
    });

    test('loads dynamic ICE servers from backend when configured', () async {
      final mockClient = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.headers['Authorization'], 'Bearer test-id-token');
        return http.Response(
          jsonEncode({
            'success': true,
            'provider': 'cloudflare',
            'iceServers': [
              {
                'urls': [
                  'turn:turn.cloudflare.com:3478?transport=udp',
                  'turn:turn.cloudflare.com:3478?transport=tcp',
                ],
                'username': 'cf-user',
                'credential': 'cf-pass',
              },
            ],
          }),
          200,
        );
      });

      final loaded = await WebRTCService.ensureRuntimeTurnLoaded(
        client: mockClient,
        authTokenResolver: () async => 'test-id-token',
      );
      expect(loaded, isTrue);

      final servers = WebRTCService.iceServers;
      expect(servers.length, greaterThanOrEqualTo(2));
      final turnEntry = servers.last;
      expect(turnEntry['username'], 'cf-user');
      expect(turnEntry['credential'], 'cf-pass');
    });

    test('falls back cleanly to STUN when backend returns 503', () async {
      final mockClient = MockClient((_) async {
        return http.Response(
          jsonEncode({'success': false, 'error': 'TURN not configured'}),
          503,
        );
      });

      final loaded = await WebRTCService.ensureRuntimeTurnLoaded(
        client: mockClient,
        authTokenResolver: () async => 'test-id-token',
      );
      expect(loaded, isFalse);
      expect(WebRTCService.iceServers.length, 1);
    });

    test('does not retry a missing TURN route in the same session', () async {
      var hits = 0;
      final mockClient = MockClient((_) async {
        hits += 1;
        return http.Response('Cannot GET /api/turn/credentials', 404);
      });

      final first = await WebRTCService.ensureRuntimeTurnLoaded(
        client: mockClient,
        authTokenResolver: () async => 'test-id-token',
      );
      final second = await WebRTCService.ensureRuntimeTurnLoaded(
        client: mockClient,
        authTokenResolver: () async => 'test-id-token',
      );

      expect(first, isFalse);
      expect(second, isFalse);
      expect(hits, 1);
      expect(WebRTCService.hasTurnRelay, isFalse);
    });
  });

  group('PushNotificationService Render FCM relay', () {
    tearDown(() {
      PushNotificationService.instance.httpClientForTest = null;
      PushNotificationService.instance.authTokenResolverForTest = null;
    });

    test('posts authenticated push payload to Render relay', () async {
      Map<String, dynamic>? capturedBody;
      String? capturedAuth;

      PushNotificationService.instance.authTokenResolverForTest =
          () async => 'firebase-id-token';
      PushNotificationService.instance.httpClientForTest =
          MockClient((request) async {
        capturedAuth = request.headers['Authorization'];
        capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(jsonEncode({'success': true, 'sent': 1}), 200);
      });

      await PushNotificationService.instance.sendPushToUser(
        targetUid: 'peer-uid-1',
        fromUid: 'caller-uid-1',
        title: 'Gelen Arama',
        body: 'Ghost seni arıyor',
        data: {'type': 'call', 'callId': 'c-123'},
      );

      expect(capturedAuth, 'Bearer firebase-id-token');
      expect(capturedBody?['targetUid'], 'peer-uid-1');
      expect(capturedBody?['title'], 'Gelen Arama');
      expect(capturedBody?['data'], {'type': 'call', 'callId': 'c-123'});
    });
  });
}
