import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/community_desk.dart';
import '../../../../core/services/voice_fx_service.dart';
import '../../../../core/services/voice_mesh_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../../../admin/presentation/pages/admin_panel_view.dart';
import 'server_common.dart';
import 'voice_space_scene.dart';

/// Ses & toplantı odası görünümü (Çoklu Katılımcı WebRTC Mesh destekli).
class ServerVoiceRoom extends StatelessWidget {
  final GhostServer server;
  final GhostChannel channel;
  final GhostUserModel user;
  final RTCVideoRenderer localRenderer;
  final List<VoicePeerState> remotePeers;
  final Animation<double> pulse;
  final bool isMuted;
  final bool isDeafened;
  final bool isCameraOn;
  final bool isScreenSharing;
  final bool membersVisible;
  final VoidCallback onToggleMic;
  final VoidCallback onToggleDeafen;
  final VoidCallback onToggleCamera;
  final VoidCallback onToggleScreenShare;
  final VoidCallback onLeave;
  final VoidCallback onCopyCode;
  final VoidCallback onToggleMembers;
  final Widget? leading;

  const ServerVoiceRoom({
    super.key,
    required this.server,
    required this.channel,
    required this.user,
    required this.localRenderer,
    this.remotePeers = const [],
    required this.pulse,
    required this.isMuted,
    required this.isDeafened,
    required this.isCameraOn,
    required this.isScreenSharing,
    required this.membersVisible,
    required this.onToggleMic,
    required this.onToggleDeafen,
    required this.onToggleCamera,
    required this.onToggleScreenShare,
    required this.onLeave,
    required this.onCopyCode,
    required this.onToggleMembers,
    this.leading,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: VoiceMeshService.instance,
      builder: (context, _) => _buildRoom(context),
    );
  }

  Widget _buildRoom(BuildContext context) {
    final l10n = AppL10n.instance;
    final totalActive = 1 + remotePeers.length;
    final localSpeaking =
        !isMuted && VoiceMeshService.instance.isSpeaking(user.uid);
    final videoTiles = <Widget>[
      if ((isCameraOn || isScreenSharing) && localRenderer.srcObject != null)
        _ParticipantTile(
          name: user.fullName.isNotEmpty ? user.fullName : user.username,
          avatar: user.profileImageUrl,
          isMe: true,
          speaking: localSpeaking,
          isMuted: isMuted,
          isCameraOn: isCameraOn,
          isScreenSharing: isScreenSharing,
          renderer: localRenderer,
          pulse: pulse,
        ),
      for (final peer in remotePeers)
        if (peer.camera || peer.screen)
          _ParticipantTile(
            name: peer.name,
            avatar: peer.avatar,
            isMe: false,
            speaking: VoiceMeshService.instance.isSpeaking(peer.uid),
            isMuted: peer.muted,
            isCameraOn: peer.camera,
            isScreenSharing: peer.screen,
            renderer: peer.renderer,
            pulse: pulse,
          ),
    ];

    return Container(
      color: AppColors.background,
      child: Column(
        children: [
          ChannelHeaderBar(
            icon: channel.isWorld
                ? Icons.view_in_ar_rounded
                : Icons.volume_up_rounded,
            title: channel.name,
            topic: channel.isWorld
                ? '3D oda (Yakında) · $totalActive kişi • ${l10n.tr('Kod', 'Code')}: ${server.code}'
                : '${l10n.tr('Ses odası', 'Voice room')} ($totalActive) • ${l10n.tr('Kod', 'Code')}: ${server.code}',
            leading: leading,
            actions: [
              GhostIconButton(
                icon: Icons.person_add_alt_1_rounded,
                size: 36,
                tooltip: l10n.tr('Toplantı Kodunu Paylaş', 'Share Room Code'),
                onPressed: onCopyCode,
              ),
              const SizedBox(width: 2),
              GhostIconButton(
                icon: Icons.people_alt_rounded,
                size: 36,
                tooltip: membersVisible
                    ? l10n.tr('Üye listesini gizle', 'Hide members')
                    : l10n.tr('Üye listesini göster', 'Show members'),
                active: membersVisible,
                onPressed: onToggleMembers,
              ),
            ],
          ),
          Expanded(
            child: channel.isWorld
                ? _WorldAccessGate(
                    mapId: channel.world,
                    user: user,
                    peers: remotePeers,
                    localRenderer: localRenderer,
                    pulse: pulse,
                    isMuted: isMuted,
                    isCameraOn: isCameraOn,
                    isScreenSharing: isScreenSharing,
                    videoTiles: videoTiles,
                  )
                : _TalkGrid(
                    user: user,
                    peers: remotePeers,
                    localRenderer: localRenderer,
                    pulse: pulse,
                    isMuted: isMuted,
                    isCameraOn: isCameraOn,
                    isScreenSharing: isScreenSharing,
                  ),
          ),
          _VoiceStrip(channelId: channel.id),
          _SoundAndStage(server: server, channel: channel, user: user),
          _PushToTalkBar(isAdmin: server.ownerId == user.uid),
          _ControlDock(
            isMuted: isMuted,
            isDeafened: isDeafened,
            isCameraOn: isCameraOn,
            isScreenSharing: isScreenSharing,
            onToggleMic: onToggleMic,
            onToggleDeafen: onToggleDeafen,
            onToggleCamera: onToggleCamera,
            onToggleScreenShare: onToggleScreenShare,
            onLeave: onLeave,
          ),
        ],
      ),
    );
  }
}

