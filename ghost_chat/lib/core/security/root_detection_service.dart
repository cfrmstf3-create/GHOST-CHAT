import 'dart:io' show File, Platform, Process;

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb, visibleForTesting;

/// Root / Jailbreak algılama servisi.
///
/// Android, iOS ve masaüstü ortamlarında yaygın root/jailbreak göstergelerini
/// (su/Magisk/SuperSU binary'leri, test-keys build etiketleri, Cydia/Sileo
/// yolları, sandbox dışına yazma testi) denetler.
class RootDetectionService {
  RootDetectionService._();
  static final RootDetectionService instance = RootDetectionService._();

  static const List<String> _androidRootPaths = [
    '/system/app/Superuser.apk',
    '/system/app/SuperSU/SuperSU.apk',
    '/sbin/su',
    '/system/bin/su',
    '/system/xbin/su',
    '/data/local/xbin/su',
    '/data/local/bin/su',
    '/system/sd/xbin/su',
    '/system/bin/failsafe/su',
    '/data/local/su',
    '/su/bin/su',
    '/sbin/.magisk',
    '/data/adb/magisk',
    '/data/adb/ksu',
    '/data/adb/modules',
    '/system/bin/.ext/.su',
    '/system/usr/we-need-root/su',
    '/debug_ramdisk/.magisk',
  ];

  static const List<String> _iosJailbreakPaths = [
    '/Applications/Cydia.app',
    '/Applications/Sileo.app',
    '/Applications/Zebra.app',
    '/Library/MobileSubstrate/MobileSubstrate.dylib',
    '/bin/bash',
    '/usr/sbin/sshd',
    '/etc/apt',
    '/private/var/lib/apt/',
    '/private/var/stash',
  ];

  /// Cihazın root/jailbreak edilip edilmediğini kontrol eder.
  Future<bool> isRooted() async {
    if (kIsWeb) return false;

    try {
      if (Platform.isAndroid) {
        return await _checkAndroidRoot();
      }
      if (Platform.isIOS) {
        return await _checkIosJailbreak();
      }
      // Masaüstü platformlarda uygulama normal kullanıcı yetkisiyle çalışır;
      // beklenmedik şekilde root (uid=0) olarak çalıştırılmışsa uyar.
      if (Platform.isLinux || Platform.isMacOS) {
        return await _checkUnixRunningAsRoot();
      }
      return false;
    } catch (e) {
      debugPrint('RootDetectionService hatası: $e');
      return false;
    }
  }

  Future<bool> _checkAndroidRoot() async {
    for (final path in _androidRootPaths) {
      try {
        if (await File(path).exists()) {
          debugPrint('⚠️ RootDetectionService: Android root göstergesi ($path)');
          return true;
        }
      } catch (_) {}
    }

    // Android's property service remains readable on builds where build.prop
    // is not directly accessible to the app process.
    for (final property in ['ro.build.tags']) {
      try {
        final result = await Process.run('getprop', [property]);
        if (result.exitCode == 0 &&
            androidPropertiesIndicateRoot({property: result.stdout.toString()})) {
          debugPrint('⚠️ RootDetectionService: Android property indicator ($property)');
          return true;
        }
      } catch (_) {
        // Some Android builds restrict process execution; filesystem checks remain.
      }
    }

    try {
      final buildProp = File('/system/build.prop');
      if (await buildProp.exists() &&
          androidPropertiesIndicateRoot(_parseAndroidProperties(await buildProp.readAsString()))) {
        debugPrint('⚠️ RootDetectionService: Android build properties indicate a modified build');
        return true;
      }
    } catch (_) {}

    return false;
  }

  /// Pure property check kept separate so supported indicators can be tested.
  @visibleForTesting
  static bool androidPropertiesIndicateRoot(Map<String, String> properties) {
    final tags = (properties['ro.build.tags'] ?? '').trim().toLowerCase();
    return tags.split(RegExp(r'[,\s]+')).contains('test-keys');
  }

  static Map<String, String> _parseAndroidProperties(String contents) {
    final result = <String, String>{};
    for (final line in contents.split(RegExp(r'\r?\n'))) {
      final separator = line.indexOf('=');
      if (separator <= 0) continue;
      result[line.substring(0, separator).trim()] = line.substring(separator + 1).trim();
    }
    return result;
  }

  Future<bool> _checkIosJailbreak() async {
    for (final path in _iosJailbreakPaths) {
      try {
        if (await File(path).exists()) {
          debugPrint('⚠️ RootDetectionService: iOS jailbreak göstergesi ($path)');
          return true;
        }
      } catch (_) {}
    }

    // Sandbox kaçış kontrolü
    try {
      const probePath = '/private/ghost_jb_probe.txt';
      final probe = File(probePath);
      await probe.writeAsString('probe');
      await probe.delete();
      debugPrint('⚠️ RootDetectionService: iOS sandbox dışına yazma başarılı');
      return true;
    } catch (_) {
      // Beklenen güvenli davranış: sandbox dışına yazılamaz.
    }

    return false;
  }

  Future<bool> _checkUnixRunningAsRoot() async {
    try {
      final res = await Process.run('id', ['-u']);
      if (res.exitCode == 0 && res.stdout.toString().trim() == '0') {
        debugPrint('⚠️ RootDetectionService: Uygulama root (UID 0) olarak çalışıyor');
        return true;
      }
    } catch (_) {}
    return false;
  }

  /// Platform bilgisi (debug amaçlı)
  String get platformInfo {
    if (kIsWeb) return 'Web (root detection not applicable)';
    if (Platform.isAndroid) return 'Android';
    if (Platform.isIOS) return 'iOS';
    if (Platform.isLinux) return 'Linux (desktop)';
    if (Platform.isWindows) return 'Windows (desktop)';
    if (Platform.isMacOS) return 'macOS (desktop)';
    return 'Unknown platform';
  }
}
