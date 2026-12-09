import 'dart:convert';

/// Sohbet balonuna gömülen karar kartı.
///
/// Metin `⟦gc1⟧` ile başlar ve geri kalanı JSON'dur. Oy, mesajın tepki
/// haritasında `§0` gibi bir jeton olarak durur; böylece mevcut mesaj
/// güncelleme kuralları iki tarafın da oy vermesine izin verir.
class DecisionCard {
  static const marker = '⟦gc1⟧';

  final String kind;
  final String title;
  final List<String> options;
  final double amount;

  const DecisionCard({
    required this.kind,
    required this.title,
    required this.options,
    this.amount = 0,
  });

  bool get isPoll => kind == 'poll';
  bool get isMeetup => kind == 'meetup';
  bool get isSplit => kind == 'split';

  String get kindLabel {
    if (isMeetup) return 'Buluşma';
    if (isSplit) return 'Hesap bölüşümü';
    return 'Oylama';
  }

  static String voteToken(int index) => '§$index';

  static int? voteIndex(String token) {
    if (!token.startsWith('§')) return null;
    return int.tryParse(token.substring(1));
  }

  static bool isVoteToken(String token) => voteIndex(token) != null;

  String encode() {
    return '$marker${jsonEncode({
          'k': kind,
          't': title,
          'o': options,
          if (amount > 0) 'a': amount,
        })}';
  }

  static DecisionCard? tryParse(String? text) {
    if (text == null || !text.startsWith(marker)) return null;
    try {
      final raw = jsonDecode(text.substring(marker.length));
      if (raw is! Map) return null;
      final options = raw['o'];
      if (options is! List || options.isEmpty) return null;
      final kind = '${raw['k'] ?? 'poll'}';
      if (kind != 'poll' && kind != 'meetup' && kind != 'split') return null;
      final amount = raw['a'];
      return DecisionCard(
        kind: kind,
        title: '${raw['t'] ?? ''}'.trim(),
        options: options.map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList(),
        amount: amount is num ? amount.toDouble() : double.tryParse('$amount') ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  /// `uid -> oy jetonu` haritasından seçenek başına oy sayısı.
  static List<int> tally(Map<String, String> reactions, int optionCount) {
    final counts = List<int>.filled(optionCount, 0);
    for (final token in reactions.values) {
      final index = voteIndex(token);
      if (index != null && index >= 0 && index < optionCount) {
        counts[index] += 1;
      }
    }
    return counts;
  }
}
