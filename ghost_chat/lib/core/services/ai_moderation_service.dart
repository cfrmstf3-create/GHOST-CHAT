import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../algorithms/spam_detection_service.dart';
import '../security/explicit_content_guard.dart';
import '../security/auth_token_manager.dart';
import '../security/pinned_http_client.dart';
import 'ghost_guard_service.dart';
import 'mssql_api_service.dart';

enum ModerationCategory {
  clean,
  spam,
  cryptoScam,
  phishingBot,
  violence,
  harassment,
  maliciousLink,
  explicit,
}

enum ModerationAction { allow, warn, blur, block }

class ModerationVerdict {
  /// 0.0 (temiz) – 1.0 (yüksek risk) arası birleşik ML + rapor skoru.
  final double riskScore;
  final ModerationCategory primaryCategory;
  final List<ModerationCategory> categories;
  final ModerationAction action;
  final List<String> reasons;
  final int reportCount;

  const ModerationVerdict({
    required this.riskScore,
    required this.primaryCategory,
    required this.categories,
    required this.action,
    required this.reasons,
    this.reportCount = 0,
  });

  bool get isFlagged => action != ModerationAction.allow;
  bool get shouldBlock => action == ModerationAction.block;

  static const clean = ModerationVerdict(
    riskScore: 0.0,
    primaryCategory: ModerationCategory.clean,
    categories: [],
    action: ModerationAction.allow,
    reasons: [],
  );
}

/// Yapay Zeka Destekli Aktif İçerik Moderasyonu (Telegram Güvenlik Merkezi modeli).
///
/// Çok faktörlü metin/bağlantı sınıflandırmasını (spam, şiddet, kripto/sahte
/// doğrulama botu dolandırıcılığı, zararlı URL) kullanıcı rapor geçmişiyle
/// birleştirerek gerçek zamanlı risk skoru ve aksiyon üretir.
class AiModerationService extends ChangeNotifier {
  AiModerationService._();
  static final AiModerationService instance = AiModerationService._();

  bool _enabled = true;
  bool get enabled => _enabled;

  /// Hedef ID (kullanıcı/grup/kanal) -> aktif rapor sayısı önbelleği.
  final Map<String, int> _reportCounts = {};

  int _blockedCount = 0;
  int _warnedCount = 0;
  int get blockedCount => _blockedCount;
  int get warnedCount => _warnedCount;

  @visibleForTesting
  http.Client? httpClientForTest;

  void setEnabled(bool value) {
    _enabled = value;
    notifyListeners();
  }

  /// Kullanıcı raporunu aktif denetim motoruna besler.
  void recordUserReport(String targetId) {
    if (targetId.trim().isEmpty) return;
    final key = targetId.trim();
    _reportCounts[key] = (_reportCounts[key] ?? 0) + 1;
    notifyListeners();
  }

  int reportCountOf(String targetId) => _reportCounts[targetId.trim()] ?? 0;

  @visibleForTesting
  void resetForTesting() {
    _enabled = true;
    _reportCounts.clear();
    _blockedCount = 0;
    _warnedCount = 0;
    httpClientForTest = null;
  }

  // Kripto dolandırıcılık ve sahte doğrulama botu kalıpları
  static final List<RegExp> _cryptoScamPatterns = [
    RegExp(r'\b(seed\s*phrase|mnemonic|12\s*kelime|24\s*kelime|kurtarma\s*kelime)\b',
        caseSensitive: false),
    RegExp(r'\b(private\s*key|gizli\s*anahtar|cüzdan\s*bağla|wallet\s*connect)\b',
        caseSensitive: false),
    RegExp(r'\b(guaranteed\s*profit|kesin\s*kazanç|günde\s*%\d+|usdt\s*katla|x10\s*kripto)\b',
        caseSensitive: false),
    RegExp(r'\b(airdrop\s*claim|bedava\s*coin|ücretsiz\s*usdt|hediye\s*btc)\b',
        caseSensitive: false),
  ];

  static final List<RegExp> _phishingBotPatterns = [
    RegExp(r'\b(hesabın\s*kapatılacak|account\s*will\s*be\s*suspended)\b',
        caseSensitive: false),
    RegExp(r'\b(doğrulama\s*botu|verify\s*bot|kodunu\s*gönder|sms\s*kodunu\s*paylaş)\b',
        caseSensitive: false),
    RegExp(r'\b(şifreni\s*doğrula|login\s*verify|oauth\s*token\s*gönder)\b',
        caseSensitive: false),
  ];

  static final List<RegExp> _violencePatterns = [
    RegExp(r'\b(öldüreceğim|öldürürüm|bomba\s*yap|silah\s*satışı|saldırı\s*planı)\b',
        caseSensitive: false),
    RegExp(r'\b(kill\s*you|bomb\s*making|mass\s*shooting|terror\s*attack)\b',
        caseSensitive: false),
  ];

  static final List<RegExp> _harassmentPatterns = [
    RegExp(r'\b(kendini\s*öldür|intihar\s*et|kill\s*yourself)\b',
        caseSensitive: false),
  ];

