import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/constants/app_colors.dart';
import 'package:ghost_chat/core/services/app_data_service.dart';

void main() {
  group('Enterprise Admin, Announcements & Theme Enhancements', () {
    test('GhostAnnouncement serializes and deserializes cleanly', () {
      final now = DateTime.utc(2026, 11, 28, 18, 30);
      final ann = GhostAnnouncement(
        id: 'ann_100',
        title: 'GHOST CHAT v2.5 Yayında',
        body: 'Yeni kurumsal yönetim konsolu ve tasarım sistemi eklendi.',
        priority: 'important',
        authorName: 'GHOST Yönetim',
        createdAt: now,
      );

      final json = ann.toJson();
      final restored = GhostAnnouncement.fromJson(json);

      expect(restored.id, 'ann_100');
      expect(restored.title, 'GHOST CHAT v2.5 Yayında');
      expect(restored.priority, 'important');
      expect(restored.authorName, 'GHOST Yönetim');
      expect(restored.createdAt.toUtc(), now);
    });

    test('AppDataService.userFromMap preserves admin privilege & ban fields',
        () {
      final user = AppDataService.userFromMap({
        'uid': 'usr_42',
        'username': 'cyber_ghost',
        'fullName': 'Cyber Ghost',
        'email': 'ghost@ghostchat.im',
        'isVerified': true,
        'badge': '🛡️ MODERATÖR',
        'isBanned': true,
        'banReason': 'Oltalama bağlantısı paylaşımı',
        'followersCount': 120,
      });

      expect(user.uid, 'usr_42');
      expect(user.isVerified, isTrue);
      expect(user.badge, '🛡️ MODERATÖR');
      expect(user.isBanned, isTrue);
      expect(user.banReason, 'Oltalama bağlantısı paylaşımı');
      expect(user.followersCount, 120);
    });

    test('GhostServer.copyWith toggles verification state without data loss',
        () {
      final srv = GhostServer(
        id: 'srv_1',
        name: 'Siber Topluluk',
        iconEmoji: '🛡️',
        ownerId: 'uid_owner',
        description: 'Güvenlik odaklı sunucu',
        createdAt: DateTime.utc(2026, 1, 1),
        code: 'ABC-1234-XYZ',
        isVerified: false,
      );

      final verified = srv.copyWith(isVerified: true);
      expect(verified.id, 'srv_1');
      expect(verified.code, 'ABC-1234-XYZ');
      expect(verified.isVerified, isTrue);
    });

    test('only normal and white themes remain', () {
      AppColors.setTheme('Gece Kızılı');
      expect(AppColors.isLight, isFalse);
      expect(AppColors.currentTheme, 'Normal');
      expect(AppColors.accent, const Color(0xFF7C5CFF));

      AppColors.setTheme('Beyaz');
      expect(AppColors.isLight, isTrue);
      expect(AppColors.currentTheme, 'Beyaz');

      AppColors.setTheme('Neon Mor');
      expect(AppColors.currentTheme, 'Normal');
      expect(AppColors.accent, const Color(0xFF7C5CFF));
    });
  });
}
