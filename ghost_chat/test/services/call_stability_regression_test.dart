// Sesli/görüntülü arama ve sunucu ses odası kararlılık regresyon testleri.
//
// Her test, sahada aramaları bozan somut bir hatayı kilitler; bu testlerden
// biri kırmızıya dönerse ilgili hata geri gelmiş demektir.
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:ghost_chat/core/security/webrtc_e2ee_service.dart';
import 'package:ghost_chat/core/services/livekit_bridge_service.dart';
import 'package:ghost_chat/core/services/voice_mesh_service.dart';
import 'package:ghost_chat/core/services/webrtc_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeKeyProvider extends KeyProvider {
  @override
  String get id => 'fake_kp';

  @override
  Future<void> setSharedKey({required Uint8List key, int index = 0}) async {}

  @override
  Future<void> dispose() async {}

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

class _FakeCryptorFactory extends FrameCryptorFactory {
  @override
  Future<KeyProvider> createDefaultKeyProvider(KeyProviderOptions options) async =>
      _FakeKeyProvider();

  @override
  Future<FrameCryptor> createFrameCryptorForRtpSender({
    required String participantId,
    required RTCRtpSender sender,
    required Algorithm algorithm,
    required KeyProvider keyProvider,
  }) =>
      throw UnimplementedError();

  @override
  Future<FrameCryptor> createFrameCryptorForRtpReceiver({
    required String participantId,
    required RTCRtpReceiver receiver,
    required Algorithm algorithm,
    required KeyProvider keyProvider,
  }) =>
      throw UnimplementedError();
}

class _FakeAudioTrack extends MediaStreamTrack {
  _FakeAudioTrack(this._id);
  final String _id;

  @override
  bool enabled = true;

  @override
  String? get id => _id;

  @override
  String? get kind => 'audio';

  @override
  String? get label => 'Fake Mic';

  @override
  bool? get muted => !enabled;

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

class _FakeStream extends MediaStream {
  _FakeStream(String id, {List<MediaStreamTrack> audio = const []})
      : _audio = audio,
        super(id, 'local');
  final List<MediaStreamTrack> _audio;

  @override
  bool? get active => true;

  @override
  Future<void> addTrack(MediaStreamTrack track,
      {bool addToNative = true}) async {}

  @override
  List<MediaStreamTrack> getAudioTracks() => _audio;

  @override
  Future<void> getMediaTracks() async {}

  @override
  List<MediaStreamTrack> getTracks() => _audio;

  @override
  List<MediaStreamTrack> getVideoTracks() => const [];

  @override
  Future<void> removeTrack(MediaStreamTrack track,
      {bool removeFromNative = true}) async {}

  @override
  Future<void> dispose() async {}
}

/// Ses göndericisine hangi track'in bağlandığını kaydeder.
class _RecordingSender extends RTCRtpSender {
  final List<String?> replaced = [];

  @override
  String get senderId => 'rec_sender';

  @override
  bool get ownsTrack => false;

  @override
  MediaStreamTrack? get track => null;

  @override
  RTCRtpParameters get parameters => RTCRtpParameters();

  @override
  RTCDTMFSender get dtmfSender => throw UnimplementedError();

  @override
  Future<void> dispose() async {}

  @override
  Future<List<StatsReport>> getStats() async => const [];

  @override
  Future<void> replaceTrack(MediaStreamTrack? track) async {
    replaced.add(track?.id);
  }

  @override
  Future<bool> setParameters(RTCRtpParameters parameters) async => true;

  @override
  Future<void> setStreams(List<MediaStream> streams) async {}

