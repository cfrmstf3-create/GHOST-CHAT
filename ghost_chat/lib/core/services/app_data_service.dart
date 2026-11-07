import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../security/auth_token_manager.dart';
import '../security/e2ee_service.dart';
import '../security/input_sanitizer.dart';
import 'desktop_notification_service.dart';
import 'firestore_service.dart';
import 'firestore_rest.dart';
import 'call_signaling_service.dart';
import 'market_service.dart';
import '../constants/app_colors.dart';

class GhostUserModel {
  final String uid;
  final String username;
  final String fullName;
  final String email;
  final String? profileImageUrl;
  final String bio;
  final bool isOnline;
  final int followersCount;
  final int followingCount;
  final int postsCount;
  final bool isVerified;
  final String badge;
  final String bannerFlag;
  final bool isBanned;
  final String banReason;

  const GhostUserModel({
    required this.uid,
    required this.username,
    required this.fullName,
    required this.email,
    this.profileImageUrl,
    this.bio = '',
    this.isOnline = true,
    this.followersCount = 0,
    this.followingCount = 0,
    this.postsCount = 0,
    this.isVerified = false,
    this.badge = '',
    this.bannerFlag = '',
    this.isBanned = false,
    this.banReason = '',
  });

  GhostUserModel copyWith({
    String? username,
    String? fullName,
    String? email,
    String? bio,
    String? profileImageUrl,
    bool? isOnline,
    int? followersCount,
    int? followingCount,
    int? postsCount,
    bool? isVerified,
    String? badge,
    String? bannerFlag,
    bool? isBanned,
    String? banReason,
  }) {
    return GhostUserModel(
      uid: uid,
      username: username ?? this.username,
      fullName: fullName ?? this.fullName,
      email: email ?? this.email,
      profileImageUrl: profileImageUrl ?? this.profileImageUrl,
      bio: bio ?? this.bio,
      isOnline: isOnline ?? this.isOnline,
      followersCount: followersCount ?? this.followersCount,
      followingCount: followingCount ?? this.followingCount,
      postsCount: postsCount ?? this.postsCount,
      isVerified: isVerified ?? this.isVerified,
      badge: badge ?? this.badge,
      bannerFlag: bannerFlag ?? this.bannerFlag,
      isBanned: isBanned ?? this.isBanned,
      banReason: banReason ?? this.banReason,
    );
  }

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'username': username,
        'fullName': fullName,
        'email': email,
        'profileImageUrl': profileImageUrl,
        'bio': bio,
        'isOnline': isOnline,
        'followersCount': followersCount,
        'followingCount': followingCount,
        'postsCount': postsCount,
        'isVerified': isVerified,
        'badge': badge,
        'bannerFlag': bannerFlag,
        'isBanned': isBanned,
        'banReason': banReason,
      };

  factory GhostUserModel.fromJson(Map<String, dynamic> json) => GhostUserModel(
        uid: json['uid'] ?? '',
        username: json['username'] ?? 'hayalet',
        fullName: json['fullName'] ?? 'Hayalet',
        email: json['email'] ?? '',
        profileImageUrl: json['profileImageUrl'],
        bio: json['bio'] ?? '',
        isOnline: json['isOnline'] ?? true,
        followersCount: json['followersCount'] ?? 0,
        followingCount: json['followingCount'] ?? 0,
        postsCount: json['postsCount'] ?? 0,
        isVerified: json['isVerified'] ?? false,
        badge: json['badge'] ?? '',
        bannerFlag: json['bannerFlag'] ?? '',
        isBanned: json['isBanned'] ?? false,
        banReason: json['banReason'] ?? '',
      );
}

class GhostPostModel {
  final String id;
  final String authorUid;
  final String authorUsername;
  final String authorName;
  final String? authorAvatar;
  final String content;
  final String? tag;
  final String? imageUrl;
  final String? videoUrl;
  final DateTime createdAt;
  final int likesCount;
  final int commentsCount;
  final bool isLiked;
  final List<String> comments;

  GhostPostModel({
    required this.id,
    required this.authorUid,
    required this.authorUsername,
    required this.authorName,
    this.authorAvatar,
    required this.content,
    this.tag,
    this.imageUrl,
    this.videoUrl,
    required this.createdAt,
    this.likesCount = 0,
    this.commentsCount = 0,
    this.isLiked = false,
    this.comments = const [],
  });

  GhostPostModel copyWith({
    int? likesCount,
    int? commentsCount,
    bool? isLiked,
    List<String>? comments,
    String? imageUrl,
    String? videoUrl,
  }) {
    return GhostPostModel(
      id: id,
      authorUid: authorUid,
      authorUsername: authorUsername,
      authorName: authorName,
      authorAvatar: authorAvatar,
      content: content,
      tag: tag,
      imageUrl: imageUrl ?? this.imageUrl,
      videoUrl: videoUrl ?? this.videoUrl,
      createdAt: createdAt,
      likesCount: likesCount ?? this.likesCount,
      commentsCount: commentsCount ?? this.commentsCount,
      isLiked: isLiked ?? this.isLiked,
      comments: comments ?? this.comments,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'authorUid': authorUid,
        'authorUsername': authorUsername,
        'authorName': authorName,
        'authorAvatar': authorAvatar,
        'content': content,
        'tag': tag,
        if (imageUrl != null) 'imageUrl': imageUrl,
        if (videoUrl != null) 'videoUrl': videoUrl,
        'createdAt': createdAt.toIso8601String(),
        'likesCount': likesCount,
        'commentsCount': commentsCount,
        'isLiked': isLiked,
        'comments': comments,
      };

  factory GhostPostModel.fromJson(Map<String, dynamic> json) => GhostPostModel(
        id: json['id'] ?? '',
        authorUid: json['authorUid'] ?? '',
        authorUsername: json['authorUsername'] ?? '',
        authorName: json['authorName'] ?? '',
        authorAvatar: json['authorAvatar'],
        content: json['content'] ?? '',
        tag: json['tag'],
        imageUrl: json['imageUrl'],
        videoUrl: json['videoUrl'],
        createdAt: json['createdAt'] != null
            ? DateTime.tryParse(json['createdAt']) ?? DateTime.now()
            : DateTime.now(),
        likesCount: json['likesCount'] ?? 0,
        commentsCount: json['commentsCount'] ?? 0,
        isLiked: json['isLiked'] ?? false,
        comments: List<String>.from(json['comments'] ?? []),
      );
}

class GhostChatMessage {
  final String id;
  final String senderUid;
  final String receiverUid;
  final String text;
  final String? imageUrl;
  final DateTime timestamp;
  final bool isRead;

  const GhostChatMessage({
    required this.id,
    required this.senderUid,
    required this.receiverUid,
    required this.text,
    this.imageUrl,
    required this.timestamp,
    this.isRead = true,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'senderUid': senderUid,
        'receiverUid': receiverUid,
        'text': text,
        if (imageUrl != null) 'imageUrl': imageUrl,
        'timestamp': timestamp.toIso8601String(),
        'isRead': isRead,
      };

  factory GhostChatMessage.fromJson(Map<String, dynamic> json) =>
      GhostChatMessage(
        id: json['id'] ?? '',
        senderUid: json['senderUid'] ?? '',
        receiverUid: json['receiverUid'] ?? '',
        text: json['text'] ?? '',
        imageUrl: json['imageUrl'],
        timestamp: json['timestamp'] != null
            ? DateTime.tryParse(json['timestamp']) ?? DateTime.now()
            : DateTime.now(),
        isRead: json['isRead'] ?? true,
      );
}

class GhostNotificationItem {
  final String id;
  final String title;
  final String body;
  final String type;
  final DateTime timestamp;
  final bool isRead;
  final String? relatedUserUid;
  final String? relatedEntityId;

  const GhostNotificationItem({
    required this.id,
    required this.title,
    required this.body,
    required this.type,
    required this.timestamp,
    this.isRead = false,
    this.relatedUserUid,
    this.relatedEntityId,
  });

  GhostNotificationItem copyWith({bool? isRead}) {
    return GhostNotificationItem(
      id: id,
      title: title,
      body: body,
      type: type,
      timestamp: timestamp,
      isRead: isRead ?? this.isRead,
      relatedUserUid: relatedUserUid,
      relatedEntityId: relatedEntityId,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'body': body,
        'type': type,
        'timestamp': timestamp.toIso8601String(),
        'isRead': isRead,
        if (relatedUserUid != null) 'relatedUserUid': relatedUserUid,
        if (relatedEntityId != null) 'relatedEntityId': relatedEntityId,
      };

  factory GhostNotificationItem.fromJson(Map<String, dynamic> json) =>
      GhostNotificationItem(
        id: json['id'] ?? '',
        title: json['title'] ?? '',
        body: json['body'] ?? '',
        type: json['type'] ?? 'system',
        timestamp: json['timestamp'] != null
            ? DateTime.tryParse(json['timestamp']) ?? DateTime.now()
            : DateTime.now(),
        isRead: json['isRead'] ?? false,
        relatedUserUid: json['relatedUserUid'] as String?,
        relatedEntityId: json['relatedEntityId'] as String?,
      );
}

// ─── Sunucu / Kanal Modelleri ────────────────────────────────────────────────

class GhostServer {
  final String id;
  final String name;
  final String iconEmoji;
  final String ownerId;
  final String description;
  final DateTime createdAt;
  final String code; // Toplantı / Katılım Kodu (örn: 1C7-C05D-DA0)
  final String
      category; // 'Destek', 'Oyun', 'Topluluk', 'Yazılım', 'Yayıncı', 'Sohbet'
  final int memberCount;
  final int onlineCount;
  final String? imageUrl;
  final String? bannerUrl; // Discord tarzı sunucu kapağı / banner fotoğrafı
  final bool isVerified;
  final List<String> tags;

