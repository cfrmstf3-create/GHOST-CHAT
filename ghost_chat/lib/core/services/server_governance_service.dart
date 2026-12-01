import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud_sync_helper.dart';

class ChannelPermissionOverride {
  final bool canSend;
  final bool canAttach;
  final bool canSpeak;

  const ChannelPermissionOverride({
    this.canSend = true,
    this.canAttach = true,
    this.canSpeak = true,
  });

  Map<String, dynamic> toMap() => {
        'canSend': canSend,
        'canAttach': canAttach,
        'canSpeak': canSpeak,
      };

  factory ChannelPermissionOverride.fromMap(Map<String, dynamic> map) =>
      ChannelPermissionOverride(
        canSend: map['canSend'] != false,
        canAttach: map['canAttach'] != false,
        canSpeak: map['canSpeak'] != false,
      );
}

class ServerOnboardingConfig {
  final String rulesText;
  final List<String> selfAssignableRoles;

  const ServerOnboardingConfig({
    this.rulesText = 'Saygılı ol, spam yapma ve gizliliğe özen göster.',
    this.selfAssignableRoles = const ['Oyuncu', 'Yazılımcı', 'Tasarımcı', 'Müzik'],
  });

  Map<String, dynamic> toMap() => {
        'rulesText': rulesText,
        'selfAssignableRoles': selfAssignableRoles,
      };

  factory ServerOnboardingConfig.fromMap(Map<String, dynamic> map) =>
      ServerOnboardingConfig(
        rulesText: '${map['rulesText'] ?? ''}',
        selfAssignableRoles: List<String>.from(
            map['selfAssignableRoles'] as List? ?? const []),
      );
}

class ServerInsights {
  final int totalMessages;
  final int uniqueAuthors;
  final Map<String, int> messagesPerChannel;
  final String? mostActiveChannelId;

  const ServerInsights({
    required this.totalMessages,
    required this.uniqueAuthors,
    required this.messagesPerChannel,
    this.mostActiveChannelId,
  });
}

/// Sunucu yönetimi: Timeout, Onboarding, Kanal İzin Matrisi,
/// Sunucu Şablonları (Export/Import), Sunucu Takma Adları ve İstatistikler.
class ServerGovernanceService extends ChangeNotifier {
  ServerGovernanceService._();
  static final ServerGovernanceService instance = ServerGovernanceService._();

  static const _prefsKey = 'ghost_server_governance_v1';

  /// "$serverId:$uid" -> timeout bitiş zamanı
  final Map<String, DateTime> _timeouts = {};

  /// "$serverId:$uid" -> sunucu içi takma ad
  final Map<String, String> _nicknames = {};

  /// "$channelId:$roleName" -> kanal izin geçersiz kılma
  final Map<String, ChannelPermissionOverride> _channelOverrides = {};

  /// serverId -> Onboarding ayarları
  final Map<String, ServerOnboardingConfig> _onboarding = {};

  /// "$serverId:$uid" -> onboarding tamamlandı mı
  final Set<String> _onboardingDone = {};

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return;
      final data = Map<String, dynamic>.from(jsonDecode(raw) as Map);

      _timeouts.clear();
      for (final e in (data['timeouts'] as Map? ?? const {}).entries) {
        final dt = DateTime.tryParse('${e.value}');
        if (dt != null && dt.isAfter(DateTime.now())) {
          _timeouts['${e.key}'] = dt;
        }
      }

      _nicknames
        ..clear()
        ..addAll(Map<String, String>.from(data['nicknames'] as Map? ?? const {}));

      _channelOverrides.clear();
      for (final e in (data['overrides'] as Map? ?? const {}).entries) {
        _channelOverrides['${e.key}'] = ChannelPermissionOverride.fromMap(
          Map<String, dynamic>.from(e.value as Map),
        );
      }

      _onboarding.clear();
      for (final e in (data['onboarding'] as Map? ?? const {}).entries) {
        _onboarding['${e.key}'] = ServerOnboardingConfig.fromMap(
          Map<String, dynamic>.from(e.value as Map),
        );
      }

      _onboardingDone
        ..clear()
        ..addAll(List<String>.from(data['onboardingDone'] as List? ?? const []));