Widget _videoStrip(List<Widget> tiles) {
  return SizedBox(
    height: 132,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      itemCount: tiles.length,
      separatorBuilder: (_, __) => const SizedBox(width: 8),
      itemBuilder: (_, i) => SizedBox(width: 210, child: tiles[i]),
    ),
  );
}

/// 3D Ses Odası erişim kapısı: yalnızca yönetici/geliştirici e-postalarına
/// (AdminPanelView.isCurrentUserAdmin) açık, diğer kullanıcılara "Yakında"
/// ekranı ve standart ses odasına geçiş seçeneği gösterir.
class _WorldAccessGate extends StatefulWidget {
  final String mapId;
  final GhostUserModel user;
  final List<VoicePeerState> peers;
  final RTCVideoRenderer localRenderer;
  final Animation<double> pulse;
  final bool isMuted;
  final bool isCameraOn;
  final bool isScreenSharing;
  final List<Widget> videoTiles;

  const _WorldAccessGate({
    required this.mapId,
    required this.user,
    required this.peers,
    required this.localRenderer,
    required this.pulse,
    required this.isMuted,
    required this.isCameraOn,
    required this.isScreenSharing,
    required this.videoTiles,
  });

  @override
  State<_WorldAccessGate> createState() => _WorldAccessGateState();
}

class _WorldAccessGateState extends State<_WorldAccessGate> {
  bool? _isAdmin;
  bool _useStandardFallback = false;

  @override
  void initState() {
    super.initState();
    _checkAccess();
  }

