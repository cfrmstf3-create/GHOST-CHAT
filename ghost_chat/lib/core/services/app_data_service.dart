import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import '../security/auth_token_manager.dart';
import '../security/server_admin_policy.dart';
import '../security/e2ee_service.dart';
import '../security/input_sanitizer.dart';
import 'desktop_notification_service.dart';
import 'ai_moderation_service.dart';
import 'community_desk.dart';
import 'firestore_service.dart';
import 'ghost_error_log.dart';
import 'server_keep.dart';
import '../chat/ghost_view.dart';
import '../chat/search_text.dart';
import 'firestore_rest.dart';
import 'media_service.dart';
import 'call_signaling_service.dart';
import 'market_service.dart';
import 'push_notification_service.dart';
import '../constants/app_colors.dart';

/// Aramalarda P2P / IP adresi koruma politikası (Telegram Güvenlik modeli).
enum CallP2PPolicy { everyone, contacts, nobody }

/// Grup ve kanal davet kısıtlama politikası.
enum GroupInvitePolicy { everyone, contacts, nobody }

class GhostUserModel {
  final String uid;
  final String username;
  final String fullName;
  final String email;
  final String? profileImageUrl;
  final String bio;
  final bool isOnline;
  final DateTime? lastSeen;
  final int followersCount;
  final int followingCount;
  final int postsCount;
  final bool isVerified;
  final String badge;
  final String bannerFlag;
  final bool isBanned;
  final String banReason;
  final String presence;
  final String customStatus;
  final String activity;

  const GhostUserModel({
    required this.uid,
    required this.username,
    required this.fullName,
    required this.email,
    this.profileImageUrl,
    this.bio = '',
    this.isOnline = false,
    this.lastSeen,
    this.followersCount = 0,
    this.followingCount = 0,
    this.postsCount = 0,
    this.isVerified = false,
    this.badge = '',
    this.bannerFlag = '',
    this.isBanned = false,
    this.banReason = '',
    this.presence = 'online',
    this.customStatus = '',
    this.activity = '',
  });

  /// Yeşil nokta yalnızca son 90 saniyede gerçekten bildirilenleri yakar.
  bool get isRecentlyActive {
    if (!isOnline || lastSeen == null) return false;
    return DateTime.now().difference(lastSeen!) <= const Duration(seconds: 90);
  }

  String get onlineStatusText {
    if (presence == 'busy') return 'Meşgul';
    if (presence == 'invisible') return 'Çevrimdışı';
    if (isRecentlyActive) return 'Çevrimiçi';
    if (lastSeen == null) return 'Çevrimdışı';
    final diff = DateTime.now().difference(lastSeen!);
    if (diff.inMinutes < 1) return 'Az önce aktifti';
    if (diff.inMinutes < 60) return '${diff.inMinutes} dk önce aktifti';
    if (diff.inHours < 24) return '${diff.inHours} saat önce aktifti';
    return '${diff.inDays} gün önce aktifti';
  }

  GhostUserModel copyWith({
    String? username,
    String? fullName,
    String? email,
    String? bio,
    String? profileImageUrl,
    bool? isOnline,
    DateTime? lastSeen,
    int? followersCount,
    int? followingCount,
    int? postsCount,
    bool? isVerified,
    String? badge,
    String? bannerFlag,
    bool? isBanned,
    String? banReason,
    String? presence,
    String? customStatus,
    String? activity,
  }) {
    return GhostUserModel(
      uid: uid,
      username: username ?? this.username,
      fullName: fullName ?? this.fullName,
      email: email ?? this.email,
      profileImageUrl: profileImageUrl ?? this.profileImageUrl,
      bio: bio ?? this.bio,
      isOnline: isOnline ?? this.isOnline,
      lastSeen: lastSeen ?? this.lastSeen,
      followersCount: followersCount ?? this.followersCount,
      followingCount: followingCount ?? this.followingCount,
      postsCount: postsCount ?? this.postsCount,
      isVerified: isVerified ?? this.isVerified,
      badge: badge ?? this.badge,
      bannerFlag: bannerFlag ?? this.bannerFlag,
      isBanned: isBanned ?? this.isBanned,
      banReason: banReason ?? this.banReason,
      presence: presence ?? this.presence,
      customStatus: customStatus ?? this.customStatus,
      activity: activity ?? this.activity,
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
        if (lastSeen != null) 'lastSeen': lastSeen!.toIso8601String(),
        'followersCount': followersCount,
        'followingCount': followingCount,
        'postsCount': postsCount,
        'isVerified': isVerified,
        'badge': badge,
        'bannerFlag': bannerFlag,
        'isBanned': isBanned,
        'banReason': banReason,
        'presence': presence,
        'customStatus': customStatus,
        'activity': activity,
      };

  factory GhostUserModel.fromJson(Map<String, dynamic> json) => GhostUserModel(
        uid: json['uid'] ?? '',
        username: json['username'] ?? 'hayalet',
        fullName: json['fullName'] ?? 'Hayalet',
        email: json['email'] ?? '',
        profileImageUrl: json['profileImageUrl'],
        bio: json['bio'] ?? '',
        isOnline: json['presence'] != 'invisible' &&
            json['isOnline'] == true &&
            DateTime.tryParse('${json['lastSeen'] ?? ''}') != null &&
            DateTime.now()
                    .difference(DateTime.tryParse('${json['lastSeen']}')!) <=
                const Duration(seconds: 90),
        lastSeen: json['lastSeen'] != null
            ? DateTime.tryParse('${json['lastSeen']}')
            : null,
        followersCount: json['followersCount'] ?? 0,
        followingCount: json['followingCount'] ?? 0,
        postsCount: json['postsCount'] ?? 0,
        isVerified: json['isVerified'] ?? false,
        badge: json['badge'] ?? '',
        bannerFlag: json['bannerFlag'] ?? '',
        isBanned: json['isBanned'] ?? false,
        banReason: json['banReason'] ?? '',
        presence: '${json['presence'] ?? 'online'}',
        customStatus: '${json['customStatus'] ?? ''}',
        activity: '${json['activity'] ?? ''}',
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
        createdAt: _looseDate(json['createdAt']) ?? DateTime.now(),
        likesCount: _looseInt(json['likesCount']),
        commentsCount: _looseInt(json['commentsCount']),
        isLiked: json['isLiked'] == true,
        comments: json['comments'] is List
            ? (json['comments'] as List).map((e) => '$e').toList()
            : const <String>[],
      );
}

/// Firestore REST (DateTime), mobil SDK (Timestamp), MSSQL/JSON (ISO metin)
/// ve epoch milisaniye biçimlerindeki tarihleri güvenle çözer.
DateTime? _looseDate(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
  try {
    return (value as dynamic).toDate() as DateTime;
  } catch (_) {
    return null;
  }
}

int _looseInt(dynamic value) =>
    value is int ? value : (value is num ? value.toInt() : int.tryParse('$value') ?? 0);

class GhostChatMessage {
  final String id;
  final String senderUid;
  final String receiverUid;
  final String text;
  final String? imageUrl;
  final String? audioDataUri;
  final int? audioDurationSec;
  final String? replyToId;
  final String? replyToText;
  final String? replyToSender;
  final bool isEdited;
  final Map<String, String> reactions;
  final DateTime timestamp;
  final bool isRead;
  final bool isEncrypted;
  final String ghostLife;
  final DateTime? ghostExpiresAt;
  final DateTime? ghostOpenedAt;

  const GhostChatMessage({
    required this.id,
    required this.senderUid,
    required this.receiverUid,
    required this.text,
    this.imageUrl,
    this.audioDataUri,
    this.audioDurationSec,
    this.replyToId,
    this.replyToText,
    this.replyToSender,
    this.isEdited = false,
    this.reactions = const {},
    required this.timestamp,
    this.isRead = false,
    this.isEncrypted = true,
    this.ghostLife = '',
    this.ghostExpiresAt,
    this.ghostOpenedAt,
  });

  bool get isGhost => GhostView.isLife(ghostLife);

  bool get ghostSpent => GhostView.spent(
        life: ghostLife,
        text: text,
        openedAt: ghostOpenedAt,
        expiresAt: ghostExpiresAt,
      );

  GhostChatMessage copyWith({
    String? text,
    String? imageUrl,
    String? audioDataUri,
    bool clearMedia = false,
    bool? isEdited,
    Map<String, String>? reactions,
    bool? isRead,
    bool? isEncrypted,
    DateTime? ghostOpenedAt,
  }) {
    return GhostChatMessage(
      id: id,
      senderUid: senderUid,
      receiverUid: receiverUid,
      text: text ?? this.text,
      imageUrl: clearMedia ? null : (imageUrl ?? this.imageUrl),
      audioDataUri: clearMedia ? null : (audioDataUri ?? this.audioDataUri),
      audioDurationSec: clearMedia ? null : audioDurationSec,
      replyToId: replyToId,
      replyToText: replyToText,
      replyToSender: replyToSender,
      isEdited: isEdited ?? this.isEdited,
      reactions: reactions ?? this.reactions,
      timestamp: timestamp,
      isRead: isRead ?? this.isRead,
      isEncrypted: isEncrypted ?? this.isEncrypted,
      ghostLife: ghostLife,
      ghostExpiresAt: ghostExpiresAt,
      ghostOpenedAt: ghostOpenedAt ?? this.ghostOpenedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'senderUid': senderUid,
        'receiverUid': receiverUid,
        'text': text,
        if (imageUrl != null) 'imageUrl': imageUrl,
        if (audioDataUri != null) 'audioDataUri': audioDataUri,
        if (audioDurationSec != null) 'audioDurationSec': audioDurationSec,
        if (replyToId != null) 'replyToId': replyToId,
        if (replyToText != null) 'replyToText': replyToText,
        if (replyToSender != null) 'replyToSender': replyToSender,
        'isEdited': isEdited,
        'reactions': reactions,
        'timestamp': timestamp.toIso8601String(),
        'isRead': isRead,
        'isEncrypted': isEncrypted,
        if (ghostLife.isNotEmpty) 'ghostLife': ghostLife,
        if (ghostExpiresAt != null)
          'ghostExpiresAt': ghostExpiresAt!.toIso8601String(),
        if (ghostOpenedAt != null)
          'ghostOpenedAt': ghostOpenedAt!.toIso8601String(),
      };

  /// Şifrelenmemiş `SharedPreferences` önbelleği için güvenli JSON:
  /// düz metin DM gövdesi ve düz metin yanıt alıntısı diske yazılmaz.
  Map<String, dynamic> toStorageJson() => {
        'id': id,
        'senderUid': senderUid,
        'receiverUid': receiverUid,
        'text': (text.isEmpty ||
                text == GhostView.tombstone ||
                E2EEService.isEncrypted(text))
            ? text
            : '',
        if (imageUrl != null) 'imageUrl': imageUrl,
        if (audioDurationSec != null) 'audioDurationSec': audioDurationSec,
        if (replyToId != null) 'replyToId': replyToId,
        if (replyToText != null && E2EEService.isEncrypted(replyToText!))
          'replyToText': replyToText,
        if (replyToSender != null) 'replyToSender': replyToSender,
        'isEdited': isEdited,
        'reactions': reactions,
        'timestamp': timestamp.toIso8601String(),
        'isRead': isRead,
        'isEncrypted': isEncrypted,
        if (ghostLife.isNotEmpty) 'ghostLife': ghostLife,
        if (ghostExpiresAt != null)
          'ghostExpiresAt': ghostExpiresAt!.toIso8601String(),
        if (ghostOpenedAt != null)
          'ghostOpenedAt': ghostOpenedAt!.toIso8601String(),
      };

  factory GhostChatMessage.fromJson(Map<String, dynamic> json) {
    final rawReactions = json['reactions'];
    final parsedReactions = rawReactions is Map
        ? rawReactions.map((k, v) => MapEntry('$k', '$v'))
        : <String, String>{};
    return GhostChatMessage(
      id: json['id'] ?? '',
      senderUid: json['senderUid'] ?? '',
      receiverUid: json['receiverUid'] ?? '',
      text: json['text'] ?? '',
      imageUrl: json['imageUrl'],
      audioDataUri: json['audioDataUri'] as String?,
      audioDurationSec: (json['audioDurationSec'] as num?)?.toInt(),
      replyToId: json['replyToId'] as String?,
      replyToText: json['replyToText'] as String?,
      replyToSender: json['replyToSender'] as String?,
      isEdited: json['isEdited'] == true,
      reactions: parsedReactions,
      timestamp: json['timestamp'] != null
          ? DateTime.tryParse('${json['timestamp']}') ?? DateTime.now()
          : DateTime.now(),
      isRead: json['isRead'] ?? true,
      isEncrypted:
          json['isEncrypted'] is bool ? json['isEncrypted'] as bool : true,
      ghostLife: '${json['ghostLife'] ?? ''}',
      ghostExpiresAt: DateTime.tryParse('${json['ghostExpiresAt'] ?? ''}'),
      ghostOpenedAt: DateTime.tryParse('${json['ghostOpenedAt'] ?? ''}'),
    );
  }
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

class GhostAnnouncement {
  final String id;
  final String title;
  final String body;
  final String priority; // 'info' | 'important' | 'maintenance' | 'event'
  final String authorName;
  final DateTime createdAt;

  const GhostAnnouncement({
    required this.id,
    required this.title,
    required this.body,
    this.priority = 'info',
    this.authorName = 'GHOST Yönetim',
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'body': body,
        'priority': priority,
        'authorName': authorName,
        'createdAt': createdAt.toIso8601String(),
      };

  factory GhostAnnouncement.fromJson(Map<String, dynamic> json) =>
      GhostAnnouncement(
        id: '${json['id'] ?? json['_docId'] ?? ''}',
        title: '${json['title'] ?? ''}',
        body: '${json['body'] ?? ''}',
        priority: '${json['priority'] ?? 'info'}',
        authorName: '${json['authorName'] ?? 'GHOST Yönetim'}',
        createdAt: json['createdAt'] != null
            ? DateTime.tryParse('${json['createdAt']}') ?? DateTime.now()
            : DateTime.now(),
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
  final String? logoUrl; // Sunucu logosu / simgesi (kare, ikon)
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
    this.logoUrl,
    this.isVerified = false,
    this.tags = const [],
  });

  GhostServer copyWith({
    String? name,
    String? iconEmoji,
    String? description,
    String? category,
    int? memberCount,
    int? onlineCount,
    String? imageUrl,
    String? bannerUrl,
    String? logoUrl,
    bool? isVerified,
    List<String>? tags,
  }) {
    return GhostServer(
      id: id,
      name: name ?? this.name,
      iconEmoji: iconEmoji ?? this.iconEmoji,
      ownerId: ownerId,
      description: description ?? this.description,
      createdAt: createdAt,
      code: code,
      category: category ?? this.category,
      memberCount: memberCount ?? this.memberCount,
      onlineCount: onlineCount ?? this.onlineCount,
      imageUrl: imageUrl ?? this.imageUrl,
      bannerUrl: bannerUrl ?? this.bannerUrl,
      logoUrl: logoUrl ?? this.logoUrl,
      isVerified: isVerified ?? this.isVerified,
      tags: tags ?? this.tags,
    );
  }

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
        'logoUrl': logoUrl,
        'isVerified': isVerified,
        'tags': tags,
      };

  factory GhostServer.fromJson(Map<String, dynamic> json) {
    String? optional(dynamic v) {
      final s = v?.toString().trim() ?? '';
      return s.isEmpty ? null : s;
    }

    final rawTags = json['tags'];
    return GhostServer(
      id: '${json['id'] ?? json['_docId'] ?? ''}',
      name: '${json['name'] ?? 'Sunucu'}',
      iconEmoji: '${json['iconEmoji'] ?? '👾'}',
      ownerId: '${json['ownerId'] ?? ''}',
      description: '${json['description'] ?? ''}',
      createdAt: _looseDate(json['createdAt']) ?? DateTime.now(),
      code: '${json['code'] ?? ''}',
      category: '${json['category'] ?? 'Topluluk'}',
      memberCount: json['memberCount'] == null
          ? 1
          : math.max(1, _looseInt(json['memberCount'])),
      onlineCount: json['onlineCount'] == null
          ? 1
          : math.max(0, _looseInt(json['onlineCount'])),
      imageUrl: optional(json['imageUrl']),
      bannerUrl: optional(json['bannerUrl']),
      logoUrl: optional(json['logoUrl']),
      isVerified: json['isVerified'] == true,
      tags: rawTags is List
          ? rawTags.map((e) => e.toString()).toList()
          : const [],
    );
  }
}

class GhostChannel {
  final String id;
  final String serverId;
  final String name;
  final String type; // 'text' | 'voice'
  final int position;

