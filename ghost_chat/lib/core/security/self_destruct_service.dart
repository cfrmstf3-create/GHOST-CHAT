import 'dart:async';
import 'package:flutter/foundation.dart';
import 'screenshot_service.dart';

/// E2EE Mesajlar için "Kendini İmha + Tek Bakış" Zamanlayıcı Servisi.
///
/// - Metin, ses kaydı veya fotoğraf okunduğu anda geri sayım başlar (varsayılan 10 sn).
/// - Aktif kendini imha mesajı ekrandayken otomatik olarak OS seviyesinde `FLAG_SECURE`
///   ekran görüntüsü korumasını devreye alır.
/// - Süre dolduğunda [onExpire] callback'ini tetikleyerek mesajı yerel bellekten/ekrandan siler.
class SelfDestructService extends ChangeNotifier {
  SelfDestructService._();
  static final SelfDestructService instance = SelfDestructService._();

  static const List<int> presetsSeconds = [10, 30, 60];

  int _selectedSeconds = 0; // 0 = kapalı
  final Map<String, DateTime> _expirations = {};
  final Map<String, Timer> _timers = {};

  int get selectedSeconds => _selectedSeconds;
  bool get isEnabled => _selectedSeconds > 0;

  void setTimerSeconds(int seconds) {
    _selectedSeconds = seconds < 0 ? 0 : seconds;
    if (_selectedSeconds > 0) {
      ScreenshotService.instance.enableScreenshotProtection();
    }
    notifyListeners();
  }

  /// Mesaj okunduğunda kendini imha geri sayımını başlatır.
  void startCountdown({
    required String messageId,
    required int durationSeconds,
    required VoidCallback onExpire,
  }) {
    if (durationSeconds <= 0 || _timers.containsKey(messageId)) return;
    ScreenshotService.instance.enableScreenshotProtection();
    final expireAt = DateTime.now().add(Duration(seconds: durationSeconds));
    _expirations[messageId] = expireAt;
    _timers[messageId] = Timer(Duration(seconds: durationSeconds), () {
      _timers.remove(messageId);
      _expirations.remove(messageId);
      onExpire();
      notifyListeners();
    });
    notifyListeners();
  }

  int remainingSeconds(String messageId) {
    final exp = _expirations[messageId];
    if (exp == null) return 0;
    final diff = exp.difference(DateTime.now()).inSeconds;
    return diff > 0 ? diff : 0;
  }

  void cancel(String messageId) {
    _timers.remove(messageId)?.cancel();
    _expirations.remove(messageId);
    notifyListeners();
  }
}
