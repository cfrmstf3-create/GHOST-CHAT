import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../security/e2ee_service.dart';

enum ThreatLevel { safe, suspicious, dangerous }

enum GuardMode { standard, high, paranoid }

class LinkScanResult {
  final bool isThreat;
  final ThreatLevel level;
  final String? url;
  final String? reason;
  final String? domain;

  const LinkScanResult({
    required this.isThreat,
    required this.level,
    this.url,
    this.reason,
    this.domain,
  });

  static const safe = LinkScanResult(
    isThreat: false,
    level: ThreatLevel.safe,
  );
}

/// GHOST GUARD 🛡️ — Gelişmiş Güvenlik Kalkanı & Tehdit Önleme Motoru
class GhostGuardService extends ChangeNotifier {
  static final GhostGuardService instance = GhostGuardService._internal();
  GhostGuardService._internal();

  // Koruma ayarları
  bool _isShieldActive = true;
  bool _antiPhishingEnabled = true;
  bool _antiFloodEnabled = true;
  bool _nsfwFilterEnabled = true;
  GuardMode _guardMode = GuardMode.high;

  // İstatistikler
  int _blockedLinksCount = 0;
  int _mitigatedFloodsCount = 0;
  int _filteredMediaCount = 0;
  int _totalScannedCount = 0;

  // Getters
  bool get isShieldActive => _isShieldActive;
  bool get antiPhishingEnabled => _antiPhishingEnabled;
  bool get antiFloodEnabled => _antiFloodEnabled;
  bool get nsfwFilterEnabled => _nsfwFilterEnabled;
  GuardMode get guardMode => _guardMode;

  int get blockedLinksCount => _blockedLinksCount;
  int get mitigatedFloodsCount => _mitigatedFloodsCount;
  int get filteredMediaCount => _filteredMediaCount;
  int get totalScannedCount => _totalScannedCount;

  // Engellenen Tehdit Geçmişi (Admin Paneli için)
  static final List<GhostThreatLog> threatHistory = [];

  // DDoS / Flood Takip Mekanizması
  final Map<String, List<int>> _messageTimestamps = {};
  static const int _floodWindowMs = 2000;
  static const int _maxMessagesPerWindow = 6;

  // Bilinen Tehlikeli, Kripto Dolandırıcılık & Sahte Doğrulama Botu Kalıpları
  static final List<String> _maliciousPatterns = [
    'grabify.link',
    'iplogger.org',
    'iplogger.com',
    '2no.co',
    'yip.su',
    'blasze.com',
    'free-nitro',
    'steam-community',
    'steamcommunyty',
    'discord-gift',
    'dlscord',
    'paypa1',
    'g00gle',
    'airdrop-claim',
    'wallet-connect-auth',
    'crypto-verify',
    'claim-usdt',
    'ghost-verify',
    'telegram-verify',
    'seed-recovery',
    'binance-gift',
  ];

  static final List<String> _suspiciousTlds = [
    '.zip',
    '.mov',
    '.top',
    '.xyz',
    '.buzz',
    '.click',
    '.work',
    '.cam',
  ];

  static final List<String> _executableExtensions = [
    '.exe',
    '.bat',
    '.cmd',
    '.vbs',
    '.scr',
    '.msi',
    '.pif',
    '.sh',
  ];

  // Müstehcen / Hassas içerik anahtar kelimeleri
  static final List<String> _nsfwKeywords = [
    'nsfw',
    '+18',
    'xxx',
    'porn',
    'adult',
    'nude',
    'sex',
  ];

  // ── KONTROL & AYARLAR ──

  void toggleShield(bool enabled) {
    // GHOST Guard sistem düzeyinde zorunlu aktiftir; kullanıcı tarafından kapatılamaz.
    _isShieldActive = true;
    notifyListeners();
  }

  void toggleAntiPhishing(bool enabled) {
    _antiPhishingEnabled = enabled;
    notifyListeners();
  }

  void toggleAntiFlood(bool enabled) {
    _antiFloodEnabled = enabled;
    notifyListeners();
  }

  void toggleNsfwFilter(bool enabled) {
    _nsfwFilterEnabled = enabled;
    notifyListeners();
  }

