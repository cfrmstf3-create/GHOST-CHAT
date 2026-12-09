import 'dart:io' show Platform;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'core/theme/app_theme.dart';
import 'core/l10n/app_l10n.dart';
import 'core/services/app_data_service.dart';
import 'core/services/ghost_guard_service.dart';
import 'features/auth/presentation/pages/splash_page.dart';

import 'core/services/offline_sync_service.dart';
import 'core/services/global_shortcut_service.dart';
import 'core/performance/image_cache_manager.dart';
import 'core/performance/memory_manager.dart';
import 'core/services/market_service.dart';
import 'core/security/root_detection_service.dart';
import 'core/security/screenshot_service.dart';
import 'core/services/bot_api_service.dart';
import 'core/services/channel_mute_service.dart';
import 'core/services/crash_telemetry_service.dart';
import 'core/chat/chat_pins.dart';
import 'core/chat/live_translate.dart';
import 'core/services/custom_status_service.dart';
import 'core/services/process_presence_service.dart';
import 'core/services/ghost_error_log.dart';
import 'core/services/group_dm_service.dart';
import 'core/services/media_codec_optimizer.dart';
import 'core/services/scheduled_event_service.dart';
import 'core/services/server_folder_service.dart';
import 'core/services/server_governance_service.dart';
import 'core/services/push_notification_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb &&
      (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
    try {
      await windowManager.ensureInitialized();
      await windowManager.setMinimumSize(const Size(320, 120));
    } catch (e) {
      debugPrint('Pencere yöneticisi açılamadı: $e');
    }
  }
  // Akıcı avatar/medya yüklemesi ve düşük RAM cihazlarda OOM önleme
  PaintingBinding.instance.imageCache.maximumSize = 200;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 120 * 1024 * 1024;

  // Merkezi hata yakalama (Sentry / Backend Telemetri entegrasyonu)
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    GhostErrorLog.instance.record(details.exceptionAsString());
    CrashTelemetryService.instance.captureError(
      details.exception,
      stack: details.stack,
      source: 'flutter_error',
    );
    GhostGuardService.instance.logSecurityEvent(
      type: 'Uygulama Hatası',
      details: details.exceptionAsString(),
      level: ThreatLevel.suspicious,
    );
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    GhostErrorLog.instance.record(error);
    CrashTelemetryService.instance.captureError(
      error,
      stack: stack,
      source: 'platform_dispatcher',
    );
    return true;
  };

  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    if (PushNotificationService.fcmSupported) {
      FirebaseMessaging.onBackgroundMessage(
        ghostFirebaseMessagingBackgroundHandler,
      );
    }
    debugPrint('Firebase initialized successfully');
  } catch (e) {
    debugPrint('Firebase offline or running local desktop mode: $e');
  }

  // Açılış I/O görevlerini paralel çalıştır (daha hızlı başlangıç)
  await Future.wait([
    AppL10n.instance.init(),
    GhostGuardService.instance.loadPersistedLogs(),
    OfflineSyncService.instance.init(),
    CustomStatusService.instance.load(),
    ChatPins.instance.load(),
    LiveTranslate.instance.load(),
    ChannelMuteService.instance.load(),
    ServerFolderService.instance.load(),
    ScheduledEventService.instance.load(),
    GroupDmService.instance.load(),
    ServerGovernanceService.instance.load(),
    BotApiService.instance.load(),
    MediaCodecOptimizer.instance.init(),
  ]);
  if (!kIsWeb && (Platform.isWindows || Platform.isLinux)) {
    ProcessPresenceService.instance.setEnabled(true);
  }
  RootDetectionService.instance.isRooted().then((rooted) {
    if (rooted) {
      GhostGuardService.instance.logSecurityEvent(
        type: 'Cihaz Güvenliği Uyarısı',
        details:
            'Cihazda root/jailbreak göstergesi tespit edildi (${RootDetectionService.instance.platformInfo}).',
        level: ThreatLevel.dangerous,
      );
    }
  });

  // Configure image cache for performance
  ImageCacheManager.configure();

  // Initialize periodic memory cleanup
  MemoryManager.initialize();

  // Market ürünlerini önceden yükle
  MarketService.instance.loadMarketItems();

  runApp(const GhostChatApp());
}

class GhostChatApp extends StatefulWidget {
  const GhostChatApp({super.key});

  @override
  State<GhostChatApp> createState() => _GhostChatAppState();
}

class _GhostChatAppState extends State<GhostChatApp> {
  late String _themeName;
  late String _langCode;

  @override
  void initState() {
    super.initState();
    _themeName = AppDataService.instance.selectedTheme;
    _langCode = AppL10n.instance.languageCode;
    AppDataService.instance.addListener(_onAppConfigChanged);
    AppL10n.instance.addListener(_onAppConfigChanged);
  }

  @override
  void dispose() {
    AppDataService.instance.removeListener(_onAppConfigChanged);
    AppL10n.instance.removeListener(_onAppConfigChanged);
    super.dispose();
  }

  void _onAppConfigChanged() {
    final nextTheme = AppDataService.instance.selectedTheme;
    final nextLang = AppL10n.instance.languageCode;
    if (nextTheme != _themeName || nextLang != _langCode) {
      setState(() {
        _themeName = nextTheme;
        _langCode = nextLang;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ScreenshotGuard(
      child: MaterialApp(
        title: 'GHOST CHAT',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.getThemeByName(_themeName),
        builder: (context, child) => AppL10nScope(
          notifier: AppL10n.instance,
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: (node, event) =>
                GlobalShortcutService.instance.handleKeyEvent(node, event),
            child: child ?? const SizedBox.shrink(),
          ),
        ),
        home: const SplashPage(),
      ),
    );
  }
}