import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/chat/ghost_view.dart';

void main() {
  test('bir saatlik gönderi süresinden sonra tükenir', () {
    final start = DateTime(2026, 11, 30, 20);
    final end = GhostView.deadline('hour', start);
    expect(
      GhostView.spent(
        life: 'hour',
        text: 'gizli',
        expiresAt: end,
        now: start.add(const Duration(hours: 1, minutes: 1)),
      ),
      isTrue,
    );
  });

  test('açılınca içerik tükenmiş sayılır', () {
    expect(
      GhostView.spent(
        life: 'once',
        text: 'gizli',
        openedAt: DateTime(2026, 11, 30, 21),
      ),
      isTrue,
    );
  });

  test('bu gece sabah beşten önce gönderilirse sabaha kadar durur', () {
    final now = DateTime(2026, 11, 30, 1, 15);
    expect(GhostView.deadline('tonight', now), DateTime(2026, 11, 30, 5));
  });
}
