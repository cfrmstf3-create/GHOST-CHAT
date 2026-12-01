import 'package:flutter/foundation.dart';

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

  void setVoicePreset(VoiceEffectPreset preset) {
    _preset = preset;
    notifyListeners();
  }

  void configureSfuUrl(String url) {
    _sfuServerUrl = url.trim();
    notifyListeners();
  }

  /// WebRTC `getUserMedia` için gelişmiş gürültü engelleme & DSP kısıtları.
  Map<String, dynamic> buildAudioConstraints() => {
        'echoCancellation': _echoCancellation,
        'noiseSuppression': _noiseSuppression,
        'autoGainControl': _autoGainControl,
        'googNoiseSuppression': _noiseSuppression,
        'googHighpassFilter': _noiseSuppression,
        'googTypingNoiseDetection': _noiseSuppression,
        'googEchoCancellation': _echoCancellation,
        'googAutoGainControl': _autoGainControl,
      };
}
