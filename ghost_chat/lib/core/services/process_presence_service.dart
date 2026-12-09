import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'custom_status_service.dart';

class DetectedActivity {
  final String name;
  final String activity;
  final String emoji;

  const DetectedActivity(this.name, this.activity, this.emoji);
}

/// Masaüstünde (Linux/Windows) çalışan oyun ve uygulamaları otomatik algılayıp
/// Rich Presence ("Şu an oynuyor / dinliyor / kodluyor") olarak günceller.
class ProcessPresenceService extends ChangeNotifier {
  ProcessPresenceService._();
  static final ProcessPresenceService instance = ProcessPresenceService._();

  static const Map<String, DetectedActivity> knownProcesses = {
    'valorant': DetectedActivity('VALORANT', 'Oynuyor', '🎮'),
    'leagueclient': DetectedActivity('League of Legends', 'Oynuyor', '🎮'),
    'league of legends': DetectedActivity('League of Legends', 'Oynuyor', '🎮'),
    'cs2': DetectedActivity('Counter-Strike 2', 'Oynuyor', '🎮'),
    'csgo': DetectedActivity('CS:GO', 'Oynuyor', '🎮'),
    'fortniteclient': DetectedActivity('Fortnite', 'Oynuyor', '🎮'),
    'r5apex': DetectedActivity('Apex Legends', 'Oynuyor', '🎮'),
    'tslgame': DetectedActivity('PUBG', 'Oynuyor', '🎮'),
    'robloxplayerbeta': DetectedActivity('Roblox', 'Oynuyor', '🎮'),
    'minecraft': DetectedActivity('Minecraft', 'Oynuyor', '⛏️'),
    'dota2': DetectedActivity('Dota 2', 'Oynuyor', '🎮'),
    'gta5': DetectedActivity('GTA V', 'Oynuyor', '🚗'),
    'fivem': DetectedActivity('FiveM (GTA RP)', 'Oynuyor', '🚗'),
    'rocketleague': DetectedActivity('Rocket League', 'Oynuyor', '⚽'),
    'rustclient': DetectedActivity('Rust', 'Oynuyor', '🔥'),
    'eldenring': DetectedActivity('Elden Ring', 'Oynuyor', '⚔️'),
    'spotify': DetectedActivity('Spotify', 'Dinliyor', '🎧'),
    'applemusic': DetectedActivity('Apple Music', 'Dinliyor', '🎵'),
    'youtube music': DetectedActivity('YouTube Music', 'Dinliyor', '🎵'),
    'vlc': DetectedActivity('VLC Media Player', 'İzliyor / Dinliyor', '🎬'),
    'code': DetectedActivity('VS Code', 'Kodluyor', '💻'),
    'studio64': DetectedActivity('Android Studio', 'Kodluyor', '💻'),
    'photoshop': DetectedActivity('Photoshop', 'Tasarlıyor', '🎨'),
    'obs': DetectedActivity('OBS Studio', 'Yayın Yapıyor', '📡'),
    'blender': DetectedActivity('Blender 3D', 'Tasarlıyor', '🎨'),
  };

  bool _enabled = true;
  DetectedActivity? _detected;
  Timer? _timer;

  bool get isEnabled => _enabled;
  DetectedActivity? get detected => _detected;

  static DetectedActivity? matchProcessList(String rawProcessOutput) {
    final lower = rawProcessOutput.toLowerCase();
    for (final entry in knownProcesses.entries) {
      if (lower.contains(entry.key)) return entry.value;
    }
    return null;
  }

  void setEnabled(bool enabled) {
    _enabled = enabled;
    _timer?.cancel();
    if (_enabled && !kIsWeb && (Platform.isLinux || Platform.isWindows)) {
      scanOnce();
      _timer = Timer.periodic(const Duration(seconds: 25), (_) => scanOnce());
    } else if (!_enabled) {
      _detected = null;
    }
    notifyListeners();
  }

  Future<DetectedActivity?> scanOnce() async {
    if (kIsWeb || !(Platform.isLinux || Platform.isWindows)) return null;
    try {
      final result = Platform.isWindows
          ? await Process.run('tasklist', ['/FO', 'CSV', '/NH'])
          : await Process.run('ps', ['-eo', 'comm']);
      final found = matchProcessList('${result.stdout}');
      if (found?.name != _detected?.name) {
        _detected = found;
        final current = CustomStatusService.instance.current;
        final manual = current != null && !current.automatic;
        if (!manual) {
          if (found != null) {
            await CustomStatusService.instance.setStatus(
              CustomStatus(
                emoji: found.emoji,
                activity: found.activity,
                text: found.name,
                automatic: true,
              ),
            );
          } else if (current?.automatic == true) {
            await CustomStatusService.instance.clear();
          }
        }
        notifyListeners();
      }
      return found;
    } catch (_) {
      return null;
    }
  }
}
