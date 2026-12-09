import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../constants/app_colors.dart';
import '../services/voice_fx_service.dart';
import '../services/voice_mesh_service.dart';
import 'ui/ghost_ui.dart';

/// Masaüstünde ses odası açıkken pencere küçültülünce (simge durumuna
/// alınınca) uygulama küçük bir şerit olarak kalır. Normal boyutta bu kart
/// gösterilmez; ses odasının kendi ekranı kullanılır.
class VoiceWindowMode extends ChangeNotifier {
  VoiceWindowMode._();
  static final VoiceWindowMode instance = VoiceWindowMode._();

  bool _mini = false;
  bool _busy = false;
  Rect? _saved;

  bool get mini => _mini;

  bool get _desktop =>
      !kIsWeb &&
      (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  Future<void> collapse() async {
    if (_mini || _busy) return;
    _busy = true;
    try {
      if (_desktop) {
        await windowManager.restore();
        _saved = await windowManager.getBounds();
        await windowManager.setAlwaysOnTop(true);
        await windowManager.setSize(const Size(380, 148));
        await windowManager.setAlignment(Alignment.bottomRight);
      }
      _mini = true;
      notifyListeners();
    } catch (e) {
      debugPrint('Ses penceresi küçülemedi: $e');
    } finally {
      _busy = false;
    }
  }

  Future<void> expand() async {
    if (!_mini || _busy) return;
    _busy = true;
    _mini = false;
    notifyListeners();
    try {
      if (_desktop) {
        await windowManager.setAlwaysOnTop(false);
        final saved = _saved;
        _saved = null;
        if (saved != null && saved.width >= 640 && saved.height >= 420) {
          await windowManager.setBounds(saved);
        }
      }
    } catch (e) {
      debugPrint('Ses penceresi geri açılamadı: $e');
    } finally {
      _busy = false;
    }
  }
}

/// Küçültme düğmesini dinler. Ses odasındayken pencere görev çubuğuna
/// inmek yerine küçük şeride dönüşür. Odadan çıkınca eski boyuta döner.
class VoiceMiniHost extends StatefulWidget {
  const VoiceMiniHost({super.key});

  @override
  State<VoiceMiniHost> createState() => _VoiceMiniHostState();
}

class _VoiceMiniHostState extends State<VoiceMiniHost> with WindowListener {
  @override
  void initState() {
    super.initState();
    VoiceMeshService.instance.addListener(_onMesh);
    if (_desktop) windowManager.addListener(this);
  }

  @override
  void dispose() {
    VoiceMeshService.instance.removeListener(_onMesh);
    if (_desktop) windowManager.removeListener(this);
    super.dispose();
  }

  bool get _desktop =>
      !kIsWeb &&
      (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  void _onMesh() {
    final active = VoiceMeshService.instance.activeChannelId;
    if ((active == null || active.isEmpty) && VoiceWindowMode.instance.mini) {
      unawaited(VoiceWindowMode.instance.expand());
    }
  }

  @override
  void onWindowMinimize() {
    final active = VoiceMeshService.instance.activeChannelId;
    if (active == null || active.isEmpty) return;
    unawaited(VoiceWindowMode.instance.collapse());
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// Ses odasındayken yalnızca pencere küçükken görünen mini kontrol.
class FloatingCallPip extends StatefulWidget {
  final VoidCallback? onReturnToCall;
  final bool fill;
  const FloatingCallPip({super.key, this.onReturnToCall, this.fill = false});

  @override
  State<FloatingCallPip> createState() => _FloatingCallPipState();
}

class _FloatingCallPipState extends State<FloatingCallPip> {
  double _right = 16;
  double _bottom = 86;

  bool _desktopShrunk(BuildContext context) {
    if (kIsWeb) return false;
    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      return false;
    }
    final size = MediaQuery.sizeOf(context);
    return size.width < 560 || size.height < 400;
  }

  bool _someoneSpeaking(VoiceMeshService mesh) {
    final me = mesh.selfUid;
    if (me != null && mesh.isSpeaking(me)) return true;
    for (final peer in mesh.peers) {
      if (mesh.isSpeaking(peer.uid)) return true;
    }
    return false;
  }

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
        if (!widget.fill && !_desktopShrunk(context)) {
          return const SizedBox.shrink();
        }
        final fx = VoiceFxService.instance;
        final peersCount = 1 + mesh.peers.length;
        final isMuted = mesh.isMuted;
        final speaking = _someoneSpeaking(mesh);
        final borderColor = speaking
            ? const Color(0xFF4ADE80)
            : AppColors.border;

        final card = GestureDetector(
          onPanUpdate: widget.fill
              ? null
              : (d) {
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
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(AppRadius.pill),
                border: Border.all(
                  color: borderColor,
                  width: speaking ? 2 : 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.graphic_eq_rounded,
                    color: speaking
                        ? const Color(0xFF4ADE80)
                        : AppColors.textMuted,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        activeId.startsWith('gdm_') ? 'Grup Araması' : 'Ses Odası',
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
                      color: isMuted ? Colors.redAccent : AppColors.textPrimary,
                    ),
                    onPressed: () => mesh.updateLocalMedia(muted: !isMuted),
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
        );

        if (widget.fill) return Center(child: card);
        return Positioned(right: _right, bottom: _bottom, child: card);
      },
    );
  }
}
