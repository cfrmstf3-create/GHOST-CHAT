/// Sunucu kapıları: yasak, susturma, doğrulama, kanal yetkisi, filtre, yavaş mod.
class DeskOverwrite {
  final String target;
  final int view;
  final int send;

  const DeskOverwrite({required this.target, this.view = 0, this.send = 0});
}

class ChannelPolicy {
  final String kind;
  final String categoryId;
  final int slowSeconds;
  final List<DeskOverwrite> overwrites;

  const ChannelPolicy({
    this.kind = 'text',
    this.categoryId = '',
    this.slowSeconds = 0,
    this.overwrites = const [],
  });
}

class DeskInvite {
  final String code;
  final String serverId;
  final String channelId;
  final int maxUses;
  final int uses;
  final DateTime? expiresAt;

  const DeskInvite({
    required this.code,
    required this.serverId,
    this.channelId = '',
    this.maxUses = 0,
    this.uses = 0,
    this.expiresAt,
  });

  bool alive(DateTime now) {
    if (expiresAt != null && !now.isBefore(expiresAt!)) return false;
    if (maxUses > 0 && uses >= maxUses) return false;
    return code.isNotEmpty && serverId.isNotEmpty;
  }
}

class DeskSync {
  static final _safeWord = RegExp(r'^[a-z0-9]{2,24}$');

  /// Sunucu kuralının okuyabildiği, düz metin kelimeler. En fazla 8.
  static List<String> safeWords(Iterable<String> words) {
    final out = <String>[];
    for (final raw in words) {
      final word = raw.trim().toLowerCase();
      if (!_safeWord.hasMatch(word) || out.contains(word)) continue;
      out.add(word);
      if (out.length == 8) break;
    }
    return out;
  }

  /// İki cihazdan gelen kullanıcı defteri. Daha yeni kayıt bütünüyle durur.
  static Map<String, dynamic> preferNewer(
    Map<String, dynamic> local,
    Map<String, dynamic> cloud,
  ) {
    final localAt = DateTime.tryParse('${local['savedAt'] ?? ''}');
    final cloudAt = DateTime.tryParse('${cloud['savedAt'] ?? ''}');
    if (cloudAt != null && (localAt == null || cloudAt.isAfter(localAt))) {
      return Map<String, dynamic>.from(cloud);
    }
    return Map<String, dynamic>.from(local);
  }
}

class SendGate {
  static bool allows(
    ChannelPolicy policy,
    List<String> roleIds,
    String uid, {
    required bool send,
  }) {
    var role = 0;
    var member = 0;
    for (final ow in policy.overwrites) {
      final bit = send ? ow.send : ow.view;
      if (bit == 0) continue;
      if (ow.target == 'user:$uid') {
        member = bit;
      } else if (ow.target.startsWith('role:') &&
          roleIds.contains(ow.target.substring(5))) {
        if (bit < 0) {
          role = -1;
        } else if (role == 0) {
          role = 1;
        }
      }
    }
    if (member != 0) return member > 0;
    if (role != 0) return role > 0;
    return true;
  }

  static String? check({
    required bool banned,
    required DateTime? timeoutUntil,
    required String verification,
    required DateTime? joinedAt,
    required bool isOwner,
    required List<String> roleIds,
    required String uid,
    required ChannelPolicy policy,
    required List<String> words,
    required DateTime? lastSent,
    required String text,
    required DateTime now,
  }) {
    if (banned) return 'Bu sunucudan yasaklısın.';
    if (timeoutUntil != null && now.isBefore(timeoutUntil)) {
      return 'Süre dolana kadar susturuldun.';
    }
    if (!isOwner &&
        verification == 'day' &&
        joinedAt != null &&
        now.difference(joinedAt) < const Duration(days: 1)) {
      return 'Yeni üyelere bir gün boyunca yazma kapalı.';
    }
    if (!allows(policy, roleIds, uid, send: false)) {
      return 'Bu kanalı göremezsin.';
    }
    if (!allows(policy, roleIds, uid, send: true)) {
      return 'Bu kanala yazamazsın.';
    }
    final low = text.toLowerCase();
    for (final raw in words) {
      final word = raw.trim().toLowerCase();
      if (word.length >= 2 && low.contains(word)) {
        return 'Bu mesaj sunucu filtresine takıldı.';
      }
    }
    if (policy.slowSeconds > 0 &&
        lastSent != null &&
        now.difference(lastSent).inSeconds < policy.slowSeconds) {
      return 'Yavaş mod açık. Biraz bekle.';
    }
    return null;
  }
}
