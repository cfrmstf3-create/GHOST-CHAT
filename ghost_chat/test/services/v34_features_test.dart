import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/services/cloud_sync_helper.dart';
import 'package:ghost_chat/core/services/livekit_bridge_service.dart';
import 'package:ghost_chat/core/services/voice_fx_service.dart';
import 'package:ghost_chat/features/admin/presentation/pages/admin_panel_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  group('v3.4 3D Room Admin Gate', () {
    test('allows only authorized developer/admin emails', () {
      expect(AdminPanelView.isAdminEmail('cfrmstf@gmail.com'), isTrue);
      expect(AdminPanelView.isAdminEmail('CFRMSTF3@GMAIL.COM'), isTrue);
      expect(AdminPanelView.isAdminEmail('  cfrmstf@gmail.com  '), isTrue);
      expect(AdminPanelView.isAdminEmail('user@example.com'), isFalse);
      expect(AdminPanelView.isAdminEmail(''), isFalse);
      expect(AdminPanelView.isAdminEmail(null), isFalse);
    });
  });

  group('v3.4 CloudSyncHelper offline safety', () {
    test('gracefully reports unavailable when Firebase is uninitialized', () async {
      expect(CloudSyncHelper.isAvailable, isFalse);
      expect(CloudSyncHelper.currentUid, isNull);
      expect(await CloudSyncHelper.getDoc('group_dms/test'), isNull);
      expect(await CloudSyncHelper.queryCollection('group_dms'), isEmpty);
      await CloudSyncHelper.setDoc('group_dms/test', {'name': 'Test'});
      await CloudSyncHelper.deleteDoc('group_dms/test');
    });
  });

  group('v3.4 LiveKitBridgeService & VoiceFx DSP', () {
    test('falls back cleanly to mesh when unauthenticated or empty room', () async {
      final creds = await LiveKitBridgeService.instance.requestRoomToken(
        roomName: '',
      );
      expect(creds, isNull);
      expect(
        LiveKitBridgeService.instance.state,
        LiveKitConnectionState.fallbackMesh,
      );
      LiveKitBridgeService.instance.disconnect();
      expect(LiveKitBridgeService.instance.state, LiveKitConnectionState.idle);
    });

    test('VoiceFxService exposes pitch/preset DSP constraints', () {
      VoiceFxService.instance.setVoicePreset(VoiceEffectPreset.radio);
      final constraints = VoiceFxService.instance.buildAudioConstraints();
      expect(constraints['ghostVoicePreset'], 'radio');
      expect(constraints['ghostPitchFactor'], VoiceEffectPreset.radio.pitchFactor);
      expect(constraints['googHighpassFilter'], isTrue);
      VoiceFxService.instance.setVoicePreset(VoiceEffectPreset.normal);
    });
  });
}