      notifyListeners();
    } catch (_) {}
  }

  // ── 1. ÜYE ZAMAN AŞIMI (TIMEOUT) ──
  Future<void> timeoutMember(
    String serverId,
    String uid,
    Duration duration,
  ) async {
    _timeouts['$serverId:$uid'] = DateTime.now().add(duration);
    notifyListeners();
    await _persist();
    await syncServerToCloud(serverId);
  }

  Future<void> clearTimeout(String serverId, String uid) async {
    _timeouts.remove('$serverId:$uid');
    notifyListeners();
    await _persist();
    await syncServerToCloud(serverId);
  }

  bool isTimedOut(String serverId, String uid) {
    final until = _timeouts['$serverId:$uid'];
    if (until == null) return false;
    if (DateTime.now().isAfter(until)) {
      _timeouts.remove('$serverId:$uid');
      return false;
    }
    return true;
  }

  Duration timeoutRemaining(String serverId, String uid) {
    final until = _timeouts['$serverId:$uid'];
    if (until == null) return Duration.zero;
    final diff = until.difference(DateTime.now());
    return diff.isNegative ? Duration.zero : diff;
  }

  // ── 2. SUNUCU TAKMA ADI (SERVER NICKNAME) ──
  String? nicknameOf(String serverId, String uid) => _nicknames['$serverId:$uid'];

  Future<void> setNickname(String serverId, String uid, String nickname) async {
    final clean = nickname.trim();
    if (clean.isEmpty) {
      _nicknames.remove('$serverId:$uid');
    } else {
      _nicknames['$serverId:$uid'] = clean;
    }
    notifyListeners();
    await _persist();
    await syncMemberToCloud(serverId, uid);
  }

  // ── 3. KANAL BAZLI İZİN MATRİSİ ──
  ChannelPermissionOverride overrideFor(String channelId, String roleName) {
    return _channelOverrides['$channelId:${roleName.toLowerCase()}'] ??
        const ChannelPermissionOverride();
  }

  Future<void> setChannelOverride(
    String channelId,
    String roleName,
    ChannelPermissionOverride override,
  ) async {
    _channelOverrides['$channelId:${roleName.toLowerCase()}'] = override;
    notifyListeners();
    await _persist();
  }

  // ── 4. ONBOARDING / KURAL ONAYI ──
  ServerOnboardingConfig onboardingFor(String serverId) =>
      _onboarding[serverId] ?? const ServerOnboardingConfig();

  Future<void> setOnboardingConfig(
    String serverId,
    ServerOnboardingConfig config,
  ) async {
    _onboarding[serverId] = config;
    notifyListeners();
    await _persist();
    await syncServerToCloud(serverId);
  }

  bool hasCompletedOnboarding(String serverId, String uid) =>
      _onboardingDone.contains('$serverId:$uid');

  Future<void> completeOnboarding(String serverId, String uid) async {
    _onboardingDone.add('$serverId:$uid');
    notifyListeners();
    await _persist();
    await syncMemberToCloud(serverId, uid);
  }

  // ── 5. SUNUCU ŞABLONLARI (EXPORT / IMPORT) ──
  static String exportTemplate({
    required String serverName,
    required List<Map<String, String>> channels,
    List<String> roles = const ['Üye', 'Moderatör', 'Yönetici'],
  }) {
    final payload = jsonEncode({
      'v': 1,
      'name': serverName,
      'channels': channels,
      'roles': roles,
    });
    return 'GHOST-TPL-${base64Url.encode(utf8.encode(payload))}';
  }

  static Map<String, dynamic>? importTemplate(String code) {
    final trimmed = code.trim();
    if (!trimmed.startsWith('GHOST-TPL-')) return null;
    try {
      final raw = utf8.decode(base64Url.decode(trimmed.substring(10)));
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> && decoded['channels'] is List) {
        return decoded;
      }
    } catch (_) {}
    return null;
  }

  // ── 6. SUNUCU İSTATİSTİKLERİ (INSIGHTS) ──
  static ServerInsights computeInsights(
    List<({String channelId, String senderUid})> messages,
  ) {
    final authors = <String>{};
    final perChannel = <String, int>{};
    for (final m in messages) {
      if (m.senderUid.isNotEmpty) authors.add(m.senderUid);
      perChannel[m.channelId] = (perChannel[m.channelId] ?? 0) + 1;
    }
    String? topChannel;
    var topCount = 0;
    for (final entry in perChannel.entries) {
      if (entry.value > topCount) {
        topCount = entry.value;
        topChannel = entry.key;
      }
    }
    return ServerInsights(
      totalMessages: messages.length,
      uniqueAuthors: authors.length,
      messagesPerChannel: perChannel,
      mostActiveChannelId: topChannel,
    );
  }

  /// Üye bazlı yönetişim belgesi (`servers/$serverId/governance/member_$uid`) için
  /// yalnızca üyenin kendi alanlarını içeren bulut payload'unu üretir.
  Map<String, dynamic> buildMemberCloudPayload(String serverId, String uid) => {
        'uid': uid,
        'nickname': _nicknames['$serverId:$uid'] ?? '',
        'onboardingDone': _onboardingDone.contains('$serverId:$uid'),
      };

  /// Üyenin yalnızca kendi `member_$uid` belgesini Firestore'a yazar;
  /// paylaşılan `config` belgesindeki `timeouts`/`onboarding` alanlarına dokunmaz.
  Future<void> syncMemberToCloud(String serverId, String uid) async {
    if (serverId.isEmpty || uid.isEmpty) return;
    await CloudSyncHelper.setDoc(
      'servers/$serverId/governance/member_$uid',
      buildMemberCloudPayload(serverId, uid),
    );
  }

  /// Belirli bir sunucunun yönetişim (timeout, takma ad, izin, onboarding)
  /// verilerini Firestore'a yazar.
  Future<void> syncServerToCloud(String serverId) async {
    if (serverId.isEmpty) return;
    final prefix = '$serverId:';
    final serverTimeouts = <String, String>{};
    for (final e in _timeouts.entries) {
      if (e.key.startsWith(prefix)) {
        serverTimeouts[e.key] = e.value.toIso8601String();
      }
    }
    final serverNicknames = <String, String>{};
    for (final e in _nicknames.entries) {
      if (e.key.startsWith(prefix)) {
        serverNicknames[e.key] = e.value;
      }
    }
    await CloudSyncHelper.setDoc('servers/$serverId/governance/config', {
      'timeouts': serverTimeouts,
      'nicknames': serverNicknames,
      'onboarding': _onboarding[serverId]?.toMap(),
      'onboardingDone': _onboardingDone
          .where((k) => k.startsWith(prefix))
          .toList(),
    });
  }

  /// Firestore'dan gelen `config` belgesi ile `member_*` belgelerini yerel
  /// önbelleğe birleştirir.
  void applyCloudGovernance(
    String serverId, {
    Map<String, dynamic>? configDoc,
    List<Map<String, dynamic>> governanceDocs = const [],
  }) {
    if (configDoc != null) {
      for (final e in (configDoc['timeouts'] as Map? ?? const {}).entries) {
        final dt = DateTime.tryParse('${e.value}');
        if (dt != null && dt.isAfter(DateTime.now())) {
          _timeouts['${e.key}'] = dt;
        }
      }
      for (final e in (configDoc['nicknames'] as Map? ?? const {}).entries) {
        _nicknames['${e.key}'] = '${e.value}';
      }
      if (configDoc['onboarding'] is Map) {
        _onboarding[serverId] = ServerOnboardingConfig.fromMap(
          Map<String, dynamic>.from(configDoc['onboarding'] as Map),
        );
      }
      for (final id in (configDoc['onboardingDone'] as List? ?? const [])) {
        _onboardingDone.add('$id');
      }
    }

    for (final doc in governanceDocs) {
      final uid = doc['uid'];
      if (uid is! String || uid.isEmpty) continue;
      final key = '$serverId:$uid';
      if (doc.containsKey('nickname')) {
        final nick = '${doc['nickname'] ?? ''}'.trim();
        if (nick.isEmpty) {
          _nicknames.remove(key);
        } else {
          _nicknames[key] = nick;
        }
      }
      if (doc['onboardingDone'] == true) {
        _onboardingDone.add(key);
      }
    }
  }

  /// Sunucunun yönetişim verilerini Firestore'dan çekip yerel önbellekle birleştirir.
  Future<void> syncServerFromCloud(String serverId) async {
    if (serverId.isEmpty) return;
    final configDoc =
        await CloudSyncHelper.getDoc('servers/$serverId/governance/config');
    final governanceDocs = await CloudSyncHelper.queryCollection(
      'servers/$serverId/governance',
      limit: 200,
    );
    if (configDoc == null && governanceDocs.isEmpty) return;
    applyCloudGovernance(
      serverId,
      configDoc: configDoc,
      governanceDocs: governanceDocs,
    );
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode({
          'timeouts': _timeouts.map((k, v) => MapEntry(k, v.toIso8601String())),
          'nicknames': _nicknames,
          'overrides': _channelOverrides.map((k, v) => MapEntry(k, v.toMap())),
          'onboarding': _onboarding.map((k, v) => MapEntry(k, v.toMap())),
          'onboardingDone': _onboardingDone.toList(),
        }),
      );
    } catch (_) {}
  }
}