  Future<void> _checkAccess() async {
    final ok = await AdminPanelView.isCurrentUserAdmin();
    if (!mounted) return;
    setState(() => _isAdmin = ok);
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = _isAdmin;
    if (isAdmin == null) {
      return const Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }

    if (isAdmin) {
      return Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                VoiceSpaceScene(
                  mapId: widget.mapId,
                  user: widget.user,
                  peers: widget.peers,
                  muted: widget.isMuted,
                ),
                Positioned(
                  top: 10,
                  right: 12,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xCC11131A),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: AppColors.primaryNeonPurple.withOpacity(0.55),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.verified_user_rounded,
                            size: 13,
                            color: AppColors.primaryNeonPurple,
                          ),
                          const SizedBox(width: 5),
                          const Text(
                            '3D Oda · Yakında (Admin Önizleme)',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (widget.videoTiles.isNotEmpty) _videoStrip(widget.videoTiles),
        ],
      );
    }

    if (_useStandardFallback) {
      return Column(
        children: [
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.primaryNeonPurple.withOpacity(0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: AppColors.primaryNeonPurple.withOpacity(0.32),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.view_in_ar_rounded,
                    size: 16, color: AppColors.primaryNeonPurple),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '3D Oda görünümü yakında açılacak — şu an standart ses odasındasın.',
                    style: TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _TalkGrid(
              user: widget.user,
              peers: widget.peers,
              localRenderer: widget.localRenderer,
              pulse: widget.pulse,
              isMuted: widget.isMuted,
              isCameraOn: widget.isCameraOn,
              isScreenSharing: widget.isScreenSharing,
            ),
          ),
        ],
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Container(
          margin: const EdgeInsets.all(20),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: AppColors.primaryNeonPurple.withOpacity(0.35),
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.primaryNeonPurple.withOpacity(0.14),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      AppColors.primaryNeonPurple.withOpacity(0.25),
                      AppColors.infoColor.withOpacity(0.20),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppColors.primaryNeonPurple.withOpacity(0.45),
                  ),
                ),
                child: Icon(
                  Icons.view_in_ar_rounded,
                  size: 32,
                  color: AppColors.primaryNeonPurple,
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.primaryNeonPurple.withOpacity(0.18),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: AppColors.primaryNeonPurple.withOpacity(0.5),
                  ),
                ),
                child: Text(
                  'YAKINDA',
                  style: TextStyle(
                    color: AppColors.primaryNeonPurple,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '3D Etkileşimli Ses Odası',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '3D oda deneyimi şu anda yalnızca admin önizlemesine açık. Çok yakında tüm Ghost Chat kullanıcıları için aktif olacak!',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 18),
              GhostButton(
                label: 'Standart Ses Odasıyla Devam Et',
                icon: Icons.headset_mic_rounded,
                onPressed: () => setState(() => _useStandardFallback = true),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TalkGrid extends StatelessWidget {
  final GhostUserModel user;
  final List<VoicePeerState> peers;
  final RTCVideoRenderer localRenderer;
  final Animation<double> pulse;
  final bool isMuted;
  final bool isCameraOn;
  final bool isScreenSharing;

  const _TalkGrid({
    required this.user,
    required this.peers,
    required this.localRenderer,
    required this.pulse,
    required this.isMuted,
    required this.isCameraOn,
    required this.isScreenSharing,
  });

  @override
  Widget build(BuildContext context) {
    final count = 1 + peers.length;
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth < 560 ? 1 : (count >= 5 ? 3 : 2);
        return GridView.builder(
          padding: EdgeInsets.all(constraints.maxWidth < 560 ? 12 : 20),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: 16 / 10,
          ),
          itemCount: count,
          itemBuilder: (context, index) {
            if (index == 0) {
              return _ParticipantTile(
                name: user.fullName.isNotEmpty ? user.fullName : user.username,
                avatar: user.profileImageUrl,
                isMe: true,
                speaking: VoiceMeshService.instance.isSpeaking(user.uid),
                isMuted: isMuted,
                isCameraOn: isCameraOn,
                isScreenSharing: isScreenSharing,
                renderer: localRenderer,
                pulse: pulse,
              );
            }
            final peer = peers[index - 1];
            return GestureDetector(
              onTap: () => _showPeerVolumeDialog(context, peer),
              child: _ParticipantTile(
                name: peer.name,
                avatar: peer.avatar,
                isMe: false,
                speaking: VoiceMeshService.instance.isSpeaking(peer.uid),
                isMuted: peer.muted,
                isCameraOn: peer.camera,
                isScreenSharing: peer.screen,
                renderer: peer.renderer,
                pulse: pulse,
              ),
            );
          },
        );
      },
    );
  }
}

class _ParticipantTile extends StatelessWidget {
  final String name;
  final String? avatar;
  final bool isMe;
  final bool speaking;
  final bool isMuted;
  final bool isCameraOn;
  final bool isScreenSharing;
  final RTCVideoRenderer renderer;
  final Animation<double> pulse;

  const _ParticipantTile({
    required this.name,
    required this.avatar,
    required this.isMe,
    required this.speaking,
    required this.isMuted,
    required this.isCameraOn,
    required this.isScreenSharing,
    required this.renderer,
    required this.pulse,
  });

