import 'dart:io';
import 'package:flutter/foundation.dart';
import 'app_data_service.dart';
import 'desktop_tray_service.dart';

/// Linux ve Windows Masaüstü için Yerel İşletim Sistemi Bildirim Servisi.
/// Harici ağır kütüphaneler yerine işletim sisteminin yerleşik bildirim mekanizmalarını
/// (Linux: `notify-send`, Windows: `PowerShell BurntToast / ToastXml`) kullanarak
/// çökme ve bağımlılık sorunu olmadan anlık masaüstü bildirimleri üretir.
class DesktopNotificationService {
  static const String _appName = 'GHOST CHAT';

  /// Masaüstü bildirimi gönderir.
  static Future<void> showNotification({
    required String title,
    required String body,
    String? subtitle,
  }) async {
    // Kullanıcı bildirimleri kapatmışsa gönderme
    if (!AppDataService.instance.desktopNotifications) {
      return;
    }

    try {
      if (kIsWeb) return;

      // Özel bildirim sesi ve masaüstü pencere yanıp sönmesi (Flashing)
      DesktopTrayService.playNotificationSound();
      DesktopTrayService.flashWindow();

      if (Platform.isLinux) {
        await _showLinuxNotification(title, body);
      } else if (Platform.isWindows) {
        await _showWindowsNotification(title, body);
      } else if (Platform.isMacOS) {
        await _showMacNotification(title, body);
      }
    } catch (e) {
      debugPrint('DesktopNotificationService hatası: $e');
    }
  }

  /// Linux için `notify-send`
  static Future<void> _showLinuxNotification(String title, String body) async {
    try {
      // notify-send gövdesi Pango markup destekler → HTML kaçışı yap.
      String esc(String s) => _clip(s)
          .replaceAll('&', '&amp;')
          .replaceAll('<', '&lt;')
          .replaceAll('>', '&gt;');
      final sanitizedTitle = esc(title);
      final sanitizedBody = esc(body);

      // notify-send -a "GHOST CHAT" -u normal -i <GHOSTECH logo> "Başlık" "Mesaj"
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final iconPath =
          '$exeDir/data/flutter_assets/assets/icons/app_icon.png';
      await Process.run('notify-send', [
        '-a',
        _appName,
        '-u',
        'normal',
        '-t',
        '4000', // 4 saniye
        if (File(iconPath).existsSync()) ...['-i', iconPath],
        '--',
        sanitizedTitle,
        sanitizedBody,
      ]);
    } catch (e) {
      debugPrint('notify-send hatası: $e');
    }
  }

  /// Windows için PowerShell Toast Bildirimi
  ///
  /// GÜVENLİK: Kullanıcı kaynaklı metin script'e ASLA string olarak gömülmez;
  /// ortam değişkeni üzerinden aktarılır (komut enjeksiyonuna karşı).
  static Future<void> _showWindowsNotification(String title, String body) async {
    try {
      const script = r'''
[Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] > $null
$template = [Windows.UI.Notifications.ToastNotificationManager]::GetTemplateContent([Windows.UI.Notifications.ToastTemplateType]::ToastText02)
$textNodes = $template.GetElementsByTagName("text")
$textNodes.Item(0).AppendChild($template.CreateTextNode($env:GC_NOTIF_TITLE)) > $null
$textNodes.Item(1).AppendChild($template.CreateTextNode($env:GC_NOTIF_BODY)) > $null
$notification = [Windows.UI.Notifications.ToastNotification]::new($template)
[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($env:GC_NOTIF_APP).Show($notification)
''';

      await Process.run(
        'powershell',
        ['-NoProfile', '-NonInteractive', '-Command', script],
        environment: {
          'GC_NOTIF_TITLE': _clip(title),
          'GC_NOTIF_BODY': _clip(body),
          'GC_NOTIF_APP': _appName,
        },
      );
    } catch (e) {
      debugPrint('Windows Toast hatası: $e');
    }
  }

  /// macOS için osascript Bildirimi (metin ortam değişkeniyle aktarılır)
  static Future<void> _showMacNotification(String title, String body) async {
    try {
      const script = 'display notification (system attribute "GC_NOTIF_BODY") '
          'with title (system attribute "GC_NOTIF_APP") '
          'subtitle (system attribute "GC_NOTIF_TITLE")';
      await Process.run('osascript', ['-e', script], environment: {
        'GC_NOTIF_TITLE': _clip(title),
        'GC_NOTIF_BODY': _clip(body),
        'GC_NOTIF_APP': _appName,
      });
    } catch (e) {
      debugPrint('macOS osascript hatası: $e');
    }
  }

  static String _clip(String s) =>
      s.length > 240 ? '${s.substring(0, 240)}…' : s;
}
