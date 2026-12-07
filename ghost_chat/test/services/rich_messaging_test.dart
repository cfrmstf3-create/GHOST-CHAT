import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/l10n/app_l10n.dart';
import 'package:ghost_chat/core/services/app_data_service.dart';

void main() {
  group('Rich GhostChatMessage & AppL10n', () {
    test('serializes and deserializes replies, edits, reactions, and voice notes', () {
      final original = GhostChatMessage(
        id: 'msg_1',
        senderUid: 'alice',
        receiverUid: 'bob',
        text: 'Düzenlenmiş yanıt',
        audioDataUri: 'data:audio/wav;base64,UklGRg==',
        audioDurationSec: 4,
        replyToId: 'msg_0',
        replyToText: 'İlk mesaj',
        replyToSender: 'Bob',
        isEdited: true,
        reactions: const {'bob': '🔥', 'alice': '❤️'},
        timestamp: DateTime.utc(2026, 11, 28, 18, 0),
        isRead: true,
      );

      final json = original.toJson();
      final decoded = GhostChatMessage.fromJson(json);

      expect(decoded.id, 'msg_1');
      expect(decoded.text, 'Düzenlenmiş yanıt');
      expect(decoded.audioDataUri, 'data:audio/wav;base64,UklGRg==');
      expect(decoded.audioDurationSec, 4);
      expect(decoded.replyToId, 'msg_0');
      expect(decoded.replyToText, 'İlk mesaj');
      expect(decoded.replyToSender, 'Bob');
      expect(decoded.isEdited, isTrue);
      expect(decoded.reactions['bob'], '🔥');
      expect(decoded.isRead, isTrue);
    });

    test('AppL10n switches cleanly between Turkish and English', () async {
      await AppL10n.instance.setLanguage('en');
      expect(AppL10n.instance.tr('Merhaba', 'Hello'), 'Hello');

      await AppL10n.instance.setLanguage('tr');
      expect(AppL10n.instance.tr('Merhaba', 'Hello'), 'Merhaba');
    });
  });
}