  @override
  Widget build(BuildContext context) {
    final showVideo =
        (isScreenSharing || isCameraOn) && renderer.srcObject != null;

    return AnimatedBuilder(
      animation: pulse,
      builder: (context, child) {
        final borderColor = speaking
            ? AppColors.successColor.withOpacity(0.55 + 0.45 * pulse.value)
            : AppColors.border;
        return Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: borderColor, width: speaking ? 2 : 1),
          ),
          child: child,
        );
      },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.lg - 1),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (showVideo)
              Container(
                color: Colors.black,
                child: RTCVideoView(
                  renderer,
                  mirror: isMe && isCameraOn && !isScreenSharing,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
                ),
              )
            else
              Center(
                child: LayoutBuilder(
                  builder: (context, c) {
                    final size = (c.maxHeight * 0.38).clamp(40.0, 88.0);
                    return GhostAvatar(
                        imageUrl: avatar,
                        name: name.isNotEmpty ? name : '?',
                        size: size);
                  },
                ),
              ),
            if (showVideo && isScreenSharing)
              const Positioned(
                top: 10,
                left: 10,
                child: _Tag(
                  icon: Icons.screen_share_rounded,
                  iconColor: AppColors.onlineIndicator,
                  label: 'Ekran Paylaşılıyor',
                ),
              ),
            Positioned(
              left: 10,
              bottom: 10,
              right: 10,
              child: Align(
                alignment: Alignment.bottomLeft,
                child: _Tag(
                  icon: isMuted
                      ? Icons.mic_off_rounded
                      : Icons.mic_rounded,
                  iconColor: isMuted
                      ? AppColors.errorColor
                      : AppColors.successColor,
                  label: isMe ? '$name (Sen)' : name,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void _showPeerVolumeDialog(BuildContext context, VoicePeerState peer) {
  var vol = VoiceMeshService.instance.getPeerVolume(peer.uid);
  showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          '${peer.name} · Ses Seviyesi',
          style: TextStyle(color: AppColors.textPrimary, fontSize: 16),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '%${(vol * 100).round()}',
              style: TextStyle(
                color: AppColors.accent,
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
            Slider(
              value: vol,
              min: 0.0,
              max: 2.0,
              divisions: 20,
              onChanged: (v) {
                setLocal(() => vol = v);
                VoiceMeshService.instance.setPeerVolume(peer.uid, v);
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              setLocal(() => vol = 1.0);
              VoiceMeshService.instance.setPeerVolume(peer.uid, 1.0);
            },
            child: const Text('Sıfırla (%100)'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Tamam'),
          ),
        ],
      ),
    ),
  );
}

class _PushToTalkBar extends StatelessWidget {
  final bool isAdmin;
  const _PushToTalkBar({required this.isAdmin});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: VoiceMeshService.instance,
      builder: (context, _) {
        final mesh = VoiceMeshService.instance;
        final ptt = mesh.pushToTalk;
        final talking = mesh.isPttTalking;
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            children: [
              FilterChip(
                selected: ptt,
                label: const Text('Bas-Konuş (PTT)'),
                avatar: Icon(
                  ptt ? Icons.radio_button_checked : Icons.mic_none_rounded,
                  size: 16,
                ),
                onSelected: (v) => mesh.setPushToTalk(v),
              ),
              if (isAdmin)
                FilterChip(
                  selected: mesh.proximityAudio,
                  label: const Text('3D Mesafe Sesi'),
                  avatar: Icon(
                    mesh.proximityAudio
                        ? Icons.spatial_audio_rounded
                        : Icons.volume_up_rounded,
                    size: 16,
                  ),
                  onSelected: (v) => mesh.setProximityAudio(v),
                ),
              ActionChip(
                avatar: const Icon(Icons.music_note_rounded, size: 16),
                label: Text(mesh.watchUrl.isEmpty
                    ? 'Spotify / YouTube Dinle'
                    : '🎵 ${mesh.watchTitle}'),
                onPressed: () => _showWatchTogetherDialog(context),
              ),
              if (mesh.watchUrl.isNotEmpty)
                ActionChip(
                  avatar: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text('Aç & Dinle'),
                  onPressed: () {
                    final uri = Uri.tryParse(mesh.watchUrl);
                    if (uri != null) {
                      launchUrl(uri, mode: LaunchMode.externalApplication);
                    }
                  },
                ),
              ActionChip(
                avatar: Icon(
                  mesh.isWhispering
                      ? Icons.hearing_rounded
                      : Icons.record_voice_over_rounded,
                  size: 16,
                  color: mesh.isWhispering ? const Color(0xFF22C55E) : null,
                ),
                label: Text(
                  mesh.isWhispering
                      ? '🤫 ${mesh.whisperTargetName} (Bitir)'
                      : '🤫 Fısıltı (Whisper)',
                ),
                onPressed: () {
                  if (mesh.isWhispering) {
                    mesh.setWhisperTarget(null);
                  } else {
                    _showWhisperPickerDialog(context);
                  }
                },
              ),
              if (isAdmin)
                ListenableBuilder(
                  listenable: VoiceFxService.instance,
                  builder: (context, _) {
                    final fx = VoiceFxService.instance;
                    return ActionChip(
                      avatar: Text(fx.preset.emoji,
                          style: const TextStyle(fontSize: 14)),
                      label: Text('Ses: ${fx.preset.label}'),
                      onPressed: () => _showVoiceFxDialog(context),
                    );
                  },
                ),
              if (ptt)
                GestureDetector(
                  onTapDown: (_) => mesh.setPttTalking(true),
                  onTapUp: (_) => mesh.setPttTalking(false),
                  onTapCancel: () => mesh.setPttTalking(false),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 10),
                    decoration: BoxDecoration(
                      color: talking
                          ? const Color(0xFF22C55E)
                          : AppColors.accent,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                    child: Text(
                      talking ? 'Konuşuyorsun...' : 'Basılı Tutarak Konuş',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

Future<void> _showWatchTogetherDialog(BuildContext context) async {
  final mesh = VoiceMeshService.instance;
  final urlCtrl = TextEditingController(text: mesh.watchUrl);
  final titleCtrl = TextEditingController(text: mesh.watchTitle);
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        '🎵 Ortak Spotify / YouTube Dinle',
        style: TextStyle(color: AppColors.textPrimary, fontSize: 16),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: titleCtrl,
            decoration: const InputDecoration(
              labelText: 'Şarkı / Video Başlığı (isteğe bağlı)',
              hintText: 'Örn. Gece Lo-Fi · Spotify',
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: urlCtrl,
            decoration: const InputDecoration(
              labelText: 'Spotify veya YouTube Bağlantısı',
              hintText: 'https://open.spotify.com/... veya https://youtube.com/...',
            ),
          ),
        ],
      ),
      actions: [
        if (mesh.watchUrl.isNotEmpty)
          TextButton(
            onPressed: () {
              final uri = Uri.tryParse(mesh.watchUrl);
              if (uri != null) {
                launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            },
            child: const Text('Aç'),
          ),
        if (mesh.watchUrl.isNotEmpty)
          TextButton(
            onPressed: () {
              mesh.clearWatchTogether();
              Navigator.of(ctx).pop();
            },
            child: const Text('Durdur',
                style: TextStyle(color: Colors.redAccent)),
          ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('İptal'),
        ),
        FilledButton(
          onPressed: () {
            var raw = urlCtrl.text.trim();
            if (raw.isEmpty) return;
            if (!raw.startsWith('https://') && !raw.startsWith('http://')) {
              raw = 'https://$raw';
            }
            final uri = Uri.tryParse(raw);
            if (uri != null && uri.host.isNotEmpty) {
              mesh.setWatchTogether(
                url: raw,
                title: titleCtrl.text.trim().isEmpty
                    ? uri.host
                    : titleCtrl.text.trim(),
              );
              launchUrl(uri, mode: LaunchMode.externalApplication);
              Navigator.of(ctx).pop();
            }
          },
          child: const Text('Paylaş & Aç'),
        ),
      ],
    ),
  );
  urlCtrl.dispose();
  titleCtrl.dispose();
}

Future<void> _showWhisperPickerDialog(BuildContext context) async {
  final mesh = VoiceMeshService.instance;
  final peers = mesh.peers;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        '🤫 Fısıltı (Tek Kişiye Konuş)',
        style: TextStyle(color: AppColors.textPrimary, fontSize: 16),
      ),
      content: peers.isEmpty
          ? Text(
              'Odada fısıldayabileceğin başka bir katılımcı yok.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final p in peers)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.hearing_rounded, size: 18),
                    title: Text(p.name.isNotEmpty ? p.name : p.uid),
                    subtitle: const Text('Sesin sadece bu kişiye gider'),
                    onTap: () {
                      mesh.setWhisperTarget(p.uid, name: p.name);
                      Navigator.of(ctx).pop();
                    },
                  ),
              ],
            ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Kapat'),
        ),
      ],
    ),
  );
}

