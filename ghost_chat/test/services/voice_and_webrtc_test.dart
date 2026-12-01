import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:ghost_chat/core/security/webrtc_e2ee_service.dart';
import 'package:ghost_chat/core/services/app_data_service.dart';
import 'package:ghost_chat/core/services/call_signaling_service.dart';
import 'package:ghost_chat/core/services/voice_fx_service.dart';
import 'package:ghost_chat/core/services/voice_mesh_service.dart';
import 'package:ghost_chat/core/services/voice_room_policy.dart';
import 'package:ghost_chat/core/services/webrtc_service.dart';
import 'package:ghost_chat/features/chat/presentation/pages/call_screen.dart';
import 'package:ghost_chat/features/servers/presentation/widgets/server_voice_room.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

class _FakeMediaStream extends MediaStream {
  _FakeMediaStream(
    super.id,
    super.ownerTag, {
    List<MediaStreamTrack> audioTracks = const [],
  }) : _audioTracks = audioTracks;

  final List<MediaStreamTrack> _audioTracks;

  @override
  bool? get active => true;

  @override
  Future<void> addTrack(MediaStreamTrack track,
      {bool addToNative = true}) async {}

  @override
  List<MediaStreamTrack> getAudioTracks() => _audioTracks;

  @override
  Future<void> getMediaTracks() async {}

  @override
  List<MediaStreamTrack> getTracks() => _audioTracks;

  @override
  List<MediaStreamTrack> getVideoTracks() => const [];

  @override
  Future<void> removeTrack(
    MediaStreamTrack track, {
    bool removeFromNative = true,
  }) async {}
}

class _FakeKeyProvider extends KeyProvider {
  bool disposed = false;

  @override
  String get id => 'fake_kp';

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

class _FakeFrameCryptor extends FrameCryptor {
  _FakeFrameCryptor(this._participantId);

  final String _participantId;
  bool isEnabled = false;
  bool disposed = false;
  final List<bool> enabledHistory = [];

  @override
  String get participantId => _participantId;

  @override
  Future<bool> get enabled async => isEnabled;

  @override
  Future<int> get keyIndex async => 0;

  @override
  Future<bool> setEnabled(bool enabled) async {
    isEnabled = enabled;
    enabledHistory.add(enabled);
    return true;
  }

  @override
  Future<bool> setKeyIndex(int index) async => true;

  @override
  Future<void> updateCodec(String codec) async {}

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

class _PartialFailFrameCryptorFactory extends FrameCryptorFactory {
  final _FakeKeyProvider keyProvider = _FakeKeyProvider();
  final List<_FakeFrameCryptor> createdCryptors = [];
  bool failOnVideo = true;

  @override
  Future<KeyProvider> createDefaultKeyProvider(
      KeyProviderOptions options) async {
    return keyProvider;
  }

  @override
  Future<FrameCryptor> createFrameCryptorForRtpSender({
    required String participantId,
    required RTCRtpSender sender,
    required Algorithm algorithm,
    required KeyProvider keyProvider,
  }) async {
    if (failOnVideo && participantId.startsWith('video_')) {
      throw StateError('Simulated video sender cryptor failure');
    }
    final cryptor = _FakeFrameCryptor(participantId);
    createdCryptors.add(cryptor);
    return cryptor;
  }

  @override
  Future<FrameCryptor> createFrameCryptorForRtpReceiver({
    required String participantId,
    required RTCRtpReceiver receiver,
    required Algorithm algorithm,
    required KeyProvider keyProvider,
  }) async {
    final cryptor = _FakeFrameCryptor(participantId);
    createdCryptors.add(cryptor);
    return cryptor;
  }
}

class _FakeRtpSender extends RTCRtpSender {
  _FakeRtpSender(this._senderId);

  final String _senderId;

  @override
  String get senderId => _senderId;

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
  Future<void> replaceTrack(MediaStreamTrack? track) async {}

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
  var nextTextureId = 100;
  var nextPcId = 1;
  var nextTransceiverId = 1;
  final registeredEventChannels = <EventChannel>[];
  final recordedWebRtcCalls = <MethodCall>[];

