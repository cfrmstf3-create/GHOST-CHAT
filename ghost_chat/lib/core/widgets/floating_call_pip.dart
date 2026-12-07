import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../services/voice_fx_service.dart';
import '../services/voice_mesh_service.dart';
import 'ui/ghost_ui.dart';

/// Ses odası veya grup aramasındayken başka sekmeye/kanala geçildiğinde
/// ekran köşesinde kalan sürüklenebilir mini arama kartı (Picture-in-Picture).
class FloatingCallPip extends StatefulWidget {
  final VoidCallback? onReturnToCall;
  const FloatingCallPip({super.key, this.onReturnToCall});

  @override
  State<FloatingCallPip> createState() => _FloatingCallPipState();
}

class _FloatingCallPipState extends State<FloatingCallPip> {
  double _right = 16;
  double _bottom = 86;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        VoiceMeshService.instance,
        VoiceFxService.instance,
      ]),
      builder: (context, _) {
        final mesh = VoiceMeshService.instance;
        final activeId = mesh.activeChannelId;
        if (activeId == null || activeId.isEmpty) {
          return const SizedBox.shrink();
        }
        final fx = VoiceFxService.instance;
        final peersCount = 1 + mesh.peers.length;
        final isMuted = mesh.isMuted;

        return Positioned(
          right: _right,
          bottom: _bottom,
          child: GestureDetector(
            onPanUpdate: (d) {
              setState(() {
                _right = (_right - d.delta.dx).clamp(8.0, 260.0);
                _bottom = (_bottom - d.delta.dy).clamp(16.0, 520.0);
              });
            },
            onTap: widget.onReturnToCall,
            child: Material(
              elevation: 10,
              color: Colors.transparent,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  border: Border.all(
                      color: const Color(0xFF4ADE80).withValues(alpha: 0.5)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.graphic_eq_rounded,
                        color: Color(0xFF4ADE80), size: 18),
                    const SizedBox(width: 8),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          activeId.startsWith('gdm_')
                              ? 'Grup Araması'
                              : 'Ses Odası',
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '$peersCount kişi · ${fx.preset.emoji} ${fx.preset.label}',
                          style: TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: isMuted ? 'Mikrofonu Aç' : 'Sustur',
                      icon: Icon(
                        isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                        size: 18,
                        color: isMuted
                            ? Colors.redAccent
                            : AppColors.textPrimary,
                      ),
                      onPressed: () =>
                          mesh.updateLocalMedia(muted: !isMuted),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Ayrıl',
                      icon: const Icon(Icons.call_end_rounded,
                          size: 18, color: Colors.redAccent),
                      onPressed: () => mesh.leaveRoom(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
