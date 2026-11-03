import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_windowmanager/flutter_windowmanager.dart';

/// Screenshot koruma servisi (Android FLAG_SECURE ile ekran görüntüsü engelleme)
/// 
/// Platform desteği:
/// - Android: FLAG_SECURE ile ekran görüntüsü ve ekran kaydı engellenir
/// - iOS: MDM profilleri gerektirir (uygulama içinde implemente edilemez)
/// - Desktop: OS-level hook gerektirir (native olarak desteklenmez)
/// 
/// Alternatif yaklaşım: WindowFocusChangedObserver ile focus kaybında
/// hassas içeriklere bulanık overlay uygulama (tüm platformlar için).
class ScreenshotService {
  static final ScreenshotService _instance = ScreenshotService._internal();
  factory ScreenshotService() => _instance;
  static ScreenshotService get instance => _instance;

  ScreenshotService._internal();

  bool _isProtected = false;
  bool get isProtected => _isProtected;

  /// Android'de FLAG_SECURE ekler, diğer platformlarda log uyarısı verir
  Future<void> enableScreenshotProtection() async {
    if (_isProtected) return;

    try {
      if (Platform.isAndroid) {
        await FlutterWindowManager.addFlags(FlutterWindowManager.FLAG_SECURE);
        _isProtected = true;
        debugPrint('✅ Screenshot protection enabled (Android FLAG_SECURE)');
      } else if (Platform.isIOS) {
        debugPrint('⚠️ Screenshot protection not supported on iOS (requires MDM profiles)');
      } else {
        debugPrint('⚠️ Screenshot protection not supported on ${Platform.operatingSystem} (requires OS-level hooks)');
      }
    } catch (e) {
      debugPrint('❌ Screenshot protection enable failed: $e');
    }
  }

  /// Android'de FLAG_SECURE kaldırır
  Future<void> disableScreenshotProtection() async {
    if (!_isProtected) return;

    try {
      if (Platform.isAndroid) {
        await FlutterWindowManager.clearFlags(FlutterWindowManager.FLAG_SECURE);
        _isProtected = false;
        debugPrint('Screenshot protection disabled');
      }
    } catch (e) {
      debugPrint('❌ Screenshot protection disable failed: $e');
    }
  }
}