  @override
  Future<void> setTrack(MediaStreamTrack? track,
      {bool takeOwnership = true}) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const webrtcChannel = MethodChannel('FlutterWebRTC.Method');

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(webrtcChannel, (call) async {
      if (call.method == 'getUserMedia') {
        return {
          'streamId': 'mock_mic_stream',
          'audioTracks': [
            {
              'id': 'mock_mic_track',
              'label': 'Mock Mic',
              'kind': 'audio',
              'enabled': true,
            },
          ],
          'videoTracks': <Map<String, dynamic>>[],
        };
      }
      return null;
    });
  });

  tearDown(() async {
    await VoiceMeshService.instance.dropRoomForTest();
    LiveKitBridgeService.instance.resetTestOverrides();
    await LiveKitBridgeService.instance.disconnect();
    WebRTCE2EEService.instance.resetTestOverrides();
    await WebRTCE2EEService.instance.reset();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(webrtcChannel, null);
  });

  group('Aynalama (yerel önizleme)', () {
    test('mobil ön kamera aynalanır, arka kamera aynalanmaz', () {
      expect(
        WebRTCService.shouldMirrorLocal(
          userPrefersMirror: true,
          frontCamera: true,
          screenSharing: false,
          desktop: false,
        ),
        isTrue,
      );
      expect(
        WebRTCService.shouldMirrorLocal(
          userPrefersMirror: true,
          frontCamera: false,
          screenSharing: false,
          desktop: false,
        ),
        isFalse,
      );
    });

    test('masaüstü web kamerası her zaman ön kameradır', () {
      expect(
        WebRTCService.shouldMirrorLocal(
          userPrefersMirror: true,
          frontCamera: false,
          screenSharing: false,
          desktop: true,
        ),
        isTrue,
      );
    });

    test('ekran paylaşımı ve kullanıcı tercihi kapalıyken aynalanmaz', () {
      for (final desktop in [true, false]) {
        expect(
          WebRTCService.shouldMirrorLocal(
            userPrefersMirror: true,
            frontCamera: true,
            screenSharing: true,
            desktop: desktop,
          ),
          isFalse,
        );
        expect(
          WebRTCService.shouldMirrorLocal(
            userPrefersMirror: false,
            frontCamera: true,
            screenSharing: false,
            desktop: desktop,
          ),
          isFalse,
        );
      }
    });

    test('cihaz listesinden seçilen kameranın yönü etiketten çıkarılır', () {
      expect(WebRTCService.facingFromLabel('Camera 0, Facing back'),
          'environment');
      expect(WebRTCService.facingFromLabel('Back Camera'), 'environment');
      expect(WebRTCService.facingFromLabel('Camera 1, Facing front'), 'user');
      expect(WebRTCService.facingFromLabel('Front Camera'), 'user');
      expect(WebRTCService.facingFromLabel('USB2.0 HD UVC WebCam'), isNull);
    });
  });

  group('E2EE anahtar parmak izi (sessiz arama önleme)', () {
    test('parmak izi anahtarı açığa çıkarmaz ve deterministiktir', () {
      final key = List<int>.generate(32, (i) => i);
      final a = WebRTCE2EEService.computeKeyCheck(key);
      final b = WebRTCE2EEService.computeKeyCheck(key);
      expect(a, b);
      expect(a, isNot(contains(base64Url.encode(key))));
      expect(
        WebRTCE2EEService.computeKeyCheck(List<int>.filled(32, 9)),
        isNot(a),
      );
    });

    test('farklı anahtar türeten eşte uyuşmazlık algılanır', () async {
      const callId = 'call_keycheck';
      final e2ee = WebRTCE2EEService.instance;
      e2ee.cryptorFactoryForTest = _FakeCryptorFactory();
      e2ee.deriveCallKeyForTest = (_, __) async => List<int>.filled(32, 7);

      expect(await e2ee.initCall(callId, 'peer'), isTrue);
      final local = e2ee.keyCheckFor(callId);
      expect(local, WebRTCE2EEService.computeKeyCheck(List<int>.filled(32, 7)));

      // Aynı anahtar: uyuşmazlık yok.
      expect(e2ee.keyCheckMismatch(callId, local), isFalse);
      // Başka cihazın anahtarı: uyuşmazlık.
      final other = WebRTCE2EEService.computeKeyCheck(List<int>.filled(32, 8));
      expect(e2ee.keyCheckMismatch(callId, other), isTrue);
      // Eski sürüm parmak izi göndermez: uyuşmazlık sayılmaz.
      expect(e2ee.keyCheckMismatch(callId, null), isFalse);
      expect(e2ee.keyCheckMismatch(callId, ''), isFalse);

      await e2ee.cleanupCall(callId);
      expect(e2ee.keyCheckFor(callId), isNull);
    });
  });

  group('LiveKit SFU', () {
    Future<void> connectFake(String room) async {
      final lkSvc = LiveKitBridgeService.instance;
      lkSvc.authTokenResolverForTest = () async => 'fb_id_token';
      lkSvc.httpClientForTest = MockClient((_) async => http.Response(
            jsonEncode({
              'url': 'wss://livekit.example.com',
              'token': 'lk_jwt',
              'room': room,
              'identity': 'me',
            }),
            200,
          ));
      lkSvc.roomConnectorForTest = (_, __) async => true;
      final ok = await lkSvc.connectToRoom(roomName: room, enableMic: false);
      expect(ok, isTrue);
    }

    test('adaptiveStream kapalı: RTCVideoView ile izlenen uzak video kapanmaz',
        () async {
      await connectFake('call_adaptive');
      final opts = LiveKitBridgeService.instance.lastBuiltRoomOptionsForTest;
      expect(opts, isNotNull);
      expect(opts!.adaptiveStream, isFalse,
          reason: 'adaptiveStream açıkken livekit_client, kendi '
              'VideoTrackRenderer widget\'ı olmadan uzak videoyu kapatır '
              've görüntü siyah kalır.');
      expect(opts.dynacast, isTrue);
    });

    test('bağlı oda adı bilinir (ses odası aramayla ezilmez)', () async {
      await connectFake('voice_channel_1');
      expect(LiveKitBridgeService.instance.connectedRoomName, 'voice_channel_1');
      expect(
        LiveKitBridgeService.instance.hasRemoteParticipant('someone'),
        isFalse,
      );
      await LiveKitBridgeService.instance.disconnect();
      expect(LiveKitBridgeService.instance.connectedRoomName, isNull);
    });
  });

  group('Sunucu ses odası sinyal oturumları', () {
    final joined = DateTime(2026, 12, 7, 12);

    test('önceki katılışa gönderilmiş sinyal yok sayılır', () {
      expect(
        VoiceMeshService.isStaleSignal(
          {'type': 'offer', 'toSession': 'eski', 'fromSession': 'x'},
          mySession: 'yeni',
          joinedAt: joined,
          knownPeerSession: '',
        ),
        isTrue,
      );
      expect(
        VoiceMeshService.isStaleSignal(
          {'type': 'offer', 'toSession': 'yeni', 'fromSession': 'x'},
          mySession: 'yeni',
          joinedAt: joined,
          knownPeerSession: '',
        ),
        isFalse,
      );
    });

    test('eşin eski oturumundan gelen cevap/ICE yok sayılır, offer kabul edilir',
        () {
      for (final type in ['answer', 'ice']) {
        expect(
          VoiceMeshService.isStaleSignal(
            {'type': type, 'toSession': 'ben', 'fromSession': 'eski_es'},
            mySession: 'ben',
            joinedAt: joined,
            knownPeerSession: 'yeni_es',
          ),
          isTrue,
        );
      }
      // Yeniden katılan eşin yeni offer'ı eski bağlantıyı değiştirmeli.
      expect(
        VoiceMeshService.isStaleSignal(
          {'type': 'offer', 'toSession': 'ben', 'fromSession': 'yeni_es'},
          mySession: 'ben',
          joinedAt: joined,
          knownPeerSession: 'eski_es',
        ),
        isFalse,
      );
    });

    test('oturumsuz (eski sürüm) sinyal katılmadan çok önce yazıldıysa atılır',
        () {
      expect(
        VoiceMeshService.isStaleSignal(
          {
            'type': 'offer',
            'createdAt':
                joined.subtract(const Duration(minutes: 5)).toIso8601String(),
          },
          mySession: 'ben',
          joinedAt: joined,
          knownPeerSession: '',
        ),
        isTrue,
      );
      expect(
        VoiceMeshService.isStaleSignal(
          {
            'type': 'offer',
            'createdAt':
                joined.add(const Duration(seconds: 2)).toIso8601String(),
          },
          mySession: 'ben',
          joinedAt: joined,
          knownPeerSession: '',
        ),
        isFalse,
      );
    });
  });

  group('Sunucu ses odası mikrofon / fısıltı / karışık oda', () {
    test('mikrofon akışı değişince eşler yeni track\'i gönderir', () async {
      final mesh = VoiceMeshService.instance;
      mesh.setRoomForTest(channelId: 'ch_mic', myUid: 'a_me');
      final sender = _RecordingSender();
      final peer = VoicePeerState(uid: 'b_peer', name: 'B')
        ..audioSender = sender;
      mesh.addPeerForTest(peer);

      final mic1 = _FakeStream('mic1', audio: [_FakeAudioTrack('mic_track_1')]);
      await mesh.updateLocalMedia(audioStream: mic1);
      final mic2 = _FakeStream('mic2', audio: [_FakeAudioTrack('mic_track_2')]);
      await mesh.updateLocalMedia(audioStream: mic2);

      // Önceden eşler durdurulmuş ilk track'te kalıyordu: kimse sesi duymuyordu.
      expect(sender.replaced.last, 'mic_track_2');
    });

    test('kamera akışı (ses track\'siz) mikrofonun yerine geçmez', () async {
      final mesh = VoiceMeshService.instance;
      mesh.setRoomForTest(channelId: 'ch_cam', myUid: 'a_me');
      final mic = _FakeStream('mic', audio: [_FakeAudioTrack('mic_track')]);
      await mesh.updateLocalMedia(audioStream: mic);
      await mesh.updateLocalMedia(audioStream: _FakeStream('camera_only'));
      expect(mesh.localAudioStreamForTest?.id, 'mic');
    });

    test('fısıltı yalnızca hedef eşe ses gönderir', () async {
      final mesh = VoiceMeshService.instance;
      mesh.setRoomForTest(channelId: 'ch_whisper', myUid: 'a_me');
      final toTarget = _RecordingSender();
      final toOther = _RecordingSender();
      mesh.addPeerForTest(
          VoicePeerState(uid: 'b_target', name: 'B')..audioSender = toTarget);
      mesh.addPeerForTest(
          VoicePeerState(uid: 'c_other', name: 'C')..audioSender = toOther);
      await mesh.updateLocalMedia(
          audioStream: _FakeStream('mic', audio: [_FakeAudioTrack('mic_t')]));

      mesh.setWhisperTarget('b_target', name: 'B');
      await Future<void>.delayed(Duration.zero);
      expect(toTarget.replaced.last, 'mic_t');
      expect(toOther.replaced.last, isNull);

      mesh.setWhisperTarget(null);
      await Future<void>.delayed(Duration.zero);
      expect(toOther.replaced.last, 'mic_t');
    });

    test('SFU\'dayken odada Mesh katılımcı görülürse Mesh\'e geçilir', () async {
      final mesh = VoiceMeshService.instance;
      mesh.setRoomForTest(channelId: 'ch_mixed', myUid: 'a_me');
      mesh.setUsingSfuForTest(true);
      mesh.addPeerForTest(VoicePeerState(uid: 'b_mesh', name: 'B')
        ..session = 's1');

      await mesh.reconcileParticipantsForTest([
        {
          'uid': 'b_mesh',
          'name': 'B',
          'session': 's1',
          'transport': 'mesh',
          'updatedAt': DateTime.now().toIso8601String(),
        },
      ]);

      // Önceden SFU'daki kişi ile Mesh'teki kişi birbirini hiç duymuyordu.
      expect(mesh.usingSfuFlagForTest, isFalse);
    });
  });
}