Future<void> _showVoiceFxDialog(BuildContext context) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => ListenableBuilder(
      listenable: VoiceFxService.instance,
      builder: (ctx, _) {
        final fx = VoiceFxService.instance;
        return AlertDialog(
          backgroundColor: AppColors.surface,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Text('🎭 Ses Değiştirici & Gürültü Filtresi',
              style: TextStyle(color: AppColors.textPrimary, fontSize: 16)),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Gelişmiş Gürültü Engelleme'),
                    subtitle: const Text('Klavye, fan ve arka plan sesini keser'),
                    value: fx.noiseSuppression,
                    onChanged: fx.setNoiseSuppression,
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Yankı Engelleme (Echo Cancel)'),
                    value: fx.echoCancellation,
                    onChanged: fx.setEchoCancellation,
                  ),
                  const Divider(height: 18),
                  Text('Ses Tonu / Anonim Filtre',
                      style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final preset in VoiceEffectPreset.values)
                        ChoiceChip(
                          selected: fx.preset == preset,
                          label: Text('${preset.emoji} ${preset.label}'),
                          onSelected: (_) {
                            fx.setVoicePreset(preset);
                            VoiceMeshService.instance.setRoomCue(
                              emote: '${preset.emoji} ${preset.label}',
                            );
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Oda Kapasitesi: ${fx.activeTransportCapacity} kişi (${fx.isSfuMediaAvailable ? "LiveKit SFU" : "P2P Mesh"})',
                    style:
                        TextStyle(color: AppColors.textMuted, fontSize: 11.5),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Tamam'),
            ),
          ],
        );
      },
    ),
  );
}

