import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/chat/decision_card.dart';
import 'package:ghost_chat/core/chat/live_translate.dart';
import 'package:ghost_chat/core/chat/local_search_index.dart';

void main() {
  test('karar kartı kodlanır, çözülür ve oylar sayılır', () {
    final card = DecisionCard(
      kind: 'meetup',
      title: 'Akşam nerede?',
      options: const ['Kafe', 'Ev'],
    );
    final parsed = DecisionCard.tryParse(card.encode());
    expect(parsed, isNotNull);
    expect(parsed!.title, 'Akşam nerede?');
    expect(parsed.options, ['Kafe', 'Ev']);
    expect(DecisionCard.tryParse('normal mesaj'), isNull);

    final counts = DecisionCard.tally(
      {'a': DecisionCard.voteToken(0), 'b': DecisionCard.voteToken(0), 'c': '👍'},
      2,
    );
    expect(counts, [2, 0]);
  });

  test('hesap kartı tutarı korur', () {
    final card = DecisionCard(
      kind: 'split',
      title: 'Yemek',
      options: const ['Varım', 'Yokum'],
      amount: 1200,
    );
    final parsed = DecisionCard.tryParse(card.encode());
    expect(parsed!.amount, 1200);
    expect(parsed.isSplit, isTrue);
  });

  test('çeviri dili Türkçe ve İngilizceyi ayırır', () {
    expect(LiveTranslate.detect('Merhaba, yarın gelir misin?'), 'tr');
    expect(LiveTranslate.detect('Hello, are you coming tomorrow?'), 'en');
    expect(LiveTranslate.detect('Hallo, wir treffen uns morgen'), 'de');
  });

  test('yerel indeks yazım hatasını ve bağlantıyı bulur', () {
    const docs = [
      SearchDoc(
        id: '1',
        kind: 'mesaj',
        title: 'Yarın kafe buluşması',
        body: 'Yarın kafe buluşması https://maps.example/kafe',
        ref: 'peer',
      ),
      SearchDoc(
        id: '1#url',
        kind: 'bağlantı',
        title: 'https://maps.example/kafe',
        body: 'https://maps.example/kafe',
        ref: 'peer',
      ),
      SearchDoc(
        id: '2',
        kind: 'dosya',
        title: 'butce.pdf',
        body: 'butce.pdf hesap dokumu',
        ref: 'peer',
      ),
    ];
    final fuzzy = LocalSearchIndex.query(docs, 'kafw');
    expect(fuzzy.map((h) => h.doc.id), contains('1'));
    final link = LocalSearchIndex.query(docs, 'maps.example');
    expect(link.any((h) => h.doc.kind == 'bağlantı'), isTrue);
    final file = LocalSearchIndex.query(docs, 'butce');
    expect(file.any((h) => h.doc.kind == 'dosya'), isTrue);
  });
}
