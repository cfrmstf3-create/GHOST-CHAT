import 'package:flutter/material.dart';
import 'performance_config.dart';

/// Manages Flutter's image cache for optimal memory usage.
class ImageCacheManager {
  ImageCacheManager._();

  /// Configures the image cache with predefined limits.
  /// Should be called during app initialization.
  static void configure() {
    final imageCache = PaintingBinding.instance.imageCache;
    imageCache.maximumSize = PerformanceConfig.imageCacheMaxSize;
    imageCache.maximumSizeBytes = PerformanceConfig.imageCacheMaxSizeBytes;
    
    debugPrint('✓ Image cache configured: ${PerformanceConfig.imageCacheMaxSize} images, '
        '${PerformanceConfig.imageCacheMaxSizeBytes ~/ (1024 * 1024)} MB');
  }

  /// Clears all cached images from memory.
  static void clearCache() {
    final imageCache = PaintingBinding.instance.imageCache;
    imageCache.clear();
    imageCache.clearLiveImages();
    debugPrint('✓ Image cache cleared');
  }

  /// Returns current cache statistics.
  static Map<String, dynamic> getCacheStats() {
    final imageCache = PaintingBinding.instance.imageCache;
    return {
      'currentSize': imageCache.currentSize,
      'maximumSize': imageCache.maximumSize,
      'currentSizeBytes': imageCache.currentSizeBytes,
      'maximumSizeBytes': imageCache.maximumSizeBytes,
      'liveImageCount': imageCache.liveImageCount,
      'pendingImageCount': imageCache.pendingImageCount,
    };
  }
}
