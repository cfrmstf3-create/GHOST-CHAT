import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/services/desktop_tray_service.dart';
import 'package:ghost_chat/core/services/voice_mesh_service.dart';
import 'package:ghost_chat/features/servers/presentation/widgets/server_dialogs.dart';
import 'package:ghost_chat/features/servers/presentation/widgets/unity_room.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('M5 CreateChannelDialog admin-only 3D room gate', () {
    testWidgets('disables and blocks 3D oda (world) for non-admin users', (tester) async {
      tester.view.physicalSize = const Size(1280, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      (String, String, String, String)? result;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    result = await showDialog<(String, String, String, String)>(
                      context: context,
                      builder: (_) => CreateChannelDialog(
                        adminCheck: () async => false,
                      ),
                    );
                  },
                  child: const Text('Aç'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Aç'));
      await tester.pumpAndSettle();

      expect(find.text('3D oda'), findsOneWidget);
      expect(find.text('Yakında (Admin Önizleme)'), findsOneWidget);
      expect(
        find.text('Yakında açılacak — şimdilik yalnızca admin önizlemesine açık'),
        findsOneWidget,
      );

      // Tapping disabled 3D oda must not reveal world chips
      await tester.tap(find.text('3D oda'));
      await tester.pumpAndSettle();
      expect(find.text('Kamp ateşi'), findsNothing);

      await tester.enterText(find.byType(TextField), 'sohbet-kanali');
      await tester.pump();
      await tester.ensureVisible(find.text('Kanal Oluştur').last);
      await tester.tap(find.text('Kanal Oluştur').last);
      await tester.pumpAndSettle();

      expect(result, ('sohbet-kanali', 'text', '', 'text'));
    });

    testWidgets('allows admin users to select 3D oda and pick a world map', (tester) async {
      tester.view.physicalSize = const Size(1280, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      (String, String, String, String)? result;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    result = await showDialog<(String, String, String, String)>(
                      context: context,
                      builder: (_) => CreateChannelDialog(
                        adminCheck: () async => true,
                      ),
                    );
                  },
                  child: const Text('Aç'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Aç'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('3D oda'));
      await tester.pumpAndSettle();

      expect(find.text('Kamp ateşi'), findsOneWidget);
      await tester.tap(find.text('Kamp ateşi'));
      await tester.pump();

      await tester.enterText(find.byType(TextField), 'kamp-alani');
      await tester.pump();
      await tester.ensureVisible(find.text('Kanal Oluştur').last);
      await tester.tap(find.text('Kanal Oluştur').last);
      await tester.pumpAndSettle();

      expect(result, ('kamp-alani', 'voice', 'camp', 'voice'));
    });
  });

  group('M5 Unity IPC JSON roundtrip & safety', () {
    test('buildPeersMessage preserves braces, commas, and quotes cleanly via jsonEncode/jsonDecode', () {
      const trickyName = 'Ada {admin}, "pro"\\n[1]';
      final peers = [
        VoicePeerState(
          uid: 'u_1',
          name: trickyName,
          x: 0.25,
          y: 0.75,
          seat: 2,
        ),
        VoicePeerState(
          uid: 'u_2',
          name: 'Bora, {guest}',
          x: 0.5,
          y: 0.5,
          seat: -1,
        ),
      ];

      final encoded = jsonEncode(UnityRoom.buildPeersMessage(peers));
      final decoded = jsonDecode(encoded) as Map<String, dynamic>;
      expect(decoded['op'], 'peers');

      final list = (decoded['list'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      expect(list.length, 2);
      expect(list[0]['uid'], 'u_1');
      expect(list[0]['name'], trickyName);
      expect(list[0]['x'], 0.25);
      expect(list[0]['y'], 0.75);
      expect(list[0]['seat'], 2);
      expect(list[1]['name'], 'Bora, {guest}');
    });

    test('parsePlaceMessage parses valid place JSON and rejects invalid payloads', () {
      final parsed = UnityRoom.parsePlaceMessage(
        jsonEncode({'op': 'place', 'x': 1.5, 'z': -2.25, 'seat': 3}),
      );
      expect(parsed, isNotNull);
      expect(parsed!.x, 1.5);
      expect(parsed.z, -2.25);
      expect(parsed.seat, 3);

      expect(UnityRoom.parsePlaceMessage('not json {'), isNull);
      expect(UnityRoom.parsePlaceMessage(jsonEncode({'op': 'other'})), isNull);
      expect(
        UnityRoom.parsePlaceMessage(
          jsonEncode({'op': 'place', 'x': 'bad', 'z': 0, 'seat': 1}),
        ),
        isNull,
      );
    });
  });

  group('M6 DesktopTrayService web/non-desktop guard safety', () {
    test('restoreFromTray runs safely and DesktopTrayService guards all Platform calls with kIsWeb', () {
      DesktopTrayService.instance.restoreFromTray();
      expect(DesktopTrayService.instance.isMinimizedToTray, isFalse);

      final source = File('lib/core/services/desktop_tray_service.dart')
          .readAsStringSync();
      // Every Platform. reference must be guarded by kIsWeb
      for (final line in source.split('\n')) {
        if (line.contains('Platform.')) {
          expect(
            line.contains('kIsWeb'),
            isTrue,
            reason: 'Platform call must be guarded by kIsWeb: $line',
          );
        }
      }
    });
  });
}
