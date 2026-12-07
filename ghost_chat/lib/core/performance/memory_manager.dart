import 'dart:async';
import 'package:flutter/foundation.dart';
import 'image_cache_manager.dart';
import 'performance_config.dart';

/// Utilities for memory monitoring and management.
class MemoryManager {
  MemoryManager._();

  static Timer? _cleanupTimer;
  static bool _isInitialized = false;

  /// Initialize periodic memory cleanup.
  static void initialize() {
    if (_isInitialized) return;
    
    _cleanupTimer = Timer.periodic(
      PerformanceConfig.cacheCleanupInterval,
      (_) => _performCleanup(),
    );
    
    _isInitialized = true;
    debugPrint('✓ Memory manager initialized with ${PerformanceConfig.cacheCleanupInterval.inMinutes}min cleanup interval');
  }

  /// Dispose of memory manager resources.
  static void dispose() {
    _cleanupTimer?.cancel();
    _cleanupTimer = null;
    _isInitialized = false;
  }

  /// Perform periodic memory cleanup.
  static void _performCleanup() {
    debugPrint('→ Running periodic memory cleanup...');
    
    // Clear image cache if it's near capacity
    final stats = ImageCacheManager.getCacheStats();
    final currentSize = stats['currentSize'] as int;
    final maxSize = stats['maximumSize'] as int;
    final currentBytes = stats['currentSizeBytes'] as int;
    final maxBytes = stats['maximumSizeBytes'] as int;
    
    // Clear if above 80% capacity
    if (currentSize > maxSize * 0.8 || currentBytes > maxBytes * 0.8) {
      debugPrint('  Image cache near capacity (${(currentSize / maxSize * 100).toStringAsFixed(1)}%), clearing...');
      ImageCacheManager.clearCache();
    }
  }

  /// Manually trigger memory cleanup.
  static void forceCleanup() {
    debugPrint('→ Force memory cleanup triggered');
    ImageCacheManager.clearCache();
  }

  /// Get current memory statistics.
  static Map<String, dynamic> getMemoryStats() {
    return {
      'imageCache': ImageCacheManager.getCacheStats(),
      'cleanupInterval': PerformanceConfig.cacheCleanupInterval.inMinutes,
      'isInitialized': _isInitialized,
    };
  }
}
