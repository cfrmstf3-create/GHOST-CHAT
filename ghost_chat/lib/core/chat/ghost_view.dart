/// Özel mesajda bir kez açılan, sonra kaybolan gönderi.
class GhostView {
  static const tombstone = '·';
  static const lives = ['once', 'hour', 'tonight'];

  static bool isLife(String? life) => life != null && lives.contains(life);

  static String label(String life) {
    switch (life) {
      case 'hour':
        return '1 saat';
      case 'tonight':
        return 'Bu gece';
      case 'once':
        return 'Bir kez';
      default:
        return '';
    }
  }

  static DateTime deadline(String life, DateTime now) {
    if (life == 'hour') return now.add(const Duration(hours: 1));
    if (life == 'tonight') {
      final morning = DateTime(now.year, now.month, now.day, 5);
      if (now.isBefore(morning)) return morning;
      final midnight = DateTime(now.year, now.month, now.day, 23, 59, 59);
      if (now.isBefore(midnight)) return midnight;
      return DateTime(now.year, now.month, now.day + 1, 5);
    }
    return now.add(const Duration(hours: 24));
  }

  static bool spent({
    required String life,
    required String text,
    DateTime? openedAt,
    DateTime? expiresAt,
    DateTime? now,
  }) {
    if (!isLife(life)) return false;
    if (openedAt != null || text == tombstone) return true;
    final clock = now ?? DateTime.now();
    return expiresAt != null && !clock.isBefore(expiresAt);
  }
}
