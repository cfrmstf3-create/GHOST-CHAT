import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'core/theme/app_theme.dart';
import 'core/services/app_data_service.dart';
import 'features/auth/presentation/pages/splash_page.dart';

import 'core/services/offline_sync_service.dart';
import 'core/services/global_shortcut_service.dart';
import 'core/performance/image_cache_manager.dart';
import 'core/performance/memory_manager.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    debugPrint('Firebase initialized successfully for desktop');
  } catch (e) {
    debugPrint('Firebase offline or running local desktop mode: $e');
  }

  // Çevrimdışı kuyruk ve taslak servisini başlat
  await OfflineSyncService.instance.init();
  
  // Configure image cache for performance
  ImageCacheManager.configure();
  
  // Initialize periodic memory cleanup
  MemoryManager.initialize();
  
  runApp(const GhostChatApp());
}

class GhostChatApp extends StatelessWidget {
  const GhostChatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final themeName = AppDataService.instance.selectedTheme;
        return Focus(
          autofocus: true,
          onKeyEvent: (node, event) =>
              GlobalShortcutService.instance.handleKeyEvent(node, event),
          child: MaterialApp(
            title: 'GHOST CHAT',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.getThemeByName(themeName),
            home: const SplashPage(),
          ),
        );
      },
    );
  }
}