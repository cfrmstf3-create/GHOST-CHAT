import 'package:flutter/material.dart';

import '../services/voice_mesh_service.dart';

/// Oyun İçi Katman (Game Overlay HUD) aç/kapat kontrolcüsü.
class GameOverlayController extends ChangeNotifier {
  GameOverlayController._();
  static final GameOverlayController instance = GameOverlayController._();

  bool _enabled = false;
  bool get enabled => _enabled;

  void setEnabled(bool v) {
    _enabled = v;
    notifyListeners();
  }
}

/// Ses odasındayken ekranın sol üst köşesinde o an konuşan kişileri gösteren
/// yarı saydam oyun katmanı (Game Overlay HUD).
class GameOverlayHud extends StatelessWidget {
  const GameOverlayHud({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        GameOverlayController.instance,
        VoiceMeshService.instance,
      ]),
      builder: (context, _) {
        final ctrl = GameOverlayController.instance;
        final mesh = VoiceMeshService.instance;
        if (!ctrl.enabled || mesh.activeChannelId == null) {
          return const SizedBox.shrink();
        }
        final speakers = [
          (name: 'Sen', active: !mesh.isMuted),
          for (final p in mesh.peers) (name: p.name, active: !p.muted),
        ];

        return Positioned(
          left: 12,
          top: 56,
          child: IgnorePointer(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.58),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'GHOST OVERLAY',
                    style: TextStyle(
                      color: Color(0xFF38BDF8),
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.0,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final s in speakers.take(6))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: s.active
                                  ? const Color(0xFF4ADE80)
                                  : Colors.white38,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            s.name,
                            style: TextStyle(
                              color: s.active ? Colors.white : Colors.white60,
                              fontSize: 12,
                              fontWeight: s.active
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