  const GhostServer({
    required this.id,
    required this.name,
    required this.iconEmoji,
    required this.ownerId,
    required this.description,
    required this.createdAt,
    this.code = '',
    this.category = 'Topluluk',
    this.memberCount = 1,
    this.onlineCount = 1,
    this.imageUrl,
    this.bannerUrl,
    this.isVerified = false,
    this.tags = const [],
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'iconEmoji': iconEmoji,
        'ownerId': ownerId,
        'description': description,
        'createdAt': createdAt.toIso8601String(),
        'code': code,
        'category': category,
        'memberCount': memberCount,
        'onlineCount': onlineCount,
        'imageUrl': imageUrl,
        'bannerUrl': bannerUrl,
        'isVerified': isVerified,
        'tags': tags,
      };

  factory GhostServer.fromJson(Map<String, dynamic> json) => GhostServer(
        id: json['id'] ?? '',
        name: json['name'] ?? 'Sunucu',
        iconEmoji: json['iconEmoji'] ?? '👾',
        ownerId: json['ownerId'] ?? '',
        description: json['description'] ?? '',
        createdAt: json['createdAt'] != null
            ? DateTime.tryParse(json['createdAt']) ?? DateTime.now()
            : DateTime.now(),
        code: json['code'] ?? '',
        category: json['category'] ?? 'Topluluk',
        memberCount: json['memberCount'] is int
            ? json['memberCount']
            : (int.tryParse(json['memberCount']?.toString() ?? '') ?? 1),
        onlineCount: json['onlineCount'] is int
            ? json['onlineCount']
            : (int.tryParse(json['onlineCount']?.toString() ?? '') ?? 1),
        imageUrl: json['imageUrl'] as String?,
        bannerUrl: json['bannerUrl'] as String?,
        isVerified: json['isVerified'] == true,
        tags: (json['tags'] as List?)?.map((e) => e.toString()).toList() ??
            const [],
      );
}

class GhostChannel {
  final String id;
  final String serverId;
  final String name;
  final String type; // 'text' | 'voice'
  final int position;

  const GhostChannel({
    required this.id,
    required this.serverId,
    required this.name,
    required this.type,
    required this.position,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'serverId': serverId,
        'name': name,
        'type': type,
        'position': position,
      };

  factory GhostChannel.fromJson(Map<String, dynamic> json) => GhostChannel(
        id: json['id'] ?? '',
        serverId: json['serverId'] ?? '',
        name: json['name'] ?? 'kanal',
        type: json['type'] ?? 'text',
        position: json['position'] ?? 0,
      );
}

class GhostRole {
  final String id;
  final String serverId;
  final String name;
  final String colorHex;
  final bool canManageChannels;
  final bool canManageMembers;
  final bool canManageRoles;

  const GhostRole({
    required this.id,
    required this.serverId,
    required this.name,
    required this.colorHex,
    required this.canManageChannels,
    required this.canManageMembers,
    required this.canManageRoles,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'serverId': serverId,
        'name': name,
        'colorHex': colorHex,
        'canManageChannels': canManageChannels,
        'canManageMembers': canManageMembers,
        'canManageRoles': canManageRoles,
      };

  factory GhostRole.fromJson(Map<String, dynamic> json) => GhostRole(
        id: json['id'] ?? '',
        serverId: json['serverId'] ?? '',
        name: json['name'] ?? 'Üye',
        colorHex: json['colorHex'] ?? '#8A2BE2',
        canManageChannels: json['canManageChannels'] ?? false,
        canManageMembers: json['canManageMembers'] ?? false,
        canManageRoles: json['canManageRoles'] ?? false,
      );
}

class GhostMember {
  final String userId;
  final String serverId;
  final String nickname;
  final List<String> roleIds;
  final DateTime joinedAt;

  const GhostMember({
    required this.userId,
    required this.serverId,
    required this.nickname,
    required this.roleIds,
    required this.joinedAt,
  });

  GhostMember copyWith({String? nickname, List<String>? roleIds}) {
    return GhostMember(
      userId: userId,
      serverId: serverId,
      nickname: nickname ?? this.nickname,
      roleIds: roleIds ?? this.roleIds,
      joinedAt: joinedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'userId': userId,
        'serverId': serverId,
        'nickname': nickname,
        'roleIds': roleIds,
        'joinedAt': joinedAt.toIso8601String(),
      };

  factory GhostMember.fromJson(Map<String, dynamic> json) => GhostMember(
        userId: json['userId'] ?? '',
        serverId: json['serverId'] ?? '',
        nickname: json['nickname'] ?? '',
        roleIds: List<String>.from(json['roleIds'] ?? []),
        joinedAt: json['joinedAt'] != null
            ? DateTime.tryParse(json['joinedAt']) ?? DateTime.now()
            : DateTime.now(),
      );
}

class GhostChannelMessage {
  final String id;
  final String channelId;
  final String senderUid;
  final String senderUsername;
  final String text;
  final DateTime timestamp;

  const GhostChannelMessage({
    required this.id,
    required this.channelId,
    required this.senderUid,
    required this.senderUsername,
    required this.text,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'channelId': channelId,
        'senderUid': senderUid,
        'senderUsername': senderUsername,
        'text': text,
        'timestamp': timestamp.toIso8601String(),
      };

  factory GhostChannelMessage.fromJson(Map<String, dynamic> json) =>
      GhostChannelMessage(
        id: json['id'] ?? '',
        channelId: json['channelId'] ?? '',
        senderUid: json['senderUid'] ?? '',
        senderUsername: json['senderUsername'] ?? '',
        text: json['text'] ?? '',
        timestamp: json['timestamp'] != null
            ? DateTime.tryParse(json['timestamp']) ?? DateTime.now()
            : DateTime.now(),
      );
}

/// Gerçek verilerle çalışan merkezi servis
class AppDataService extends ChangeNotifier {
  static final AppDataService _instance = AppDataService._internal();
  factory AppDataService() => _instance;
  static AppDataService get instance => _instance;

  final Completer<void> _readyCompleter = Completer<void>();
  Future<void> get ready => _readyCompleter.future;

  AppDataService._internal() {
    _loadFromStorage();
  }

  GhostUserModel? _currentUser;
  GhostUserModel get currentUser =>
      _currentUser ??
      const GhostUserModel(
        uid: '',
        username: '',
        fullName: '',
        email: '',
        bio: '',
        isOnline: false,
      );

  bool get isAuthenticated =>
      _currentUser != null && _currentUser!.uid.isNotEmpty;

  final List<GhostUserModel> _allUsers = [];
  List<GhostUserModel> get allUsers => List.unmodifiable(_allUsers);

  final List<GhostPostModel> _posts = [];
  List<GhostPostModel> get posts => List.unmodifiable(_posts);

  final Map<String, List<GhostChatMessage>> _chatMessages = {};
  Map<String, List<GhostChatMessage>> get chatMessages =>
      Map.unmodifiable(_chatMessages);

  int get totalUnreadDirectMessagesCount {
    int count = 0;
    _chatMessages.forEach((_, list) {
      count +=
          list.where((m) => m.senderUid != currentUser.uid && !m.isRead).length;
    });
    return count;
  }

  final List<GhostNotificationItem> _notifications = [];
  List<GhostNotificationItem> get notifications =>
      List.unmodifiable(_notifications);

  // Kayıtlı hesaplar (Hesap değiştir özelliği için)
  final List<GhostUserModel> _savedAccounts = [];
  List<GhostUserModel> get savedAccounts => List.unmodifiable(_savedAccounts);

  // Kayıtlı / bilinen kullanıcılar (arama için)
  final List<GhostUserModel> _registeredUsers = [];
  List<GhostUserModel> get registeredUsers =>
      List.unmodifiable(_registeredUsers);

  // ── Sunucu verileri ────────────────────────────────────────────
  final List<GhostServer> _servers = [];
  final List<GhostChannel> _channels = [];
  final List<GhostMember> _members = [];
  final List<GhostRole> _roles = [];
  final Map<String, List<GhostChannelMessage>> _channelMessages = {};

  List<GhostServer> getServers() => List.unmodifiable(_servers);

  List<GhostChannel> getChannels(String serverId) =>
      _channels.where((c) => c.serverId == serverId).toList()
        ..sort((a, b) => a.position.compareTo(b.position));

  List<GhostMember> getMembers(String serverId) =>
      _members.where((m) => m.serverId == serverId).toList();

  // Ayarlar
  String _selectedTheme = 'Neon Mor';
  bool _stealthMode = false;
  bool _desktopNotifications = true;
  bool _hasSeenIntro = false;
  bool _urlProtectionEnabled = true; // Kötü amaçlı bağlantı koruması
  bool _screenshotProtectionEnabled =
      false; // Ekran görüntüsü koruması (Android FLAG_SECURE)
  bool _watermarkingEnabled = false; // Görsel filigranı (LSB watermarking)
  bool _spamFilterEnabled = true; // Bot ve spam içerik filtresi

  String get selectedTheme => _selectedTheme;
  bool get stealthMode => _stealthMode;
  bool get desktopNotifications => _desktopNotifications;
  bool get hasSeenIntro => _hasSeenIntro;
  bool get urlProtectionEnabled => _urlProtectionEnabled;
  bool get screenshotProtectionEnabled => _screenshotProtectionEnabled;
  bool get watermarkingEnabled => _watermarkingEnabled;
  bool get spamFilterEnabled => _spamFilterEnabled;

  void setHasSeenIntro(bool val) {
    _hasSeenIntro = val;
    _saveToStorage();
    notifyListeners();
  }

  // Takipçiler / Arkadaşlar (GT - Karşılıklı Takip Sistemi)
  final Set<String> _followingUids = {};
  Set<String> get followingUids => Set.unmodifiable(_followingUids);
  bool isFollowing(String uid) => _followingUids.contains(uid);

  final Set<String> _followerUids = {};
  Set<String> get followerUids => Set.unmodifiable(_followerUids);
  bool isFollower(String uid) => _followerUids.contains(uid);

  /// Karşılıklı takipleşme (GT) durumu: İki taraf da birbirini takip ediyorsa true
  bool isMutualFollow(String uid) {
    if (uid.isEmpty) return false;
    if (_currentUser != null && uid == _currentUser!.uid) return true;
    return _followingUids.contains(uid) && _followerUids.contains(uid);
  }

  // Etiketler (Hashtag'ler)
  final List<String> _tags = [
    '#genel',
    '#sohbet',
    '#yazilim',
    '#cyberpunk',
    '#linux',
    '#windows',
    '#discord',
    '#oyun',
  ];
  List<String> get tags => List.unmodifiable(_tags);

