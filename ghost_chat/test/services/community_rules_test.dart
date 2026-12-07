import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/services/community_rules.dart';

void main() {
  final now = DateTime(2026, 11, 30, 20);

  test('yasak, yavaş mod ve kelime filtresi mesajı durdurur', () {
    expect(
      SendGate.check(
        banned: true,
        timeoutUntil: null,
        verification: 'none',
        joinedAt: null,
        isOwner: false,
        roleIds: const [],
        uid: 'a',
        policy: const ChannelPolicy(),
        words: const [],
        lastSent: null,
        text: 'merhaba',
        now: now,
      ),
      'Bu sunucudan yasaklısın.',
    );
    expect(
      SendGate.check(
        banned: false,
        timeoutUntil: null,
        verification: 'none',
        joinedAt: null,
        isOwner: false,
        roleIds: const [],
        uid: 'a',
        policy: const ChannelPolicy(slowSeconds: 10),
        words: const [],
        lastSent: now.subtract(const Duration(seconds: 3)),
        text: 'merhaba',
        now: now,
      ),
      'Yavaş mod açık. Biraz bekle.',
    );
    expect(
      SendGate.check(
        banned: false,
        timeoutUntil: null,
        verification: 'none',
        joinedAt: null,
        isOwner: false,
        roleIds: const [],
        uid: 'a',
        policy: const ChannelPolicy(),
        words: const ['spam'],
        lastSent: null,
        text: 'bu bir SPAM',
        now: now,
      ),
      'Bu mesaj sunucu filtresine takıldı.',
    );
  });

  test('rol yasağı yazmayı kapatır, üye izni onu açar', () {
    const denied = ChannelPolicy(overwrites: [
      DeskOverwrite(target: 'role:mod', send: -1),
    ]);
    expect(
      SendGate.allows(denied, const ['mod'], 'a', send: true),
      isFalse,
    );
    const opened = ChannelPolicy(overwrites: [
      DeskOverwrite(target: 'role:mod', send: -1),
      DeskOverwrite(target: 'user:a', send: 1),
    ]);
    expect(SendGate.allows(opened, const ['mod'], 'a', send: true), isTrue);
  });

  test('davet süresi ve hakkı bitince kapanır', () {
    final invite = DeskInvite(
      code: 'ABCD2345',
      serverId: 'srv',
      maxUses: 1,
      uses: 1,
      expiresAt: now.add(const Duration(hours: 1)),
    );
    expect(invite.alive(now), isFalse);
    final fresh = DeskInvite(
      code: 'ABCD2345',
      serverId: 'srv',
      maxUses: 2,
      uses: 0,
      expiresAt: now.subtract(const Duration(minutes: 1)),
    );
    expect(fresh.alive(now), isFalse);
  });
}
