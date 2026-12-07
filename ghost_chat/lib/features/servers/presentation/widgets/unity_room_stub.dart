import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import '../../../../core/services/voice_mesh_service.dart';

bool isFlutterTestEnvironment() => const bool.fromEnvironment('FLUTTER_TEST');

String? unityPlayerPath() => null;

class UnityRoom {
  UnityRoom({
    required this.player,
    required this.onFrame,
    required this.onPlace,
    required this.onLost,
  });

  final String player;
  final void Function(ui.Image image) onFrame;
  final void Function(double x, double z, int seat) onPlace;
  final void Function() onLost;

  bool live = false;

  Future<bool> start({required String mapId, required String name}) async =>
      false;

  void map(String id) {}

  void syncKeys({
    required bool forward,
    required bool back,
    required bool left,
    required bool right,
    required bool q,
    required bool e,
  }) {}

  void look(double dx) {}

  void zoom(double delta) {}

  void click(double u, double v) {}

  void peers(List<VoicePeerState> people) {}

  Future<void> stop() async {}

  static Map<String, Object?> buildPeersMessage(List<VoicePeerState> people) {
    return {
      'op': 'peers',
      'list': [
        for (final peer in people.take(8))
          {
            'uid': peer.uid,
            'name': peer.name,
            'x': peer.x,
            'y': peer.y,
            'seat': peer.seat,
          },
      ],
    };
  }

  static ({double x, double z, int seat})? parsePlaceMessage(String text) {
    try {
      final msg = jsonDecode(text);
      if (msg is! Map || msg['op'] != 'place') return null;
      final x = msg['x'];
      final z = msg['z'];
      final seat = msg['seat'];
      if (x is! num || z is! num || seat is! num) return null;
      return (x: x.toDouble(), z: z.toDouble(), seat: seat.toInt());
    } catch (_) {
      return null;
    }
  }
}

void debugNote(String message) {}
