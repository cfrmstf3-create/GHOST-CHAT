import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _windowChannel = MethodChannel('ghost_chat/window');

/// Masaüstü Sistem Tepsisi (Tray), Pencere Yanıp Sönmesi (Flashing)
/// ve Özel Bildirim Sesleri Yönetim Servisi.
class DesktopTrayService {
  DesktopTrayService._();
  static final DesktopTrayService instance = DesktopTrayService._();

  bool _isMinimizedToTray = false;
  bool get isMinimizedToTray => _isMinimizedToTray;

  final bool _isMuted = false;
  bool get isMuted => _isMuted;

  /// Pencereyi kapatmak ("X") yerine sistem tepsisine/arka plana küçültür
  Future<void> minimizeToTray() async {
    if (kIsWeb) return;
    _isMinimizedToTray = true;
    try {
      await _windowChannel.invokeMethod('hide');
      return;
    } catch (_) {}
    if (!kIsWeb && Platform.isLinux) {
      try {
        await Process.run(
            'xdotool', ['search', '--name', 'GHOST CHAT', 'windowminimize']);
      } catch (_) {}
    }
  }

  Future<void> quit() async {
    if (kIsWeb) return;
    try {
      await _windowChannel.invokeMethod('quit');
    } catch (_) {
      exit(0);
    }
  }

  /// Tepsiden tekrar öne getir
  void restoreFromTray() {
    _isMinimizedToTray = false;
    if (!kIsWeb && Platform.isLinux) {
      try {
        Process.run('xdotool', ['search', '--name', 'GHOST CHAT', 'windowactivate']);
      } catch (_) {}
    }
  }

  /// Yeni mesaj veya önemli bir olay geldiğinde pencereyi yanıp söndürür (Flash Window / Urgency)
  static Future<void> flashWindow() async {
    if (kIsWeb) return;
    try {
      if (!kIsWeb && Platform.isLinux) {
        // Linux X11 pencere yöneticilerine "Urgent / Dikkat Çek" sinyali gönder
        await Process.run('sh', [
          '-c',
          'wmctrl -r "GHOST CHAT" -b add,demands_attention 2>/dev/null || xdotool search --name "GHOST CHAT" windowactivate 2>/dev/null || true'
        ]);
      } else if (!kIsWeb && Platform.isWindows) {
        // Windows görev çubuğunda pencere simgesini turuncu/mavi yanıp söndür
        const script = r'''
$sig = '[DllImport("user32.dll")] public static extern bool FlashWindow(IntPtr hWnd, bool bInvert);'
$type = Add-Type -MemberDefinition $sig -Name FlashWin -Namespace Win32 -PassThru
$p = Get-Process -Name "ghost_chat" -ErrorAction SilentlyContinue | Select-Object -First 1
if ($p -and $p.MainWindowHandle -ne [IntPtr]::Zero) {
    [Win32.FlashWin]::FlashWindow($p.MainWindowHandle, $true) > $null
}
''';
        await Process.run('powershell', ['-NoProfile', '-Command', script]);
      }
    } catch (e) {
      debugPrint('flashWindow hatası: $e');
    }
  }

  /// Özel ve şık bildirim sesi çalar
  static Future<void> playNotificationSound() async {
    if (kIsWeb) return;
    try {
      if (!kIsWeb && Platform.isLinux) {
        // Linux freedesktop standart bildirim sesi
        final res = await Process.run('paplay', ['/usr/share/sounds/freedesktop/stereo/message.oga']);
        if (res.exitCode != 0) {
          await Process.run('canberra-gtk-play', ['-i', 'message']);
        }
      } else if (!kIsWeb && Platform.isWindows) {
        // Windows yerel şık bildirim tonu
        await Process.run('powershell', [
          '-NoProfile',
          '-Command',
          '[System.Media.SystemSounds]::Asterisk.Play()'
        ]);
      } else {
        SystemSound.play(SystemSoundType.alert);
      }
    } catch (_) {
      // Hata durumunda Flutter'ın yerleşik sistem sesini çal
      SystemSound.play(SystemSoundType.alert);
    }
  }
}