  // --- STORAGE & PERSISTENCE ---
  Future<void> _loadFromStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      // Aktif kullanıcıyı yükle
      final userJson = prefs.getString('current_user');
      if (userJson != null) {
        _currentUser = GhostUserModel.fromJson(jsonDecode(userJson));
      }

      // Kayıtlı hesapları yükle
      final accountsJson = prefs.getStringList('saved_accounts') ?? [];
      _savedAccounts.clear();
      for (final a in accountsJson) {
        _savedAccounts.add(GhostUserModel.fromJson(jsonDecode(a)));
      }

      // Gönderileri yükle
      final postsJson = prefs.getStringList('user_posts') ?? [];
      _posts.clear();
      for (final p in postsJson) {
        _posts.add(GhostPostModel.fromJson(jsonDecode(p)));
      }

      // Bildirimleri yükle
      final notifsJson = prefs.getStringList('user_notifications') ?? [];
      _notifications.clear();
      for (final n in notifsJson) {
        _notifications.add(GhostNotificationItem.fromJson(jsonDecode(n)));
      }

      // Sohbet mesajlarını yükle
      final chatsRaw = prefs.getString('user_chats');
      if (chatsRaw != null) {
        final Map<String, dynamic> decoded = jsonDecode(chatsRaw);
        _chatMessages.clear();
        decoded.forEach((key, val) {
          _chatMessages[key] = (val as List)
              .map((item) => GhostChatMessage.fromJson(item))
              .toList();
        });
      }

      // DM kişi listesini yükle
      final contactsJson = prefs.getStringList('user_contacts') ?? [];
      _allUsers.clear();
      for (final c in contactsJson) {
        _allUsers.add(GhostUserModel.fromJson(jsonDecode(c)));
      }

      // Kayıtlı kullanıcıları yükle (arama için)
      final registeredJson = prefs.getStringList('registered_users') ?? [];
      _registeredUsers.clear();
      for (final r in registeredJson) {
        _registeredUsers.add(GhostUserModel.fromJson(jsonDecode(r)));
      }

      // Sunucuları yükle (sahte olanları temizle)
      final serversJson = prefs.getStringList('user_servers') ?? [];
      _servers.clear();
      for (final s in serversJson) {
        final srv = GhostServer.fromJson(jsonDecode(s));
        if (!srv.id.startsWith('srv_topluyo_')) {
          _servers.add(srv);
        }
      }
      _channels.removeWhere((c) => c.serverId.startsWith('srv_topluyo_'));
      _members.removeWhere((m) => m.serverId.startsWith('srv_topluyo_'));

      // Kanalları yükle
      final channelsJson = prefs.getStringList('user_channels') ?? [];
      _channels.clear();
      for (final c in channelsJson) {
        _channels.add(GhostChannel.fromJson(jsonDecode(c)));
      }

      // Üyeleri yükle
      final membersJson = prefs.getStringList('user_members') ?? [];
      _members.clear();
      for (final m in membersJson) {
        _members.add(GhostMember.fromJson(jsonDecode(m)));
      }

      // Rolleri yükle
      final rolesJson = prefs.getStringList('user_roles') ?? [];
      _roles.clear();
      for (final r in rolesJson) {
        _roles.add(GhostRole.fromJson(jsonDecode(r)));
      }

      // Kanal mesajlarını yükle
      final channelMsgsRaw = prefs.getString('user_channel_messages');
      if (channelMsgsRaw != null) {
        final Map<String, dynamic> decoded = jsonDecode(channelMsgsRaw);
        _channelMessages.clear();
        decoded.forEach((key, val) {
          _channelMessages[key] = (val as List)
              .map((item) => GhostChannelMessage.fromJson(item))
              .toList();
        });
      }

      // Takip edilenler ve Takipçiler
      final followList = prefs.getStringList('following_uids') ?? [];
      _followingUids.clear();
      _followingUids.addAll(followList);

      final followerList = prefs.getStringList('follower_uids') ?? [];
      _followerUids.clear();
      _followerUids.addAll(followerList);

      // Özel etiketler
      final customTags = prefs.getStringList('custom_tags') ?? [];
      for (final t in customTags) {
        if (!_tags.contains(t)) _tags.add(t);
      }

      // Masaüstü bildirim ayarı
      _desktopNotifications = prefs.getBool('desktop_notifications') ?? true;

      // URL koruma ayarı
      _urlProtectionEnabled = prefs.getBool('url_protection_enabled') ?? true;

      // Media protection ayarları
      _screenshotProtectionEnabled =
          prefs.getBool('screenshot_protection_enabled') ?? false;
      _watermarkingEnabled = prefs.getBool('watermarking_enabled') ?? false;

      // Spam filtresi ayarı
      _spamFilterEnabled = prefs.getBool('spam_filter_enabled') ?? true;

      // Tema ve Tanıtım Durumu
      _selectedTheme = prefs.getString('selected_theme') ?? 'Neon Mor';
      AppColors.setTheme(_selectedTheme);
      _hasSeenIntro = prefs.getBool('has_seen_intro') ?? false;

      notifyListeners();
      if (isAuthenticated) _onUserActive();
    } catch (e) {
      debugPrint('Storage yükleme hatası: $e');
    } finally {
      if (!_readyCompleter.isCompleted) _readyCompleter.complete();
    }
  }

  Future<void> _saveToStorage() async {
    // Debounce: yoğun işlem döngülerinde her çağrıda disk yazımını önler
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 500), _doSaveToStorage);
  }

  Timer? _saveTimer;

  Future<void> _doSaveToStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_currentUser != null) {
        await prefs.setString(
            'current_user', jsonEncode(_currentUser!.toJson()));
      } else {
        await prefs.remove('current_user');
      }

      await prefs.setStringList(
        'saved_accounts',
        _savedAccounts.map((a) => jsonEncode(a.toJson())).toList(),
      );

      await prefs.setStringList(
        'user_posts',
        _posts.map((p) => jsonEncode(p.toJson())).toList(),
      );

      await prefs.setStringList(
        'user_notifications',
        _notifications.map((n) => jsonEncode(n.toJson())).toList(),
      );

      final Map<String, dynamic> chatsMap = {};
      _chatMessages.forEach((key, val) {
        chatsMap[key] = val.map((msg) => msg.toJson()).toList();
      });
      await prefs.setString('user_chats', jsonEncode(chatsMap));

      await prefs.setStringList(
        'user_contacts',
        _allUsers.map((u) => jsonEncode(u.toJson())).toList(),
      );

      await prefs.setStringList(
        'registered_users',
        _registeredUsers.map((u) => jsonEncode(u.toJson())).toList(),
      );

      // Sunucu verilerini kaydet
      await prefs.setStringList(
        'user_servers',
        _servers.map((s) => jsonEncode(s.toJson())).toList(),
      );

      await prefs.setStringList(
        'user_channels',
        _channels.map((c) => jsonEncode(c.toJson())).toList(),
      );

      await prefs.setStringList(
        'user_members',
        _members.map((m) => jsonEncode(m.toJson())).toList(),
      );

      await prefs.setStringList(
        'user_roles',
        _roles.map((r) => jsonEncode(r.toJson())).toList(),
      );

      final Map<String, dynamic> channelMsgsMap = {};
      _channelMessages.forEach((key, val) {
        channelMsgsMap[key] = val.map((msg) => msg.toJson()).toList();
      });
      await prefs.setString(
          'user_channel_messages', jsonEncode(channelMsgsMap));

      // Takip edilenler, takipçiler ve etiketleri kaydet
      await prefs.setStringList('following_uids', _followingUids.toList());
      await prefs.setStringList('follower_uids', _followerUids.toList());
      await prefs.setStringList('custom_tags', _tags);
      await prefs.setBool('desktop_notifications', _desktopNotifications);
      await prefs.setBool('url_protection_enabled', _urlProtectionEnabled);
      await prefs.setBool(
          'screenshot_protection_enabled', _screenshotProtectionEnabled);
      await prefs.setBool('watermarking_enabled', _watermarkingEnabled);
      await prefs.setBool('spam_filter_enabled', _spamFilterEnabled);
      await prefs.setString('selected_theme', _selectedTheme);
      await prefs.setBool('has_seen_intro', _hasSeenIntro);
    } catch (e) {
      debugPrint('Storage kaydetme hatası: $e');
    }
  }

  // --- HESAP VE PROFİL İŞLEMLERİ ---
  void setCurrentUser(GhostUserModel user) {
    _currentUser = user;
    // Kayıtlı hesaplara ekle veya güncelle
    final index = _savedAccounts.indexWhere((a) => a.uid == user.uid);
    if (index >= 0) {
      _savedAccounts[index] = user;
    } else {
      _savedAccounts.add(user);
    }
    // Arama indeksine de ekle
    registerUser(user);
    _saveToStorage();
    notifyListeners();
    _onUserActive();

    // Kullanıcı envanterini yükle
    MarketService.instance.loadUserInventory(user.uid);
  }

  // ── BULUT SENKRONIZASYONU ───────────────────────────────────────
  static const Duration _syncInterval = Duration(seconds: 15);
  static const Duration _pendingGrace = Duration(minutes: 2);
  Timer? _syncTimer;
  bool _syncing = false;
  String _lastSyncSig = '';
  final Set<String> _cloudMsgIds = {};
  final Set<String> _cloudNotifIds = {};

  void _onUserActive() {
    final uid = _currentUser?.uid;
    if (uid == null || uid.isEmpty) return;
    FirestoreService.restUid = uid;
    FirestoreService.updateOnlineStatus(true);
    E2EEService.instance.init(uid);
    CallSignalingService.instance.init(uid, username: _currentUser?.username);
    _syncTimer?.cancel();
    _lastSyncSig = '';
    () async {
      await _migrateLocalOnlyData(uid);
      await syncNow();
    }();
    _syncTimer = Timer.periodic(_syncInterval, (_) => syncNow());
  }

  void _stopSync() {
    _syncTimer?.cancel();
    _syncTimer = null;
    FirestoreService.restUid = null;
  }

  static DateTime _dt(dynamic v) {
    if (v is DateTime) return v;
    if (v is String) return DateTime.tryParse(v) ?? DateTime.now();
    try {
      // cloud_firestore Timestamp (mobil SDK) — toDate() üzerinden
      return (v as dynamic).toDate() as DateTime;
    } catch (_) {
      return DateTime.now();
    }
  }

