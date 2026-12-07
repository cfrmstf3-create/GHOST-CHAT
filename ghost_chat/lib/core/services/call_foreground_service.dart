import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Android ön plan servisi köprüsü (bkz. android/.../CallForegroundService.kt).
///
/// Android'de ekran paylaşımı için `mediaProjection` tipinde bir ön plan
/// servisi ZORUNLUDUR; ayrıca arama sırasında uygulama arka plana geçince
/// mikrofonun kesilmemesi için `microphone` tipi kullanılır.
/// Diğer platformlarda tüm çağrılar sessizce yok sayılır.
class CallForegroundService {
  static const MethodChannel _channel = MethodChannel('ghost_chat/call_service');

  static const int typeMicrophone = 1;
  static const int typeCamera = 2;
  static const int typeMediaProjection = 4;

  static bool get _supported => !kIsWeb && Platform.isAndroid;

  /// Servisi verilen tiplerle başlatır (zaten çalışıyorsa tipleri günceller).
  static Future<bool> start({
    required int types,
    String title = 'GHOST CHAT',
    String text = 'Arama devam ediyor',
  }) async {
    if (!_supported) return true;
    try {
      final ok = await _channel.invokeMethod<bool>('start', {
        'types': types,
        'title': title,
        'text': text,
      });
      return ok ?? false;
    } catch (e) {
      debugPrint('CallForegroundService.start hatası: $e');
      return false;
    }
  }

  static Future<void> stop() async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod('stop');
    } catch (e) {
      debugPrint('CallForegroundService.stop hatası: $e');
    }
  }
}
