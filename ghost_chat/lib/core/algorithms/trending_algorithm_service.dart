import 'dart:math' as math;
import '../services/app_data_service.dart';

/// GHOST CHAT Gelişmiş Popülarite & Trend Algoritması Motoru
///
/// Hacker News (Zaman Bozunumu / Time Decay) ve Reddit Hot (Logaritmik Ölçek)
/// matematiksel modellerini temel alarak hem Gönderiler (Posts) hem de
/// Sunucular/Topluluklar (Servers) için anlık trend skorları hesaplar.
class TrendingAlgorithmService {
  TrendingAlgorithmService._();
  static final TrendingAlgorithmService instance = TrendingAlgorithmService._();

  // Algoritma Sabitleri
  static const double hackerNewsGravity = 1.8; // Yerçekimi katsayısı (G)
  static const double serverGravity = 1.5;

  // =========================================================================
  // 1. GÖNDERİ / İÇERİK POPÜLARİTE SKORU (HACKER NEWS + REDDIT HİBRİT)
  // =========================================================================
  /// [GhostPostModel] için anlık trend puanı hesaplar.
  ///
  /// * Puan (P): Beğeniler (1x) + Yorumlar (2.5x) + Medya Varlığı (+5 puan)
  /// * Zaman (T): Paylaşım anından bu yana geçen süre (saat cinsinden)
  /// * Formül: Score = (P - 1) / ((T + 2) ^ 1.8)
  static double calculatePostScore(GhostPostModel post) {
    final now = DateTime.now();
    final ageInHours = math.max(0.0, now.difference(post.createdAt).inMinutes / 60.0);

    // Etkileşim puanı (Yorumlar tartışmayı gösterdiği için beğeniye göre daha ağırlıklıdır)
    double points = (post.likesCount * 1.0) + (post.commentsCount * 2.5);
    
    // Görsel veya video içeren gönderiler keşfette daha çok ilgi çeker
    if (post.imageUrl != null || post.videoUrl != null) {
      points += 4.0;
    }

    // Negatif veya sıfır puanları minimum 0'a çek
    final baseScore = math.max(0.0, points);

    // Hacker News Time-Decay formülü: S = P / (T + 2)^G
    final denominator = math.pow(ageInHours + 2.0, hackerNewsGravity);
    final score = (baseScore + 1.0) / denominator;

    return score.toDouble();
  }

  /// Gönderi listesini en popülerden (Hot / Trending) en düşüğe doğru sıralar.
  static List<GhostPostModel> rankPosts(List<GhostPostModel> posts) {
    final list = List<GhostPostModel>.from(posts);
    list.sort((a, b) {
      final scoreA = calculatePostScore(a);
      final scoreB = calculatePostScore(b);
      return scoreB.compareTo(scoreA); // Azalan sıralama
    });
    return list;
  }

  // =========================================================================
  // 2. SUNUCU / TOPLULUK TREND VE CANLILIK SKORU (COMMUNITY VELOCITY)
  // =========================================================================
  /// Bir sunucunun öne çıkanlar vitrinine çıkabilmesi için:
  ///
  /// * Çevrimiçi Üye (1.5x)
  /// * Canlı Ses Kanalı Katılımcıları (Voice Activity) (5.0x - En değerli sinyal)
  /// * Son 1 saatteki Etkileşim Hızı (Velocity) ve Benzersiz Katılımcı Sayısı
  /// * Toplam Üye Sayısının logaritmik etkisi (Büyük sunucuların küçükleri ezmesini engeller)
  /// * Son aktivite üzerinden geçen süreye bağlı Time-Decay
  static double calculateServerScore({
    required GhostServer server,
    int activeVoiceUsers = 0,
    int recentMessageCount = 0,
    int uniqueRecentSpeakers = 0,
    DateTime? lastActivityAt,
  }) {
    final now = DateTime.now();
    final effectiveLastActivity = lastActivityAt ?? server.createdAt;
    final ageInHours = math.max(0.0, now.difference(effectiveLastActivity).inMinutes / 60.0);

    // 1. Logaritmik Üye Tabanı Puanı (Örn: 1000 üye ile 10000 üye arasındaki fark logaritmiktir)
    final memberBaseScore = math.log(math.max(server.memberCount, 1)) / math.ln10;

    // 2. Canlılık Ağırlıkları
    final onlineScore = server.onlineCount * 1.5;
    final voiceBonus = activeVoiceUsers * 5.0; // Ses odasındaki aktif konuşma en yüksek skoru getirir
    final messageVelocity = recentMessageCount * 0.8;
    final uniqueParticipantMultiplier = uniqueRecentSpeakers > 0 ? (1.0 + (uniqueRecentSpeakers * 0.2)) : 1.0;

    // Ham Puan
    final rawPoints = (memberBaseScore + onlineScore + voiceBonus + messageVelocity) * uniqueParticipantMultiplier;

    // 3. Zaman Bozunumu (Tazelik): Aktif olmayan sunucu zamanla vitrinden düşer
    final denominator = math.pow(ageInHours + 2.0, serverGravity);
    final score = (rawPoints + 1.0) / denominator;

    return score.toDouble();
  }

  /// Sunucu listesini hesaplanan Trend puanına göre sıralar
  static List<GhostServer> rankServers(
    List<GhostServer> servers, {
    Map<String, int> voiceUsersPerServer = const {},
  }) {
    final list = List<GhostServer>.from(servers);
    list.sort((a, b) {
      final voiceA = voiceUsersPerServer[a.id] ?? 0;
      final voiceB = voiceUsersPerServer[b.id] ?? 0;
      final scoreA = calculateServerScore(server: a, activeVoiceUsers: voiceA);
      final scoreB = calculateServerScore(server: b, activeVoiceUsers: voiceB);
      return scoreB.compareTo(scoreA);
    });
    return list;
  }
}