class _Tag extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  const _Tag(
      {required this.icon, required this.iconColor, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.55),
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: iconColor),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

class _SoundAndStage extends StatefulWidget {
  final GhostServer server;
  final GhostChannel channel;
  final GhostUserModel user;
  const _SoundAndStage({
    required this.server,
    required this.channel,
    required this.user,
  });

  @override
  State<_SoundAndStage> createState() => _SoundAndStageState();
}

class _SoundAndStageState extends State<_SoundAndStage> {
  @override
  void initState() {
    super.initState();
    CommunityDesk.instance.addListener(_reload);
  }

  @override
  void dispose() {
    CommunityDesk.instance.removeListener(_reload);
    super.dispose();
  }

  void _reload() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final server = widget.server;
    final channel = widget.channel;
    final user = widget.user;
    final desk = CommunityDesk.instance;
    final stage = desk.kindOf(server.id, channel.id) == 'stage';
    final owner = server.ownerId == user.uid;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 6,
        children: [
          if (owner)
            for (final sound in CommunityDesk.sounds)
              TextButton(
                onPressed: () => VoiceMeshService.instance.setRoomCue(emote: sound.$1),
                child: Text(sound.$2),
              ),
          if (stage && !owner)
            TextButton(
              onPressed: () => desk.requestStage(server.id, channel.id, user.uid),
              child: const Text('Söz iste'),
            ),
          if (stage && owner)
            for (final uid in desk.stageAsks(server.id, channel.id))
              TextButton(
                onPressed: () => desk.grantStage(server.id, channel.id, uid, true),
                child: Text('Söz ver · $uid'),
              ),
        ],
      ),
    );
  }
}

