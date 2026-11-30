import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/services/app_data_service.dart';
import 'package:ghost_chat/features/servers/presentation/widgets/character_anim.dart';
import 'package:ghost_chat/features/servers/presentation/widgets/space_raster.dart';
import 'package:ghost_chat/features/servers/presentation/widgets/voice_space_scene.dart';

void main() {
  testWidgets('3D oda iskele sahnesini çizer', (tester) async {
    final user = GhostUserModel(
      uid: 'me',
      username: 'ada',
      fullName: 'Ada',
      email: 'ada@ghost.chat',
      isOnline: true,
      lastSeen: DateTime.now(),
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 800,
          height: 600,
          child: VoiceSpaceScene(
            mapId: 'fish',
            user: user,
            peers: const [],
            muted: false,
          ),
        ),
      ),
    ));
    await tester.pump();

    expect(find.text('Balık iskelesi'), findsOneWidget);
    expect(find.textContaining('Zemine dokunarak yürü'), findsOneWidget);

    await tester.tapAt(const Offset(400, 420));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

  test('çam modeli renkli üçgen olarak okunur', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final mesh = await SpaceMesh.load('kit_pine');
    expect(mesh.triangles, greaterThan(20));
    expect(mesh.color.any((channel) => channel > 0.3), isTrue);
  });

  test('yürüme kolları ve bacakları oynatır', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final rig = await CharacterRig.load();
    final idle = rig.spawn();
    final walk = rig.spawn();
    expect(idle.restGap(), lessThan(0.08));
    idle.pose(clip: 'Idle', time: 0.2);
    walk.pose(clip: 'Walk', time: 0.45);
    var delta = 0.0;
    for (var i = 0; i < 1500; i++) {
      delta += (idle.mesh.soup[i] - walk.mesh.soup[i]).abs();
    }
    expect(delta, greaterThan(2));
    final sit = rig.spawn();
    sit.pose(clip: 'SitDown', time: 10, loop: false);
    var sitDelta = 0.0;
    for (var i = 0; i < 1500; i++) {
      sitDelta += (idle.mesh.soup[i] - sit.mesh.soup[i]).abs();
    }
    expect(sitDelta, greaterThan(2));
  });

  test('düz ses kanalı 3D oda sayılmaz', () {
    const talk = GhostChannel(
      id: 'a',
      serverId: 's',
      name: 'sohbet',
      type: 'voice',
      position: 0,
    );
    const world = GhostChannel(
      id: 'b',
      serverId: 's',
      name: 'iskele',
      type: 'voice',
      position: 1,
      world: 'fish',
    );
    expect(talk.isWorld, isFalse);
    expect(world.isWorld, isTrue);
  });
}
