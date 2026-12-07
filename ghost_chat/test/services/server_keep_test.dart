import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/services/server_keep.dart';

void main() {
  test('boş bulut listesi yerel sunucuları silmez', () {
    final kept = ServerKeep.merge<String>(
      incoming: const [],
      previous: const ['kamp', 'kutuphane'],
      idOf: (s) => s,
      keepPrevious: (_) => true,
    );
    expect(kept, ['kamp', 'kutuphane']);
  });

  test('bulutta olmayan üyelik ve takip geri gelir', () {
    final kept = ServerKeep.merge<String>(
      incoming: const ['baska'],
      previous: const ['benim', 'takip'],
      idOf: (s) => s,
      keepPrevious: (s) => s == 'benim' || s == 'takip',
    );
    expect(kept, containsAll(['baska', 'benim', 'takip']));
  });

  test('ayrılan sunucu yalnızca üyelik olarak geri gelmez', () {
    final kept = ServerKeep.merge<String>(
      incoming: const ['genel'],
      previous: const ['ayrildim'],
      idOf: (s) => s,
      keepPrevious: (s) => s != 'ayrildim',
    );
    expect(kept, ['genel']);
  });

  test('kanalı boş dönen sunucunun eski kanalları durur', () {
    final channels = ServerKeep.mergeChildren<Map<String, String>>(
      incoming: const [
        {'id': 'c1', 'server': 'a'},
      ],
      previous: const [
        {'id': 'c2', 'server': 'b'},
        {'id': 'eski', 'server': 'a'},
      ],
      idOf: (c) => c['id']!,
      parentOf: (c) => c['server']!,
      keptParents: {'a', 'b'},
    );
    expect(channels.map((c) => c['id']), ['c1', 'c2']);
  });
}
