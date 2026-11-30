/// Performance configuration constants for Ghost Chat.
class PerformanceConfig {
  PerformanceConfig._();

  // Image cache configuration
  static const int imageCacheMaxSize = 100; // Maximum number of images
  static const int imageCacheMaxSizeBytes = 50 * 1024 * 1024; // 50 MB

  // Pagination configuration
  static const int messagePaginationLimit = 20; // Messages to load at a time
  static const int initialMessageLoad = 20; // Initial message batch

  // Memory management
  static const Duration cacheCleanupInterval = Duration(minutes: 10);
  static const int maxCachedScreens = 3; // Max number of screens to keep in memory
}