  static int _int(dynamic v) => v is int ? v : int.tryParse('$v') ?? 0;

  static GhostUserModel userFromMap(Map<String, dynamic> m) {
    final email = '${m['email'] ?? ''}';
    final username = (m['username'] as String?)?.isNotEmpty == true
        ? m['username'] as String
        : (email.contains('@') ? email.split('@')[0] : 'hayalet');
    final fullName = (m['fullName'] as String?)?.isNotEmpty == true
        ? m['fullName'] as String
        : ((m['displayName'] as String?)?.isNotEmpty == true
            ? m['displayName'] as String
            : username);
    return GhostUserModel(
      uid: '${m['uid'] ?? m['_docId'] ?? ''}',
      username: username,
      fullName: fullName,
      email: email,
      profileImageUrl: m['profileImageUrl'] as String?,
      bio: '${m['bio'] ?? ''}',
      isOnline: m['isOnline'] == true,
      followersCount: _int(m['followersCount']),
      followingCount: _int(m['followingCount']),
      postsCount: _int(m['postsCount']),
      badge: '${m['badge'] ?? ''}',
      bannerFlag: '${m['bannerFlag'] ?? ''}',
    );
  }

  /// Bulut öncesi dönemde yalnızca yerelde kalan verileri bir kerelik yükler.
  Future<void> _migrateLocalOnlyData(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = 'cloud_migrated_v1_$uid';
      if (prefs.getBool(key) == true) return;
      final me = currentUser;

      for (final p in _posts.where((p) => p.authorUid == uid).toList()) {
        await FirestoreService.createPost(
          id: p.id,
          contentText: p.content,
          tag: p.tag,
          authorName: me.fullName,
          authorUsername: me.username,
          authorAvatar: me.profileImageUrl,
        );
      }
      for (final entry in _chatMessages.entries) {
        for (final m in entry.value.where((m) => m.senderUid == uid)) {
          await FirestoreService.sendMessage(
            id: m.id,
            receiverUid: m.receiverUid,
            messageText: m.text,
            senderUid: uid,
            senderUsername: me.username,
          );
        }
      }
      for (final s in _servers.where((s) => s.ownerId == uid).toList()) {
        await FirestoreService.createServer(
          id: s.id,
          name: s.name,
          iconEmoji: s.iconEmoji,
          description: s.description,
          ownerId: uid,
        );
        for (final c in _channels.where((c) => c.serverId == s.id)) {
          await FirestoreService.createChannel(
            channelId: c.id,
            serverId: s.id,
            name: c.name,
            type: c.type,
            position: c.position,
          );
          for (final m in _channelMessages[c.id] ?? <GhostChannelMessage>[]) {
            await FirestoreService.sendChannelMessage(
              id: m.id,
              channelId: c.id,
              text: m.text,
              senderUid: m.senderUid,
              senderUsername: m.senderUsername,
            );
          }
        }
      }
      await prefs.setBool(key, true);
    } catch (e) {
      debugPrint('Yerel veri taşıma hatası: $e');
    }
  }

