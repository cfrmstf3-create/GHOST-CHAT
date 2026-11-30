/// Bulut listesi kısa, boş veya hatalı gelse bile eldeki toplulukları düşürmez.
class ServerKeep {
  static List<T> merge<T>({
    required List<T> incoming,
    required List<T> previous,
    required String Function(T item) idOf,
    required bool Function(T item) keepPrevious,
    bool trustEmptyIncoming = false,
  }) {
    if (!trustEmptyIncoming && incoming.isEmpty) {
      return List<T>.from(previous);
    }
    final seen = <String>{};
    final out = <T>[];
    for (final item in incoming) {
      final id = idOf(item);
      if (id.isEmpty || !seen.add(id)) continue;
      out.add(item);
    }
    for (final item in previous) {
      final id = idOf(item);
      if (id.isEmpty || !keepPrevious(item) || !seen.add(id)) continue;
      out.add(item);
    }
    return out;
  }

  /// Bir sunucunun buluttan hiç kanalı gelmediyse yerel kanalları yerinde kalır.
  static List<T> mergeChildren<T>({
    required List<T> incoming,
    required List<T> previous,
    required String Function(T item) idOf,
    required String Function(T item) parentOf,
    required Set<String> keptParents,
    bool trustEmptyIncoming = false,
  }) {
    if (!trustEmptyIncoming && incoming.isEmpty) {
      return previous
          .where((item) => keptParents.contains(parentOf(item)))
          .toList();
    }
    final parentsWithCloud = incoming.map(parentOf).toSet();
    final seen = incoming.map(idOf).toSet();
    final out = List<T>.from(incoming);
    for (final item in previous) {
      final parent = parentOf(item);
      if (!keptParents.contains(parent)) continue;
      if (parentsWithCloud.contains(parent)) continue;
      if (!seen.add(idOf(item))) continue;
      out.add(item);
    }
    return out;
  }
}