  void setGuardMode(GuardMode mode) {
    _guardMode = mode;
    notifyListeners();
  }

  // ── 1. OLTALAMA (PHISHING) & ZARARLI LİNK TARAYICI ──

  LinkScanResult scanTextForMaliciousLinks(String text) {
    if (!_isShieldActive || !_antiPhishingEnabled) {
      return LinkScanResult.safe;
    }

    _totalScannedCount++;

    final urlRegex = RegExp(
      r'(https?:\/\/(?:www\.|(?!www))[a-zA-Z0-9][a-zA-Z0-9-]+[a-zA-Z0-9]\.[^\s]{2,}|www\.[a-zA-Z0-9][a-zA-Z0-9-]+[a-zA-Z0-9]\.[^\s]{2,}|https?:\/\/[^\s]+)',
      caseSensitive: false,
    );

    final matches = urlRegex.allMatches(text);
    if (matches.isEmpty) {
      return LinkScanResult.safe;
    }

    for (final m in matches) {
      final rawUrl = m.group(0)?.toLowerCase() ?? '';
      final normalized =
          rawUrl.startsWith('http') ? rawUrl : 'https://$rawUrl';
      final uri = Uri.tryParse(normalized);
      final host = (uri?.host ?? '').toLowerCase();
      final path = (uri?.path ?? '').toLowerCase();

      // 1. IP Grabber / Bilinen oltalama domain tespiti (host üzerinde)
      for (final bad in _maliciousPatterns) {
        if (host == bad || host.endsWith('.$bad') || host.contains(bad)) {
          _blockedLinksCount++;
          notifyListeners();
          return LinkScanResult(
            isThreat: true,
            level: ThreatLevel.dangerous,
            url: rawUrl,
            domain: bad,
            reason: 'IP Logger / Oltalama Tuzağı Tespiti ($bad)',
          );
        }
      }

      // 2. Tehlikeli çalıştırılabilir dosya uzantısı tespiti (path sonu)
      for (final ext in _executableExtensions) {
        if (path.endsWith(ext)) {
          _blockedLinksCount++;
          notifyListeners();
          return LinkScanResult(
            isThreat: true,
            level: ThreatLevel.dangerous,
            url: rawUrl,
            reason: 'Zararlı Dosya / Truva Atı İndirme Riski ($ext)',
          );
        }
      }

      // 3. Şüpheli TLD incelemesi (yalnızca host sonu - Yüksek ve Paranoyak modda)
      if (_guardMode == GuardMode.high || _guardMode == GuardMode.paranoid) {
        for (final tld in _suspiciousTlds) {
          if (host.endsWith(tld)) {
            _blockedLinksCount++;
            notifyListeners();
            return LinkScanResult(
              isThreat: true,
              level: ThreatLevel.suspicious,
              url: rawUrl,
              reason: 'Güvensiz Alan Adı Uzantısı ($tld)',
            );
          }
        }
      }
    }

    return LinkScanResult.safe;
  }

  // ── 2. DDoS / DOS & SPAM FLOOD ÖNLEME KALKANI ──

