import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'call_foreground_service.dart';

/// Telefon ve masaüstünde ekran görüntüsü akışını açar.
///
/// Android'de önce sistem izin penceresi, sonra mediaProjection ön plan
/// servisi gerekir. Masaüstünde seçilen kaynak `deviceId` ile verilir;
/// kaynak yoksa işletim sistemi kendi seçicisini kullanır.
class ScreenShareCapture {
  static bool get supported => !kIsWeb && !Platform.isIOS;

  static bool get isDesktop =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  static Future<List<DesktopCapturerSource>> desktopSources() async {
    if (!isDesktop) return const [];
    try {
      return await desktopCapturer.getSources(
        types: const [SourceType.Screen, SourceType.Window],
      );
    } catch (e) {
      debugPrint('Ekran kaynakları alınamadı: $e');
      return const [];
    }
  }

  /// Kullanıcı izin penceresini kapatırsa `null` döner.
  static Future<MediaStream?> open({DesktopCapturerSource? source}) async {
    if (!supported) {
      throw UnsupportedError('Ekran paylaşımı bu cihazda desteklenmiyor.');
    }

    if (!kIsWeb && Platform.isAndroid) {
      final granted = await Helper.requestCapturePermission();
      if (!granted) return null;
      final ok = await CallForegroundService.start(
        types: CallForegroundService.typeMicrophone |
            CallForegroundService.typeMediaProjection,
        text: 'Ekranınız paylaşılıyor',
      );
      if (!ok) {
        throw StateError(
            'Ekran paylaşımı servisi başlatılamadı. Bildirim iznini kontrol edin.');
      }
    }

    final Object video = source == null
        ? true
        : <String, dynamic>{
            'deviceId': {'exact': source.id},
            'mandatory': {'frameRate': 15.0},
          };

    try {
      return await navigator.mediaDevices.getDisplayMedia({
        'audio': false,
        'video': video,
      });
    } catch (e) {
      final text = e.toString();
      if (text.contains('source not found')) {
        throw StateError(
          'Paylaşılacak ekran bulunamadı. Linux oturumunda PipeWire ve xdg-desktop-portal açık olmalı; paylaşım penceresinden bir ekran seçin.',
        );
      }
      rethrow;
    }
  }
}