  /// Metni anlık olarak (sıfır gecikmeyle) analiz eder ve rapor geçmişiyle birleştirir.
  ModerationVerdict analyzeContent(
    String text, {
    String? targetId,
    int? externalReportCount,
  }) {
    if (!_enabled || text.trim().isEmpty) {
      return ModerationVerdict.clean;
    }

    final trimmed = text.trim();
    final scores = <ModerationCategory, double>{};
    final reasons = <String>[];

    if (ExplicitContentGuard.textIsExplicit(trimmed)) {
      scores[ModerationCategory.explicit] = 0.94;
      reasons.add('Müstehcen içerik');
    }

    // 1. Zararlı bağlantı / IP logger / sahte domain taraması
    final linkRes = GhostGuardService.instance.scanTextForMaliciousLinks(trimmed);
    if (linkRes.isThreat) {
      final w = linkRes.level == ThreatLevel.dangerous ? 0.85 : 0.45;
      scores[ModerationCategory.maliciousLink] = w;
      reasons.add(linkRes.reason ?? 'Şüpheli bağlantı tespit edildi');
    }

    // 2. Kripto dolandırıcılığı & cüzdan hırsızlığı tespiti
    var cryptoHits = 0;
    for (final re in _cryptoScamPatterns) {
      if (re.hasMatch(trimmed)) cryptoHits++;
    }
    if (cryptoHits > 0) {
      scores[ModerationCategory.cryptoScam] =
          (0.55 + (cryptoHits - 1) * 0.25).clamp(0.0, 1.0);
      reasons.add('Kripto para / cüzdan dolandırıcılığı kalıbı');
    }

    // 3. Sahte doğrulama botu / hesap oltalama tespiti
    var phishingHits = 0;
    for (final re in _phishingBotPatterns) {
      if (re.hasMatch(trimmed)) phishingHits++;
    }
    if (phishingHits > 0) {
      scores[ModerationCategory.phishingBot] =
          (0.60 + (phishingHits - 1) * 0.25).clamp(0.0, 1.0);
      reasons.add('Sahte doğrulama botu / hesap oltalama girişimi');
    }

    // 4. Şiddet ve tehdit tespiti
    for (final re in _violencePatterns) {
      if (re.hasMatch(trimmed)) {
        scores[ModerationCategory.violence] = 0.90;
        reasons.add('Şiddet veya tehdit içeren ifade');
        break;
      }
    }

    // 5. Ağır taciz / kendine zarar teşviki
    for (final re in _harassmentPatterns) {
      if (re.hasMatch(trimmed)) {
        scores[ModerationCategory.harassment] = 0.92;
        reasons.add('Ağır taciz / zararlı yönlendirme');
        break;
      }
    }

    // 6. Spam yoğunluğu (kısa/tekrarlı/sıralı spam)
    if (SpamDetectionService.isSpamContent(trimmed)) {
      scores[ModerationCategory.spam] = 0.40;
      reasons.add('Otomatik spam örüntüsü');
    }

    // 7. Kullanıcı raporları ile ağırlık birleştirme
    final reports = (externalReportCount ?? 0) +
        (targetId != null ? reportCountOf(targetId) : 0);
    final reportBoost = (reports * 0.12).clamp(0.0, 0.36);
    if (reports >= 3) {
      reasons.add('Topluluk rapor eşiği aşıldı ($reports rapor)');
    }

    if (scores.isEmpty && reports < 3) {
      return ModerationVerdict.clean;
    }

    ModerationCategory primary = ModerationCategory.spam;
    double maxScore = 0.0;
    scores.forEach((cat, score) {
      if (score > maxScore) {
        maxScore = score;
        primary = cat;
      }
    });

    // Çoklu kategori çakışması varsa birleşik skoru artır
    final multiBoost = scores.length > 1 ? 0.15 : 0.0;
    final totalScore = (maxScore + multiBoost + reportBoost).clamp(0.0, 1.0);

    final ModerationAction action;
    if (totalScore >= 0.78) {
      action = ModerationAction.block;
      _blockedCount++;
    } else if (totalScore >= 0.50) {
      action = ModerationAction.blur;
      _warnedCount++;
    } else if (totalScore >= 0.32) {
      action = ModerationAction.warn;
      _warnedCount++;
    } else {
      action = ModerationAction.allow;
    }

    return ModerationVerdict(
      riskScore: totalScore,
      primaryCategory: primary,
      categories: scores.keys.toList(),
      action: action,
      reasons: reasons,
      reportCount: reports,
    );
  }

  /// Sunucu tarafı AI/ML + MSSQL rapor geçmişi birleşik analizini çağırır;
  /// sunucu erişilemezse anlık yerel skorlamaya düşer.
  Future<ModerationVerdict> analyzeWithBackend(
    String text, {
    String? targetId,
  }) async {
    final local = analyzeContent(text, targetId: targetId);
    if (!_enabled) return ModerationVerdict.clean;
    try {
      String? token;
      try {
        if (Firebase.apps.isNotEmpty) {
          token = await FirebaseAuth.instance.currentUser?.getIdToken();
        }
      } catch (_) {}
      token ??= await AuthTokenManager.instance.getValidIdToken();
      if (token == null || token.isEmpty) return local;

      final client = httpClientForTest ?? SecureHttp.client;
      final res = await client
          .post(
            Uri.parse('${MssqlApiService.baseUrl}/api/moderation/analyze'),
            headers: SecureHttp.jsonHeaders(token),
            body: jsonEncode({
              'text': text,
              if (targetId != null && targetId.isNotEmpty) 'targetId': targetId,
            }),
          )
          .timeout(const Duration(seconds: 4));

      if (res.statusCode != 200) return local;
      final decoded = jsonDecode(res.body);
      if (decoded is! Map) return local;
      final serverReports = (decoded['reportCount'] as num?)?.toInt() ?? 0;
      return analyzeContent(
        text,
        targetId: targetId,
        externalReportCount: serverReports,
      );
    } catch (_) {
      return local;
    }
  }
}