  /// Buluttan tüm verileri çeker ve yerel durumla birleştirir.
  Future<void> syncNow() async {
    if (_syncing || !isAuthenticated || FirestoreRest.isQuotaBlocked) return;
    _syncing = true;
    try {
      final me = _currentUser!.uid;
      final now = DateTime.now();
      final r = await Future.wait<dynamic>([
        FirestoreService.fetchFeedPosts(),
        FirestoreService.fetchLikedPostIds(me),
        FirestoreService.fetchUserMessages(me),
        FirestoreService.fetchNotifications(me),
        FirestoreService.fetchServers(),
      ]);
      if (!isAuthenticated || _currentUser!.uid != me) return;

      // ── Gönderiler ──
      final cloudPosts = (r[0] as List).cast<Map<String, dynamic>>();
      final liked = r[1] as Set<String>;
      final postIds = cloudPosts.map((p) => '${p['_docId']}').toList();
      final comments = postIds.isEmpty
          ? <Map<String, dynamic>>[]
          : await FirestoreService.fetchCommentsForPosts(postIds);
      comments
          .sort((a, b) => _dt(a['createdAt']).compareTo(_dt(b['createdAt'])));
      final commentsByPost = <String, List<String>>{};
      for (final c in comments) {
        commentsByPost
            .putIfAbsent('${c['postId']}', () => [])
            .add('${c['username'] ?? 'hayalet'}: ${c['text'] ?? ''}');
      }
      final newPosts = cloudPosts.map((p) {
        final id = '${p['_docId']}';
        final cs = commentsByPost[id] ?? const <String>[];
        return GhostPostModel(
          id: id,
          authorUid: '${p['authorUid'] ?? ''}',
          authorUsername: '${p['authorUsername'] ?? 'hayalet'}',
          authorName: '${p['authorName'] ?? 'Hayalet'}',
          authorAvatar: p['authorAvatar'] as String?,
          content: '${p['contentText'] ?? p['content'] ?? ''}',
          tag: p['tag'] as String?,
          imageUrl: p['mediaUrl'] as String? ?? p['imageUrl'] as String?,
          createdAt: _dt(p['createdAt']),
          likesCount: math.max(0, _int(p['likesCount'])),
          commentsCount: math.max(_int(p['commentsCount']), cs.length),
          isLiked: liked.contains(id),
          comments: cs,
        );
      }).toList();
      final cloudPostIds = postIds.toSet();
      final pendingPosts = _posts.where((p) =>
          !cloudPostIds.contains(p.id) &&
          now.difference(p.createdAt) < _pendingGrace);
      final mergedPosts = [...pendingPosts, ...newPosts]
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

      // ── Direkt mesajlar ──
      final cloudMsgs = (r[2] as List).cast<Map<String, dynamic>>();
      final newChats = <String, List<GhostChatMessage>>{};
      final newMsgIds = <String>{};
      for (final m in cloudMsgs) {
        final sender = '${m['senderUid'] ?? ''}';
        final receiver = '${m['receiverUid'] ?? ''}';
        final other = sender == me ? receiver : sender;
        if (other.isEmpty) continue;
        final id = '${m['_docId']}';
        final rawMsgText = '${m['messageText'] ?? m['text'] ?? ''}';
        final String msgText;
        if (E2EEService.isEncrypted(rawMsgText)) {
          msgText = await E2EEService.instance.decrypt(
            rawMsgText,
            senderUid: sender,
            receiverUid: receiver,
          );
        } else {
          msgText = rawMsgText;
        }
        final imgUrl = m['mediaUrl'] as String? ?? m['imageUrl'] as String?;
        final isRead = m['isRead'] == true;

        // Karşıdan gelen yepyeni okunmamış mesaj için masaüstü bildirimi tetikle
        if (sender != me && !isRead) {
          final isAlreadyKnown =
              _chatMessages[other]?.any((x) => x.id == id) ?? false;
          if (!isAlreadyKnown) {
            final senderName = '${m['senderUsername'] ?? 'Bir Hayalet'}';
            final notifBody = msgText.isNotEmpty
                ? msgText
                : (imgUrl != null
                    ? '📷 Bir fotoğraf gönderdi'
                    : 'Yeni bir mesajın var');
            DesktopNotificationService.showNotification(
              title: '💬 $senderName',
              body: notifBody,
            );
          }
        }

        newMsgIds.add(id);
        newChats.putIfAbsent(other, () => []).add(GhostChatMessage(
              id: id,
              senderUid: sender,
              receiverUid: receiver,
              text: msgText,
              imageUrl: imgUrl,
              timestamp: _dt(m['createdAt']),
              isRead: isRead,
            ));
      }
      _chatMessages.forEach((other, list) {
        for (final m in list) {
          if (!newMsgIds.contains(m.id) &&
              now.difference(m.timestamp) < _pendingGrace) {
            newChats.putIfAbsent(other, () => []).add(m);
          }
        }
      });
      for (final list in newChats.values) {
        list.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      }

      // Yeni kişileri profil bilgileriyle ekle ve Bulut Kişilerini / Takipleşenleri Çek
      final unknown = newChats.keys
          .where((uid) => !_allUsers.any((u) => u.uid == uid))
          .toList();
      final fetchedUsers = unknown.isEmpty
          ? <Map<String, dynamic>>[]
          : await FirestoreService.fetchUsersByIds(unknown);

      // Buluttaki kayıtlı rehberi ve takipçileri senkronize et (Farklı cihazda kaybolmayı önler)
      List<Map<String, dynamic>> cloudContacts = [];
      List<Map<String, dynamic>> cloudFollowing = [];
      List<Map<String, dynamic>> cloudFollowers = [];
      try {
        cloudContacts = await FirestoreService.fetchUserContacts(me);
        cloudFollowing = await FirestoreService.getFollowing(me);
        cloudFollowers = await FirestoreService.getFollowers(me);

        for (final f in cloudFollowing) {
          final fUid = '${f['uid'] ?? ''}';
          if (fUid.isNotEmpty) _followingUids.add(fUid);
        }
        for (final f in cloudFollowers) {
          final fUid = '${f['uid'] ?? ''}';
          if (fUid.isNotEmpty) _followerUids.add(fUid);
        }
      } catch (_) {}

      // Tüm kişileri tek çatı altında toplayıp _allUsers'a ekle
      final allIncomingUserMaps = [
        ...fetchedUsers,
        ...cloudContacts,
        ...cloudFollowing,
        ...cloudFollowers
      ];
      for (final uMap in allIncomingUserMaps) {
        final uUid = '${uMap['uid'] ?? ''}';
        if (uUid.isEmpty || uUid == me) continue;
        final u = GhostUserModel(
          uid: uUid,
          username: '${uMap['username'] ?? 'kullanici'}',
          fullName: '${uMap['fullName'] ?? uMap['username'] ?? 'Kullanıcı'}',
          email: '${uMap['email'] ?? ''}',
          profileImageUrl: uMap['profileImageUrl'] as String?,
          bio: '${uMap['bio'] ?? ''}',
          isOnline: uMap['isOnline'] == true,
          followersCount: _int(uMap['followersCount']),
          followingCount: _int(uMap['followingCount']),
        );
        final existingIdx = _allUsers.indexWhere((x) => x.uid == u.uid);
        if (existingIdx >= 0) {
          _allUsers[existingIdx] = u;
        } else {
          _allUsers.add(u);
        }
      }

      // Eğer hala _allUsers içinde bulunamayan mesaj partneri varsa güvenli placeholder ekle
      for (final uid in newChats.keys) {
        if (!_allUsers.any((x) => x.uid == uid)) {
          _allUsers.add(GhostUserModel(
            uid: uid,
            username: 'kullanici_${uid.length > 5 ? uid.substring(0, 5) : uid}',
            fullName: 'Kullanıcı ($uid)',
            email: '$uid@ghostchat.im',
          ));
        }
      }

      // Platformdaki diğer kullanıcıları da getir (Keşfet ve aramada görünmesi için)
      try {
        final recentPlatformUsers =
            await FirestoreService.fetchRecentUsers(limit: 50);
        for (final uMap in recentPlatformUsers) {
          final uUid = '${uMap['uid'] ?? ''}';
          if (uUid.isEmpty || uUid == me) continue;
          if (!_allUsers.any((x) => x.uid == uUid)) {
            _allUsers.add(GhostUserModel(
              uid: uUid,
              username: '${uMap['username'] ?? 'kullanici'}',
              fullName:
                  '${uMap['fullName'] ?? uMap['username'] ?? 'Kullanıcı'}',
              email: '${uMap['email'] ?? ''}',
              profileImageUrl: uMap['profileImageUrl'] as String?,
              bio: '${uMap['bio'] ?? ''}',
              isOnline: uMap['isOnline'] == true,
            ));
          }
        }
      } catch (_) {}

      // ── Bildirimler ──
      final cloudNotifs = (r[3] as List).cast<Map<String, dynamic>>();
      final newNotifIds = <String>{};
      final mergedNotifs = <GhostNotificationItem>[
        ..._notifications.where((n) => n.id.startsWith('notif_')),
        ...cloudNotifs.map((n) {
          final id = '${n['_docId']}';
          newNotifIds.add(id);
          return GhostNotificationItem(
            id: id,
            title: '${n['title'] ?? ''}',
            body: '${n['body'] ?? ''}',
            type: '${n['type'] ?? 'system'}',
            timestamp: _dt(n['createdAt']),
            isRead: n['isRead'] == true,
            relatedUserUid: n['relatedUserUid'] as String?,
            relatedEntityId: n['relatedEntityId'] as String?,
          );
        }),
      ]..sort((a, b) => b.timestamp.compareTo(a.timestamp));

      // ── Sunucular / kanallar / üyeler / kanal mesajları ──
      final cloudServers = (r[4] as List).cast<Map<String, dynamic>>();
      final serverIds = cloudServers.map((s) => '${s['_docId']}').toList();
      final channelsRaw = serverIds.isEmpty
          ? <Map<String, dynamic>>[]
          : await FirestoreService.fetchChannels(serverIds);
      final membersRaw = serverIds.isEmpty
          ? <Map<String, dynamic>>[]
          : await FirestoreService.fetchMembers(serverIds);
      final myServerIds = membersRaw
          .where((m) => m['userId'] == me)
          .map((m) => '${m['serverId']}')
          .toSet();
      final myTextChannelIds = channelsRaw
          .where((c) =>
              myServerIds.contains(c['serverId']) && c['type'] != 'voice')
          .map((c) => '${c['_docId']}')
          .toList();
      final chMsgsRaw = myTextChannelIds.isEmpty
          ? <Map<String, dynamic>>[]
          : await FirestoreService.fetchChannelMessages(myTextChannelIds);

      final newServers = cloudServers
          .map((s) => GhostServer(
                id: '${s['_docId']}',
                name: '${s['name'] ?? 'Sunucu'}',
                iconEmoji: '${s['iconEmoji'] ?? '👾'}',
                ownerId: '${s['ownerId'] ?? ''}',
                description: '${s['description'] ?? ''}',
                category: '${s['category'] ?? 'Topluluk'}',
                imageUrl: s['imageUrl'] as String?,
                bannerUrl: s['bannerUrl'] as String?,
                code: '${s['code'] ?? ''}',
                createdAt: _dt(s['createdAt']),
              ))
          .toList();
      final serverIdSet = serverIds.toSet();
      newServers.addAll(_servers.where((s) =>
          !serverIdSet.contains(s.id) &&
          now.difference(s.createdAt) < _pendingGrace));

      final newChannels = channelsRaw
          .map((c) => GhostChannel(
                id: '${c['_docId']}',
                serverId: '${c['serverId'] ?? ''}',
                name: '${c['name'] ?? 'kanal'}',
                type: '${c['type'] ?? 'text'}',
                position: _int(c['position']),
              ))
          .toList();
      final chIdSet = newChannels.map((c) => c.id).toSet();
      // Yeni oluşturulmuş ama henüz yüklenmemiş sunucuların kanallarını koru
      final pendingServerIds = newServers
          .where((s) => !serverIdSet.contains(s.id))
          .map((s) => s.id)
          .toSet();
      newChannels.addAll(_channels.where((c) =>
          !chIdSet.contains(c.id) && pendingServerIds.contains(c.serverId)));

      final newMembers = membersRaw
          .map((m) => GhostMember(
                userId: '${m['userId'] ?? ''}',
                serverId: '${m['serverId'] ?? ''}',
                nickname: '${m['nickname'] ?? ''}',
                roleIds: ((m['roleIds'] as List?) ?? const [])
                    .map((e) => '$e')
                    .toList(),
                joinedAt: _dt(m['joinedAt']),
              ))
          .toList();
      newMembers.addAll(_members.where((m) =>
          pendingServerIds.contains(m.serverId) ||
          (m.userId == me &&
              !newMembers
                  .any((x) => x.serverId == m.serverId && x.userId == me) &&
              now.difference(m.joinedAt) < _pendingGrace)));

      final newChMsgs = <String, List<GhostChannelMessage>>{};
      final chMsgIds = <String>{};
      for (final m in chMsgsRaw) {
        final id = '${m['_docId']}';
        chMsgIds.add(id);
        newChMsgs
            .putIfAbsent('${m['channelId']}', () => [])
            .add(GhostChannelMessage(
              id: id,
              channelId: '${m['channelId']}',
              senderUid: '${m['senderUid'] ?? ''}',
              senderUsername: '${m['senderUsername'] ?? 'hayalet'}',
              text: '${m['text'] ?? ''}',
              timestamp: _dt(m['createdAt']),
            ));
      }
      _channelMessages.forEach((chId, list) {
        for (final m in list) {
          if (!chMsgIds.contains(m.id) &&
              now.difference(m.timestamp) < _pendingGrace) {
            newChMsgs.putIfAbsent(chId, () => []).add(m);
          }
        }
      });
      for (final list in newChMsgs.values) {
        list.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      }

      // ── Değişiklik varsa uygula ──
      final sig = jsonEncode([
        mergedPosts.map((p) => p.toJson()).toList(),
        newChats.map((k, v) => MapEntry(k, v.map((m) => m.toJson()).toList())),
        fetchedUsers.map((u) => u['_docId']).toList(),
        mergedNotifs.map((n) => n.toJson()).toList(),
        newServers.map((s) => s.toJson()).toList(),
        newChannels.map((c) => c.toJson()).toList(),
        newMembers.map((m) => m.toJson()).toList(),
        newChMsgs.map((k, v) => MapEntry(k, v.map((m) => m.toJson()).toList())),
      ]);
      if (sig == _lastSyncSig) return;
      _lastSyncSig = sig;

      _posts
        ..clear()
        ..addAll(mergedPosts);
      _chatMessages
        ..clear()
        ..addAll(newChats);
      _cloudMsgIds
        ..clear()
        ..addAll(newMsgIds);
      for (final u in fetchedUsers) {
        final model = userFromMap(u);
        if (model.uid.isNotEmpty && !_allUsers.any((x) => x.uid == model.uid)) {
          _allUsers.add(model);
        }
      }
      _notifications
        ..clear()
        ..addAll(mergedNotifs);
      _cloudNotifIds
        ..clear()
        ..addAll(newNotifIds);
      _servers
        ..clear()
        ..addAll(newServers);
      _channels
        ..clear()
        ..addAll(newChannels);
      _members
        ..clear()
        ..addAll(newMembers);
      _channelMessages
        ..clear()
        ..addAll(newChMsgs);

      if (_currentUser != null) {
        _currentUser = _currentUser!.copyWith(
          postsCount: _posts.where((p) => p.authorUid == me).length,
        );
      }
      _saveToStorage();
      notifyListeners();
    } catch (e) {
      debugPrint('Bulut senkronizasyon hatası: $e');
    } finally {
      _syncing = false;
    }
  }

  void updateProfile({
    String? fullName,
    String? bio,
    String? username,
    String? profileImageUrl,
    String? badge,
    String? bannerFlag,
  }) {
    if (_currentUser == null) return;

    _currentUser = _currentUser!.copyWith(
      fullName: fullName,
      bio: bio,
      username: username,
      profileImageUrl: profileImageUrl,
      badge: badge,
      bannerFlag: bannerFlag,
    );

    // Kayıtlı hesap listesini güncelle
    final index = _savedAccounts.indexWhere((a) => a.uid == _currentUser!.uid);
    if (index >= 0) {
      _savedAccounts[index] = _currentUser!;
    }

    // Gönderilerdeki author bilgilerini de güncelle
    for (int i = 0; i < _posts.length; i++) {
      if (_posts[i].authorUid == _currentUser!.uid) {
        _posts[i] = _posts[i].copyWith();
      }
    }

    // Firestore'a da gönder
    try {
      FirestoreService.updateUserProfile(
        fullName: fullName,
        username: username,
        bio: bio,
        profileImageUrl: profileImageUrl,
        badge: badge,
      );
    } catch (_) {}

    _saveToStorage();
    notifyListeners();
  }

  // Hesap değiştir
  void switchAccount(GhostUserModel account) {
    _currentUser = account;
    _saveToStorage();
    notifyListeners();
    _onUserActive();
  }