  void registerMockEventChannel(String name) {
    final ch = EventChannel(name);
    registeredEventChannels.add(ch);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(
      ch,
      MockStreamHandler.inline(
        onListen: (_, __) {},
        onCancel: (_) {},
      ),
    );
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    nextTextureId = 100;
    nextPcId = 1;
    nextTransceiverId = 1;
    registeredEventChannels.clear();
    recordedWebRtcCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(webrtcChannel, (call) async {
      recordedWebRtcCalls.add(call);
      switch (call.method) {
        case 'createVideoRenderer':
          final id = nextTextureId++;
          registerMockEventChannel('FlutterWebRTC/Texture$id');
          return {'textureId': id};
        case 'videoRendererSetSrcObject':
        case 'videoRendererDispose':
        case 'setVolume':
        case 'mediaStreamTrackSetEnable':
        case 'trackDispose':
        case 'streamDispose':
        case 'peerConnectionClose':
        case 'peerConnectionDispose':
          return null;
        case 'getUserMedia':
          return {
            'streamId': 'mock_mic_stream',
            'audioTracks': [
              {
                'id': 'mock_mic_track_1',
                'label': 'Mock Mic',
                'kind': 'audio',
                'enabled': true,
              },
            ],
            'videoTracks': <Map<String, dynamic>>[],
          };
        case 'createPeerConnection':
          final pcId = 'mock_pc_${nextPcId++}';
          registerMockEventChannel('FlutterWebRTC/peerConnectoinEvent$pcId');
          return {'peerConnectionId': pcId};
        case 'createDataChannel':
          final args = Map<String, dynamic>.from(call.arguments as Map);
          final pcId = '${args['peerConnectionId'] ?? ''}';
          registerMockEventChannel('FlutterWebRTC/dataChannelEvent${pcId}dc_7');
          return {'id': 7, 'flutterId': 'dc_7'};
        case 'addTransceiver':
          final args = Map<String, dynamic>.from(call.arguments as Map);
          final kind = '${args['mediaType'] ?? 'audio'}';
          final idx = nextTransceiverId++;
          final emptyRtpParams = <String, dynamic>{
            'transactionId': 'tx_param_$idx',
            'encodings': <Map<String, dynamic>>[],
            'headerExtensions': <Map<String, dynamic>>[],
            'codecs': <Map<String, dynamic>>[],
            'degradationPreference': 'balanced',
            'rtcp': <String, dynamic>{'cname': '', 'reducedSize': false},
          };
          return {
            'transceiverId': 'tx_$idx',
            'direction': 'sendrecv',
            'mid': '${idx - 1}',
            'sender': {
              'senderId': 'sender_${kind}_$idx',
              'ownsTrack': false,
              'track': <String, dynamic>{},
              'rtpParameters': emptyRtpParams,
            },
            'receiver': {
              'receiverId': 'receiver_${kind}_$idx',
              'track': {
                'id': 'recv_track_${kind}_$idx',
                'label': 'recv',
                'kind': kind,
                'enabled': true,
              },
              'rtpParameters': emptyRtpParams,
            },
          };
        default:
          return null;
      }
    });
  });

  tearDown(() async {
    await VoiceMeshService.instance.dropRoomForTest();
    CallSignalingService.instance.resetForTest();
    WebRTCE2EEService.instance.resetTestOverrides();
    await WebRTCE2EEService.instance.reset();
    for (final ch in registeredEventChannels) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockStreamHandler(ch, null);
    }
    registeredEventChannels.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(webrtcChannel, null);
  });

