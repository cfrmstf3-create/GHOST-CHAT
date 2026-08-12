class AppConstants {
  // App Info
  static const String appName = 'GHOST CHAT';
  static const String appVersion = '1.0.0';
  static const String appDescription = 'Yerli Sosyal Medya Platformu';
  
  // API Constants
  static const String baseUrl = 'https://api.ghostchat.com.tr';
  static const Duration connectTimeout = Duration(seconds: 30);
  static const Duration receiveTimeout = Duration(seconds: 30);
  
  // Firebase Collections
  static const String usersCollection = 'users';
  static const String postsCollection = 'posts';
  static const String chatsCollection = 'chats';
  static const String messagesCollection = 'messages';
  static const String storiesCollection = 'stories';
  static const String notificationsCollection = 'notifications';
  
  // Storage Paths
  static const String profileImagesPath = 'profile_images';
  static const String postImagesPath = 'post_images';
  static const String storyImagesPath = 'story_images';
  static const String chatImagesPath = 'chat_images';
  
  // Pagination
  static const int postsPerPage = 20;
  static const int messagesPerPage = 50;
  static const int usersPerPage = 30;
  
  // Animation Durations
  static const Duration shortAnimation = Duration(milliseconds: 200);
  static const Duration mediumAnimation = Duration(milliseconds: 350);
  static const Duration longAnimation = Duration(milliseconds: 500);
  
  // Story Constants
  static const Duration storyDuration = Duration(seconds: 10);
  static const int maxStoryImages = 1;
  
  // Chat Constants
  static const int maxMessageLength = 1000;
  static const int maxChatImageSize = 5; // MB
  
  // Post Constants
  static const int maxPostLength = 280;
  static const int maxPostImages = 4;
  
  // Profile Constants
  static const int maxUsernameLength = 20;
  static const int maxBioLength = 150;
  
  // Validation Patterns
  static const String emailPattern = r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$';
  static const String usernamePattern = r'^[a-zA-Z0-9_]{3,20}$';
  static const String phonePattern = r'^(\+90|0)?[0-9]{10}$';
  
  // Error Messages
  static const String networkErrorMessage = 'İnternet bağlantınızı kontrol edin';
  static const String unknownErrorMessage = 'Beklenmeyen bir hata oluştu';
  static const String authErrorMessage = 'Giriş bilgilerinizi kontrol edin';
}