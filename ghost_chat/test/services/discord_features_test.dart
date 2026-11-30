import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/chat/rich_text_parser.dart';
import 'package:ghost_chat/core/services/custom_status_service.dart';
import 'package:ghost_chat/core/services/voice_mesh_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Rich text parser (spoiler, code, mention, channel)', () {
    test('parses spoiler, inline code, mention, and channel tokens', () {
      final tokens = parseRichTokens(
        'Selam @everyone #genel kanalında ||gizli bilgi|| ve `flutter test` var',
      );
      expect(tokens.any((t) => t.type == RichTokenType.mention && t.text == '@everyone'), isTrue);
      expect(tokens.any((t) => t.type == RichTokenType.channel && t.text == '#genel'), isTrue);
      expect(tokens.any((t) => t.type == RichTokenType.spoiler && t.text == 'gizli bilgi'), isTrue);
      expect(tokens.any((t) => t.type == RichTokenType.inlineCode && t.text == 'flutter test'), isTrue);
    });

    test('parses fenced code block with language', () {
      final tokens = parseRichTokens('Kod:\n```dart\nprint("hi");\n```');
      final block = tokens.firstWhere((t) => t.type == RichTokenType.codeBlock);
      expect(block.language, 'dart');
      expect(block.text, 'print("hi");');
    });
  });

  group('CustomStatusService', () {
    test('persists, formats, and expires custom status', () async {
      SharedPreferences.setMockInitialValues({});
      final active = CustomStatus(
        emoji: '🎮',
        activity: 'Oynuyor',
        text: 'Valorant',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      );
      await CustomStatusService.instance.setStatus(active);
      expect(CustomStatusService.instance.current?.formatted, '🎮 Oynuyor: Valorant');

      final expired = CustomStatus(
        emoji: '🎧',
        activity: 'Dinliyor',
        text: 'Lo-Fi',
        expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
      );
      expect(expired.isExpired, isTrue);

      await CustomStatusService.instance.clear();
      expect(CustomStatusService.instance.current, isNull);
    });
  });

  group('VoiceMeshService PTT & per-user volume', () {
    test('toggles push-to-talk mode cleanly', () async {
      await VoiceMeshService.instance.setPushToTalk(true);
      expect(VoiceMeshService.instance.pushToTalk, isTrue);
      await VoiceMeshService.instance.setPushToTalk(false);
      expect(VoiceMeshService.instance.pushToTalk, isFalse);
      expect(VoiceMeshService.instance.getPeerVolume('unknown'), 1.0);
    });
  });
}