class _ControlDock extends StatelessWidget {
  final bool isMuted;
  final bool isDeafened;
  final bool isCameraOn;
  final bool isScreenSharing;
  final VoidCallback onToggleMic;
  final VoidCallback onToggleDeafen;
  final VoidCallback onToggleCamera;
  final VoidCallback onToggleScreenShare;
  final VoidCallback onLeave;

  const _ControlDock({
    required this.isMuted,
    required this.isDeafened,
    required this.isCameraOn,
    required this.isScreenSharing,
    required this.onToggleMic,
    required this.onToggleDeafen,
    required this.onToggleCamera,
    required this.onToggleScreenShare,
    required this.onLeave,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
        child: Center(
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppRadius.pill),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _DockButton(
                        icon: isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                        tooltip: isMuted ? 'Mikrofonu Aç' : 'Sustur',
                        danger: isMuted,
                        onTap: onToggleMic,
                      ),
                      _DockButton(
                        icon: isDeafened
                            ? Icons.headset_off_rounded
                            : Icons.headset_rounded,
                        tooltip: isDeafened ? 'Sesi Aç' : 'Sağırlaştır',
                        danger: isDeafened,
                        onTap: onToggleDeafen,
                      ),
                      _DockButton(
                        icon: isCameraOn
                            ? Icons.videocam_rounded
                            : Icons.videocam_off_rounded,
                        tooltip: isCameraOn ? 'Kamerayı Kapat' : 'Kamerayı Aç',
                        active: isCameraOn,
                        onTap: onToggleCamera,
                      ),
                      _DockButton(
                        icon: isScreenSharing
                            ? Icons.stop_screen_share_rounded
                            : Icons.screen_share_rounded,
                        tooltip: isScreenSharing
                            ? 'Paylaşımı Durdur'
                            : 'Ekran Paylaş',
                        active: isScreenSharing,
                        onTap: onToggleScreenShare,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Tooltip(
                  message: 'Odadan Ayrıl',
                  child: Material(
                    color: AppColors.errorColor,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                      onTap: onLeave,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                            horizontal: 18, vertical: 12),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.call_end_rounded,
                                color: Colors.white, size: 20),
                            SizedBox(width: 6),
                            Text('Ayrıl',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DockButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;
  final bool danger;

  const _DockButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
    this.danger = false,
  });

  @override
  Widget build(BuildContext context) {
    final bg = danger
        ? AppColors.errorColor.withOpacity(0.16)
        : (active ? AppColors.accent : AppColors.surfaceAlt);
    final fg = danger
        ? AppColors.errorColor
        : (active ? Colors.white : AppColors.textPrimary);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: bg,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
                width: 46, height: 46, child: Icon(icon, color: fg, size: 21)),
          ),
        ),
      ),
    );
  }
}

class _VoiceStrip extends StatefulWidget {
  final String channelId;
  const _VoiceStrip({required this.channelId});

  @override
  State<_VoiceStrip> createState() => _VoiceStripState();
}

class _VoiceStripState extends State<_VoiceStrip> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send(String raw) async {
    final text = raw.trim();
    if (text.isEmpty) return;
    final err = await AppDataService.instance.sendChannelMessage(widget.channelId, text);
    if (err != null && mounted) {
      showGhostToast(context, err, type: GhostToastType.error);
      return;
    }
    _text.clear();
  }

  @override
  Widget build(BuildContext context) {
    final messages =
        AppDataService.instance.getChannelMessages(widget.channelId);
    final last = messages.length <= 3
        ? messages
        : messages.sublist(messages.length - 3);
    return Material(
      color: AppColors.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final message in last)
              Text(
                '${message.senderUsername}: ${message.text}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
              ),
            TextField(
              controller: _text,
              onSubmitted: (value) {
                _send(value);
              },
              style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
              decoration: InputDecoration(
                hintText: 'Odaya yaz',
                isDense: true,
                hintStyle: TextStyle(color: AppColors.textMuted),
                border: InputBorder.none,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

