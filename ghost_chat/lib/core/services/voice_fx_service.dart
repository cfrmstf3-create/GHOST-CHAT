import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'livekit_bridge_service.dart';
import 'voice_room_policy.dart';

enum VoiceEffectPreset {
  normal('Normal', '🎙️', 1.0, 'Doğal mikrofon sesi'),
  robot('Robot', '🤖', 0.85, 'Metalik robotik ton'),
  deep('Derin', '👹', 0.72, 'Kalın/bas anonim ses'),
  chipmunk('Sincap', '🐿️', 1.45, 'Tiz helyum komik ses'),
  radio('Telsiz', '📻', 0.95, 'Kısa dalga telsiz filtresi'),
  ghost('Hayalet', '👻', 0.80, 'Yankılı hayalet efekti'),
  anonymous('Anonim', '🕵️', 0.68, 'Kimlik gizleyici ses maskesi');

  final String label;
  final String emoji;
  final double pitchFactor;
  final String description;
  const VoiceEffectPreset(
    this.label,
    this.emoji,
    this.pitchFactor,
    this.description,
  );
}

class FunnySoundItem {
  final String id;
  final String emoji;
  final String label;

  const FunnySoundItem(this.id, this.emoji, this.label);
}

/// Gerçek zamanlı gürültü engelleme (RNNoise/WebRTC DSP), SFU/LiveKit kapasite
/// yapılandırması, ses değiştirici ve komik ses paneli (Soundboard) servisi.
class VoiceFxService extends ChangeNotifier {
  VoiceFxService._();
  static final VoiceFxService instance = VoiceFxService._();

  static const List<FunnySoundItem> funnySounds = [
    FunnySoundItem('horn', '🎺', 'Korna'),
    FunnySoundItem('badum', '🥁', 'Badum-Tss'),
    FunnySoundItem('clap', '👏', 'Alkış'),
    FunnySoundItem('duck', '🦆', 'Vak!'),
    FunnySoundItem('bruh', '😱', 'Bruh'),
    FunnySoundItem('boing', '🌀', 'Boing'),
    FunnySoundItem('fbi', '🚨', 'FBI!'),
    FunnySoundItem('party', '🎉', 'Konfeti'),
  ];

  bool _noiseSuppression = true;
  bool _echoCancellation = true;
  bool _autoGainControl = true;
  VoiceEffectPreset _preset = VoiceEffectPreset.normal;
  String _sfuServerUrl = const String.fromEnvironment(
    'GHOST_LIVEKIT_URL',
    defaultValue: 'wss://ghost-chat-9ek9qk4e.livekit.cloud',
  );
  static const String _tokenEndpoint = String.fromEnvironment(
    'GHOST_LIVEKIT_TOKEN_ENDPOINT',
    defaultValue: 'https://ghost-chat-backend-voae.onrender.com/api/livekit/token',
  );
  String get tokenEndpoint => _tokenEndpoint;

  bool get noiseSuppression => _noiseSuppression;
  bool get echoCancellation => _echoCancellation;
  bool get autoGainControl => _autoGainControl;
  VoiceEffectPreset get preset => _preset;
  String get sfuServerUrl => _sfuServerUrl;
  bool get isSfuEnabled => _sfuServerUrl.isNotEmpty;

  /// SFU (LiveKit) tanımlıysa 500 kişi, yoksa P2P Mesh ile 20 kişi.
  int get effectiveRoomCapacity => isSfuEnabled ? 500 : 20;

  /// LiveKit SFU medya bağlantısı şu an aktifse `true`, P2P Mesh modundaysa `false`.
  bool get isSfuMediaAvailable => LiveKitBridgeService.instance.isConnected;

  /// Aktif medya taşıma katmanının gerçek katılımcı kapasitesi:
  /// LiveKit SFU bağlıysa 500, P2P Mesh modundaysa 20.
  int get activeTransportCapacity => isSfuMediaAvailable
      ? VoiceRoomPolicy.sfuMaxParticipants
      : VoiceRoomPolicy.maxParticipants;

  void setNoiseSuppression(bool value) {
    _noiseSuppression = value;
    notifyListeners();
  }

  void setEchoCancellation(bool value) {
    _echoCancellation = value;
    notifyListeners();
  }

  void setAutoGainControl(bool value) {
    _autoGainControl = value;
    notifyListeners();
  }

  static const MethodChannel _dspChannel = MethodChannel('ghost_chat/voice_fx');

  bool _nativeDspAttached = false;
  bool get nativeDspAttached => _nativeDspAttached;

  void setVoicePreset(VoiceEffectPreset preset) {
    _preset = preset;
    notifyListeners();
    _syncNativeDsp();
  }

  void configureSfuUrl(String url) {
    _sfuServerUrl = url.trim();
    notifyListeners();
  }

  /// Seçili ses efektini yerel DSP katmanına (`ghost_chat/voice_fx`) iletir.
  /// Desteklenmeyen platformlarda sessizce WebRTC kısıtlarına düşer.
  Future<void> _syncNativeDsp() async {
    try {
      await _dspChannel.invokeMethod<void>('setVoiceFx', {
        'preset': _preset.name,
        'pitchFactor': _preset.pitchFactor,
        'noiseSuppression': _noiseSuppression,
        'echoCancellation': _echoCancellation,
        'autoGainControl': _autoGainControl,
        'highpassHz': _preset == VoiceEffectPreset.radio ? 450 : 85,
        'lowpassHz': _preset == VoiceEffectPreset.radio ? 3200 : 16000,
        'reverbMix': _preset == VoiceEffectPreset.ghost ? 0.42 : 0.0,
      });
      _nativeDspAttached = true;
    } catch (_) {
      _nativeDspAttached = false;
    }
  }

  /// WebRTC `getUserMedia` için gelişmiş gürültü engelleme & DSP kısıtları.
  Map<String, dynamic> buildAudioConstraints() => {
        'echoCancellation': _echoCancellation,
        'noiseSuppression': _noiseSuppression,
        'autoGainControl': _autoGainControl,
        'googNoiseSuppression': _noiseSuppression,
        'googHighpassFilter':
            _noiseSuppression || _preset == VoiceEffectPreset.radio,
        'googTypingNoiseDetection': _noiseSuppression,
        'googEchoCancellation': _echoCancellation,
        'googAutoGainControl': _autoGainControl,
        'ghostPitchFactor': _preset.pitchFactor,
        'ghostVoicePreset': _preset.name,
      };
}
