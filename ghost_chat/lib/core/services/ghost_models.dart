part of 'app_data_service.dart';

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
