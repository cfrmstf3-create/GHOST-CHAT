import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud_sync_helper.dart';

class GhostBotApp {
  final String id;
  final String serverId;
  final String name;
  final String token;
  final String tokenHash;
  final List<String> scopes;
  final String triggerPrefix;
  final String autoReply;
  final bool enabled;

  const GhostBotApp({
    required this.id,
    required this.serverId,
    required this.name,
    required this.token,
    this.tokenHash = '',
    this.scopes = const ['read_messages', 'send_messages'],
    this.triggerPrefix = '!merhaba',
    this.autoReply = 'Merhaba! Ghost Bot hizmetinde 🤖',
    this.enabled = true,
  });

  String get resolvedTokenHash => tokenHash.isNotEmpty
      ? tokenHash
      : (token.isNotEmpty ? BotApiService.hashToken(token) : '');

  Map<String, dynamic> toMap() => {
        'id': id,
        'serverId': serverId,
        'name': name,
        'token': token,
        if (resolvedTokenHash.isNotEmpty) 'tokenHash': resolvedTokenHash,
        'scopes': scopes,
        'triggerPrefix': triggerPrefix,
        'autoReply': autoReply,
        'enabled': enabled,
      };

  /// Üyelere okunabilir `servers/{serverId}/bots/{botId}` dokümanı için
  /// düz metin `token` alanını asla içermeyen genel harita.
  Map<String, dynamic> toPublicMap() => {
        'id': id,
        'serverId': serverId,
        'name': name,
        'tokenHash': resolvedTokenHash,
        'scopes': scopes,
        'triggerPrefix': triggerPrefix,
        'autoReply': autoReply,
        'enabled': enabled,
      };

  GhostBotApp copyWith({
    String? token,
    String? tokenHash,
  }) =>
      GhostBotApp(
        id: id,
        serverId: serverId,
        name: name,
        token: token ?? this.token,
        tokenHash: tokenHash ?? this.tokenHash,
        scopes: scopes,
        triggerPrefix: triggerPrefix,
        autoReply: autoReply,
        enabled: enabled,
      );

  factory GhostBotApp.fromMap(Map<String, dynamic> map) => GhostBotApp(
        id: '${map['id'] ?? ''}',
        serverId: '${map['serverId'] ?? ''}',
        name: '${map['name'] ?? 'Bot'}',
        token: '${map['token'] ?? ''}',
        tokenHash: '${map['tokenHash'] ?? ''}',
        scopes: List<String>.from(map['scopes'] as List? ?? const []),
        triggerPrefix: '${map['triggerPrefix'] ?? '!merhaba'}',
        autoReply: '${map['autoReply'] ?? ''}',
        enabled: map['enabled'] != false,
      );
}

/// 3. Parti Bot API & Geliştirici Portalı (Token üretimi, OAuth2 kapsamları,
/// otomatik komut yanıtlayıcı).
class BotApiService extends ChangeNotifier {
  BotApiService._();
  static final BotApiService instance = BotApiService._();

  static const _prefsKey = 'ghost_bot_apps_v1';

  final List<GhostBotApp> _bots = [];

  static const Set<String> highRiskScopes = {
    'admin',
    'manage_server',
    'manage_members',
    'read_private_messages',
    'export_tokens',
    'wallet_access',
  };

  /// Botun istediği izinleri ve yanıt kalıplarını güvenlik açısından denetler.
  /// Şüpheli kripto/doğrulama linki veya gereksiz yüksek izinler için uyarı listesi döner.
  static List<String> auditBotSafety(GhostBotApp bot) {
    final warnings = <String>[];
    final risky = bot.scopes
        .where((s) => highRiskScopes.contains(s.trim().toLowerCase()))
        .toList();
    if (risky.isNotEmpty) {
      warnings.add(
        'Yüksek riskli hesap/sunucu izinleri istiyor: ${risky.join(', ')}',
      );
    }
    final lowerReply = bot.autoReply.toLowerCase();
    if (lowerReply.contains('seed phrase') ||
        lowerReply.contains('private key') ||
        lowerReply.contains('wallet-connect') ||
        lowerReply.contains('airdrop-claim') ||
        lowerReply.contains('sms kodunu')) {
      warnings.add(
        'Otomatik yanıtında şüpheli kripto veya sahte doğrulama kalıbı bulundu.',
      );
    }
    return warnings;
  }

