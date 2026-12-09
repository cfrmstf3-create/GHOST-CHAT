import '../services/app_data_service.dart';
import 'search_text.dart';

class SearchDoc {
  final String id;
  final String kind;
  final String title;
  final String body;
  final String ref;

  const SearchDoc({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.ref,
  });
}

class LocalSearchHit {
  final SearchDoc doc;
  final int score;

  const LocalSearchHit(this.doc, this.score);
}

/// Cihazdaki mesaj, bağlantı ve dosya metinlerinde sunucuya gitmeden
/// bulanık arama. Sözlük, kelime uzunluğu ve ilk harfe göre bölünür.
class LocalSearchIndex {
  LocalSearchIndex._();

  static final RegExp _link = RegExp(r'https?://[^\s<>]+', caseSensitive: false);

  static List<SearchDoc> catalog(AppDataService data) {
    final docs = <SearchDoc>[];
    data.chatMessages.forEach((peer, messages) {
      for (final message in messages) {
        final text = AppDataService.searchableChatText(message);
        if (text == null) continue;
        docs.add(SearchDoc(
          id: message.id,
          kind: 'mesaj',
          title: text,
          body: text,
          ref: peer,
        ));
        _addExtracts(docs, text, message.id, peer);
      }
    });
    for (final entry in data.channelMessagesById.entries) {
      for (final message in entry.value) {
        final text = message.text.trim();
        if (text.isEmpty || text.startsWith('⟦gc1⟧')) continue;
        docs.add(SearchDoc(
          id: message.id,
          kind: 'kanal',
          title: text,
          body: '${message.senderUsername} $text',
          ref: message.channelId,
        ));
        _addExtracts(docs, text, message.id, message.channelId);
      }
    }
    return docs;
  }

  static void _addExtracts(
    List<SearchDoc> docs,
    String text,
    String id,
    String ref,
  ) {
    for (final match in _link.allMatches(text)) {
      final url = match.group(0) ?? '';
      if (url.length < 8) continue;
      docs.add(SearchDoc(
        id: '$id#url',
        kind: 'bağlantı',
        title: url,
        body: url,
        ref: ref,
      ));
    }
    if (text.startsWith('[dosya:') ||
        text.contains('data:application') ||
        RegExp(r'\.(pdf|zip|docx|mp3|mp4|apk)(\?|$)', caseSensitive: false)
            .hasMatch(text)) {
      docs.add(SearchDoc(
        id: '$id#file',
        kind: 'dosya',
        title: text,
        body: text,
        ref: ref,
      ));
    }
  }

  static List<LocalSearchHit> query(
    List<SearchDoc> docs,
    String raw, {
    int limit = 24,
  }) {
    final tokens = SearchText.tokens(raw);
    if (tokens.isEmpty || docs.isEmpty) return const [];

    final buckets = <String, List<String>>{};
    final wordsOf = <List<String>>[];
    for (var i = 0; i < docs.length; i++) {
      final words = SearchText.tokens('${docs[i].title} ${docs[i].body}');
      wordsOf.add(words);
      for (final word in words) {
        if (word.length < 2 || word.length > 32) continue;
        final bucket = '${word.length}:${word.codeUnitAt(0)}';
        (buckets[bucket] ??= <String>[]).add(word);
      }
    }

    final hits = <LocalSearchHit>[];
    for (var i = 0; i < docs.length; i++) {
      var score = 0;
      var matched = 0;
      for (final token in tokens) {
        final strength = _best(token, wordsOf[i], buckets);
        if (strength <= 0) {
          matched = -1;
          break;
        }
        matched++;
        score += strength;
      }
      if (matched == tokens.length) {
        hits.add(LocalSearchHit(docs[i], score));
      }
    }
    hits.sort((a, b) => b.score.compareTo(a.score));
    if (hits.length > limit) return hits.sublist(0, limit);
    return hits;
  }

  static int _best(
    String token,
    List<String> words,
    Map<String, List<String>> buckets,
  ) {
    var best = 0;
    for (final word in words) {
      if (word == token) return 100;
      if (word.contains(token) || (token.length >= 4 && token.contains(word))) {
        best = best < 70 ? 70 : best;
      }
    }
    if (best >= 70 || token.length < 4) return best;
    final start = token.length - 1;
    final end = token.length + 1;
    final seen = <String>{};
    for (var len = start; len <= end; len++) {
      final list = buckets['$len:${token.codeUnitAt(0)}'];
      if (list == null) continue;
      for (final word in list) {
        if (!seen.add(word)) continue;
        if (_distance(token, word) <= 1) return 55;
      }
    }
    return best;
  }

  static int _distance(String a, String b) {
    if (a == b) return 0;
    if ((a.length - b.length).abs() > 1) return 9;
    var i = 0;
    var j = 0;
    var edits = 0;
    while (i < a.length && j < b.length) {
      if (a.codeUnitAt(i) == b.codeUnitAt(j)) {
        i++;
        j++;
        continue;
      }
      edits++;
      if (edits > 1) return edits;
      if (a.length > b.length) {
        i++;
      } else if (b.length > a.length) {
        j++;
      } else {
        i++;
        j++;
      }
    }
    if (i < a.length || j < b.length) edits++;
    return edits;
  }
}
