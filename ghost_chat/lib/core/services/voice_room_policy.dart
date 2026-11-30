/// Ses odası kapasitesi.
///
/// Tam mesh WebRTC her katılımcıyı diğer herkese bağlar. Bağlantı sayısı
/// kişi sayısıyla karesel büyüdüğü için oda sert bir sınırda kapanır.
/// Video ve ekran paylaşımı daha erken kapanır; oda sesle devam eder.
class VoiceRoomPolicy {
  /// Kendisi hariç bağlanabilecek uzak kişi sayısı.
  /// Tam ağ 12 kişide 66 bağlantıya çıkar; bunun üstü bu mimaride kararsız.
  static const int maxRemotePeers = 11;

  /// Kamera ve ekran paylaşımının açık kaldığı toplam kişi sayısı (kendisi dahil).
  static const int videoParticipantLimit = 6;

  static int get maxParticipants => maxRemotePeers + 1;

  static bool canJoin(int otherActiveCount) =>
      otherActiveCount < maxRemotePeers;

  static bool allowVideo(int totalParticipants) =>
      totalParticipants <= videoParticipantLimit;
}

class VoiceRoomFullException implements Exception {
  final int maxParticipants;
  const VoiceRoomFullException(this.maxParticipants);

  @override
  String toString() =>
      'Ses odası dolu. En fazla $maxParticipants kişi katılabilir.';
}