  // Oturumu kapat
  void logout() {
    FirestoreService.updateOnlineStatus(false);
    _stopSync();
    _currentUser = null;
    E2EEService.instance.reset();
    AuthTokenManager.instance.clear();
    try {
      FirebaseAuth.instance.signOut();
    } catch (_) {}
    _saveToStorage();
    notifyListeners();
  }

  /// Tüm yerel depolanan verileri sıfırlar ve temizler.
  Future<void> clearAllData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.clear();
      _currentUser = null;
      _savedAccounts.clear();
      _posts.clear();
      _notifications.clear();
      _chatMessages.clear();
      _allUsers.clear();
      _registeredUsers.clear();
      _servers.clear();
      _channels.clear();
      _members.clear();
      _roles.clear();
      _channelMessages.clear();
      notifyListeners();
    } catch (e) {
      debugPrint('clearAllData error: $e');
    }
  }

  void updateTheme(String theme) {
    _selectedTheme = theme;
    AppColors.setTheme(theme);
    _saveToStorage();
    notifyListeners();
  }

  void toggleStealthMode(bool val) {
    _stealthMode = val;
    if (_currentUser != null) {
      _currentUser = _currentUser!.copyWith(isOnline: !val);
    }
    _saveToStorage();
    notifyListeners();
  }

  void toggleNotifications(bool val) {
    _desktopNotifications = val;
    notifyListeners();
  }

  void toggleUrlProtection(bool val) {
    _urlProtectionEnabled = val;
    _saveToStorage();
    notifyListeners();
  }

  void toggleScreenshotProtection(bool val) {
    _screenshotProtectionEnabled = val;
    _saveToStorage();
    notifyListeners();
  }

  void toggleWatermarking(bool val) {
    _watermarkingEnabled = val;
    _saveToStorage();
    notifyListeners();
  }

  void toggleSpamFilter(bool val) {
    _spamFilterEnabled = val;
    _saveToStorage();
    notifyListeners();
  }

  // --- INSTAGRAM TARZI ARKADAŞ / TAKİP SİSTEMİ (GT) ---
  void toggleFollow(String targetUid) {
    if (targetUid.isEmpty || targetUid == currentUser.uid) return;
    final isNowFollowing = !_followingUids.contains(targetUid);
    if (isNowFollowing) {
      _followingUids.add(targetUid);
      FirestoreService.followUser(targetUid, currentUid: currentUser.uid);
      FirestoreService.saveUserContact(targetUid, currentUid: currentUser.uid);
      _currentUser = _currentUser?.copyWith(
        followingCount: (_currentUser?.followingCount ?? 0) + 1,
      );
    } else {
      _followingUids.remove(targetUid);
      FirestoreService.unfollowUser(targetUid, currentUid: currentUser.uid);
      final currentFollowing = _currentUser?.followingCount ?? 1;
      _currentUser = _currentUser?.copyWith(
        followingCount: currentFollowing > 0 ? currentFollowing - 1 : 0,
      );
    }

    final idx = _allUsers.indexWhere((u) => u.uid == targetUid);
    if (idx >= 0) {
      final old = _allUsers[idx];
      final newCount = isNowFollowing
          ? old.followersCount + 1
          : (old.followersCount > 0 ? old.followersCount - 1 : 0);
      _allUsers[idx] = old.copyWith(followersCount: newCount);
    }
    final regIdx = _registeredUsers.indexWhere((u) => u.uid == targetUid);
    if (regIdx >= 0) {
      final old = _registeredUsers[regIdx];
      final newCount = isNowFollowing
          ? old.followersCount + 1
          : (old.followersCount > 0 ? old.followersCount - 1 : 0);
      _registeredUsers[regIdx] = old.copyWith(followersCount: newCount);
    }

    _saveToStorage();
    notifyListeners();
  }

  // --- ÖZEL ETİKET EKLEME SİSTEMİ ---
  void addCustomTag(String tag) {
    var clean = tag.trim();
    if (clean.isEmpty) return;
    if (!clean.startsWith('#')) clean = '#$clean';
    clean = clean.replaceAll(' ', '_');
    if (clean.length > 1 && !_tags.contains(clean)) {
      _tags.add(clean);
      _saveToStorage();
      notifyListeners();
    }
  }

  // --- GERÇEK GÖNDERİ PAYLAŞMA ---
  void addPost(String content,
      {String? tag, String? mediaUrl, String? videoUrl}) {
    if (currentUser.isBanned) {
      throw Exception('Hesabınız askıya alınmıştır. Gönderi paylaşamazsınız.');
    }
    if (content.trim().isEmpty && mediaUrl == null && videoUrl == null) return;

    final user = currentUser;
    final newPost = GhostPostModel(
      id: 'post_${DateTime.now().millisecondsSinceEpoch}',
      authorUid: user.uid,
      authorUsername: user.username,
      authorName: user.fullName,
      authorAvatar: user.profileImageUrl,
      content: content.trim(),
      tag: tag ?? '#ghost',
      imageUrl: mediaUrl,
      videoUrl: videoUrl,
      createdAt: DateTime.now(),
      likesCount: 0,
      commentsCount: 0,
      isLiked: false,
      comments: [],
    );

    _posts.insert(0, newPost);
    if (_currentUser != null) {
      _currentUser =
          _currentUser!.copyWith(postsCount: _currentUser!.postsCount + 1);
    }

    // Firestore'a kaydetmeyi dene
    try {
      FirestoreService.createPost(
        id: newPost.id,
        contentText: content.trim(),
        mediaUrl: mediaUrl,
        tag: newPost.tag,
        authorName: user.fullName,
        authorUsername: user.username,
        authorAvatar: user.profileImageUrl,
      );
    } catch (_) {}

    _saveToStorage();
    notifyListeners();
  }

  void deletePost(String postId) {
    _posts.removeWhere((p) => p.id == postId);
    if (_currentUser != null && _currentUser!.postsCount > 0) {
      _currentUser =
          _currentUser!.copyWith(postsCount: _currentUser!.postsCount - 1);
    }
    try {
      FirestoreService.deletePost(postId);
    } catch (_) {}
    _saveToStorage();
    notifyListeners();
  }

  void toggleLikePost(String postId) {
    final index = _posts.indexWhere((p) => p.id == postId);
    if (index != -1) {
      final post = _posts[index];
      final newLiked = !post.isLiked;
      final newLikes = newLiked
          ? post.likesCount + 1
          : (post.likesCount > 0 ? post.likesCount - 1 : 0);
      _posts[index] = post.copyWith(isLiked: newLiked, likesCount: newLikes);
      try {
        if (newLiked) {
          FirestoreService.likePost(postId);
          // Gönderi sahibine bildirim gönder (kendi gönderisi değilse)
          if (post.authorUid.isNotEmpty && post.authorUid != currentUser.uid) {
            FirestoreService.createNotification(
              userUid: post.authorUid,
              type: 'like',
              title: 'Yeni Beğeni ❤️',
              body:
                  '${currentUser.fullName.isNotEmpty ? currentUser.fullName : currentUser.username} gönderini beğendi.',
              relatedUserUid: currentUser.uid,
              relatedEntityId: postId,
            );
          }
        } else {
          FirestoreService.unlikePost(postId);
        }
      } catch (_) {}
      _saveToStorage();
      notifyListeners();
    }
  }

  void addCommentToPost(String postId, String commentText) {
    if (commentText.trim().isEmpty) return;
    final index = _posts.indexWhere((p) => p.id == postId);
    if (index != -1) {
      final post = _posts[index];
      final updatedComments = List<String>.from(post.comments)
        ..add('${currentUser.username}: ${commentText.trim()}');
      _posts[index] = post.copyWith(
        comments: updatedComments,
        commentsCount: post.commentsCount + 1,
      );
      try {
        FirestoreService.addComment(
          postId: postId,
          text: commentText.trim(),
          username: currentUser.username,
        );
        // Gönderi sahibine yorum bildirimi gönder
        if (post.authorUid.isNotEmpty && post.authorUid != currentUser.uid) {
          FirestoreService.createNotification(
            userUid: post.authorUid,
            type: 'comment',
            title: 'Yeni Yorum 💬',
            body:
                '${currentUser.fullName.isNotEmpty ? currentUser.fullName : currentUser.username}: "$commentText"',
            relatedUserUid: currentUser.uid,
            relatedEntityId: postId,
          );
        }
      } catch (_) {}
      _saveToStorage();
      notifyListeners();
    }
  }

  // --- GERÇEK SOHBET VE MESAJLAŞMA ---
  List<GhostChatMessage> getMessagesForUser(String otherUid) {
    return _chatMessages[otherUid] ?? [];
  }

  void injectDirectMessage({
    required String conversationWithUid,
    required GhostChatMessage message,
  }) {
    if (!_chatMessages.containsKey(conversationWithUid)) {
      _chatMessages[conversationWithUid] = [];
    }
    _chatMessages[conversationWithUid]!.add(message);
    _saveToStorage();
    notifyListeners();
  }

  void sendDirectMessage(String receiverUid, String text, {String? imageUrl}) {
    if (currentUser.isBanned) {
      throw Exception(
          'Hesabınız askıya alınmıştır. Sebep: ${currentUser.banReason}');
    }

    final sanitized = InputSanitizer.sanitizeMessage(text);
    if (sanitized.isEmpty && (imageUrl == null || imageUrl.isEmpty)) return;

    final msg = GhostChatMessage(
      id: 'msg_${DateTime.now().millisecondsSinceEpoch}',
      senderUid: currentUser.uid,
      receiverUid: receiverUid,
      text: sanitized,
      imageUrl: imageUrl,
      timestamp: DateTime.now(),
    );

    if (!_chatMessages.containsKey(receiverUid)) {
      _chatMessages[receiverUid] = [];
    }
    _chatMessages[receiverUid]!.add(msg);

    // Firestore'a E2EE ile şifrelenmiş olarak gönder
    () async {
      String wireText = sanitized;
      if (sanitized.isNotEmpty && E2EEService.instance.isReady) {
        wireText =
            await E2EEService.instance.encryptFor(receiverUid, sanitized);
      }
      try {
        FirestoreService.sendMessage(
          id: msg.id,
          receiverUid: receiverUid,
          messageText: wireText,
          mediaUrl: imageUrl,
          senderUid: currentUser.uid,
          senderUsername: currentUser.username,
        );
      } catch (_) {}
    }();

    _saveToStorage();
    notifyListeners();
  }

  void updateProfilePhoto(String photoUrl) {
    if (_currentUser != null) {
      _currentUser = _currentUser!.copyWith(profileImageUrl: photoUrl);
      FirestoreService.updateUserProfile(profileImageUrl: photoUrl);
      _saveToStorage();
      notifyListeners();
    }
  }

  // --- KULLANICI EKLEME / BAŞLATMA ---
  void addContact(GhostUserModel user) {
    if (!_allUsers.any((u) => u.uid == user.uid)) {
      _allUsers.add(user);
    }
    // Buluta kaydet (cihazlar arası kaybolmayı önler)
    FirestoreService.saveUserContact(user.uid, currentUid: currentUser.uid);
    _saveToStorage();
    notifyListeners();
  }

  /// Kayıt/giriş sonrası kullanıcıyı arama indeksine ekle.
  void registerUser(GhostUserModel user) {
    final idx = _registeredUsers.indexWhere((u) => u.uid == user.uid);
    if (idx >= 0) {
      _registeredUsers[idx] = user;
    } else {
      _registeredUsers.add(user);
    }
    _saveToStorage();
  }

  /// Firebase online ise Firestore'dan ara, offline ise lokal ara.
  Future<List<GhostUserModel>> searchUsers(String query) async {
    if (query.trim().isEmpty) return [];

    // Önce local'de ara (hızlı sonuç)
    final q = query.trim().toLowerCase();
    final seen = <String>{};
    final results = <GhostUserModel>[];

    for (final u in [..._registeredUsers, ..._allUsers]) {
      if (u.uid == currentUser.uid) continue;
      if (seen.contains(u.uid)) continue;
      seen.add(u.uid);
      if (u.username.toLowerCase().contains(q) ||
          u.fullName.toLowerCase().contains(q) ||
          u.email.toLowerCase().contains(q)) {
        results.add(u);
      }
    }

    // Firestore'dan da ara (arka planda)
    try {
      final firestoreResults = await FirestoreService.searchUsers(query)
          .timeout(const Duration(seconds: 3));

      if (firestoreResults.isNotEmpty) {
        final fsUsers = firestoreResults
            .map(userFromMap)
            .where((u) => u.uid.isNotEmpty && u.uid != currentUser.uid)
            .toList();

        // Yeni bulunan kullanıcıları ekle
        for (final u in fsUsers) {
          if (!seen.contains(u.uid)) {
            seen.add(u.uid);
            results.add(u);

            // _allUsers'a da ekle
            final idx = _allUsers.indexWhere((x) => x.uid == u.uid);
            if (idx >= 0) {
              _allUsers[idx] = u;
            } else {
              _allUsers.add(u);
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Firestore search timed out or failed: $e');
    }

    return results;
  }

  /// UID ile kullanıcı ara
  GhostUserModel? findUserByUid(String uid) {
    try {
      final all = [..._allUsers, ..._registeredUsers];
      for (final u in all) {
        if (u.uid == uid) return u;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Süper Yönetici: Kullanıcıyı Banla / Banını Kaldır
  void toggleUserBan(String uid,
      {String reason = 'Süper Yönetici tarafından askıya alındı.'}) {
    for (int i = 0; i < _allUsers.length; i++) {
      if (_allUsers[i].uid == uid) {
        final cur = _allUsers[i];
        _allUsers[i] = cur.copyWith(
            isBanned: !cur.isBanned, banReason: !cur.isBanned ? reason : '');
      }
    }
    for (int i = 0; i < _registeredUsers.length; i++) {
      if (_registeredUsers[i].uid == uid) {
        final cur = _registeredUsers[i];
        _registeredUsers[i] = cur.copyWith(
            isBanned: !cur.isBanned, banReason: !cur.isBanned ? reason : '');
      }
    }
    if (_currentUser?.uid == uid) {
      _currentUser = _currentUser!.copyWith(
          isBanned: !_currentUser!.isBanned,
          banReason: !_currentUser!.isBanned ? reason : '');
    }
    _saveToStorage();
    notifyListeners();
  }

  /// Süper Yönetici: Mavi Tik (Doğrulama) Durumunu Değiştir
  void toggleUserVerification(String uid) {
    for (int i = 0; i < _allUsers.length; i++) {
      if (_allUsers[i].uid == uid) {
        final cur = _allUsers[i];
        _allUsers[i] = cur.copyWith(isVerified: !cur.isVerified);
      }
    }
    for (int i = 0; i < _registeredUsers.length; i++) {
      if (_registeredUsers[i].uid == uid) {
        final cur = _registeredUsers[i];
        _registeredUsers[i] = cur.copyWith(isVerified: !cur.isVerified);
      }
    }
    if (_currentUser?.uid == uid) {
      _currentUser =
          _currentUser!.copyWith(isVerified: !_currentUser!.isVerified);
    }
    _saveToStorage();
    notifyListeners();
  }

  /// Süper Yönetici: Kullanıcıya Yetki / Rozet Ver
  void setUserBadge(String uid, String badge) {
    for (int i = 0; i < _allUsers.length; i++) {
      if (_allUsers[i].uid == uid) {
        _allUsers[i] = _allUsers[i].copyWith(badge: badge);
      }
    }
    for (int i = 0; i < _registeredUsers.length; i++) {
      if (_registeredUsers[i].uid == uid) {
        _registeredUsers[i] = _registeredUsers[i].copyWith(badge: badge);
      }
    }
    if (_currentUser?.uid == uid) {
      _currentUser = _currentUser!.copyWith(badge: badge);
    }
    _saveToStorage();
    notifyListeners();
  }

  /// Seçilen kişinin tüm mesajlarını okundu olarak işaretle.
  void markMessagesAsRead(String otherUid) {
    final msgs = _chatMessages[otherUid];
    if (msgs == null) return;
    bool changed = false;
    final remoteIds = <String>[];
    for (int i = 0; i < msgs.length; i++) {
      if (!msgs[i].isRead && msgs[i].senderUid == otherUid) {
        if (_cloudMsgIds.contains(msgs[i].id)) remoteIds.add(msgs[i].id);
        msgs[i] = GhostChatMessage(
          id: msgs[i].id,
          senderUid: msgs[i].senderUid,
          receiverUid: msgs[i].receiverUid,
          text: msgs[i].text,
          timestamp: msgs[i].timestamp,
          isRead: true,
        );
        changed = true;
      }
    }
    if (remoteIds.isNotEmpty) {
      FirestoreService.markMessagesReadRemote(remoteIds);
    }
    if (changed) {
      _saveToStorage();
      notifyListeners();
    }
  }

  /// Okunmamış mesaj sayısını döndürür.
  int unreadCount(String otherUid) {
    final msgs = _chatMessages[otherUid] ?? [];
    return msgs.where((m) => !m.isRead && m.senderUid == otherUid).length;
  }

  /// Toplam okunmamış direkt mesaj sayısını döndürür (Rozet gösterimi için)
  int get totalUnreadMessages {
    int total = 0;
    for (final entry in _chatMessages.entries) {
      total += entry.value
          .where((m) => !m.isRead && m.senderUid == entry.key)
          .length;
    }
    return total;
  }

  // --- BİLDİRİM İŞLEMLERİ ---
  void addNotification(String title, String body, {String type = 'system'}) {
    _notifications.insert(
      0,
      GhostNotificationItem(
        id: 'notif_${DateTime.now().millisecondsSinceEpoch}',
        title: title,
        body: body,
        type: type,
        timestamp: DateTime.now(),
        isRead: false,
      ),
    );
    _saveToStorage();
    notifyListeners();
  }

  void markAllNotificationsAsRead() {
    for (int i = 0; i < _notifications.length; i++) {
      final n = _notifications[i];
      if (!n.isRead && _cloudNotifIds.contains(n.id)) {
        FirestoreService.markNotificationAsRead(n.id);
      }
      _notifications[i] = n.copyWith(isRead: true);
    }
    _saveToStorage();
    notifyListeners();
  }

  void markNotificationAsRead(String id) {
    final idx = _notifications.indexWhere((n) => n.id == id);
    if (idx != -1) {
      final n = _notifications[idx];
      if (!n.isRead && _cloudNotifIds.contains(n.id)) {
        FirestoreService.markNotificationAsRead(n.id);
      }
      _notifications[idx] = n.copyWith(isRead: true);
      _saveToStorage();
      notifyListeners();
    }
  }

  void deleteNotification(String id) {
    _notifications.removeWhere((n) => n.id == id);
    _saveToStorage();
    notifyListeners();
  }

  // --- KULLANICI ŞİKAYET / RAPORLAMA LİSTESİ ---
  final List<Map<String, dynamic>> _userReports = [];
  List<Map<String, dynamic>> get userReports => List.unmodifiable(_userReports);

  void submitUserReport({
    required String reportedUid,
    required String reportedUsername,
    required String subject,
    required String description,
    String? evidenceImagePath,
  }) {
    final report = {
      'id': 'rep_${DateTime.now().millisecondsSinceEpoch}',
      'reporterUid': currentUser.uid,
      'reporterUsername': currentUser.username,
      'reportedUid': reportedUid,
      'reportedUsername': reportedUsername,
      'subject': subject,
      'description': description,
      'evidenceImagePath': evidenceImagePath,
      'timestamp': DateTime.now().toIso8601String(),
      'status': 'pending',
    };
    _userReports.insert(0, report);
    addNotification(
      '🛡️ Şikayet İletildi',
      '@$reportedUsername hakkındaki "$subject" başlıklı şikayetiniz alındı. Moderatör ekibi inceleyecektir.',
      type: 'report',
    );
    notifyListeners();
  }

  /// Rol etiketlendiğinde ilgili üyelere bildirim gönderme
  void notifyRoleMembers({
    required String serverId,
    required String roleName,
    required String channelName,
    required String senderUsername,
    required String messageText,
  }) {
    final server = _servers.firstWhere(
      (s) => s.id == serverId,
      orElse: () => GhostServer(
        id: '',
        name: 'Sunucu',
        iconEmoji: '👾',
        ownerId: '',
        description: '',
        createdAt: DateTime.now(),
      ),
    );

    // Bildirimi kaydet
    addNotification(
      '🏷️ @$roleName Etiketlendiniz',
      '${server.name} > #$channelName: $senderUsername: $messageText',
      type: 'role_mention',
    );
  }

  // ── SUNUCU İŞLEM METODLARI ─────────────────────────────────────

  /// Toplantı / Sunucu Katılım Kodu üretici (örn: 1C7-C05D-DA0)
  static String generateMeetingCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rnd = math.Random();
    String seg(int len) =>
        List.generate(len, (_) => chars[rnd.nextInt(chars.length)]).join();
    return '${seg(3)}-${seg(4)}-${seg(3)}';
  }

  /// Koda göre sunucu bulur (Toplantı kodu veya ID bazlı eşleşme)
  GhostServer? getServerByCode(String query) {
    final clean = query.trim().toUpperCase().replaceAll(' ', '');
    if (clean.isEmpty) return null;
    final cleanNoHyphen = clean.replaceAll('-', '');

    for (final s in _servers) {
      final sCode =
          s.code.toUpperCase().replaceAll('-', '').replaceAll(' ', '');
      final sId = s.id.toUpperCase();
      if (s.code.toUpperCase() == clean ||
          sCode == cleanNoHyphen ||
          sId == clean ||
          s.name.toUpperCase() == clean) {
        return s;
      }
    }
    return null;
  }

  /// Koda göre sunucuya katılıp döner
  GhostServer? joinServerByCode(String query) {
    final server = getServerByCode(query);
    if (server != null) {
      joinServer(server.id);
      return server;
    }
    return null;
  }

  /// Yeni sunucu oluşturur; otomatik '#genel' ve '#ses-odası' kanalları ile
  /// currentUser'ı owner olarak üye listesine ekler.
  void createServer(
    String name,
    String iconEmoji,
    String description, {
    String? category,
    String? code,
    String? imageUrl,
    String? bannerUrl,
    List<String>? tags,
    List<Map<String, String>>? customChannels,
  }) {
    final user = currentUser;
    final serverId = 'srv_${DateTime.now().millisecondsSinceEpoch}';
    final meetingCode = (code != null && code.trim().isNotEmpty)
        ? code.trim().toUpperCase()
        : generateMeetingCode();

    final server = GhostServer(
      id: serverId,
      name: name.trim(),
      iconEmoji: iconEmoji,
      ownerId: user.uid,
      description: description.trim(),
      createdAt: DateTime.now(),
      code: meetingCode,
      category: category ?? 'Topluluk',
      memberCount: 1,
      onlineCount: 1,
      imageUrl: imageUrl,
      bannerUrl: bannerUrl,
      tags: tags ?? const [],
    );
    _servers.add(server);

    // Discord tarzı özel veya varsayılan kanallar
    final channelsList = (customChannels != null && customChannels.isNotEmpty)
        ? customChannels
        : [
            {'name': 'genel', 'type': 'text'},
            {'name': 'duyurular', 'type': 'text'},
            {'name': 'ses-odası', 'type': 'voice'},
            {'name': 'toplantı-salonu', 'type': 'voice'},
          ];

    int pos = 0;
    for (final ch in channelsList) {
      final safeName = ch['name'] ?? 'kanal';
      final chId =
          '${serverId}_${pos}_${safeName.replaceAll(' ', '-').toLowerCase()}';
      _channels.add(GhostChannel(
        id: chId,
        serverId: serverId,
        name: safeName,
        type: ch['type'] ?? 'text',
        position: pos++,
      ));
    }

    // Owner üye olarak eklenir
    _members.add(GhostMember(
      userId: user.uid,
      serverId: serverId,
      nickname: '',
      roleIds: const ['owner'],
      joinedAt: DateTime.now(),
    ));

    try {
      FirestoreService.createServer(
        id: serverId,
        name: name.trim(),
        iconEmoji: iconEmoji,
        description: description.trim(),
        ownerId: user.uid,
        imageUrl: imageUrl,
        bannerUrl: bannerUrl,
        category: category ?? 'Topluluk',
      );
    } catch (_) {}

    _saveToStorage();
    notifyListeners();
  }

  /// Buluttaki (Firestore) gerçek topluluk sunucularını ve kanallarını senkronize eder
  Future<void> syncServersFromCloud() async {
    try {
      final cloudServers = await FirestoreService.fetchServers();
      bool changed = false;
      for (final sData in cloudServers) {
        final sid =
            sData['id']?.toString() ?? sData['_docId']?.toString() ?? '';
        if (sid.isEmpty || sid.startsWith('srv_topluyo_')) continue;
        final existingIdx = _servers.indexWhere((s) => s.id == sid);
        final server = GhostServer.fromJson(sData);
        if (existingIdx >= 0) {
          _servers[existingIdx] = server;
        } else {
          _servers.add(server);
          changed = true;
        }
      }
      if (changed) {
        _saveToStorage();
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Sunucu senkronizasyon hatası: $e');
    }
  }

  /// Sunucuya katıl (zaten üyeyse işlem yapma).
  void joinServer(String serverId) {
    final user = currentUser;
    final alreadyMember =
        _members.any((m) => m.serverId == serverId && m.userId == user.uid);
    if (alreadyMember) return;

    _members.add(GhostMember(
      userId: user.uid,
      serverId: serverId,
      nickname: '',
      roleIds: const [],
      joinedAt: DateTime.now(),
    ));

    try {
      FirestoreService.joinServer(serverId: serverId, userId: user.uid);
    } catch (_) {}

    _saveToStorage();
    notifyListeners();
  }

  /// Sunucudan ayrıl (owner ise ayrılamaz).
  void leaveServer(String serverId) {
    final user = currentUser;
    final server = _servers.firstWhere(
      (s) => s.id == serverId,
      orElse: () => GhostServer(
        id: '',
        name: '',
        iconEmoji: '',
        ownerId: '',
        description: '',
        createdAt: DateTime.now(),
      ),
    );
    if (server.ownerId == user.uid) return; // Owner ayrılamaz
    _members.removeWhere((m) => m.serverId == serverId && m.userId == user.uid);

    try {
      FirestoreService.leaveServer(serverId: serverId, userId: user.uid);
    } catch (_) {}

    _saveToStorage();
    notifyListeners();
  }

  /// Sunucuya yeni kanal ekler.
  void createChannel(String serverId, String name, String type) {
    final position = _channels.where((c) => c.serverId == serverId).length;
    final channelId = 'ch_${DateTime.now().millisecondsSinceEpoch}';
    _channels.add(GhostChannel(
      id: channelId,
      serverId: serverId,
      name: name.trim(),
      type: type,
      position: position,
    ));

    try {
      FirestoreService.createChannel(
        channelId: channelId,
        serverId: serverId,
        name: name.trim(),
        type: type,
        position: position,
      );
    } catch (_) {}

    _saveToStorage();
    notifyListeners();
  }

  /// Kanalı siler (mesajlarıyla birlikte).
  void deleteChannel(String channelId) {
    _channels.removeWhere((c) => c.id == channelId);
    _channelMessages.remove(channelId);

    try {
      FirestoreService.deleteChannel(channelId);
    } catch (_) {}

    _saveToStorage();
    notifyListeners();
  }

  /// Kanal mesajı gönderir.
  void sendChannelMessage(String channelId, String text) {
    if (text.trim().isEmpty) return;
    final user = currentUser;
    final msg = GhostChannelMessage(
      id: 'cmsg_${DateTime.now().millisecondsSinceEpoch}',
      channelId: channelId,
      senderUid: user.uid,
      senderUsername: user.username,
      text: text.trim(),
      timestamp: DateTime.now(),
    );
    if (!_channelMessages.containsKey(channelId)) {
      _channelMessages[channelId] = [];
    }
    _channelMessages[channelId]!.add(msg);

    try {
      FirestoreService.sendChannelMessage(
        id: msg.id,
        channelId: channelId,
        text: text.trim(),
        senderUid: user.uid,
        senderUsername: user.username,
      );
    } catch (_) {}

    _saveToStorage();
    notifyListeners();
  }

  /// Kanaldaki mesajları döndürür.
  List<GhostChannelMessage> getChannelMessages(String channelId) =>
      _channelMessages[channelId] ?? [];

  /// Üyenin takma adını ayarlar.
  void setMemberNickname(String serverId, String userId, String nickname) {
    final idx = _members
        .indexWhere((m) => m.serverId == serverId && m.userId == userId);
    if (idx < 0) return;
    _members[idx] = _members[idx].copyWith(nickname: nickname.trim());
    _saveToStorage();
    notifyListeners();
  }

  /// Üyenin takma adını döndürür; boşsa username döndürür.
  String getMemberNickname(String serverId, String userId) {
    final member = _members.firstWhere(
      (m) => m.serverId == serverId && m.userId == userId,
      orElse: () => GhostMember(
        userId: userId,
        serverId: serverId,
        nickname: '',
        roleIds: const [],
        joinedAt: DateTime.now(),
      ),
    );
    if (member.nickname.isNotEmpty) return member.nickname;
    // Kullanıcı adını bul
    final user = _allUsers.firstWhere(
      (u) => u.uid == userId,
      orElse: () => GhostUserModel(
        uid: userId,
        username: userId,
        fullName: userId,
        email: '',
      ),
    );
    return user.username;
  }

  // Track last read timestamps for channels (channelId -> timestamp)
  final Map<String, DateTime> _lastReadTimestamps = {};

  /// Kanaldaki okunmamış mesaj sayısını döndürür.
  /// Kullanıcının son okuduğu zamandan sonraki mesajları sayar.
  int getUnreadCountForChannel(String channelId) {
    final messages = _channelMessages[channelId] ?? [];
    if (messages.isEmpty) return 0;

    final lastRead = _lastReadTimestamps[channelId];
    if (lastRead == null) {
      // Never read this channel - all messages are unread
      return messages.length;
    }

    // Count messages after last read timestamp
    return messages.where((msg) => msg.timestamp.isAfter(lastRead)).length;
  }

  /// Kanalı okundu olarak işaretle (kullanıcı kanalı görüntülediğinde çağrılmalı)
  void markChannelAsRead(String channelId) {
    _lastReadTimestamps[channelId] = DateTime.now();
    notifyListeners();
  }
}
