/// Ses odası kapasitesi.
///
/// Tam mesh WebRTC her katılımcıyı diğer herkese bağlar. Bağlantı sayısı
/// kişi sayısıyla karesel büyüdüğü için oda sert bir sınırda kapanır.
/// Video ve ekran paylaşımı daha erken kapanır; oda sesle devam eder.
class VoiceRoomPolicy {
  /// Kendisi hariç bağlanabilecek uzak kişi sayısı.
  /// Ses odası en fazla 20 katılımcıya kadar (kendisi + 19 uzak) açıktır.
  /// Video ve ekran paylaşımı 6 kişiden sonra otomatik kapanır; oda sesle devam eder.
  static const int maxRemotePeers = 19;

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