  /// Boşsa düz ses odası. Doluysa 3D harita: camp, library, grill, raki, fish.
  final String world;

  const GhostChannel({
    required this.id,
    required this.serverId,
    required this.name,
    required this.type,
    required this.position,
    this.world = '',
  });

  bool get isWorld => type == 'voice' && world.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'id': id,
        'serverId': serverId,
        'name': name,
        'type': type,
        'position': position,
        'world': world,
      };

  factory GhostChannel.fromJson(Map<String, dynamic> json) => GhostChannel(
        id: json['id'] ?? '',
        serverId: json['serverId'] ?? '',
        name: json['name'] ?? 'kanal',
        type: json['type'] ?? 'text',
        position: json['position'] ?? 0,
        world: '${json['world'] ?? ''}',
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

/// Sunucuya bağlı uygulama botu. Anahtar düz metin olarak saklanmaz.
class GhostBot {
  final String id;
  final String serverId;
  final String name;
  final String tokenHash;
  final bool canRead;
  final bool canSend;
  final bool canManageChannels;
  final DateTime createdAt;

  const GhostBot({
    required this.id,
    required this.serverId,
    required this.name,
    required this.tokenHash,
    required this.canRead,
    required this.canSend,
    required this.canManageChannels,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'serverId': serverId,
        'name': name,
        'tokenHash': tokenHash,
        'canRead': canRead,
        'canSend': canSend,
        'canManageChannels': canManageChannels,
        'createdAt': createdAt.toIso8601String(),
      };

  factory GhostBot.fromJson(Map<String, dynamic> json) => GhostBot(
        id: json['id'] ?? '',
        serverId: json['serverId'] ?? '',
        name: json['name'] ?? 'Bot',
        tokenHash: json['tokenHash'] ?? '',
        canRead: json['canRead'] == true,
        canSend: json['canSend'] == true,
        canManageChannels: json['canManageChannels'] == true,
        createdAt: DateTime.tryParse('${json['createdAt']}') ?? DateTime.now(),
      );
}

class GhostMember {
  final String userId;
  final String serverId;
  final String nickname;
  final String customRank;
  final List<String> roleIds;
  final DateTime joinedAt;

  const GhostMember({
    required this.userId,
    required this.serverId,
    required this.nickname,
    this.customRank = '',
    required this.roleIds,
    required this.joinedAt,
  });

  GhostMember copyWith({
    String? nickname,
    String? customRank,
    List<String>? roleIds,
  }) {
    return GhostMember(
      userId: userId,
      serverId: serverId,
      nickname: nickname ?? this.nickname,
      customRank: customRank ?? this.customRank,
      roleIds: roleIds ?? this.roleIds,
      joinedAt: joinedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'userId': userId,
        'serverId': serverId,
        'nickname': nickname,
        'customRank': customRank,
        'roleIds': roleIds,
        'joinedAt': joinedAt.toIso8601String(),
      };

  factory GhostMember.fromJson(Map<String, dynamic> json) => GhostMember(
        userId: json['userId'] ?? '',
        serverId: json['serverId'] ?? '',
        nickname: json['nickname'] ?? '',
        customRank: json['customRank'] ?? '',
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
  final String? replyToText;
  final String? replyToSender;
  final Map<String, String> reactions;
  final bool pinned;
  final DateTime? editedAt;
  final String threadId;
  final String forwardFrom;

  const GhostChannelMessage({
    required this.id,
    required this.channelId,
    required this.senderUid,
    required this.senderUsername,
    required this.text,
    required this.timestamp,
    this.replyToText,
    this.replyToSender,
    this.reactions = const {},
    this.pinned = false,
    this.editedAt,
    this.threadId = '',
    this.forwardFrom = '',
  });

  GhostChannelMessage copyWith({
    String? text,
    Map<String, String>? reactions,
    bool? pinned,
    DateTime? editedAt,
    String? threadId,
    String? forwardFrom,
  }) {
    return GhostChannelMessage(
      id: id,
      channelId: channelId,
      senderUid: senderUid,
      senderUsername: senderUsername,
      text: text ?? this.text,
      timestamp: timestamp,
      replyToText: replyToText,
      replyToSender: replyToSender,
      reactions: reactions ?? this.reactions,
      pinned: pinned ?? this.pinned,
      editedAt: editedAt ?? this.editedAt,
      threadId: threadId ?? this.threadId,
      forwardFrom: forwardFrom ?? this.forwardFrom,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'channelId': channelId,
        'senderUid': senderUid,
        'senderUsername': senderUsername,
        'text': text,
        'timestamp': timestamp.toIso8601String(),
        if (replyToText != null) 'replyToText': replyToText,
        if (replyToSender != null) 'replyToSender': replyToSender,
        if (reactions.isNotEmpty) 'reactions': reactions,
        if (pinned) 'pinned': true,
        if (editedAt != null) 'editedAt': editedAt!.toIso8601String(),
        if (threadId.isNotEmpty) 'threadId': threadId,
        if (forwardFrom.isNotEmpty) 'forwardFrom': forwardFrom,
      };

  factory GhostChannelMessage.fromJson(Map<String, dynamic> json) {
    final rawReactions = json['reactions'];
    final reactions = <String, String>{};
    if (rawReactions is Map) {
      rawReactions.forEach((key, value) {
        reactions['$key'] = '$value';
      });
    }
    return GhostChannelMessage(
      id: json['id'] ?? '',
      channelId: json['channelId'] ?? '',
      senderUid: json['senderUid'] ?? '',
      senderUsername: json['senderUsername'] ?? '',
      text: json['text'] ?? '',
      timestamp: json['timestamp'] != null
          ? DateTime.tryParse('${json['timestamp']}') ?? DateTime.now()
          : DateTime.now(),
      replyToText: json['replyToText'] as String?,
      replyToSender: json['replyToSender'] as String?,
      reactions: reactions,
      pinned: json['pinned'] == true,
      editedAt: DateTime.tryParse('${json['editedAt'] ?? ''}'),
      threadId: '${json['threadId'] ?? ''}',
      forwardFrom: '${json['forwardFrom'] ?? ''}',
    );
  }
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

  /// Direkt mesaj gönderme / düzenleme sırasında oluşan E2EE hataları.
  final ValueNotifier<String?> lastDirectMessageError =
      ValueNotifier<String?>(null);

  final Set<String> _e2eeKeyAsked = {};

  /// Son `sendDirectMessage` çağrısının asenkron gönderim sonucu (`true` = başarılı).
  Future<bool>? lastSendFuture;

  void clearDirectMessageError() {
    lastDirectMessageError.value = null;
  }

  void _emitDirectMessageError(String message) {
    if (lastDirectMessageError.value == message) {
      lastDirectMessageError.value = null;
    }
    lastDirectMessageError.value = message;
  }

  @visibleForTesting
  void setCurrentUserForTesting(GhostUserModel? user) {
    _currentUser = user;
  }

  @visibleForTesting
  Future<void> saveToStorageForTesting() => _doSaveToStorage();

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

  final List<GhostAnnouncement> _announcements = [];
  final Set<String> _dismissedAnnouncementIds = {};
  List<GhostAnnouncement> get allAnnouncements =>
      List.unmodifiable(_announcements);
  List<GhostAnnouncement> get activeAnnouncements => _announcements
      .where((a) => !_dismissedAnnouncementIds.contains(a.id))
      .toList();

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
  final Set<String> _followedServerIds = {};
  final Set<String> _leftServerIds = {};
  final Set<String> _mutedChannelIds = {};
  final Map<String, String> _channelDrafts = {};
  final Map<String, Map<String, String>> _channelTyping = {};
  bool _allowEmptyLedger = false;
  bool _pushToTalk = false;
  String _presence = 'online';
  GhostChannelMessage? _replyingTo;
  final List<GhostRole> _roles = [];
  final List<GhostBot> _bots = [];
  final Map<String, List<GhostChannelMessage>> _channelMessages = {};

  List<GhostServer> getServers() => List.unmodifiable(_servers);

  GhostServer? getServerById(String id) {
    for (final server in _servers) {
      if (server.id == id) return server;
    }
    return null;
  }

  List<GhostServer> getServersForUser(String uid) {
    final ids =
        _members.where((m) => m.userId == uid).map((m) => m.serverId).toSet();
    return _servers
        .where((s) => ids.contains(s.id) || s.ownerId == uid)
        .toList();
  }

  void setCustomStatus(String status, String activity) {
    final cleanStatus = status.trim();
    final cleanActivity = activity.trim();
    _currentUser = currentUser.copyWith(
      customStatus:
          cleanStatus.length > 80 ? cleanStatus.substring(0, 80) : cleanStatus,
      activity: cleanActivity.length > 80
          ? cleanActivity.substring(0, 80)
          : cleanActivity,
    );
    try {
      FirestoreService.setProfileExtras(
        customStatus: currentUser.customStatus,
        activity: currentUser.activity,
      );
    } catch (_) {}
    _saveToStorage();
    notifyListeners();
  }

  bool isFollowingServer(String serverId) =>
      _followedServerIds.contains(serverId);

  bool isChannelMuted(String channelId) => _mutedChannelIds.contains(channelId);

  String channelDraft(String channelId) => _channelDrafts[channelId] ?? '';

  GhostChannelMessage? get replyingTo => _replyingTo;

  bool get pushToTalk => _pushToTalk;

  /// online, busy, invisible
  String get presence => _presence;

  bool get alertsEnabled => _presence == 'online';

  Map<String, String> typingIn(String channelId) {
    final raw = _channelTyping[channelId];
    if (raw == null || raw.isEmpty) return const {};
    final now = DateTime.now();
    final fresh = <String, String>{};
    raw.forEach((uid, packed) {
      final split = packed.split('\n');
      if (split.length < 2) return;
      final at = DateTime.tryParse(split[0]);
      if (at == null || now.difference(at).inSeconds > 5) return;
      if (uid == currentUser.uid) return;
      fresh[uid] = split.sublist(1).join('\n');
    });
    return fresh;
  }

  List<GhostChannel> getChannels(String serverId) =>
      _channels.where((c) => c.serverId == serverId).toList()
        ..sort((a, b) => a.position.compareTo(b.position));

  List<GhostMember> getMembers(String serverId) =>
      _members.where((m) => m.serverId == serverId).toList();

  List<GhostRole> getRoles(String serverId) =>
      _roles.where((r) => r.serverId == serverId).toList();

  List<GhostBot> getBots(String serverId) =>
      _bots.where((b) => b.serverId == serverId).toList();

  bool isServerOwner(String serverId) {
    for (final s in _servers) {
      if (s.id == serverId) return s.ownerId == currentUser.uid;
    }
    return false;
  }

  // Ayarlar
  String _selectedTheme = 'Normal';
  bool _stealthMode = false;
  bool _desktopNotifications = true;
  bool _hasSeenIntro = false;
  bool _urlProtectionEnabled = true; // Kötü amaçlı bağlantı koruması
  bool _screenshotProtectionEnabled =
      false; // Ekran görüntüsü koruması (Android FLAG_SECURE)
  bool _watermarkingEnabled = false; // Görsel filigranı (LSB watermarking)
  bool _spamFilterEnabled = true; // Bot ve spam içerik filtresi
  bool _aiModerationEnabled = true; // Yapay zeka destekli aktif moderasyon
  bool _ephemeralDeliveryEnabled =
      false; // WhatsApp modu: teslim sonrası sunucudan sil
  CallP2PPolicy _callP2PPolicy = CallP2PPolicy.contacts; // Aramalarda IP koruma
  GroupInvitePolicy _groupInvitePolicy =
      GroupInvitePolicy.contacts; // Grup/kanal davet izni
  bool _messageSounds = true;
  double _chatFontSize = 14.5;
  double _micVolume = 85;
  double _speakerVolume = 90;
  bool _echoCancellation = true;
  bool _noiseSuppression = true;
  bool _autoGain = true;

  String get selectedTheme => _selectedTheme;
  bool get stealthMode => _stealthMode;
  bool get desktopNotifications => _desktopNotifications;
  bool get hasSeenIntro => _hasSeenIntro;
  bool get urlProtectionEnabled => _urlProtectionEnabled;
  bool get screenshotProtectionEnabled => _screenshotProtectionEnabled;
  bool get watermarkingEnabled => _watermarkingEnabled;
  bool get spamFilterEnabled => _spamFilterEnabled;
  bool get aiModerationEnabled => _aiModerationEnabled;
  bool get ephemeralDeliveryEnabled => _ephemeralDeliveryEnabled;
  CallP2PPolicy get callP2PPolicy => _callP2PPolicy;
  GroupInvitePolicy get groupInvitePolicy => _groupInvitePolicy;
  bool get messageSounds => _messageSounds;
  double get chatFontSize => _chatFontSize;
  double get micVolume => _micVolume;
  double get speakerVolume => _speakerVolume;
  double get micGain => (_micVolume / 100).clamp(0.0, 1.0);
  double get speakerGain => (_speakerVolume / 100).clamp(0.0, 1.0);
  bool get echoCancellation => _echoCancellation;
  bool get noiseSuppression => _noiseSuppression;
  bool get autoGain => _autoGain;

  Map<String, dynamic> get microphoneConstraints => {
        'echoCancellation': _echoCancellation,
        'noiseSuppression': _noiseSuppression,
        'autoGainControl': _autoGain,
      };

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

      // Sunucuları yükle (sahte olanları temizle). Bozuk bir kayıt listeyi silmez.
      final serversJson = prefs.getStringList('user_servers') ?? [];
      final loadedServers = <GhostServer>[];
      for (final s in serversJson) {
        try {
          final srv = GhostServer.fromJson(
              Map<String, dynamic>.from(jsonDecode(s) as Map));
          if (srv.id.isNotEmpty && !srv.id.startsWith('srv_topluyo_')) {
            loadedServers.add(srv);
          }
        } catch (_) {}
      }
      _servers
        ..clear()
        ..addAll(loadedServers);

      final channelsJson = prefs.getStringList('user_channels') ?? [];
      final loadedChannels = <GhostChannel>[];
      for (final c in channelsJson) {
        try {
          loadedChannels.add(GhostChannel.fromJson(
              Map<String, dynamic>.from(jsonDecode(c) as Map)));
        } catch (_) {}
      }
      _channels
        ..clear()
        ..addAll(loadedChannels);

      final membersJson = prefs.getStringList('user_members') ?? [];
      final loadedMembers = <GhostMember>[];
      for (final m in membersJson) {
        try {
          loadedMembers.add(GhostMember.fromJson(
              Map<String, dynamic>.from(jsonDecode(m) as Map)));
        } catch (_) {}
      }
      _members
        ..clear()
        ..addAll(loadedMembers);
      _restoreCommunityLedger(prefs.getString('community_ledger'));
      _followedServerIds
        ..clear()
        ..addAll(prefs.getStringList('followed_server_ids') ?? const []);
      _leftServerIds
        ..clear()
        ..addAll(prefs.getStringList('left_server_ids') ?? const []);
      final me = _currentUser?.uid ?? '';
      if (me.isNotEmpty) {
        _members.removeWhere((m) =>
            m.userId == me &&
            _leftServerIds.contains(m.serverId) &&
            !_followedServerIds.contains(m.serverId));
      }
      _mutedChannelIds
        ..clear()
        ..addAll(prefs.getStringList('muted_channel_ids') ?? const []);
      _channelDrafts.clear();
      final draftsRaw = prefs.getString('channel_drafts');
      if (draftsRaw != null) {
        try {
          final decoded = jsonDecode(draftsRaw);
          if (decoded is Map) {
            decoded.forEach((key, value) {
              _channelDrafts['$key'] = '$value';
            });
          }
        } catch (_) {}
      }
      _pushToTalk = prefs.getBool('push_to_talk') ?? false;
      _presence = prefs.getString('presence_mode') ?? 'online';
      if (_presence != 'busy' && _presence != 'invisible') _presence = 'online';
      if (_presence == 'invisible') _stealthMode = true;

      // Rolleri yükle
      final rolesJson = prefs.getStringList('user_roles') ?? [];
      _roles.clear();
      for (final r in rolesJson) {
        _roles.add(GhostRole.fromJson(jsonDecode(r)));
      }

      final botsJson = prefs.getStringList('server_bots') ?? [];
      _bots.clear();
      for (final b in botsJson) {
        final map = jsonDecode(b);
        if (map is Map<String, dynamic>) {
          _bots.add(GhostBot.fromJson(map));
        } else if (map is Map) {
          _bots.add(GhostBot.fromJson(Map<String, dynamic>.from(map)));
        }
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

      // Spam filtresi & gizlilik politikası ayarları
      _spamFilterEnabled = prefs.getBool('spam_filter_enabled') ?? true;
      _aiModerationEnabled = prefs.getBool('ai_moderation_enabled') ?? true;
      AiModerationService.instance.setEnabled(_aiModerationEnabled);
      _ephemeralDeliveryEnabled =
          prefs.getBool('ephemeral_delivery_enabled') ?? false;
      final savedP2p = prefs.getString('call_p2p_policy') ?? 'contacts';
      _callP2PPolicy = CallP2PPolicy.values.firstWhere(
        (e) => e.name == savedP2p,
        orElse: () => CallP2PPolicy.contacts,
      );
      final savedInvite = prefs.getString('group_invite_policy') ?? 'contacts';
      _groupInvitePolicy = GroupInvitePolicy.values.firstWhere(
        (e) => e.name == savedInvite,
        orElse: () => GroupInvitePolicy.contacts,
      );
      _messageSounds = prefs.getBool('message_sounds') ?? true;
      _chatFontSize =
          (prefs.getDouble('chat_font_size') ?? 14.5).clamp(12, 20).toDouble();
      _micVolume =
          (prefs.getDouble('mic_volume') ?? 85).clamp(0, 100).toDouble();
      _speakerVolume =
          (prefs.getDouble('speaker_volume') ?? 90).clamp(0, 100).toDouble();
      _echoCancellation = prefs.getBool('echo_cancellation') ?? true;
      _noiseSuppression = prefs.getBool('noise_suppression') ?? true;
      _autoGain = prefs.getBool('auto_gain') ?? true;

      // Tema ve Tanıtım Durumu
      final saved = prefs.getString('selected_theme') ?? 'Normal';
      _selectedTheme = AppColors.isLightThemeName(saved) ? 'Beyaz' : 'Normal';
      AppColors.setTheme(_selectedTheme);
      _hasSeenIntro = prefs.getBool('has_seen_intro') ?? false;

      notifyListeners();
      if (isAuthenticated) _onUserActive();
    } catch (e) {
      debugPrint('Storage yükleme hatası: $e');
    } finally {
      await CommunityDesk.instance.ensureLoaded();
      final me = _currentUser?.uid ?? '';
      if (me.isNotEmpty) {
        try {
          await CommunityDesk.instance.bindUser(me);
        } catch (e) {
          GhostErrorLog.instance.record(e);
        }
      }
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
        chatsMap[key] = val.map((msg) => msg.toStorageJson()).toList();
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
      await _writeCommunityLedger(prefs);
      await prefs.setStringList(
          'followed_server_ids', _followedServerIds.toList());
      await prefs.setStringList('left_server_ids', _leftServerIds.toList());
      await prefs.setStringList('muted_channel_ids', _mutedChannelIds.toList());
      await prefs.setString('channel_drafts', jsonEncode(_channelDrafts));
      await prefs.setBool('push_to_talk', _pushToTalk);
      await prefs.setString('presence_mode', _presence);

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

      await prefs.setStringList(
        'server_bots',
        _bots.map((b) => jsonEncode(b.toJson())).toList(),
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
      await prefs.setBool('ai_moderation_enabled', _aiModerationEnabled);
      await prefs.setBool(
          'ephemeral_delivery_enabled', _ephemeralDeliveryEnabled);
      await prefs.setString('call_p2p_policy', _callP2PPolicy.name);
      await prefs.setString('group_invite_policy', _groupInvitePolicy.name);
      await prefs.setBool('message_sounds', _messageSounds);
      await prefs.setDouble('chat_font_size', _chatFontSize);
      await prefs.setDouble('mic_volume', _micVolume);
      await prefs.setDouble('speaker_volume', _speakerVolume);
      await prefs.setBool('echo_cancellation', _echoCancellation);
      await prefs.setBool('noise_suppression', _noiseSuppression);
      await prefs.setBool('auto_gain', _autoGain);
      await prefs.setString('selected_theme', _selectedTheme);
      await prefs.setBool('has_seen_intro', _hasSeenIntro);
    } catch (e) {
      debugPrint('Storage kaydetme hatası: $e');
    }
  }

  // --- HESAP VE PROFİL İŞLEMLERİ ---
  /// Sunucuya özel takma ad ve özel rütbe adını yalnızca o sunucu için günceller.
  Future<void> updateMemberServerIdentity({
    required String serverId,
    required String userId,
    String? nickname,
    String? customRank,
  }) async {
    final idx = _members
        .indexWhere((m) => m.serverId == serverId && m.userId == userId);
    if (idx < 0) return;
    final cleanNick =
        nickname != null ? nickname.trim() : _members[idx].nickname;
    final cleanRank =
        customRank != null ? customRank.trim() : _members[idx].customRank;
    _members[idx] = _members[idx].copyWith(
      nickname: cleanNick,
      customRank: cleanRank,
    );
    _saveToStorage();
    notifyListeners();
    try {
      await FirestoreRest.setDoc(
        'server_members',
        '${serverId}_$userId',
        {
          'serverId': serverId,
          'userId': userId,
          'nickname': cleanNick,
          'customRank': cleanRank,
        },
        merge: true,
      );
    } catch (e) {
      debugPrint('updateMemberServerIdentity sync: $e');
    }
  }

  void setCurrentUser(GhostUserModel user) {
    _currentUser = user;
    _alertsSessionStartedAt = DateTime.now();
    _hasCompletedInitialSync = false;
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
    if (user.uid.isNotEmpty) {
      PushNotificationService.instance.bindCurrentUser(user.uid);
    }
  }

  // ── BULUT SENKRONIZASYONU ───────────────────────────────────────
  static const Duration _syncInterval = Duration(seconds: 15);
  static const Duration _pendingGrace = Duration(minutes: 2);
  Timer? _syncTimer;
  Timer? _messagePoll;
  StreamSubscription<List<Map<String, dynamic>>>? _notifWatch;
  bool _notifWatchPrimed = false;
  bool _foreground = true;
  bool _syncing = false;
  DateTime _alertsSessionStartedAt = DateTime.now();
  bool _hasCompletedInitialSync = false;
  bool get hasCompletedInitialSync => _hasCompletedInitialSync;
  Future<void>? _e2eeInitFuture;
  String _lastSyncSig = '';
  final Set<String> _cloudMsgIds = {};
  final Set<String> _heldMessageIds = {};
  final List<_PendingEncryptedSend> _e2eeOutbox = [];
  bool _messageRefreshing = false;
  final Set<String> _cloudNotifIds = {};

  Future<void> _awaitE2EEInit() async {
    final pending = _e2eeInitFuture;
    if (pending != null) {
      try {
        await pending;
      } catch (_) {}
    }
  }

  // ── PROFİL FOTOĞRAFI CACHE YÖNETİMİ ───────────────────────────────
  final Map<String, String> _userImageUrlCache =
      {}; // uid -> last known profileImageUrl
  final Map<String, Timer> _pendingCacheEvictions = {}; // uid -> debounce timer

  /// Dış widget'ların korumalı [notifyListeners] metodunu doğrudan çağırması
  /// yerine güvenli UI yenileme tetikleyicisi.
  void refreshUI() => notifyListeners();

  void setAppForeground(bool foreground) {
    _foreground = foreground;
    final uid = _currentUser?.uid;
    if (uid == null || uid.isEmpty) return;
    final visible = foreground && _presence != 'invisible';
    if (visible) {
      _currentUser =
          currentUser.copyWith(isOnline: true, lastSeen: DateTime.now());
    }
    FirestoreService.updateOnlineStatus(visible);
    if (foreground) {
      // Timers are throttled while Android is backgrounded; refresh social
      // data and retry FCM token registration as soon as the app resumes.
      unawaited(syncNow());
      unawaited(PushNotificationService.instance.bindCurrentUser(uid));
    }
  }

  void _onUserActive() {
    final uid = _currentUser?.uid;
    if (uid == null || uid.isEmpty) return;
    FirestoreService.restUid = uid;
    FirestoreService.updateOnlineStatus(
        _foreground && _presence != 'invisible');
    unawaited(FirestoreService.setPresence(_presence));
    late final Future<void> e2eeFuture;
    e2eeFuture = E2EEService.instance.init(uid).whenComplete(() {
      if (identical(_e2eeInitFuture, e2eeFuture)) {
        _e2eeInitFuture = null;
      }
    });
    _e2eeInitFuture = e2eeFuture;
    CallSignalingService.instance.init(uid, username: _currentUser?.username);
    _watchNotifications(uid);
    unawaited(_republishIfKeyRequested(uid));
    _syncTimer?.cancel();
    _lastSyncSig = '';
    () async {
      await _awaitE2EEInit();
      await _migrateLocalOnlyData(uid);
      await syncNow();
    }();
    _syncTimer = Timer.periodic(_syncInterval, (_) => syncNow());
    _messagePoll?.cancel();
    if (!FirestoreService.liveMessageStream) {
      _messagePoll = Timer.periodic(const Duration(seconds: 2), (_) {
        unawaited(refreshDirectMessages());
      });
    }
  }

  void _stopSync() {
    _syncTimer?.cancel();
    _syncTimer = null;
    _messagePoll?.cancel();
    _messagePoll = null;
    _notifWatch?.cancel();
    _notifWatch = null;
    _notifWatchPrimed = false;
    _e2eeInitFuture = null;
    FirestoreService.restUid = null;
  }

  Future<void> _republishIfKeyRequested(String uid) async {
    await _awaitE2EEInit();
    if (_currentUser?.uid != uid) return;
    try {
      final rows = await FirestoreService.fetchNotifications(uid);
      final pending = rows.any(
        (n) => n['type'] == 'e2ee_key_request' && n['isRead'] != true,
      );
      if (!pending) return;
      await E2EEService.instance.retryPublishPublicKey();
    } catch (e) {
      debugPrint('E2EE anahtar isteği kontrolü: $e');
    }
  }

  void _watchNotifications(String uid) {
    _notifWatch?.cancel();
    _notifWatchPrimed = false;
    _notifWatch = FirestoreService.watchNotifications(uid).listen((rows) {
      var changed = false;
      for (final n in rows) {
        final id = '${n['_docId'] ?? ''}';
        if (id.isEmpty || _notifications.any((item) => item.id == id)) continue;
        final item = GhostNotificationItem(
          id: id,
          title: '${n['title'] ?? ''}',
          body: '${n['body'] ?? ''}',
          type: '${n['type'] ?? 'system'}',
          timestamp: _dt(n['createdAt']),
          isRead: n['isRead'] == true,
          relatedUserUid: n['relatedUserUid'] as String?,
          relatedEntityId: n['relatedEntityId'] as String?,
        );
        _notifications.insert(0, item);
        changed = true;
        if (item.type == 'e2ee_key_request' && !item.isRead) {
          unawaited(E2EEService.instance.retryPublishPublicKey());
        }
        if (_notifWatchPrimed && !item.isRead && alertsEnabled) {
          unawaited(PushNotificationService.instance.showLocalAlert(
            title: item.title.isEmpty ? 'GHOST CHAT' : item.title,
            body: item.body,
          ));
        }
      }
      _notifWatchPrimed = true;
      if (!changed) return;
      _notifications.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      notifyListeners();
    });
  }

  /// Kullanıcının profil fotoğrafı değiştiğinde eski cache'i temizler.
  /// Debounce mekanizması ile hızlı değişikliklerde performans korunur.
  Future<void> evictUserImageCache(
      String uid, String? oldUrl, String? newUrl) async {
    if (oldUrl == newUrl) return;

    // Guard: Validate URLs before proceeding
    if (oldUrl == null || oldUrl.isEmpty) {
      // Only handle newUrl pre-caching if oldUrl is empty
      if (newUrl != null && newUrl.trim().isNotEmpty) {
        _pendingCacheEvictions[uid]?.cancel();
        _pendingCacheEvictions[uid] =
            Timer(const Duration(seconds: 2), () async {
          _pendingCacheEvictions.remove(uid);
          try {
            if (newUrl.startsWith('http://') || newUrl.startsWith('https://')) {
              await DefaultCacheManager().downloadFile(newUrl);
              debugPrint('✅ Pre-cached new profile image: $newUrl');
            }
            notifyListeners();
          } catch (e) {
            debugPrint('⚠️ Cache pre-load error for $uid: $e');
          }
        });
      }
      return;
    }

    // Pending işlemleri iptal et
    _pendingCacheEvictions[uid]?.cancel();

    // 2 saniye debounce
    _pendingCacheEvictions[uid] = Timer(const Duration(seconds: 2), () async {
      _pendingCacheEvictions.remove(uid);

      try {
        // Eski URL'i cache'den temizle
        if (oldUrl.trim().isNotEmpty) {
          if (oldUrl.startsWith('http://') || oldUrl.startsWith('https://')) {
            await DefaultCacheManager().removeFile(oldUrl);
            debugPrint('🗑️ Cache evicted for old profile image: $oldUrl');
          }
        }

        // Yeni URL'i pre-cache'le (opsiyonel, hızlı yüklenme için)
        if (newUrl != null && newUrl.trim().isNotEmpty) {
          if (newUrl.startsWith('http://') || newUrl.startsWith('https://')) {
            await DefaultCacheManager().downloadFile(newUrl);
            debugPrint('✅ Pre-cached new profile image: $newUrl');
          }
        }

        // UI'yi güncelle
        notifyListeners();
      } catch (e) {
        debugPrint('⚠️ Cache eviction error for $uid: $e');
      }
    });
  }

  static DateTime? _seen(dynamic v) {
    if (v == null) return null;
    if (v is DateTime) return v;
    if (v is String) return DateTime.tryParse(v);
    try {
      return (v as dynamic).toDate() as DateTime;
    } catch (_) {
      return null;
    }
  }

  static bool _liveOnline(Map<String, dynamic> m) {
    if ('${m['presence'] ?? ''}' == 'invisible') return false;
    if (m['isOnline'] != true) return false;
    final seen = _seen(m['lastSeen']);
    if (seen == null) return false;
    return DateTime.now().difference(seen) <= const Duration(seconds: 90);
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

  bool _shouldKeepServer(GhostServer server, String me) {
    if (server.ownerId == me) return true;
    if (_followedServerIds.contains(server.id)) return true;
    if (_leftServerIds.contains(server.id)) return false;
    return _members.any((m) => m.serverId == server.id && m.userId == me);
  }

  GhostServer _serverFromCloud(Map<String, dynamic> s) =>
      GhostServer.fromJson({
        ...s,
        'id': '${s['id'] ?? s['_docId'] ?? ''}',
        'createdAt': _dt(s['createdAt']),
      });

  GhostChannelMessage _channelMessageFromCloud(
      Map<String, dynamic> m, String id) {
    final rawReactions = m['reactions'];
    final reactions = <String, String>{};
    if (rawReactions is Map) {
      rawReactions.forEach((key, value) {
        reactions['$key'] = '$value';
      });
    }
    final created = m['createdAt'] ?? m['timestamp'];
    return GhostChannelMessage(
      id: id,
      channelId: '${m['channelId']}',
      senderUid: '${m['senderUid'] ?? ''}',
      senderUsername: '${m['senderUsername'] ?? 'hayalet'}',
      text: '${m['text'] ?? ''}',
      timestamp: _dt(created),
      replyToText: m['replyToText'] as String?,
      replyToSender: m['replyToSender'] as String?,
      reactions: reactions,
      pinned: m['pinned'] == true,
      editedAt: DateTime.tryParse('${m['editedAt'] ?? ''}'),
      threadId: '${m['threadId'] ?? ''}',
      forwardFrom: '${m['forwardFrom'] ?? ''}',
    );
  }

  void _restoreCommunityLedger(String? raw) {
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final servers = decoded['servers'];
      if (servers is List) {
        for (final item in servers) {
          if (item is! Map) continue;
          final server = GhostServer.fromJson(Map<String, dynamic>.from(item));
          if (server.id.isEmpty || _servers.any((s) => s.id == server.id)) {
            continue;
          }
          _servers.add(server);
        }
      }
      final channels = decoded['channels'];
      if (channels is List) {
        for (final item in channels) {
          if (item is! Map) continue;
          final channel =
              GhostChannel.fromJson(Map<String, dynamic>.from(item));
          if (channel.id.isEmpty || _channels.any((c) => c.id == channel.id)) {
            continue;
          }
          _channels.add(channel);
        }
      }
      final members = decoded['members'];
      if (members is List) {
        for (final item in members) {
          if (item is! Map) continue;
          final member = GhostMember.fromJson(Map<String, dynamic>.from(item));
          if (_members.any((m) =>
              m.serverId == member.serverId && m.userId == member.userId)) {
            continue;
          }
          _members.add(member);
        }
      }
    } catch (_) {}
  }

  Future<void> _writeCommunityLedger(SharedPreferences prefs) async {
    final me = _currentUser?.uid ?? '';
    final kept = _servers.where((s) => _shouldKeepServer(s, me)).toList();
    if (kept.isEmpty && !_allowEmptyLedger) return;
    _allowEmptyLedger = false;
    final ids = kept.map((s) => s.id).toSet();
    final payload = {
      'servers': kept.map((s) => s.toJson()).toList(),
      'channels': _channels
          .where((c) => ids.contains(c.serverId))
          .map((c) => c.toJson())
          .toList(),
      'members': _members
          .where((m) => ids.contains(m.serverId) && m.userId == me)
          .map((m) => m.toJson())
          .toList(),
    };
    await prefs.setString('community_ledger', jsonEncode(payload));
  }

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
      isOnline: _liveOnline(m),
      lastSeen: _seen(m['lastSeen']),
      followersCount: _int(m['followersCount']),
      followingCount: _int(m['followingCount']),
      postsCount: _int(m['postsCount']),
      isVerified: m['isVerified'] == true,
      badge: '${m['badge'] ?? ''}',
      bannerFlag: '${m['bannerFlag'] ?? ''}',
      isBanned: m['isBanned'] == true,
      banReason: '${m['banReason'] ?? ''}',
      presence: '${m['presence'] ?? 'online'}',
      customStatus: '${m['customStatus'] ?? ''}',
      activity: '${m['activity'] ?? ''}',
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
            world: c.world,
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
    if (_syncing ||
        _messageRefreshing ||
        !isAuthenticated ||
        FirestoreRest.isQuotaBlocked) {
      return;
    }
    _syncing = true;
    try {
      await _awaitE2EEInit();
      if (!isAuthenticated || FirestoreRest.isQuotaBlocked) return;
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
        final bool wasRawEncrypted = E2EEService.isEncrypted(rawMsgText);
        final bool msgIsEncrypted;
        if (wasRawEncrypted) {
          msgIsEncrypted = true;
        } else if (m['isEncrypted'] is bool) {
          msgIsEncrypted = m['isEncrypted'] as bool;
        } else if (rawMsgText.isNotEmpty && rawMsgText != GhostView.tombstone) {
          msgIsEncrypted = false;
        } else {
          msgIsEncrypted = true;
        }
        String msgText;
        if (wasRawEncrypted) {
          try {
            msgText = await E2EEService.instance.decrypt(
              rawMsgText,
              senderUid: sender,
              receiverUid: receiver,
            );
            if (E2EEService.isEncrypted(msgText) || msgText.isEmpty) {
              msgText = '🔒 Şifreli mesaj çözülemedi';
            }
          } catch (_) {
            msgText = '🔒 Şifreli mesaj çözülemedi';
          }
        } else {
          msgText = rawMsgText;
        }
        final life = '${m['ghostLife'] ?? ''}';
        final openedAt = DateTime.tryParse('${m['ghostOpenedAt'] ?? ''}');
        final expiresAt = DateTime.tryParse('${m['ghostExpiresAt'] ?? ''}');
        final spent = GhostView.spent(
          life: life,
          text: msgText,
          openedAt: openedAt,
          expiresAt: expiresAt,
        );
        final visibleText = spent ? GhostView.tombstone : msgText;
        final imgUrl = spent
            ? null
            : (m['mediaUrl'] as String? ?? m['imageUrl'] as String?);
        final isRead = m['isRead'] == true;

        // Karşıdan gelen yepyeni okunmamış mesaj için masaüstü bildirimi tetikle
        // (İlk senkronizasyonda ve oturum açılmadan önceki eski mesajlarda asla bildirim çalma)
        final msgCreatedAt = _dt(m['createdAt']);
        final isAfterLogin = msgCreatedAt.isAfter(
            _alertsSessionStartedAt.subtract(const Duration(seconds: 5)));
        if (sender != me &&
            !isRead &&
            _hasCompletedInitialSync &&
            isAfterLogin) {
          final isAlreadyKnown =
              _chatMessages[other]?.any((x) => x.id == id) ?? false;
          if (!isAlreadyKnown) {
            final senderName = '${m['senderUsername'] ?? 'Bir Hayalet'}';
            final notifBody = GhostView.isLife(life)
                ? 'Tek bakışlık bir gönderi'
                : (visibleText.isNotEmpty
                    ? visibleText
                    : (imgUrl != null
                        ? '📷 Bir fotoğraf gönderdi'
                        : 'Yeni bir mesajın var'));
            if (alertsEnabled) {
              DesktopNotificationService.showNotification(
                title: '💬 $senderName',
                body: notifBody,
              );
            }
          }
        }

        newMsgIds.add(id);
        final stored = GhostChatMessage(
          id: id,
          senderUid: sender,
          receiverUid: receiver,
          text: visibleText,
          imageUrl: imgUrl,
          audioDataUri: spent ? null : m['audioDataUri'] as String?,
          audioDurationSec:
              spent ? null : (m['audioDurationSec'] as num?)?.toInt(),
          timestamp: _dt(m['createdAt']),
          isRead: isRead,
          isEncrypted: msgIsEncrypted,
          ghostLife: life,
          ghostExpiresAt: expiresAt,
          ghostOpenedAt: openedAt ?? (spent ? DateTime.now() : null),
        );
        newChats.putIfAbsent(other, () => []).add(stored);
        if (spent && GhostView.isLife(life) && msgText != GhostView.tombstone) {
          unawaited(FirestoreService.consumeGhostMessage(id));
        }
      }
      _chatMessages.forEach((other, list) {
        for (final m in list) {
          if (!newMsgIds.contains(m.id) &&
              (now.difference(m.timestamp) < _pendingGrace ||
                  _heldMessageIds.contains(m.id))) {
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
          isOnline: _liveOnline(uMap),
          lastSeen: _seen(uMap['lastSeen']),
          followersCount: _int(uMap['followersCount']),
          followingCount: _int(uMap['followingCount']),
          postsCount: _int(uMap['postsCount']),
          isVerified: uMap['isVerified'] == true,
          badge: '${uMap['badge'] ?? ''}',
          bannerFlag: '${uMap['bannerFlag'] ?? ''}',
          isBanned: uMap['isBanned'] == true,
          banReason: '${uMap['banReason'] ?? ''}',
          presence: '${uMap['presence'] ?? 'online'}',
          customStatus: '${uMap['customStatus'] ?? ''}',
          activity: '${uMap['activity'] ?? ''}',
        );
        final existingIdx = _allUsers.indexWhere((x) => x.uid == u.uid);
        if (existingIdx >= 0) {
          // Profil fotoğrafı değişikliğini kontrol et
          final oldUser = _allUsers[existingIdx];
          if (oldUser.profileImageUrl != u.profileImageUrl) {
            evictUserImageCache(
                u.uid, oldUser.profileImageUrl, u.profileImageUrl);
          }
          _allUsers[existingIdx] = u;
        } else {
          _allUsers.add(u);
          // İlk kez eklenen kullanıcı için cache'i kaydet
          if (u.profileImageUrl != null) {
            _userImageUrlCache[u.uid] = u.profileImageUrl!;
          }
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

      if (_foreground && _presence != 'invisible') {
        FirestoreService.updateOnlineStatus(true);
      }

      // Platformdaki diğer kullanıcıları ve özellikle ÇEVRİM İÇİ olanları getir
      try {
        final onlinePlatformUsers =
            await FirestoreService.fetchOnlineUsers(limit: 100);
        final recentPlatformUsers =
            await FirestoreService.fetchRecentUsers(limit: 60);

        final Map<String, Map<String, dynamic>> combinedUsers = {};
        for (final u in recentPlatformUsers) {
          final uid = '${u['uid'] ?? ''}';
          if (uid.isNotEmpty) combinedUsers[uid] = u;
        }
        for (final u in onlinePlatformUsers) {
          final uid = '${u['uid'] ?? ''}';
          if (uid.isNotEmpty) combinedUsers[uid] = u;
        }

        for (final uMap in combinedUsers.values) {
          final uUid = '${uMap['uid'] ?? ''}';
          if (uUid.isEmpty || uUid == me) continue;
          final existingIdx = _allUsers.indexWhere((x) => x.uid == uUid);
          final isUserOnline = _liveOnline(uMap);
          final userLastSeen = _seen(uMap['lastSeen']);

          final newUser = GhostUserModel(
            uid: uUid,
            username: '${uMap['username'] ?? 'kullanici'}',
            fullName: '${uMap['fullName'] ?? uMap['username'] ?? 'Kullanıcı'}',
            email: '${uMap['email'] ?? ''}',
            profileImageUrl: uMap['profileImageUrl'] as String?,
            bio: '${uMap['bio'] ?? ''}',
            isOnline: isUserOnline,
            lastSeen: userLastSeen,
            followersCount: _int(uMap['followersCount']),
            followingCount: _int(uMap['followingCount']),
            postsCount: _int(uMap['postsCount']),
            isVerified: uMap['isVerified'] == true,
            badge: '${uMap['badge'] ?? ''}',
            bannerFlag: '${uMap['bannerFlag'] ?? ''}',
            isBanned: uMap['isBanned'] == true,
            banReason: '${uMap['banReason'] ?? ''}',
            presence: '${uMap['presence'] ?? 'online'}',
            customStatus: '${uMap['customStatus'] ?? ''}',
            activity: '${uMap['activity'] ?? ''}',
          );
          if (existingIdx >= 0) {
            // Profil fotoğrafı değişikliğini kontrol et
            final oldUser = _allUsers[existingIdx];
            if (oldUser.profileImageUrl != newUser.profileImageUrl) {
              evictUserImageCache(newUser.uid, oldUser.profileImageUrl,
                  newUser.profileImageUrl);
            }
            _allUsers[existingIdx] = newUser;
          } else {
            _allUsers.add(newUser);
            // İlk kez eklenen kullanıcı için cache'i kaydet
            if (newUser.profileImageUrl != null) {
              _userImageUrlCache[newUser.uid] = newUser.profileImageUrl!;
            }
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
      try {
        final memberships = await FirestoreRest.query(
          'server_members',
          where: [
            ['userId', '==', me],
          ],
          limit: 200,
        );
        for (final row in memberships) {
          final sid = '${row['serverId'] ?? ''}';
          if (sid.isEmpty || serverIds.contains(sid)) continue;
          final doc = await FirestoreRest.getDoc('servers', sid);
          if (doc == null) continue;
          cloudServers.add(doc);
          serverIds.add(sid);
        }
        final follows = await FirestoreRest.query(
          'server_follows',
          where: [
            ['uid', '==', me],
          ],
          limit: 200,
        );
        for (final row in follows) {
          final sid = '${row['serverId'] ?? ''}';
          if (sid.isNotEmpty) _followedServerIds.add(sid);
        }
      } catch (_) {}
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

      final incomingServers = cloudServers
          .map(_serverFromCloud)
          .where((s) => s.id.isNotEmpty && !s.id.startsWith('srv_topluyo_'))
          .toList();
      final newServers = ServerKeep.merge<GhostServer>(
        incoming: incomingServers,
        previous:
            _servers.where((s) => !s.id.startsWith('srv_topluyo_')).toList(),
        idOf: (s) => s.id,
        keepPrevious: (s) => _shouldKeepServer(s, me),
      );
      final keptServerIds = newServers
          .where((s) => _shouldKeepServer(s, me))
          .map((s) => s.id)
          .toSet();

      final incomingChannels = channelsRaw
          .map((c) => GhostChannel(
                id: '${c['_docId']}',
                serverId: '${c['serverId'] ?? ''}',
                name: '${c['name'] ?? 'kanal'}',
                type: '${c['type'] ?? 'text'}',
                position: _int(c['position']),
                world: '${c['world'] ?? ''}',
              ))
          .toList();
      final newChannels = ServerKeep.mergeChildren<GhostChannel>(
        incoming: incomingChannels,
        previous: _channels,
        idOf: (c) => c.id,
        parentOf: (c) => c.serverId,
        keptParents: keptServerIds,
      );

      final incomingMembers = membersRaw
          .map((m) => GhostMember(
                userId: '${m['userId'] ?? ''}',
                serverId: '${m['serverId'] ?? ''}',
                nickname: '${m['nickname'] ?? ''}',
                customRank: '${m['customRank'] ?? ''}',
                roleIds: ((m['roleIds'] as List?) ?? const [])
                    .map((e) => '$e')
                    .toList(),
                joinedAt: _dt(m['joinedAt']),
              ))
          .toList();
      final newMembers = ServerKeep.mergeChildren<GhostMember>(
        incoming: incomingMembers,
        previous: _members,
        idOf: (m) => '${m.serverId}_${m.userId}',
        parentOf: (m) => m.serverId,
        keptParents: keptServerIds,
      );
      for (final s in newServers) {
        if (_leftServerIds.contains(s.id)) continue;
        final wasMine = s.ownerId == me ||
            _members.any((m) => m.serverId == s.id && m.userId == me);
        if (!wasMine) continue;
        if (newMembers.any((m) => m.serverId == s.id && m.userId == me)) {
          continue;
        }
        newMembers.add(GhostMember(
          userId: me,
          serverId: s.id,
          nickname: '',
          roleIds: s.ownerId == me ? const ['owner'] : const [],
          joinedAt: s.createdAt,
        ));
        unawaited(FirestoreService.joinServer(serverId: s.id, userId: me));
      }

      final newChMsgs = <String, List<GhostChannelMessage>>{};
      final chMsgIds = <String>{};
      for (final m in chMsgsRaw) {
        final id = '${m['_docId']}';
        chMsgIds.add(id);
        newChMsgs
            .putIfAbsent('${m['channelId']}', () => [])
            .add(_channelMessageFromCloud(m, id));
      }
      final cloudChannelsWithMessages =
          chMsgsRaw.map((m) => '${m['channelId']}').toSet();
      _channelMessages.forEach((chId, list) {
        final cloudHas = cloudChannelsWithMessages.contains(chId);
        for (final m in list) {
          if (chMsgIds.contains(m.id)) continue;
          if (!cloudHas || now.difference(m.timestamp) < _pendingGrace) {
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
      if (alertsEnabled && _hasCompletedInitialSync) {
        for (final n in mergedNotifs) {
          if (n.isRead || n.type != 'mention') continue;
          if (!n.timestamp.isAfter(
              _alertsSessionStartedAt.subtract(const Duration(seconds: 5)))) {
            continue;
          }
          if (_notifications.any((old) => old.id == n.id)) continue;
          final channelId = n.relatedEntityId ?? '';
          if (channelId.isNotEmpty && isChannelMuted(channelId)) continue;
          DesktopNotificationService.showNotification(
            title: n.title,
            body: n.body,
          );
        }
      }
      _hasCompletedInitialSync = true;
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

      // ── Küresel duyurular ──
      List<GhostAnnouncement> cloudAnns = const [];
      try {
        final rawAnns = await FirestoreService.fetchAnnouncements(limit: 10);
        cloudAnns = rawAnns
            .map((a) => GhostAnnouncement.fromJson(a))
            .where((a) => a.title.isNotEmpty || a.body.isNotEmpty)
            .toList();
      } catch (_) {}
      if (cloudAnns.isNotEmpty) {
        _announcements
          ..clear()
          ..addAll(cloudAnns);
      }

      if (_currentUser != null) {
        _currentUser = _currentUser!.copyWith(
          postsCount: _posts.where((p) => p.authorUid == me).length,
        );
      }
      _saveToStorage();
      notifyListeners();
      await _flushE2eeOutbox();
    } catch (e) {
      debugPrint('Bulut senkronizasyon hatası: $e');
    } finally {
      _syncing = false;
    }
  }

  /// Masaüstünde yerel dinleyici yoktur. Gelen mesajları kısa aralıkla çeker.
  Future<void> refreshDirectMessages() async {
    if (_messageRefreshing ||
        _syncing ||
        !_foreground ||
        !isAuthenticated ||
        FirestoreRest.isQuotaBlocked ||
        FirestoreService.liveMessageStream) {
      return;
    }
    _messageRefreshing = true;
    try {
      await _awaitE2EEInit();
      final me = _currentUser?.uid;
      if (me == null || !isAuthenticated) return;
      final cloudMsgs = await FirestoreService.fetchUserMessages(me);
      var changed = false;
      for (final m in cloudMsgs) {
        final sender = '${m['senderUid'] ?? ''}';
        final receiver = '${m['receiverUid'] ?? ''}';
        final other = sender == me ? receiver : sender;
        if (other.isEmpty) continue;
        final id = '${m['_docId']}';
        if (_chatMessages[other]?.any((x) => x.id == id) ?? false) continue;
        final rawMsgText = '${m['messageText'] ?? m['text'] ?? ''}';
        final wasRawEncrypted = E2EEService.isEncrypted(rawMsgText);
        String msgText = rawMsgText;
        if (wasRawEncrypted) {
          try {
            msgText = await E2EEService.instance.decrypt(
              rawMsgText,
              senderUid: sender,
              receiverUid: receiver,
            );
            if (E2EEService.isEncrypted(msgText) || msgText.isEmpty) {
              msgText = '🔒 Şifreli mesaj çözülemedi';
            }
          } catch (_) {
            msgText = '🔒 Şifreli mesaj çözülemedi';
          }
        }
        final life = '${m['ghostLife'] ?? ''}';
        final openedAt = DateTime.tryParse('${m['ghostOpenedAt'] ?? ''}');
        final expiresAt = DateTime.tryParse('${m['ghostExpiresAt'] ?? ''}');
        final spent = GhostView.spent(
          life: life,
          text: msgText,
          openedAt: openedAt,
          expiresAt: expiresAt,
        );
        final visibleText = spent ? GhostView.tombstone : msgText;
        final imgUrl = spent
            ? null
            : (m['mediaUrl'] as String? ?? m['imageUrl'] as String?);
        final stored = GhostChatMessage(
          id: id,
          senderUid: sender,
          receiverUid: receiver,
          text: visibleText,
          imageUrl: imgUrl,
          audioDataUri: spent ? null : m['audioDataUri'] as String?,
          audioDurationSec:
              spent ? null : (m['audioDurationSec'] as num?)?.toInt(),
          timestamp: _dt(m['createdAt']),
          isRead: m['isRead'] == true,
          isEncrypted: wasRawEncrypted || m['isEncrypted'] == true,
          ghostLife: life,
          ghostExpiresAt: expiresAt,
          ghostOpenedAt: openedAt ?? (spent ? DateTime.now() : null),
        );
        _chatMessages.putIfAbsent(other, () => []).add(stored);
        changed = true;
        if (sender != me &&
            m['isRead'] != true &&
            _hasCompletedInitialSync &&
            alertsEnabled) {
          final senderName = '${m['senderUsername'] ?? 'Bir Hayalet'}';
          DesktopNotificationService.showNotification(
            title: '💬 $senderName',
            body: GhostView.isLife(life)
                ? 'Tek bakışlık bir gönderi'
                : (visibleText.isNotEmpty
                    ? visibleText
                    : (imgUrl != null ? '📷 Bir fotoğraf gönderdi' : 'Yeni bir mesajın var')),
          );
        }
      }
      if (changed) {
        for (final list in _chatMessages.values) {
          list.sort((a, b) => a.timestamp.compareTo(b.timestamp));
        }
        _saveToStorage();
        notifyListeners();
      }
      await _flushE2eeOutbox();
    } catch (e) {
      debugPrint('Mesaj yenileme hatası: $e');
    } finally {
      _messageRefreshing = false;
    }
  }

  Future<void> _flushE2eeOutbox() async {
    if (_e2eeOutbox.isEmpty || !isAuthenticated) return;
    final me = _currentUser?.uid;
    if (me == null) return;
    final pending = List<_PendingEncryptedSend>.of(_e2eeOutbox);
    for (final item in pending) {
      try {
        await _awaitE2EEInit();
        var wireText = item.text;
        if (item.text.isNotEmpty) {
          wireText = await E2EEService.instance.encryptFor(
            item.receiverUid,
            item.text,
            allowPlaintextIfPeerUnregistered: true,
          );
          if (!E2EEService.isEncrypted(wireText)) continue;
        }
        final sentEncrypted = item.text.isNotEmpty
            ? E2EEService.isEncrypted(wireText)
            : E2EEService.instance.isReady;
        await FirestoreService.sendMessage(
          id: item.id,
          receiverUid: item.receiverUid,
          messageText: wireText,
          mediaUrl: item.imageUrl,
          audioDataUri: item.audioDataUri,
          audioDurationSec: item.audioDurationSec,
          replyToId: item.replyToId,
          replyToText: (item.replyToText != null &&
                  item.replyToText!.isNotEmpty &&
                  sentEncrypted)
              ? '🔒 Şifreli mesaj'
              : item.replyToText,
          replyToSender: item.replyToSender,
          senderUid: me,
          senderUsername: currentUser.username,
          ghostLife: item.ghostLife,
          ghostExpiresAt: item.expires,
          isEncrypted: sentEncrypted,
        );
        _e2eeOutbox.removeWhere((p) => p.id == item.id);
        _heldMessageIds.remove(item.id);
        unawaited(PushNotificationService.instance.sendPushToUser(
          targetUid: item.receiverUid,
          fromUid: me,
          title: '@${currentUser.username}',
          body: item.ghostLife.isNotEmpty
              ? 'Tek bakışlık bir gönderi'
              : '🔒 Yeni şifreli mesaj',
        ));
      } catch (_) {}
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
    PushNotificationService.instance.unbind();
    _stopSync();
    _currentUser = null;
    _searchUserCache.clear();
    FirestoreService.clearSearchCache();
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
      _e2eeInitFuture = null;
      _savedAccounts.clear();
      _posts.clear();
      _notifications.clear();
      _chatMessages.clear();
      _allUsers.clear();
      _registeredUsers.clear();
      _searchUserCache.clear();
      FirestoreService.clearSearchCache();
      _servers.clear();
      _channels.clear();
      _members.clear();
      _followedServerIds.clear();
      _leftServerIds.clear();
      _allowEmptyLedger = true;
      _roles.clear();
      _bots.clear();
      _channelMessages.clear();
      notifyListeners();
    } catch (e) {
      debugPrint('clearAllData error: $e');
    }
  }

  void updateTheme(String theme) {
    _selectedTheme = AppColors.isLightThemeName(theme) ? 'Beyaz' : 'Normal';
    AppColors.setTheme(_selectedTheme);
    _saveToStorage();
    notifyListeners();
  }

  void toggleStealthMode(bool val) {
    setPresence(val ? 'invisible' : 'online');
  }

  void setPresence(String mode) {
    if (mode != 'busy' && mode != 'invisible') mode = 'online';
    _presence = mode;
    _stealthMode = mode == 'invisible';
    if (_currentUser != null) {
      _currentUser = _currentUser!.copyWith(
        isOnline: mode != 'invisible',
        presence: mode,
      );
    }
    unawaited(FirestoreService.updateOnlineStatus(mode != 'invisible'));
    unawaited(FirestoreService.setPresence(mode));
    _saveToStorage();
    notifyListeners();
  }

  void setPushToTalk(bool value) {
    _pushToTalk = value;
    _saveToStorage();
    notifyListeners();
  }

  void setChannelDraft(String channelId, String text) {
    final clean = text.trimRight();
    if (clean.isEmpty) {
      _channelDrafts.remove(channelId);
    } else {
      _channelDrafts[channelId] = text;
    }
    _saveToStorage();
  }

  void setReplyingTo(GhostChannelMessage? message) {
    _replyingTo = message;
    notifyListeners();
  }

  void toggleFollowServer(String serverId) {
    final me = currentUser.uid;
    if (_followedServerIds.contains(serverId)) {
      _followedServerIds.remove(serverId);
    } else {
      _followedServerIds.add(serverId);
      _leftServerIds.remove(serverId);
    }
    _allowEmptyLedger = _servers.where((s) => _shouldKeepServer(s, me)).isEmpty;
    unawaited(FirestoreService.setServerFollow(
      serverId: serverId,
      follow: _followedServerIds.contains(serverId),
    ));
    _saveToStorage();
    notifyListeners();
  }

  void toggleChannelMute(String channelId) {
    if (!_mutedChannelIds.add(channelId)) {
      _mutedChannelIds.remove(channelId);
    }
    _saveToStorage();
    notifyListeners();
  }

  void toggleChannelReaction(String channelId, String messageId, String emoji) {
    final list = _channelMessages[channelId];
    if (list == null) return;
    final index = list.indexWhere((m) => m.id == messageId);
    if (index < 0) return;
    final uid = currentUser.uid;
    final next = Map<String, String>.from(list[index].reactions);
    if (next[uid] == emoji) {
      next.remove(uid);
    } else {
      next[uid] = emoji;
    }
    list[index] = list[index].copyWith(reactions: next);
    unawaited(FirestoreService.updateChannelMessage(messageId, {
      'reactions': next,
    }));
    _saveToStorage();
    notifyListeners();
  }

  void togglePinChannelMessage(String channelId, String messageId) {
    final list = _channelMessages[channelId];
    if (list == null) return;
    final index = list.indexWhere((m) => m.id == messageId);
    if (index < 0) return;
    final next = !list[index].pinned;
    list[index] = list[index].copyWith(pinned: next);
    unawaited(FirestoreService.updateChannelMessage(messageId, {
      'pinned': next,
    }));
    _saveToStorage();
    notifyListeners();
  }

  void setChannelTyping(String channelId, String text) {
    final uid = currentUser.uid;
    if (uid.isEmpty) return;
    final name = currentUser.username.isNotEmpty
        ? currentUser.username
        : currentUser.fullName;
    _channelTyping.putIfAbsent(channelId, () => {});
    if (text.trim().isEmpty) {
      _channelTyping[channelId]?.remove(uid);
    } else {
      _channelTyping[channelId]![uid] =
          '${DateTime.now().toIso8601String()}\n$name';
    }
    _typingSend?.cancel();
    final active = text.trim().isNotEmpty;
    _typingSend = Timer(const Duration(milliseconds: 450), () {
      unawaited(FirestoreService.setChannelTyping(
        channelId: channelId,
        uid: uid,
        name: name,
        active: active,
      ));
    });
    notifyListeners();
  }

  Timer? _typingSend;

  void noteRemoteTyping(
      String channelId, String uid, String name, DateTime at) {
    if (uid == currentUser.uid) return;
    _channelTyping.putIfAbsent(channelId, () => {});
    _channelTyping[channelId]![uid] = '${at.toIso8601String()}\n$name';
    notifyListeners();
  }

  void toggleNotifications(bool val) {
    _desktopNotifications = val;
    _saveToStorage();
    notifyListeners();
  }

  void setMessageSounds(bool val) {
    _messageSounds = val;
    _saveToStorage();
    notifyListeners();
  }

  void setChatFontSize(double value) {
    _chatFontSize = value.clamp(12, 20).toDouble();
    _saveToStorage();
    notifyListeners();
  }

  void setMicVolume(double value) {
    _micVolume = value.clamp(0, 100).toDouble();
    _saveToStorage();
    notifyListeners();
  }

  void setSpeakerVolume(double value) {
    _speakerVolume = value.clamp(0, 100).toDouble();
    _saveToStorage();
    notifyListeners();
  }

  void setEchoCancellation(bool val) {
    _echoCancellation = val;
    _saveToStorage();
    notifyListeners();
  }

  void setNoiseSuppression(bool val) {
    _noiseSuppression = val;
    _saveToStorage();
    notifyListeners();
  }

  void setAutoGain(bool val) {
    _autoGain = val;
    _saveToStorage();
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

  void toggleAiModeration(bool val) {
    _aiModerationEnabled = val;
    AiModerationService.instance.setEnabled(val);
    _saveToStorage();
    notifyListeners();
  }

  void toggleEphemeralDelivery(bool val) {
    _ephemeralDeliveryEnabled = val;
    _saveToStorage();
    notifyListeners();
  }

  void setCallP2PPolicy(CallP2PPolicy policy) {
    _callP2PPolicy = policy;
    _saveToStorage();
    notifyListeners();
  }

  void setGroupInvitePolicy(GroupInvitePolicy policy) {
    _groupInvitePolicy = policy;
    _saveToStorage();
    notifyListeners();
  }

  /// Aramalarda karşı tarafın IP adresimizi görmesini engellemek için
  /// sunucu rölesi (TURN / LiveKit SFU) zorlanmalı mı?
  bool shouldForceRelayForPeer(String peerUid) {
    switch (_callP2PPolicy) {
      case CallP2PPolicy.nobody:
        return true;
      case CallP2PPolicy.contacts:
        if (peerUid.isEmpty) return true;
        return !isFollowing(peerUid) && !isMutualFollow(peerUid);
      case CallP2PPolicy.everyone:
        return false;
    }
  }

  /// Belirtilen kullanıcı bizi bir gruba veya kanala davet edebilir mi?
  bool canBeInvitedToGroupBy(String inviterUid) {
    if (inviterUid == currentUser.uid) return true;
    switch (_groupInvitePolicy) {
      case GroupInvitePolicy.nobody:
        return false;
      case GroupInvitePolicy.contacts:
        if (inviterUid.isEmpty) return false;
        return isFollowing(inviterUid) || isMutualFollow(inviterUid);
      case GroupInvitePolicy.everyone:
        return true;
    }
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

  String sendDirectMessage(
    String receiverUid,
    String text, {
    String? imageUrl,
    String? audioDataUri,
    int? audioDurationSec,
    String? replyToId,
    String? replyToText,
    String? replyToSender,
    String? messageIdOverride,
    String ghostLife = '',
  }) {
    if (currentUser.isBanned) {
      throw Exception(
          'Hesabınız askıya alınmıştır. Sebep: ${currentUser.banReason}');
    }

    final sanitized = InputSanitizer.sanitizeMessage(text);
    final hasImage = imageUrl != null && imageUrl.isNotEmpty;
    final hasAudio = audioDataUri != null && audioDataUri.isNotEmpty;
    if (sanitized.isEmpty && !hasImage && !hasAudio) return '';

    final life = GhostView.isLife(ghostLife) ? ghostLife : '';
    final expires =
        life.isEmpty ? null : GhostView.deadline(life, DateTime.now());
    final msg = GhostChatMessage(
      id: messageIdOverride ?? 'msg_${DateTime.now().millisecondsSinceEpoch}',
      senderUid: currentUser.uid,
      receiverUid: receiverUid,
      text: sanitized,
      imageUrl: imageUrl,
      audioDataUri: audioDataUri,
      audioDurationSec: audioDurationSec,
      replyToId: replyToId,
      replyToText: replyToText,
      replyToSender: replyToSender,
      timestamp: DateTime.now(),
      isRead: false,
      ghostLife: life,
      ghostExpiresAt: expires,
    );

    if (!_chatMessages.containsKey(receiverUid)) {
      _chatMessages[receiverUid] = [];
    }
    _chatMessages[receiverUid]!.add(msg);

    // Firestore'a E2EE ile şifrelenmiş olarak gönder + Push tetikle
    lastSendFuture = () async {
      await _awaitE2EEInit();
      var wireAudio = audioDataUri;
      if (wireAudio != null && wireAudio.startsWith('data:audio/')) {
        final uploaded = await MediaService.uploadAudioDataUri(wireAudio);
        if (uploaded != wireAudio) {
          wireAudio = uploaded;
          final localList = _chatMessages[receiverUid];
          final idx = localList?.indexWhere((m) => m.id == msg.id) ?? -1;
          if (localList != null && idx >= 0) {
            localList[idx] = localList[idx].copyWith(audioDataUri: uploaded);
          }
        }
      }
      if (wireAudio != null &&
          wireAudio.startsWith('data:') &&
          wireAudio.length > 500000) {
        _emitDirectMessageError(
            'Ses kaydı yüklenemedi. Bağlantıyı kontrol edip tekrar dene.');
        final list = _chatMessages[receiverUid];
        list?.removeWhere((m) => m.id == msg.id);
        if (list != null && list.isEmpty) _chatMessages.remove(receiverUid);
        _saveToStorage();
        notifyListeners();
        return false;
      }
      String wireText = sanitized;
      if (E2EEService.instance.isReady) {
        try {
          if (sanitized.isNotEmpty) {
            wireText = await E2EEService.instance.encryptFor(
              receiverUid,
              sanitized,
              allowPlaintextIfPeerUnregistered: true,
            );
          } else if (E2EEService.instance.hasUnverifiedKeyChange(receiverUid)) {
            throw E2EEException(
                'Karşı tarafın ($receiverUid) güvenlik anahtarı değişti. Güvenlik numarasını doğrulayıp onaylayın.');
          }
        } catch (e) {
          debugPrint('🚨 E2EE gönderim engellendi: $e');
          final missingKey = e is E2EETofuException &&
              e.message.contains('sunucuda yok');
          if (missingKey) {
            if (_e2eeKeyAsked.add(receiverUid)) {
              unawaited(FirestoreService.createNotification(
                userUid: receiverUid,
                type: 'e2ee_key_request',
                title: 'Şifreleme anahtarı gerekli',
                body: 'Sana şifreli mesaj gönderilebilmesi için uygulamayı aç.',
                relatedUserUid: currentUser.uid,
                sendPush: false,
              ));
            }
            _heldMessageIds.add(msg.id);
            _e2eeOutbox.removeWhere((p) => p.id == msg.id);
            _e2eeOutbox.add(_PendingEncryptedSend(
              id: msg.id,
              receiverUid: receiverUid,
              text: sanitized,
              imageUrl: imageUrl,
              audioDataUri: wireAudio,
              audioDurationSec: audioDurationSec,
              replyToId: replyToId,
              replyToText: replyToText,
              replyToSender: replyToSender,
              ghostLife: life,
              expires: expires,
            ));
            _emitDirectMessageError(
                'Mesaj bekliyor. Karşı taraf uygulamayı açınca gönderilecek.');
            _saveToStorage();
            notifyListeners();
            return false;
          }
          final list = _chatMessages[receiverUid];
          if (list != null) {
            list.removeWhere((m) => m.id == msg.id);
            if (list.isEmpty) {
              _chatMessages.remove(receiverUid);
            }
          }
          _emitDirectMessageError(
              e is E2EEException ? e.message : 'E2EE şifreleme hatası: $e');
          _saveToStorage();
          notifyListeners();
          return false;
        }
      }
      final bool sentEncrypted = sanitized.isNotEmpty
          ? E2EEService.isEncrypted(wireText)
          : E2EEService.instance.isReady;
      final localList = _chatMessages[receiverUid];
      if (localList != null) {
        final idx = localList.indexWhere((m) => m.id == msg.id);
        if (idx >= 0 && localList[idx].isEncrypted != sentEncrypted) {
          localList[idx] = localList[idx].copyWith(isEncrypted: sentEncrypted);
          _saveToStorage();
          notifyListeners();
        }
      }
      final String? wireReplyToText = (replyToText != null &&
              replyToText.isNotEmpty &&
              (E2EEService.isEncrypted(wireText) ||
                  E2EEService.instance.isReady))
          ? '🔒 Şifreli mesaj'
          : replyToText;
      try {
        await FirestoreService.sendMessage(
          id: msg.id,
          receiverUid: receiverUid,
          messageText: wireText,
          mediaUrl: imageUrl,
          audioDataUri: wireAudio,
          audioDurationSec: audioDurationSec,
          replyToId: replyToId,
          replyToText: wireReplyToText,
          replyToSender: replyToSender,
          senderUid: currentUser.uid,
          senderUsername: currentUser.username,
          ghostLife: life,
          ghostExpiresAt: expires,
          isEncrypted: sentEncrypted,
        );
        unawaited(PushNotificationService.instance.sendPushToUser(
          targetUid: receiverUid,
          fromUid: currentUser.uid,
          title: '@${currentUser.username}',
          body: life.isNotEmpty
              ? 'Tek bakışlık bir gönderi'
              : (hasAudio
                  ? '🎤 Sesli mesaj gönderdi'
                  : (hasImage
                      ? '📷 Fotoğraf gönderdi'
                      : '🔒 Yeni şifreli mesaj')),
        ));
        return true;
      } catch (e) {
        debugPrint('Mesaj gönderim hatası: $e');
        final list = _chatMessages[receiverUid];
        if (list != null) {
          list.removeWhere((m) => m.id == msg.id);
          if (list.isEmpty) _chatMessages.remove(receiverUid);
        }
        _emitDirectMessageError('Mesaj gönderilemedi: $e');
        _saveToStorage();
        notifyListeners();
        return false;
      }
    }();

    _saveToStorage();
    notifyListeners();
    return msg.id;
  }

  Future<void> consumeGhostMessage(String messageId) async {
    GhostChatMessage? found;
    String? otherUid;
    for (final entry in _chatMessages.entries) {
      final index = entry.value.indexWhere((m) => m.id == messageId);
      if (index < 0) continue;
      found = entry.value[index];
      otherUid = entry.key;
      entry.value[index] = found.copyWith(
        text: GhostView.tombstone,
        clearMedia: true,
        isRead: true,
        ghostOpenedAt: DateTime.now(),
      );
      break;
    }
    if (found == null || !found.isGhost) return;
    _saveToStorage();
    notifyListeners();
    try {
      await FirestoreService.consumeGhostMessage(messageId);
    } catch (_) {}
    if (otherUid != null) markMessagesAsRead(otherUid);
  }

  /// Mesaj düzenleme (E2EE ile yeniden şifreler; E2EE hatasında düz metne düşmez).
  Future<void> editDirectMessage(
      String otherUid, String messageId, String newText) async {
    final sanitized = InputSanitizer.sanitizeMessage(newText);
    if (sanitized.isEmpty) return;

    await _awaitE2EEInit();
    String wireText = sanitized;
    if (E2EEService.instance.isReady) {
      try {
        wireText = await E2EEService.instance.encryptFor(
          otherUid,
          sanitized,
          allowPlaintextIfPeerUnregistered: true,
        );
      } catch (e) {
        debugPrint('🚨 E2EE düzenleme engellendi: $e');
        _emitDirectMessageError(
            e is E2EEException ? e.message : 'E2EE şifreleme hatası: $e');
        return;
      }
    }

    final bool sentEncrypted = E2EEService.isEncrypted(wireText);
    final list = _chatMessages[otherUid];
    if (list != null) {
      final idx = list.indexWhere((m) => m.id == messageId);
      if (idx >= 0) {
        list[idx] = list[idx].copyWith(
          text: sanitized,
          isEdited: true,
          isEncrypted: sentEncrypted,
        );
        _saveToStorage();
        notifyListeners();
      }
    }

    await FirestoreService.editMessage(
      messageId,
      wireText,
      isEncrypted: sentEncrypted,
    );
  }

  /// Mesaj silme (yerel + bulut).
  Future<void> deleteDirectMessage(String otherUid, String messageId) async {
    final list = _chatMessages[otherUid];
    if (list != null) {
      list.removeWhere((m) => m.id == messageId);
      _saveToStorage();
      notifyListeners();
    }
    await FirestoreService.deleteMessage(messageId);
  }

  /// Mesaja emoji tepkisi ekle/kaldır.
  Future<void> toggleDirectMessageReaction(
      String otherUid, String messageId, String emoji) async {
    final uid = currentUser.uid;
    if (uid.isEmpty) return;

    final list = _chatMessages[otherUid];
    if (list != null) {
      final idx = list.indexWhere((m) => m.id == messageId);
      if (idx >= 0) {
        final next = Map<String, String>.from(list[idx].reactions);
        if (next[uid] == emoji) {
          next.remove(uid);
        } else {
          next[uid] = emoji;
        }
        list[idx] = list[idx].copyWith(reactions: next);
        _saveToStorage();
        notifyListeners();
      }
    }
    await FirestoreService.toggleMessageReaction(messageId, uid, emoji);
  }

  void updateProfilePhoto(String photoUrl) {
    if (_currentUser != null) {
      final oldUrl = _currentUser!.profileImageUrl;
      _currentUser = _currentUser!.copyWith(profileImageUrl: photoUrl);
      FirestoreService.updateUserProfile(profileImageUrl: photoUrl);

      // Cache'i temizle ve yeniyi yükle
      evictUserImageCache(_currentUser!.uid, oldUrl, photoUrl);

      _saveToStorage();
      notifyListeners();
    }
  }

  // --- KULLANICI EKLEME / BAŞLATMA ---
  String? _pendingChatPeerUid;
  String? _pendingJumpMessageText;
  String? _pendingServerId;

  void requestOpenChatWith(String peerUid, {String? jumpToText}) {
    if (peerUid.trim().isEmpty) return;
    _pendingChatPeerUid = peerUid.trim();
    _pendingJumpMessageText =
        (jumpToText != null && jumpToText.trim().isNotEmpty)
            ? jumpToText.trim()
            : null;
    notifyListeners();
  }

  String? takePendingChatPeerUid() {
    final uid = _pendingChatPeerUid;
    _pendingChatPeerUid = null;
    return uid;
  }

  String? takePendingJumpMessageText() {
    final text = _pendingJumpMessageText;
    _pendingJumpMessageText = null;
    return text;
  }

  void requestOpenServer(String serverId) {
    if (serverId.trim().isEmpty) return;
    _pendingServerId = serverId.trim();
    notifyListeners();
  }

  String? takePendingServerId() {
    final id = _pendingServerId;
    _pendingServerId = null;
    return id;
  }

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

  /// Aramada bulunan ama sohbet listesine (kişilere) eklenmeyen kullanıcılar.
  /// Profil/sohbet açılırken UID ile çözülebilmeleri için tutulur.
  final Map<String, GhostUserModel> _searchUserCache = {};

  static Map<String, dynamic> _userSearchFields(GhostUserModel u) => {
        'username': u.username,
        'fullName': u.fullName,
        'email': u.email,
      };

  /// Eski sürümlerden kalan `google_…` kimlikli artık kayıtlar, aynı
  /// e-postaya sahip gerçek hesabın kopyası olarak listede ikinci kez
  /// görünmesin. Aynı e-postalı kayıtlardan gerçek (eski biçimde olmayan)
  /// kimlik tutulur; [excludeEmail] (oturumdaki kullanıcının e-postası)
  /// tamamen çıkarılır. Sıra korunur.
  static List<GhostUserModel> dedupeUsers(
    Iterable<GhostUserModel> users, {
    String excludeEmail = '',
  }) {
    String key(GhostUserModel u) {
      final e = u.email.trim().toLowerCase();
      // uid@ghostchat.im biçimli yer tutucu e-postalar zaten tekildir.
      if (!e.contains('@') || e.endsWith('@ghostchat.im')) return 'uid:${u.uid}';
      return 'mail:$e';
    }

    bool legacy(GhostUserModel u) => u.uid.startsWith('google_');
    final mine = excludeEmail.trim().toLowerCase();
    final order = <String>[];
    final chosen = <String, GhostUserModel>{};
    for (final u in users) {
      if (u.uid.isEmpty) continue;
      if (mine.isNotEmpty && u.email.trim().toLowerCase() == mine) continue;
      final k = key(u);
      final prev = chosen[k];
      if (prev == null) {
        order.add(k);
        chosen[k] = u;
      } else if (legacy(prev) && !legacy(u)) {
        chosen[k] = u;
      }
    }
    return [for (final k in order) chosen[k]!];
  }

  /// Sohbet listesi için kişiler: oturumdaki kullanıcı ve (mesajı olmayan)
  /// eski `google_…` kopya kayıtlar çıkarılmış hali. Geçmişi olan bir kayıt
  /// asla gizlenmez.
  List<GhostUserModel> chatContacts() {
    final me = _currentUser;
    final others = _allUsers.where((u) => u.uid != me?.uid).toList();
    final unique = dedupeUsers(others, excludeEmail: me?.email ?? '')
        .map((u) => u.uid)
        .toSet();
    return others
        .where((u) =>
            unique.contains(u.uid) || getMessagesForUser(u.uid).isNotEmpty)
        .toList();
  }

  static void _sortUsersByRelevance(
      List<GhostUserModel> users, List<String> tokens) {
    int score(GhostUserModel u) => SearchText.score(
          tokens,
          primary: [u.username],
          secondary: [u.fullName],
        );
    users.sort((a, b) {
      final byScore = score(b).compareTo(score(a));
      if (byScore != 0) return byScore;
      if (a.isRecentlyActive != b.isRecentlyActive) {
        return a.isRecentlyActive ? -1 : 1;
      }
      return a.username.compareTo(b.username);
    });
  }

  /// Anında (ağ beklemeden) yerel kullanıcı araması: kişiler, kayıtlı
  /// kullanıcılar ve daha önceki aramalarda bulunanlar.
  List<GhostUserModel> searchUsersLocal(String query) {
    final raw = query.trim();
    final tokens = SearchText.tokens(raw);
    if (tokens.isEmpty) return [];
    final me = _currentUser?.uid ?? '';
    final seen = <String>{};
    final results = <GhostUserModel>[];
    for (final u in [
      ..._allUsers,
      ..._registeredUsers,
      ..._searchUserCache.values,
    ]) {
      if (u.uid.isEmpty || u.uid == me || !seen.add(u.uid)) continue;
      if (FirestoreService.userMatchesSearch(_userSearchFields(u), raw)) {
        results.add(u);
      }
    }
    final unique =
        dedupeUsers(results, excludeEmail: _currentUser?.email ?? '');
    _sortUsersByRelevance(unique, tokens);
    return unique;
  }

  /// Yerel sonuçlarla bulut (Firebase + varsa MSSQL) sonuçlarını birleştirir.
  /// Türkçe karakter ve büyük/küçük harf farkından etkilenmez.
  Future<List<GhostUserModel>> searchUsers(String query) async {
    final raw = query.trim();
    final tokens = SearchText.tokens(raw);
    if (tokens.isEmpty) return [];
    final me = _currentUser?.uid ?? '';

    final byUid = <String, GhostUserModel>{
      for (final u in searchUsersLocal(raw)) u.uid: u,
    };

    try {
      final remote = await FirestoreService.searchUsers(raw)
          .timeout(const Duration(seconds: 15));
      if (_searchUserCache.length > 500) _searchUserCache.clear();
      for (final m in remote) {
        final u = userFromMap(m);
        if (u.uid.isEmpty || u.uid == me) continue;
        byUid[u.uid] = u;
        _searchUserCache[u.uid] = u;
        // Zaten kişilerde olanların bilgisini tazele; yeni kişi ekleme.
        final idx = _allUsers.indexWhere((x) => x.uid == u.uid);
        if (idx >= 0) _allUsers[idx] = u;
      }
    } catch (e) {
      debugPrint('Kullanıcı araması bulutta tamamlanamadı: $e');
    }

    final list = dedupeUsers(byUid.values,
        excludeEmail: _currentUser?.email ?? '');
    _sortUsersByRelevance(list, tokens);
    return list;
  }

  /// Buluttaki gönderilerde arama (yerel akışta olmayan eski gönderiler dahil).
  Future<List<GhostPostModel>> searchPostsRemote(String query) async {
    if (!SearchText.hasQuery(query)) return const [];
    String? str(dynamic v) {
      final s = v?.toString().trim() ?? '';
      return s.isEmpty ? null : s;
    }

    try {
      final rows = await FirestoreService.searchPosts(query)
          .timeout(const Duration(seconds: 15));
      final out = <GhostPostModel>[];
      for (final p in rows) {
        final id = '${p['_docId'] ?? p['id'] ?? ''}';
        if (id.isEmpty) continue;
        final local = _posts.where((x) => x.id == id);
        if (local.isNotEmpty) {
          out.add(local.first);
          continue;
        }
        out.add(GhostPostModel(
          id: id,
          authorUid: '${p['authorUid'] ?? ''}',
          authorUsername: '${p['authorUsername'] ?? 'hayalet'}',
          authorName: '${p['authorName'] ?? p['authorUsername'] ?? 'Hayalet'}',
          authorAvatar: str(p['authorAvatar']),
          content: '${p['contentText'] ?? p['content'] ?? ''}',
          tag: str(p['tag']),
          imageUrl: str(p['mediaUrl']) ?? str(p['imageUrl']),
          videoUrl: str(p['videoUrl']),
          createdAt: _dt(p['createdAt']),
          likesCount: math.max(0, _int(p['likesCount'])),
          commentsCount: math.max(0, _int(p['commentsCount'])),
        ));
      }
      out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return out;
    } catch (e) {
      debugPrint('Gönderi araması bulutta tamamlanamadı: $e');
      return const [];
    }
  }

  /// Buluttaki sunucularda arama. Bulunan sunucular keşif listesine eklenir;
  /// böylece açılabilir ve katılınabilir.
  Future<List<GhostServer>> searchServersRemote(String query) async {
    if (!SearchText.hasQuery(query)) return const [];
    try {
      final rows = await FirestoreService.searchServers(query)
          .timeout(const Duration(seconds: 15));
      final found = <GhostServer>[];
      var changed = false;
      for (final row in rows) {
        final GhostServer server;
        try {
          server = _serverFromCloud(row);
        } catch (_) {
          continue;
        }
        if (server.id.isEmpty) continue;
        found.add(server);
        if (!_servers.any((s) => s.id == server.id)) {
          _servers.add(server);
          changed = true;
        }
      }
      if (changed) notifyListeners();
      return found;
    } catch (e) {
      debugPrint('Sunucu araması bulutta tamamlanamadı: $e');
      return const [];
    }
  }

  /// Özel mesajın aramada kullanılabilecek düz metni. Tek seferlik (ghost)
  /// mesajlar, çözülememiş şifreli yükler ve sistem yer tutucuları aranmaz.
  static String? searchableChatText(GhostChatMessage m) {
    if (m.isGhost) return null;
    var text = m.text.trim();
    if (text.isEmpty || text == GhostView.tombstone) return null;
    if (E2EEService.isEncrypted(text) || E2EEService.isGroupEncrypted(text)) {
      final plain = E2EEService.instance.cachedPlaintext(text)?.trim();
      if (plain == null || plain.isEmpty) return null;
      text = plain;
    }
    if (text.startsWith('🔒 ') || text.startsWith('⚠️ Mesaj doğrulanamadı')) {
      return null;
    }
    return text;
  }

  /// Özel mesajlarda yerel arama. Her eşleşme (karşı taraf UID'si, mesaj)
  /// çifti olarak döner; en yeni mesaj önce gelir.
  List<({String peerUid, GhostChatMessage message, String text})>
      searchChatMessages(String query, {int limit = 30}) {
    final tokens = SearchText.tokens(query);
    if (tokens.isEmpty) return const [];
    final hits = <({String peerUid, GhostChatMessage message, String text})>[];
    _chatMessages.forEach((peer, messages) {
      for (final m in messages) {
        final text = searchableChatText(m);
        if (text == null) continue;
        if (SearchText.matchesAll(tokens, [text])) {
          hits.add((peerUid: peer, message: m, text: text));
        }
      }
    });
    hits.sort((a, b) => b.message.timestamp.compareTo(a.message.timestamp));
    return hits.length > limit ? hits.sublist(0, limit) : hits;
  }

  /// UID ile kullanıcı ara
  GhostUserModel? findUserByUid(String uid) {
    if (uid.isEmpty) return null;
    for (final u in _allUsers) {
      if (u.uid == uid) return u;
    }
    for (final u in _registeredUsers) {
      if (u.uid == uid) return u;
    }
    return _searchUserCache[uid];
  }

  /// Süper Yönetici: Kullanıcıyı Banla / Banını Kaldır (Bulut + Denetim İzi)
  void toggleUserBan(String uid,
      {String reason = 'Süper Yönetici tarafından askıya alındı.'}) {
    bool? nextBanned;
    String targetLabel = uid;
    for (int i = 0; i < _allUsers.length; i++) {
      if (_allUsers[i].uid == uid) {
        final cur = _allUsers[i];
        nextBanned ??= !cur.isBanned;
        targetLabel = '@${cur.username}';
        _allUsers[i] = cur.copyWith(
            isBanned: nextBanned, banReason: nextBanned ? reason : '');
      }
    }
    for (int i = 0; i < _registeredUsers.length; i++) {
      if (_registeredUsers[i].uid == uid) {
        final cur = _registeredUsers[i];
        nextBanned ??= !cur.isBanned;
        targetLabel = '@${cur.username}';
        _registeredUsers[i] = cur.copyWith(
            isBanned: nextBanned, banReason: nextBanned ? reason : '');
      }
    }
    if (_currentUser?.uid == uid) {
      nextBanned ??= !_currentUser!.isBanned;
      targetLabel = '@${_currentUser!.username}';
      _currentUser = _currentUser!
          .copyWith(isBanned: nextBanned, banReason: nextBanned ? reason : '');
    }
    if (nextBanned != null) {
      unawaited(FirestoreService.adminUpdateUserFields(uid, {
        'isBanned': nextBanned,
        'banReason': nextBanned ? reason : '',
      }));
      unawaited(FirestoreService.logAdminAudit(
        action: nextBanned ? 'KULLANICI_YASAKLA' : 'YASAK_KALDIR',
        targetLabel: targetLabel,
        details: nextBanned ? 'Neden: $reason' : 'Hesap erişimi yeniden açıldı',
        severity: nextBanned ? 'warning' : 'info',
        adminUsername: currentUser.username,
      ));
    }
    _saveToStorage();
    notifyListeners();
  }

  /// Süper Yönetici: Mavi Tik (Doğrulama) Durumunu Değiştir (Bulut + Denetim İzi)
  void toggleUserVerification(String uid) {
    bool? nextVerified;
    String targetLabel = uid;
    for (int i = 0; i < _allUsers.length; i++) {
      if (_allUsers[i].uid == uid) {
        final cur = _allUsers[i];
        nextVerified ??= !cur.isVerified;
        targetLabel = '@${cur.username}';
        _allUsers[i] = cur.copyWith(isVerified: nextVerified);
      }
    }
    for (int i = 0; i < _registeredUsers.length; i++) {
      if (_registeredUsers[i].uid == uid) {
        final cur = _registeredUsers[i];
        nextVerified ??= !cur.isVerified;
        targetLabel = '@${cur.username}';
        _registeredUsers[i] = cur.copyWith(isVerified: nextVerified);
      }
    }
    if (_currentUser?.uid == uid) {
      nextVerified ??= !_currentUser!.isVerified;
      targetLabel = '@${_currentUser!.username}';
      _currentUser = _currentUser!.copyWith(isVerified: nextVerified);
    }
    if (nextVerified != null) {
      unawaited(FirestoreService.adminUpdateUserFields(uid, {
        'isVerified': nextVerified,
      }));
      unawaited(FirestoreService.logAdminAudit(
        action: nextVerified ? 'MAVI_TIK_VER' : 'MAVI_TIK_KALDIR',
        targetLabel: targetLabel,
        details: nextVerified
            ? 'Hesap onaylı kullanıcı olarak işaretlendi'
            : 'Hesap doğrulaması kaldırıldı',
        adminUsername: currentUser.username,
      ));
    }
    _saveToStorage();
    notifyListeners();
  }

  /// Süper Yönetici: Kullanıcıya Yetki / Rozet Ver (Bulut + Denetim İzi)
  void setUserBadge(String uid, String badge) {
    String targetLabel = uid;
    for (int i = 0; i < _allUsers.length; i++) {
      if (_allUsers[i].uid == uid) {
        targetLabel = '@${_allUsers[i].username}';
        _allUsers[i] = _allUsers[i].copyWith(badge: badge);
      }
    }
    for (int i = 0; i < _registeredUsers.length; i++) {
      if (_registeredUsers[i].uid == uid) {
        targetLabel = '@${_registeredUsers[i].username}';
        _registeredUsers[i] = _registeredUsers[i].copyWith(badge: badge);
      }
    }
    if (_currentUser?.uid == uid) {
      targetLabel = '@${_currentUser!.username}';
      _currentUser = _currentUser!.copyWith(badge: badge);
    }
    unawaited(FirestoreService.adminUpdateUserFields(uid, {'badge': badge}));
    unawaited(FirestoreService.logAdminAudit(
      action: badge.isEmpty ? 'ROZET_KALDIR' : 'ROZET_ATA',
      targetLabel: targetLabel,
      details: badge.isEmpty ? 'Rozet temizlendi' : 'Yeni rozet: $badge',
      adminUsername: currentUser.username,
    ));
    _saveToStorage();
    notifyListeners();
  }

  /// Yönetici: Sunucunun "Onaylı Topluluk" rozetini değiştirir.
  void adminToggleServerVerify(String serverId) {
    final idx = _servers.indexWhere((s) => s.id == serverId);
    if (idx < 0) return;
    final cur = _servers[idx];
    final next = !cur.isVerified;
    _servers[idx] = cur.copyWith(isVerified: next);
    unawaited(FirestoreService.adminSetServerVerified(serverId, next));
    unawaited(FirestoreService.logAdminAudit(
      action: next ? 'SUNUCU_ONAYLA' : 'SUNUCU_ONAY_KALDIR',
      targetLabel: cur.name,
      details: 'Sunucu ID: $serverId',
      adminUsername: currentUser.username,
    ));
    _saveToStorage();
    notifyListeners();
  }

  /// Yönetici: Kural ihlali yapan sunucuyu kapatır ve kanallarını temizler.
  void adminDeleteServer(String serverId,
      {String reason = 'Moderasyon kararı'}) {
    final idx = _servers.indexWhere((s) => s.id == serverId);
    final name = idx >= 0 ? _servers[idx].name : serverId;
    final chIds = _channels
        .where((c) => c.serverId == serverId)
        .map((c) => c.id)
        .toList();
    _servers.removeWhere((s) => s.id == serverId);
    _channels.removeWhere((c) => c.serverId == serverId);
    _members.removeWhere((m) => m.serverId == serverId);
    _followedServerIds.remove(serverId);
    _leftServerIds.add(serverId);
    _allowEmptyLedger =
        _servers.where((s) => _shouldKeepServer(s, currentUser.uid)).isEmpty;
    for (final cid in chIds) {
      _channelMessages.remove(cid);
    }
    unawaited(FirestoreService.deleteServer(serverId));
    unawaited(FirestoreService.logAdminAudit(
      action: 'SUNUCU_KAPAT',
      targetLabel: name,
      details: 'Neden: $reason',
      severity: 'critical',
      adminUsername: currentUser.username,
    ));
    _saveToStorage();
    notifyListeners();
  }

  /// Yönetici: Herhangi bir gönderiyi moderasyon kapsamında kaldırır.
  void adminDeletePost(String postId,
      {String reason = 'Topluluk kuralları ihlali'}) {
    final idx = _posts.indexWhere((p) => p.id == postId);
    final label = idx >= 0
        ? '@${_posts[idx].authorUsername} (${postId.substring(0, math.min(8, postId.length))})'
        : postId;
    deletePost(postId);
    unawaited(FirestoreService.logAdminAudit(
      action: 'GONDERI_KALDIR',
      targetLabel: label,
      details: 'Neden: $reason',
      severity: 'warning',
      adminUsername: currentUser.username,
    ));
  }

  /// Yönetici: Küresel platform duyurusu yayınlar.
  Future<void> publishGlobalAnnouncement({
    required String title,
    required String body,
    String priority = 'info',
  }) async {
    final id = 'ann_${DateTime.now().millisecondsSinceEpoch}';
    final author = currentUser.fullName.isNotEmpty
        ? currentUser.fullName
        : 'GHOST Yönetim';
    final item = GhostAnnouncement(
      id: id,
      title: title.trim(),
      body: body.trim(),
      priority: priority,
      authorName: author,
      createdAt: DateTime.now(),
    );
    _announcements.insert(0, item);
    notifyListeners();

    await FirestoreService.publishAnnouncement(
      id: id,
      title: title,
      body: body,
      priority: priority,
      authorName: author,
    );
    unawaited(FirestoreService.logAdminAudit(
      action: 'DUYURU_YAYINLA',
      targetLabel: title.trim(),
      details: 'Öncelik: $priority',
      adminUsername: currentUser.username,
    ));
  }

  /// Yönetici: Küresel duyuruyu kaldırır.
  Future<void> removeGlobalAnnouncement(String id) async {
    final idx = _announcements.indexWhere((a) => a.id == id);
    final title = idx >= 0 ? _announcements[idx].title : id;
    _announcements.removeWhere((a) => a.id == id);
    notifyListeners();
    await FirestoreService.deleteAnnouncement(id);
    unawaited(FirestoreService.logAdminAudit(
      action: 'DUYURU_SIL',
      targetLabel: title,
      adminUsername: currentUser.username,
    ));
  }

  /// Kullanıcı: Duyuru bandını kendi ekranında gizler.
  void dismissAnnouncement(String id) {
    if (_dismissedAnnouncementIds.add(id)) {
      notifyListeners();
    }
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
        msgs[i] = msgs[i].copyWith(isRead: true);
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
    final invite = CommunityDesk.instance.takeInvite(query, DateTime.now());
    if (invite == null) return null;
    joinServer(invite.serverId);
    return getServerById(invite.serverId);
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
    List<String>? initialMemberIds,
  }) {
    final user = currentUser;
    final extraMemberIds = (initialMemberIds ?? const <String>[])
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && e != user.uid)
        .toSet()
        .toList();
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
      memberCount: 1 + extraMemberIds.length,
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
    for (final memberUid in extraMemberIds) {
      _members.add(GhostMember(
        userId: memberUid,
        serverId: serverId,
        nickname: '',
        roleIds: const ['member'],
        joinedAt: DateTime.now(),
      ));
    }

    final cloudChannels = <Map<String, String>>[];
    for (final ch in _channels.where((c) => c.serverId == serverId)) {
      cloudChannels.add({
        'id': ch.id,
        'name': ch.name,
        'type': ch.type,
      });
    }
    unawaited(FirestoreService.createServer(
      id: serverId,
      name: name.trim(),
      iconEmoji: iconEmoji,
      description: description.trim(),
      ownerId: user.uid,
      imageUrl: imageUrl,
      bannerUrl: bannerUrl,
      category: category ?? 'Topluluk',
      code: meetingCode,
      channels: cloudChannels,
    ).then((_) async {
      for (final memberUid in extraMemberIds) {
        await FirestoreService.joinServer(
          serverId: serverId,
          userId: memberUid,
        );
      }
    }).catchError((Object e) {
      GhostErrorLog.instance.record('Sunucu buluta yazılamadı: $e');
    }));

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
          changed = true;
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

  /// Yeni rol. Sahip değilse veya ad geçersizse açıklama döner.
  String? createRole(
    String serverId, {
    required String name,
    required bool canManageChannels,
    required bool canManageMembers,
    required bool canManageRoles,
  }) {
    if (!isServerOwner(serverId)) return 'Yalnızca sunucu sahibi rol açabilir.';
    if (getRoles(serverId).length >= ServerAdminPolicy.maxRoles) {
      return 'Bu sunucuda en fazla ${ServerAdminPolicy.maxRoles} rol olabilir.';
    }
    final clean = ServerAdminPolicy.cleanName(name);
    if (clean == null) return 'Rol adı 2 ile 32 karakter olmalı.';
    _roles.add(GhostRole(
      id: 'role_${DateTime.now().microsecondsSinceEpoch}',
      serverId: serverId,
      name: clean,
      colorHex: '#7C5CFF',
      canManageChannels: canManageChannels,
      canManageMembers: canManageMembers,
      canManageRoles: false,
    ));
    _saveToStorage();
    notifyListeners();
    return null;
  }

  /// Üyeye rol verir veya alır. Rol yönetme yetkisi sahipte kalır.
  String? setMemberRole(String serverId, String userId, String roleId,
      {required bool grant}) {
    if (!isServerOwner(serverId)) {
      return 'Yalnızca sunucu sahibi yetki verebilir.';
    }
    if (userId == currentUser.uid) {
      return 'Kendi yetkini bu ekrandan değiştiremezsin.';
    }
    final role = getRoles(serverId).where((r) => r.id == roleId).toList();
    if (role.isEmpty) return 'Rol bulunamadı.';
    final idx = _members
        .indexWhere((m) => m.serverId == serverId && m.userId == userId);
    if (idx < 0) return 'Üye bulunamadı.';
    final ids = List<String>.from(_members[idx].roleIds);
    if (grant) {
      if (!ids.contains(roleId)) ids.add(roleId);
    } else {
      ids.remove(roleId);
    }
    _members[idx] = _members[idx].copyWith(roleIds: ids);
    unawaited(FirestoreService.patchMemberRoles(serverId, userId, ids)
        .then((_) {}, onError: (Object e) {
      GhostErrorLog.instance.record(e);
    }));
    _saveToStorage();
    notifyListeners();
    return null;
  }

  /// Bot oluşturur. Dönen anahtar yalnızca bu çağrıda görünür.
  ({GhostBot bot, String token})? createServerBot(
    String serverId, {
    required String name,
    required bool canRead,
    required bool canSend,
    required bool canManageChannels,
  }) {
    if (!isServerOwner(serverId)) return null;
    if (getBots(serverId).length >= ServerAdminPolicy.maxBots) return null;
    final clean = ServerAdminPolicy.cleanName(name);
    if (clean == null) return null;
    final bytes =
        List<int>.generate(24, (_) => math.Random.secure().nextInt(256));
    final token = base64Url.encode(bytes);
    final bot = GhostBot(
      id: 'bot_${DateTime.now().microsecondsSinceEpoch}',
      serverId: serverId,
      name: clean,
      tokenHash: sha256.convert(utf8.encode(token)).toString(),
      canRead: canRead,
      canSend: canSend,
      canManageChannels: canManageChannels,
      createdAt: DateTime.now(),
    );
    _bots.add(bot);
    _saveToStorage();
    notifyListeners();
    return (bot: bot, token: token);
  }

  String? deleteServerBot(String serverId, String botId) {
    if (!isServerOwner(serverId)) {
      return 'Yalnızca sunucu sahibi bot silebilir.';
    }
    _bots.removeWhere((b) => b.serverId == serverId && b.id == botId);
    _saveToStorage();
    notifyListeners();
    return null;
  }

  /// Sunucu banner görselini yerel ve bulutta günceller
  void updateServerBanner(String serverId, String? bannerUrl) {
    final idx = _servers.indexWhere((s) => s.id == serverId);
    if (idx >= 0) {
      _servers[idx] = _servers[idx].copyWith(bannerUrl: bannerUrl);
      try {
        FirestoreService.updateServerImages(serverId, bannerUrl: bannerUrl);
      } catch (_) {}
      _saveToStorage();
      notifyListeners();
    }
  }

  /// Sunucu logo görselini yerel ve bulutta günceller
  void updateServerLogo(String serverId, String? logoUrl) {
    final idx = _servers.indexWhere((s) => s.id == serverId);
    if (idx >= 0) {
      _servers[idx] = _servers[idx].copyWith(logoUrl: logoUrl);
      try {
        FirestoreService.updateServerImages(serverId, logoUrl: logoUrl);
      } catch (_) {}
      _saveToStorage();
      notifyListeners();
    }
  }

  /// Sunucu detaylarını topluca günceller
  void updateServerDetails(
    String serverId, {
    String? name,
    String? description,
    String? bannerUrl,
    String? logoUrl,
    String? category,
    String? iconEmoji,
  }) {
    final idx = _servers.indexWhere((s) => s.id == serverId);
    if (idx >= 0) {
      _servers[idx] = _servers[idx].copyWith(
        name: name,
        description: description,
        bannerUrl: bannerUrl,
        logoUrl: logoUrl,
        category: category,
        iconEmoji: iconEmoji,
      );
      try {
        FirestoreService.updateServerImages(
          serverId,
          bannerUrl: bannerUrl,
          logoUrl: logoUrl,
        );
      } catch (_) {}
      final patchFields = <String, dynamic>{
        if (name != null) 'name': name,
        if (description != null) 'description': description,
        if (category != null) 'category': category,
        if (iconEmoji != null) 'iconEmoji': iconEmoji,
      };
      if (patchFields.isNotEmpty) {
        try {
          FirestoreService.patchServer(serverId, patchFields);
        } catch (_) {}
      }
      _saveToStorage();
      notifyListeners();
    }
  }

  /// Sunucuya katıl (zaten üyeyse işlem yapma).
  void joinServer(String serverId) {
    final user = currentUser;
    if (CommunityDesk.instance.isBanned(serverId, user.uid)) return;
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
    _leftServerIds.remove(serverId);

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
    if (!_followedServerIds.contains(serverId)) {
      _leftServerIds.add(serverId);
    }
    _allowEmptyLedger =
        _servers.where((s) => _shouldKeepServer(s, user.uid)).isEmpty;

    try {
      FirestoreService.leaveServer(serverId: serverId, userId: user.uid);
    } catch (_) {}

    _saveToStorage();
    notifyListeners();
  }

  /// Üyeyi sunucudan çıkarır. Kurucu çıkarılamaz.
  void removeMember(String serverId, String userId) {
    final server = getServerById(serverId);
    if (server == null ||
        server.ownerId == userId ||
        userId == currentUser.uid) {
      return;
    }
    final me = getMembers(serverId).where((m) => m.userId == currentUser.uid);
    final roles = getRoles(serverId);
    final can = server.ownerId == currentUser.uid ||
        me.any((m) =>
            roles.any((r) => m.roleIds.contains(r.id) && r.canManageMembers));
    if (!can) return;
    _members.removeWhere((m) => m.serverId == serverId && m.userId == userId);
    try {
      FirestoreService.leaveServer(serverId: serverId, userId: userId);
    } catch (_) {}
    _saveToStorage();
    notifyListeners();
  }

  /// Sunucuya yeni kanal ekler.
  String createChannel(String serverId, String name, String type,
      {String world = ''}) {
    final position = _channels.where((c) => c.serverId == serverId).length;
    final channelId = 'ch_${DateTime.now().millisecondsSinceEpoch}';
    _channels.add(GhostChannel(
      id: channelId,
      serverId: serverId,
      name: name.trim(),
      type: type,
      position: position,
      world: type == 'voice' ? world : '',
    ));

    try {
      FirestoreService.createChannel(
        channelId: channelId,
        serverId: serverId,
        name: name.trim(),
        type: type,
        position: position,
        world: type == 'voice' ? world : '',
      );
    } catch (_) {}

    _saveToStorage();
    notifyListeners();
    return channelId;
  }

  /// Canlı Firestore kanal dinleyicisinden gelen kanalları anında günceller.
  void mergeRemoteChannels(
      String serverId, List<Map<String, dynamic>> rawChannels) {
    if (serverId.isEmpty) return;
    final incoming = rawChannels
        .map((c) => GhostChannel(
              id: '${c['_docId'] ?? c['id'] ?? ''}',
              serverId: '${c['serverId'] ?? serverId}',
              name: '${c['name'] ?? 'kanal'}',
              type: '${c['type'] ?? 'text'}',
              position: _int(c['position']),
              world: '${c['world'] ?? ''}',
            ))
        .where((c) => c.id.isNotEmpty)
        .toList()
      ..sort((a, b) => a.position.compareTo(b.position));
    final others = _channels.where((c) => c.serverId != serverId).toList();
    _channels
      ..clear()
      ..addAll(others)
      ..addAll(incoming);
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

  /// Kanal mesajı gönderir. Engel varsa açıklama döner.
  Future<String?> sendChannelMessage(
    String channelId,
    String text, {
    String threadId = '',
    String forwardFrom = '',
    String? messageId,
    String? asName,
  }) async {
    if (text.trim().isEmpty) return null;
    final user = currentUser;
    final channel = _channels.where((c) => c.id == channelId).toList();
    final serverId = channel.isEmpty ? '' : channel.first.serverId;
    final server = serverId.isEmpty ? null : getServerById(serverId);
    final member =
        _members.where((m) => m.serverId == serverId && m.userId == user.uid);
    final isOwner = server?.ownerId == user.uid;
    final command = serverId.isEmpty
        ? null
        : CommunityDesk.instance.commandReply(serverId, text);
    final body = command ?? text.trim();
    if (serverId.isNotEmpty) {
      final blocked = CommunityDesk.instance.gateSend(
        serverId: serverId,
        channelId: channelId,
        uid: user.uid,
        isOwner: isOwner,
        roleIds: member.isEmpty ? const [] : member.first.roleIds,
        joinedAt: member.isEmpty ? null : member.first.joinedAt,
        text: body,
      );
      if (blocked != null) return blocked;
    }
    final reply = _replyingTo?.channelId == channelId ? _replyingTo : null;
    final sent = command == null ? body : '⚡ ${text.trim()}\n$command';
    final msg = GhostChannelMessage(
      id: messageId ?? 'cmsg_${DateTime.now().millisecondsSinceEpoch}',
      channelId: channelId,
      senderUid: user.uid,
      senderUsername: (asName != null && asName.trim().isNotEmpty)
          ? asName.trim()
          : user.username,
      text: sent,
      timestamp: DateTime.now(),
      replyToText: reply?.text,
      replyToSender: reply?.senderUsername,
      threadId: threadId,
      forwardFrom: forwardFrom,
    );
    if (!_channelMessages.containsKey(channelId)) {
      _channelMessages[channelId] = [];
    }
    _channelMessages[channelId]!.add(msg);
    _replyingTo = null;
    _channelDrafts.remove(channelId);
    setChannelTyping(channelId, '');
    if (serverId.isNotEmpty) {
      CommunityDesk.instance.noteSent(serverId, channelId, user.uid);
    }

    try {
      await FirestoreService.sendChannelMessage(
        id: msg.id,
        channelId: channelId,
        text: sent,
        senderUid: user.uid,
        senderUsername: msg.senderUsername,
        replyToText: msg.replyToText,
        replyToSender: msg.replyToSender,
      );
      await FirestoreService.noteChannelSend(channelId, user.uid);
    } catch (e) {
      GhostErrorLog.instance.record(e);
      _saveToStorage();
      notifyListeners();
      return 'Mesaj bu cihazda duruyor, buluta yazılamadı.';
    }
    if (command == null) _notifyMentions(channelId, sent, user.username);

    _saveToStorage();
    notifyListeners();
    return null;
  }

  String? editChannelMessage(String channelId, String messageId, String text) {
    final clean = text.trim();
    if (clean.isEmpty) return 'Mesaj boş olamaz.';
    final list = _channelMessages[channelId];
    if (list == null) return 'Mesaj bulunamadı.';
    final idx = list.indexWhere((m) => m.id == messageId);
    if (idx < 0) return 'Mesaj bulunamadı.';
    if (list[idx].senderUid != currentUser.uid) {
      return 'Yalnızca kendi mesajını düzenleyebilirsin.';
    }
    list[idx] = list[idx].copyWith(text: clean, editedAt: DateTime.now());
    try {
      FirestoreService.updateChannelMessage(messageId, {
        'text': clean,
        'editedAt': DateTime.now().toIso8601String(),
      });
    } catch (_) {}
    _saveToStorage();
    notifyListeners();
    return null;
  }

  void _notifyMentions(String channelId, String text, String senderName) {
    final channel = _channels.where((c) => c.id == channelId).toList();
    if (channel.isEmpty) return;
    final serverId = channel.first.serverId;
    final members = getMembers(serverId);
    final notified = <String>{};
    for (final member in members) {
      if (member.userId == currentUser.uid || !notified.add(member.userId)) {
        continue;
      }
      final person = findUserByUid(member.userId);
      final names = [
        person?.username ?? '',
        person?.fullName ?? '',
        member.nickname,
      ].where((n) => n.trim().length >= 2);
      final hit =
          names.any((n) => text.toLowerCase().contains('@${n.toLowerCase()}'));
      if (!hit) continue;
      unawaited(FirestoreService.createNotification(
        userUid: member.userId,
        type: 'mention',
        title: '@$senderName seni etiketledi',
        body: text.length > 140 ? text.substring(0, 140) : text,
        relatedUserUid: currentUser.uid,
        relatedEntityId: channelId,
      ));
    }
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

class _PendingEncryptedSend {
  final String id;
  final String receiverUid;
  final String text;
  final String? imageUrl;
  final String? audioDataUri;
  final int? audioDurationSec;
  final String? replyToId;
  final String? replyToText;
  final String? replyToSender;
  final String ghostLife;
  final DateTime? expires;

  const _PendingEncryptedSend({
    required this.id,
    required this.receiverUid,
    required this.text,
    this.imageUrl,
    this.audioDataUri,
    this.audioDurationSec,
    this.replyToId,
    this.replyToText,
    this.replyToSender,
    required this.ghostLife,
    this.expires,
  });
}