  bool checkFloodViolation(String senderId) {
    if (!_isShieldActive || !_antiFloodEnabled) {
      return false;
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final timestamps = _messageTimestamps.putIfAbsent(senderId, () => []);

    // Pencere dışındaki eski zamanları temizle
    timestamps.removeWhere((t) => now - t > _floodWindowMs);
    timestamps.add(now);

    final limit = _guardMode == GuardMode.paranoid
        ? 3
        : (_guardMode == GuardMode.high ? 5 : _maxMessagesPerWindow);

    if (timestamps.length > limit) {
      _mitigatedFloodsCount++;
      notifyListeners();
      return true; // Flood / Spam tespit edildi!
    }

    return false;
  }

  // ── 3. MÜSTEHCEN & HASSAS İÇERİK KONTROLÜ ──

  static final RegExp _nsfwWordRegex = RegExp(
    r'(?:^|\W)(?:' +
        _nsfwKeywords.map(RegExp.escape).join('|') +
        r')(?:$|\W)',
    caseSensitive: false,
  );

  bool isPotentiallySensitiveContent(String? text, String? mediaUrl) {
    if (!_isShieldActive || !_nsfwFilterEnabled) {
      return false;
    }

    final combined = '${text ?? ''} ${mediaUrl ?? ''}';
    if (_nsfwWordRegex.hasMatch(combined)) {
      _filteredMediaCount++;
      notifyListeners();
      return true;
    }
    return false;
  }

  // ── 4. UÇTAN UCA ŞİFRELEME (E2EE) DOĞRULAMA PARMAK İZİ ──

  /// Gerçek X25519 açık anahtarları üzerinden hesaplanan Signal-benzeri
  /// 60 haneli güvenlik numarasını döndürür.
  Future<String?> getCryptographicSafetyNumber(String peerUid) {
    return E2EEService.instance.safetyNumber(peerUid);
  }

  // ── 5. CANLI GÜVENLİK GÜNLÜĞÜ (SECURITY AUDIT LOG) ──

  static const String _logsStorageKey = 'ghost_guard_security_logs_v1';
  final List<GhostSecurityEvent> _securityLogs = [];
  List<GhostSecurityEvent> get securityLogs => List.unmodifiable(_securityLogs);

  /// Kalıcı depolamadan güvenlik günlüklerini yükler.
  Future<void> loadPersistedLogs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_logsStorageKey);
      if (raw == null || raw.isEmpty) return;
      final list = jsonDecode(raw) as List<dynamic>;
      _securityLogs
        ..clear()
        ..addAll(list.whereType<Map<String, dynamic>>().map((m) {
          final levelName = m['level'] as String? ?? 'suspicious';
          final level = ThreatLevel.values.firstWhere(
            (l) => l.name == levelName,
            orElse: () => ThreatLevel.suspicious,
          );
          return GhostSecurityEvent(
            timestamp: DateTime.tryParse(m['timestamp'] as String? ?? '') ??
                DateTime.now(),
            type: m['type'] as String? ?? 'Bilinmeyen',
            details: m['details'] as String? ?? '',
            level: level,
          );
        }));
      notifyListeners();
    } catch (e) {
      debugPrint('GhostGuard log yükleme hatası: $e');
    }
  }

  Future<void> _persistLogs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(_securityLogs
          .map((e) => {
                'timestamp': e.timestamp.toIso8601String(),
                'type': e.type,
                'details': e.details,
                'level': e.level.name,
              })
          .toList());
      await prefs.setString(_logsStorageKey, encoded);
    } catch (_) {}
  }

  void logSecurityEvent({
    required String type,
    required String details,
    required ThreatLevel level,
  }) {
    _securityLogs.insert(
      0,
      GhostSecurityEvent(
        timestamp: DateTime.now(),
        type: type,
        details: details,
        level: level,
      ),
    );
    if (_securityLogs.length > 50) {
      _securityLogs.removeLast();
    }
    _persistLogs();
    notifyListeners();
  }

  // ── 6. KOD / SQL / XSS ENJEKSİYON DENETİMİ ──

  bool checkInjectionPayload(String text) {
    if (!_isShieldActive) return false;
    final lower = text.toLowerCase();
    final dangerousPatterns = [
      '<script',
      'javascript:',
      'union select',
      'drop table',
      'or 1=1',
      '-- -',
      'eval(',
      'exec(',
      'document.cookie',
    ];

    for (final pattern in dangerousPatterns) {
      if (lower.contains(pattern)) {
        logSecurityEvent(
          type: 'Saldırı & Kod Enjeksiyonu',
          details: 'Yasaklı kalıp yakalandı: "$pattern"',
          level: ThreatLevel.dangerous,
        );
        return true;
      }
    }
    return false;
  }
}

class GhostSecurityEvent {
  final DateTime timestamp;
  final String type;
  final String details;
  final ThreatLevel level;

  const GhostSecurityEvent({
    required this.timestamp,
    required this.type,
    required this.details,
    required this.level,
  });
}

class GhostThreatLog {
  final String targetUrl;
  final String reason;
  final DateTime timestamp;

  const GhostThreatLog({
    required this.targetUrl,
    required this.reason,
    required this.timestamp,
  });
}