  group('ServerVoiceRoom remote peer rendering & capacity', () {
    testWidgets(
      'renders RTCVideoView for remote peer camera/screen and mic_off icon for muted remote peer',
      (tester) async {
        final localRenderer = RTCVideoRenderer();
        await localRenderer.initialize();

        final remotePeer = VoicePeerState(
          uid: 'peer_1',
          name: 'Zeynep',
          muted: true,
          camera: true,
          screen: false,
        );
        await remotePeer.renderer.initialize();
        remotePeer.renderer.srcObject = _FakeMediaStream('remote_1', 'peer_1');

        final server = GhostServer(
          id: 'srv_1',
          name: 'Test Sunucu',
          iconEmoji: '👻',
          ownerId: 'me_1',
          description: 'Test',
          createdAt: DateTime(2026),
          code: 'ABC-123',
        );
        const channel = GhostChannel(
          id: 'ch_voice',
          serverId: 'srv_1',
          name: 'Sesli Sohbet',
          type: 'voice',
          position: 0,
        );
        const me = GhostUserModel(
          uid: 'me_1',
          username: 'ali',
          fullName: 'Ali',
          email: 'ali@ghost.chat',
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 960,
                height: 700,
                child: ServerVoiceRoom(
                  server: server,
                  channel: channel,
                  user: me,
                  localRenderer: localRenderer,
                  remotePeers: [remotePeer],
                  pulse: const AlwaysStoppedAnimation(0.5),
                  isMuted: false,
                  isDeafened: false,
                  isCameraOn: false,
                  isScreenSharing: false,
                  membersVisible: false,
                  onToggleMic: () {},
                  onToggleDeafen: () {},
                  onToggleCamera: () {},
                  onToggleScreenShare: () {},
                  onLeave: () {},
                  onCopyCode: () {},
                  onToggleMembers: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Remote peer's camera stream must render RTCVideoView even though isMe == false.
        final videoViews =
            tester.widgetList<RTCVideoView>(find.byType(RTCVideoView)).toList();
        expect(videoViews, hasLength(1));
        expect(videoViews.first.mirror, isFalse);

        // Local peer is unmuted (mic_rounded) and remote peer is muted (mic_off_rounded).
        expect(find.byIcon(Icons.mic_off_rounded), findsAtLeastNWidgets(1));
        expect(find.text('Zeynep'), findsOneWidget);
        expect(find.text('Ali (Sen)'), findsOneWidget);

        // Open VoiceFx dialog and verify transport capacity reflects P2P Mesh (20).
        await tester.tap(find.textContaining('Ses:'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.text('Oda Kapasitesi: 20 kişi (P2P Mesh)'),
          findsOneWidget,
        );
        expect(VoiceFxService.instance.isSfuMediaAvailable, isFalse);

        await tester.tap(find.text('Tamam'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(() async {
          await localRenderer.dispose();
          await remotePeer.renderer.dispose();
        });
      },
    );
  });

  group('VoiceMeshService capacity, spatial volume, mic cleanup & Watch-Together',
      () {
    test('enforces maxMeshPeers cap in _handleSignal', () async {
      final mesh = VoiceMeshService.instance;
      mesh.setRoomForTest(channelId: 'ch_cap', myUid: 'me');

      for (var i = 0; i < VoiceRoomPolicy.maxRemotePeers; i++) {
        await mesh.handleSignalForTest({
          'id': 'sig_$i',
          'fromUid': 'peer_$i',
          'fromName': 'Peer $i',
          'type': 'noop',
        });
      }
      expect(mesh.peers.length, VoiceMeshService.maxMeshPeers);

      // 20th remote peer must be rejected.
      await mesh.handleSignalForTest({
        'id': 'sig_overflow',
        'fromUid': 'peer_overflow',
        'fromName': 'Overflow',
        'type': 'noop',
      });
      expect(mesh.peers.length, VoiceMeshService.maxMeshPeers);
      expect(
        mesh.peers.any((p) => p.uid == 'peer_overflow'),
        isFalse,
      );
    });

    test('setPeerVolume respects deafened and _applySpatial track.enabled state',
        () async {
      final mesh = VoiceMeshService.instance;
      mesh.setRoomForTest(channelId: 'ch_vol', myUid: 'me');

      final track = _FakeAudioTrack('remote_audio_1');
      final peer = VoicePeerState(uid: 'peer_vol', name: 'Deniz');
      peer.remoteStream = _FakeMediaStream(
        'remote_stream_vol',
        'peer_vol',
        audioTracks: [track],
      );
      mesh.addPeerForTest(peer);

      // Deafened must keep remote audio track disabled even after setPeerVolume.
      await mesh.updateLocalMedia(deafened: true);
      expect(track.enabled, isFalse);

      await mesh.setPeerVolume('peer_vol', 1.5);
      expect(mesh.getPeerVolume('peer_vol'), 1.5);
      expect(track.enabled, isFalse);

      // Un-deafening restores track.enabled via _applySpatial.
      await mesh.updateLocalMedia(deafened: false);
      expect(track.enabled, isTrue);

      // Setting peer volume to 0 disables track; raising it re-enables it.
      await mesh.setPeerVolume('peer_vol', 0.0);
      expect(track.enabled, isFalse);

      await mesh.setPeerVolume('peer_vol', 1.0);
      expect(track.enabled, isTrue);
    });

    test('leaveRoom stops and disposes self-opened mic stream', () async {
      final mesh = VoiceMeshService.instance;
      await mesh.joinRoom(
        channelId: 'ch_mic_leak',
        uid: 'me_mic',
        name: 'Ali',
      );
      expect(mesh.ownsLocalAudioStreamForTest, isTrue);
      expect(mesh.localAudioStreamForTest, isNotNull);

      recordedWebRtcCalls.clear();
      await mesh.leaveRoom();

      expect(mesh.ownsLocalAudioStreamForTest, isFalse);
      expect(mesh.localAudioStreamForTest, isNull);
      expect(
        recordedWebRtcCalls.any((c) => c.method == 'trackDispose'),
        isTrue,
      );
      expect(
        recordedWebRtcCalls.any((c) => c.method == 'streamDispose'),
        isTrue,
      );
    });

    test('updates Watch-Together state and preserves listeners on room drop',
        () async {
      final mesh = VoiceMeshService.instance;
      var notifyCount = 0;
      void listener() => notifyCount++;
      mesh.addListener(listener);

      mesh.setRoomForTest(channelId: 'ch_watch', myUid: 'me');
      mesh.setWatchTogether(
        url: 'https://youtube.com/watch?v=ghost',
        title: 'Ghost Stream',
      );
      expect(mesh.watchUrl, 'https://youtube.com/watch?v=ghost');
      expect(mesh.watchTitle, 'Ghost Stream');
      expect(notifyCount, greaterThanOrEqualTo(1));

      await mesh.dropRoomForTest();
      expect(mesh.watchUrl, isEmpty);
      expect(mesh.watchTitle, isEmpty);

      // Listener must still be active after _dropRoom().
      final countBefore = notifyCount;
      mesh.setWatchTogether(
        url: 'https://youtube.com/watch?v=next',
        title: 'Next',
      );
      expect(notifyCount, greaterThan(countBefore));
      mesh.clearWatchTogether();
      mesh.removeListener(listener);
    });
  });

  group('CallSignalingService security & subscription lifecycle', () {
    test('disables plaintext public MQTT and LAN UDP signaling by default',
        () async {
      final signaling = CallSignalingService.instance;
      expect(CallSignalingService.defaultAllowInsecurePublicSignaling, isFalse);
      expect(signaling.isInsecurePublicSignalingEnabled, isFalse);

      await signaling.init('user_1');
      expect(signaling.isInsecurePublicSignalingEnabled, isFalse);
    });

    test(
      'cancels prior Firestore StreamSubscriptions on re-listen and cleanupCall',
      () async {
        final signaling = CallSignalingService.instance;
        const callId = 'call_leak_test';

        var updateCancels = 0;
        var offerCancels = 0;
        var answerCancels = 0;
        var callerIceCancels = 0;
        var answererIceCancels = 0;

        signaling.callUpdatesStreamFactory = (_) {
          late final StreamController<Map<String, dynamic>> ctrl;
          ctrl = StreamController<Map<String, dynamic>>(
            onCancel: () {
              updateCancels++;
            },
          );
          return ctrl.stream;
        };

        signaling.callSignalStreamFactory = (_, path) {
          late final StreamController<Map<String, dynamic>> ctrl;
          ctrl = StreamController<Map<String, dynamic>>(
            onCancel: () {
              if (path == 'offer') offerCancels++;
              if (path == 'answer') answerCancels++;
            },
          );
          return ctrl.stream;
        };

        signaling.iceCandidatesStreamFactory = (_, path) {
          late final StreamController<Map<String, dynamic>> ctrl;
          ctrl = StreamController<Map<String, dynamic>>(
            onCancel: () {
              if (path == 'callerIceCandidates') callerIceCancels++;
              if (path == 'answererIceCandidates') answererIceCancels++;
            },
          );
          return ctrl.stream;
        };

        // Calling listen* twice must cancel the first Firestore subscription each time.
        signaling.listenToCallUpdates(callId).listen((_) {});
        signaling.listenToCallUpdates(callId).listen((_) {});
        expect(updateCancels, 1);

        signaling.listenToOffer(callId).listen((_) {});
        signaling.listenToOffer(callId).listen((_) {});
        expect(offerCancels, 1);

        signaling.listenToAnswer(callId).listen((_) {});
        signaling.listenToAnswer(callId).listen((_) {});
        expect(answerCancels, 1);

        signaling.listenToIceCandidates(callId, isCaller: true).listen((_) {});
        signaling.listenToIceCandidates(callId, isCaller: true).listen((_) {});
        expect(callerIceCancels, 1);

        signaling.listenToIceCandidates(callId, isCaller: false).listen((_) {});
        signaling.listenToIceCandidates(callId, isCaller: false).listen((_) {});
        expect(answererIceCancels, 1);

        expect(signaling.activeFirestoreSubscriptionCount(callId), 5);

        // cleanupCall must cancel all remaining active Firestore subscriptions.
        signaling.cleanupCall(callId);
        await Future<void>.delayed(Duration.zero);

        expect(signaling.activeFirestoreSubscriptionCount(callId), 0);
        expect(updateCancels, 2);
        expect(offerCancels, 2);
        expect(answerCancels, 2);
        expect(callerIceCancels, 2);
        expect(answererIceCancels, 2);
      },
    );

    testWidgets(
      'CallScreen runs cleanupCall on normal hangup (Reddet -> pop -> dispose)',
      (tester) async {
        const callId = 'call_hangup_cleanup_test';
        final signaling = CallSignalingService.instance;
        signaling.callUpdatesStreamFactory = (_) =>
            StreamController<Map<String, dynamic>>.broadcast().stream;

        var updatesClosed = false;
        signaling
            .listenToCallUpdates(callId)
            .listen((_) {}, onDone: () => updatesClosed = true);
        expect(signaling.activeFirestoreSubscriptionCount(callId), 1);

        const remoteUser = GhostUserModel(
          uid: 'remote_u1',
          username: 'zeynep',
          fullName: 'Zeynep',
          email: 'zeynep@ghost.chat',
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const CallScreen(
                            remoteUser: remoteUser,
                            callType: CallType.voice,
                            isIncoming: true,
                            callId: callId,
                          ),
                        ),
                      );
                    },
                    child: const Text('OpenCall'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('OpenCall'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.text('Reddet'), findsOneWidget);
        await tester.tap(find.byIcon(Icons.call_end_rounded));
        await tester.pump();
        expect(find.text('Arama reddedildi'), findsOneWidget);

        // Advance past the 1400ms auto-pop delay + MaterialPageRoute exit transition.
        await tester.pump(const Duration(milliseconds: 1500));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();

        expect(updatesClosed, isTrue);
        expect(signaling.activeFirestoreSubscriptionCount(callId), 0);
      },
    );
  });

  group('WebRTCE2EEService & WebRTCService hardening', () {
    test('reports FrameCryptor supported across mobile and desktop platforms',
        () {
      expect(WebRTCE2EEService.isSupported, isTrue);
      expect(WebRTCE2EEService.instance.isE2EEActive('nonexistent'), isFalse);
    });

    test(
      'WebRTCE2EEService rolls back and disposes partial cryptors when video setup fails',
      () async {
        const callId = 'call_partial_fail';
        final e2ee = WebRTCE2EEService.instance;
        final fakeFactory = _PartialFailFrameCryptorFactory();
        e2ee.cryptorFactoryForTest = fakeFactory;
        e2ee.deriveCallKeyForTest = (_, __) async => List<int>.filled(32, 7);

        final initialized = await e2ee.initCall(callId, 'peer_u1');
        expect(initialized, isTrue);
        expect(e2ee.isE2EEActive(callId), isTrue);

        // Audio sender cryptor succeeds.
        await e2ee.setupSenderCryptor(
          _FakeRtpSender('audio_sender'),
          callId,
          'audio',
        );
        expect(fakeFactory.createdCryptors, hasLength(1));
        final audioCryptor = fakeFactory.createdCryptors.first;
        expect(audioCryptor.isEnabled, isTrue);
        expect(e2ee.attachedCryptorCountForTest(callId), 1);

        // Video sender cryptor fails -> must disable & dispose audioCryptor and KeyProvider.
        await e2ee.setupSenderCryptor(
          _FakeRtpSender('video_sender'),
          callId,
          'video',
        );
        expect(e2ee.isE2EEActive(callId), isFalse);
        expect(e2ee.attachedCryptorCountForTest(callId), 0);
        expect(audioCryptor.isEnabled, isFalse);
        expect(audioCryptor.enabledHistory, contains(false));
        expect(audioCryptor.disposed, isTrue);
        expect(fakeFactory.keyProvider.disposed, isTrue);
      },
    );

    test(
      'WebRTCService voice-call createPeer adds SendRecv video transceiver for mid-call upgrade',
      () async {
        final rtc = WebRTCService();
        await rtc.createPeer(
          callId: 'call_voice_transceiver',
          peerUid: 'peer_u2',
          isCaller: true,
        );

        expect(rtc.hasVideoSenderForTest, isTrue);

        final transceiverCalls = recordedWebRtcCalls
            .where((c) => c.method == 'addTransceiver')
            .toList();
        expect(transceiverCalls, hasLength(2));
        expect(transceiverCalls[0].arguments['mediaType'], 'audio');
        expect(transceiverCalls[1].arguments['mediaType'], 'video');
        expect(
          transceiverCalls[1].arguments['transceiverInit']['direction'],
          'sendrecv',
        );

        await rtc.dispose();
      },
    );
  });
}
