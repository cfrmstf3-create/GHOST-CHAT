import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as webrtc;
import 'package:ghost_chat/core/security/webrtc_e2ee_service.dart';
import 'package:ghost_chat/core/services/livekit_bridge_service.dart';
import 'package:ghost_chat/core/services/voice_fx_service.dart';
import 'package:ghost_chat/core/services/voice_mesh_service.dart';
import 'package:ghost_chat/core/services/voice_room_policy.dart';
import 'package:ghost_chat/core/services/webrtc_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:shared_preferences/shared_preferences.dart';

class _FakeRtcKeyProvider extends webrtc.KeyProvider {
  bool disposed = false;

  @override
  String get id => 'fake_lk_kp';

  @override
  Future<void> setSharedKey({required Uint8List key, int index = 0}) async {}

  @override
  Future<void> dispose() async {
    disposed = true;
  }

  @override
  Future<Uint8List> exportKey({
    required String participantId,
    required int index,
  }) =>
      throw UnimplementedError();

  @override
  Future<Uint8List> ratchetKey({
    required String participantId,
    required int index,
  }) =>
      throw UnimplementedError();

  @override
  Future<bool> setKey({
    required String participantId,
    required int index,
    required Uint8List key,
  }) =>
      throw UnimplementedError();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late String initialSfuUrl;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    initialSfuUrl = VoiceFxService.instance.sfuServerUrl;
    LiveKitBridgeService.instance.resetTestOverrides();
    await LiveKitBridgeService.instance.disconnect();
    VoiceMeshService.instance.setRoomKeyMaterial();
  });

  tearDown(() async {
    VoiceFxService.instance.configureSfuUrl(initialSfuUrl);
    LiveKitBridgeService.instance.resetTestOverrides();
    await LiveKitBridgeService.instance.disconnect();
    VoiceMeshService.instance.setRoomKeyMaterial();
  });

  group('M3 WebRTCService SFU handoff & recovery', () {
    test('staged releaseLocalMediaForSfu(closePeerConnection: false) and finalizeSfuHandoff / reacquireLocalMedia work cleanly', () async {
      final rtc = WebRTCService();

      await rtc.releaseLocalMediaForSfu(closePeerConnection: false);
      expect(rtc.isScreenSharing, isFalse);

      await rtc.finalizeSfuHandoff();
      await rtc.dispose();

      // After dispose, reacquireLocalMedia returns false safely without throwing
      final reacquired = await rtc.reacquireLocalMedia(video: false);
      expect(reacquired, isFalse);
    });
  });

  group('M3 LiveKitBridgeService structured diagnostics & E2EE wiring', () {
    test('returns invalidInput diagnostic on blank room name', () async {
      final result = await LiveKitBridgeService.instance.connectToRoomDetailed(
        roomName: '   ',
      );
      expect(result.connected, isFalse);
      expect(result.diagnostic?.stage, LiveKitFailureStage.invalidInput);
      expect(
        LiveKitBridgeService.instance.state,
        LiveKitConnectionState.fallbackMesh,
      );
    });

    test('returns authTokenMissing diagnostic when Firebase token is unavailable', () async {
      LiveKitBridgeService.instance.authTokenResolverForTest = () async => null;

      final result = await LiveKitBridgeService.instance.connectToRoomDetailed(
        roomName: 'call_123',
      );
      expect(result.connected, isFalse);
      expect(result.diagnostic?.stage, LiveKitFailureStage.authTokenMissing);
      expect(
        LiveKitBridgeService.instance.state,
        LiveKitConnectionState.fallbackMesh,
      );
    });

    test('returns tokenRequestFailed with HTTP status when token endpoint returns 503', () async {
      LiveKitBridgeService.instance.authTokenResolverForTest =
          () async => 'fb_id_token';
      LiveKitBridgeService.instance.httpClientForTest = MockClient((req) async {
        expect(req.url.toString(), VoiceFxService.instance.tokenEndpoint);
        expect(req.headers['Authorization'], 'Bearer fb_id_token');
        return http.Response('{"error":"failed-precondition"}', 503);
      });

      final result = await LiveKitBridgeService.instance.connectToRoomDetailed(
        roomName: 'call_503',
      );
      expect(result.connected, isFalse);
      expect(result.diagnostic?.stage, LiveKitFailureStage.tokenRequestFailed);
      expect(result.diagnostic?.httpStatusCode, 503);
      expect(
        LiveKitBridgeService.instance.state,
        LiveKitConnectionState.fallbackMesh,
      );
    });

    test('returns invalidCredentials when token response omits token or url', () async {
      LiveKitBridgeService.instance.authTokenResolverForTest =
          () async => 'fb_id_token';
      LiveKitBridgeService.instance.httpClientForTest = MockClient((_) async {
        return http.Response(jsonEncode({'url': '', 'token': ''}), 200);
      });

      final result = await LiveKitBridgeService.instance.connectToRoomDetailed(
        roomName: 'call_bad_creds',
      );
      expect(result.connected, isFalse);
      expect(result.diagnostic?.stage, LiveKitFailureStage.invalidCredentials);
      expect(result.diagnostic?.httpStatusCode, 200);
    });

    test('returns e2eeSetupFailed when E2EE key setup throws', () async {
      LiveKitBridgeService.instance.authTokenResolverForTest =
          () async => 'fb_id_token';
      LiveKitBridgeService.instance.httpClientForTest = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'url': 'wss://livekit.example.com',
            'token': 'lk_jwt_token',
            'room': 'call_e2ee_fail',
            'identity': 'u1',
          }),
          200,
        );
      });
      LiveKitBridgeService.instance.e2eeOptionsBuilderForTest = (_, __) async {
        throw StateError('KeyProvider failed');
      };

      final result = await LiveKitBridgeService.instance.connectToRoomDetailed(
        roomName: 'call_e2ee_fail',
        e2eeKeyBytes: Uint8List.fromList(List<int>.filled(32, 9)),
      );
      expect(result.connected, isFalse);
      expect(result.diagnostic?.stage, LiveKitFailureStage.e2eeSetupFailed);
    });

    test('returns roomConnectFailed when room connector fails and preserves fallbackMesh state', () async {
      LiveKitBridgeService.instance.authTokenResolverForTest =
          () async => 'fb_id_token';
      LiveKitBridgeService.instance.httpClientForTest = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'url': 'wss://livekit.example.com',
            'token': 'lk_jwt_token',
            'room': 'call_conn_fail',
            'identity': 'u1',
          }),
          200,
        );
      });
      LiveKitBridgeService.instance.roomConnectorForTest = (_, __) async => false;

      final result = await LiveKitBridgeService.instance.connectToRoomDetailed(
        roomName: 'call_conn_fail',
      );
      expect(result.connected, isFalse);
      expect(result.diagnostic?.stage, LiveKitFailureStage.roomConnectFailed);
      expect(LiveKitBridgeService.instance.isConnected, isFalse);
      expect(LiveKitBridgeService.instance.isE2eeEnabled, isFalse);
      expect(
        LiveKitBridgeService.instance.state,
        LiveKitConnectionState.fallbackMesh,
      );
    });

    test('connectToRoomDetailed wires E2EEOptions into RoomOptions and invokes onConnectedBeforePublish', () async {
      LiveKitBridgeService.instance.authTokenResolverForTest =
          () async => 'fb_id_token';
      LiveKitBridgeService.instance.httpClientForTest = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'url': 'wss://livekit.example.com',
            'token': 'lk_jwt_token',
            'room': 'call_e2ee_ok',
            'identity': 'u1',
          }),
          200,
        );
      });

      String? capturedSalt;
      Uint8List? capturedKeyBytes;
      LiveKitBridgeService.instance.e2eeOptionsBuilderForTest =
          (keyBytes, ratchetSalt) async {
        capturedKeyBytes = keyBytes;
        capturedSalt = ratchetSalt;
        final baseKp = lk.BaseKeyProvider(
          _FakeRtcKeyProvider(),
          webrtc.KeyProviderOptions(
            sharedKey: true,
            ratchetSalt: Uint8List.fromList('salt'.codeUnits),
            ratchetWindowSize: 16,
            failureTolerance: -1,
          ),
        );
        return lk.E2EEOptions(keyProvider: baseKp);
      };

      final events = <String>[];
      LiveKitBridgeService.instance.roomConnectorForTest = (room, creds) async {
        events.add('roomConnect:${creds.room}');
        return true;
      };

      final key = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
      final result = await LiveKitBridgeService.instance.connectToRoomDetailed(
        roomName: 'call_e2ee_ok',
        e2eeKeyBytes: key,
        onConnectedBeforePublish: () async {
          events.add('releaseLocalMediaForSfu');
        },
      );

      expect(result.connected, isTrue);
      expect(result.e2eeEnabled, isTrue);
      expect(LiveKitBridgeService.instance.isConnected, isTrue);
      expect(LiveKitBridgeService.instance.isE2eeEnabled, isTrue);
      expect(capturedKeyBytes, equals(key));
      expect(capturedSalt, 'ghost-lk-ratchet-call_e2ee_ok');
      expect(
        LiveKitBridgeService.instance.lastBuiltRoomOptionsForTest?.encryption,
        isNotNull,
      );
      expect(
        events,
        ['roomConnect:call_e2ee_ok', 'releaseLocalMediaForSfu'],
      );
    });
  });

  group('M3 VoiceMeshService E2EE hook & VoiceFxService P2P Mesh contract', () {
    test('VoiceMeshService configures FrameCryptor room key material without altering VoiceFxService P2P Mesh contract', () {
      expect(VoiceMeshService.instance.isRoomE2EEActive, isFalse);

      VoiceMeshService.instance.setRoomKeyMaterial(roomKey: 'oda-gizli-parola');
      expect(
        VoiceMeshService.instance.isRoomE2EEActive,
        WebRTCE2EEService.isSupported,
      );

      VoiceMeshService.instance.setRoomKeyMaterial();
      expect(VoiceMeshService.instance.isRoomE2EEActive, isFalse);

      VoiceMeshService.instance.setRoomKeyMaterial(enablePeerE2ee: true);
      expect(
        VoiceMeshService.instance.isRoomE2EEActive,
        WebRTCE2EEService.isSupported,
      );

      // VoiceFxService / VoiceRoomPolicy P2P Mesh contracts remain intact
      expect(VoiceFxService.instance.isSfuMediaAvailable, isFalse);
      expect(VoiceFxService.instance.activeTransportCapacity, 20);
      expect(VoiceRoomPolicy.maxParticipants, 20);
    });
  });
}