  List<GhostBotApp> botsForServer(String serverId) =>
      _bots.where((b) => b.serverId == serverId).toList();

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return;
      final list = jsonDecode(raw) as List;
      _bots
        ..clear()
        ..addAll(list.map(
            (e) => GhostBotApp.fromMap(Map<String, dynamic>.from(e as Map))));
      notifyListeners();
    } catch (_) {}
  }

  static String generateBotToken({Random? random}) {
    final rng = random ?? Random.secure();
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
    final body =
        List.generate(32, (_) => chars[rng.nextInt(chars.length)]).join();
    return 'ghbot_$body';
  }

  static String hashToken(String token) =>
      sha256.convert(utf8.encode(token)).toString();

  Future<GhostBotApp> createBot({
    required String serverId,
    required String name,
    List<String> scopes = const ['read_messages', 'send_messages'],
    String triggerPrefix = '!merhaba',
    String autoReply = 'Merhaba! Ghost Bot aktif 🤖',
  }) async {
    final token = generateBotToken();
    final tokenHash = hashToken(token);
    final bot = GhostBotApp(
      id: 'bot_${DateTime.now().microsecondsSinceEpoch}',
      serverId: serverId,
      name: name.trim().isEmpty ? 'Ghost Bot' : name.trim(),
      token: token,
      tokenHash: tokenHash,
      scopes: scopes,
      triggerPrefix: triggerPrefix.trim(),
      autoReply: autoReply.trim(),
    );
    _bots.add(bot);
    notifyListeners();
    await _persist();
    await CloudSyncHelper.setDoc(
      'servers/$serverId/bots/${bot.id}',
      bot.toPublicMap(),
    );
    await CloudSyncHelper.setDoc(
      'servers/$serverId/bot_secrets/${bot.id}',
      {
        'id': bot.id,
        'serverId': serverId,
        'token': bot.token,
        'tokenHash': tokenHash,
      },
    );
    return bot;
  }

  Future<void> syncServerBots(String serverId) async {
    if (serverId.isEmpty) return;
    final docs = await CloudSyncHelper.queryCollection('servers/$serverId/bots');
    if (docs.isEmpty) return;
    for (final map in docs) {
      var remote = GhostBotApp.fromMap(map);
      if (remote.id.isEmpty) continue;
      final idx = _bots.indexWhere((b) => b.id == remote.id);
      if (remote.token.isEmpty) {
        if (idx >= 0 && _bots[idx].token.isNotEmpty) {
          remote = remote.copyWith(token: _bots[idx].token);
        } else {
          final secretDoc = await CloudSyncHelper.getDoc(
            'servers/$serverId/bot_secrets/${remote.id}',
          );
          final secretToken = secretDoc?['token'];
          if (secretToken is String && secretToken.isNotEmpty) {
            remote = remote.copyWith(token: secretToken);
          }
        }
      }
      if (idx >= 0) {
        _bots[idx] = remote;
      } else {
        _bots.add(remote);
      }
    }
    notifyListeners();
    await _persist();
  }

  Future<void> deleteBot(String botId) async {
    final target = _bots.where((b) => b.id == botId).firstOrNull;
    _bots.removeWhere((b) => b.id == botId);
    notifyListeners();
    await _persist();
    if (target != null) {
      await CloudSyncHelper.deleteDoc('servers/${target.serverId}/bots/$botId');
      await CloudSyncHelper.deleteDoc(
        'servers/${target.serverId}/bot_secrets/$botId',
      );
    }
  }

  /// Sunucudaki aktif botlardan eşleşen bir tetikleyici varsa otomatik yanıt döner.
  ({String botName, String reply})? matchAutoReply(
      String serverId, String messageText) {
    final lower = messageText.trim().toLowerCase();
    for (final bot in botsForServer(serverId)) {
      if (!bot.enabled || bot.triggerPrefix.isEmpty || bot.autoReply.isEmpty) {
        continue;
      }
      if (lower.startsWith(bot.triggerPrefix.toLowerCase())) {
        return (botName: bot.name, reply: bot.autoReply);
      }
    }
    return null;
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode(_bots.map((b) => b.toMap()).toList()),
      );
    } catch (_) {}
  }
}
