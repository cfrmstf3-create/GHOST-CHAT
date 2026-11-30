/// Hikaye yaşam süresi. Firestore ve arayüz aynı kuralı kullanır.
class StoryPolicy {
  static const Duration lifetime = Duration(hours: 24);

  static DateTime expiresAt(DateTime createdAt) => createdAt.add(lifetime);

  static bool isLive(DateTime createdAt, DateTime now) =>
      now.isBefore(expiresAt(createdAt));

  /// İzleyiciyi bir kez ekler. Boş kimlik yok sayılır.
  static List<String> addViewer(List<String> viewers, String uid) {
    if (uid.isEmpty || viewers.contains(uid)) return List<String>.from(viewers);
    return [...viewers, uid];
  }
}
