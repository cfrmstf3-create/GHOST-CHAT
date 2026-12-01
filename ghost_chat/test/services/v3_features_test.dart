import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/chat/slash_commands.dart';
import 'package:ghost_chat/core/services/burner_room_service.dart';
import 'package:ghost_chat/core/services/voice_mesh_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  group('SlashCommands', () {
    test('suggests matching commands and executes /zar, /yazıtura, /anket, /oda', () {
      expect(SlashCommands.suggest('/z').any((c) => c.name == '/zar'), isTrue);

      final roll = SlashCommands.execute('/zar 20', random: Random(42));
      expect(roll?.messageText, contains('Zar (1–20)'));

      final coin = SlashCommands.execute('/yazıtura', random: Random(1));
      expect(coin?.messageText, contains('Yazı-Tura'));

      final poll = SlashCommands.execute('/anket Akşam ne oynayalım? | Valorant | CS2');
      expect(poll?.poll?.$1, 'Akşam ne oynayalım?');
      expect(poll?.poll?.$2, ['Valorant', 'CS2']);

      final burner = SlashCommands.execute('/oda 30');
      expect(burner?.openBurnerMinutes, 30);

      final pass = SlashCommands.execute('/şifre 20', random: Random(7));
      expect(pass?.toastText, contains('20 karakter'));
    });
  });

  group('BurnerRoomService', () {
    test('creates, accepts messages, and destroys ephemeral RAM-only room', () {
      final svc = BurnerRoomService.instance;
      final room = svc.createRoom(title: 'Gizli', ttlMinutes: 15, random: Random(5));
      expect(room.code.startsWith('GHOST-'), isTrue);
      expect(svc.sendMessage(room.code, sender: 'ali', text: 'selam'), isTrue);
      expect(svc.getRoom(room.code)?.messages.length, 1);

      svc.destroyRoom(room.code);
      expect(svc.getRoom(room.code), isNull);
    });
  });

  group('VoiceMeshService Proximity & Watch-Together', () {
    test('attenuates volume by distance and manages watch-together state', () {
      final near = VoiceMeshService.computeProximityGain(0.5, 0.5, 0.52, 0.52);
      final far = VoiceMeshService.computeProximityGain(0.1, 0.1, 0.9, 0.9);
      expect(near, greaterThan(far));
      expect(near, closeTo(1.0, 0.05));
      expect(far, closeTo(0.08, 0.05));

      final mesh = VoiceMeshService.instance;
      mesh.setWatchTogether(url: 'https://youtube.com/watch?v=test', title: 'Lo-Fi');
      expect(mesh.watchUrl, 'https://youtube.com/watch?v=test');
      expect(mesh.watchTitle, 'Lo-Fi');
      mesh.clearWatchTogether();
      expect(mesh.watchUrl, isEmpty);
    });
  });
}
