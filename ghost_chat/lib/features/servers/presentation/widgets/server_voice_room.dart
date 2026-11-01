import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import 'server_common.dart';

/// Ses & toplantı odası görünümü. Tüm medya mantığı üst bileşende kalır;
/// bu widget yalnızca durumu çizer ve geri çağrıları tetikler.
class ServerVoiceRoom extends StatelessWidget {
  final GhostServer server;
  final GhostChannel channel;
  final GhostUserModel user;
  final RTCVideoRenderer localRenderer;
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
    // Yalnızca ses odasına gerçekten katılmış aktif kullanıcılar
    final participants = <Map<String, dynamic>>[
      {
        'name': user.fullName.isNotEmpty ? user.fullName : user.username,
        'isMe': true,
        'speaking': !isMuted,
        'avatar': user.profileImageUrl,
      },
    ];

    return Container(
      color: AppColors.background,
      child: Column(
        children: [
          ChannelHeaderBar(
            icon: Icons.volume_up_rounded,
            title: channel.name,
            topic: 'Bağlı • Kod: ${server.code}',
            leading: leading,
            actions: [
              GhostIconButton(
                icon: Icons.person_add_alt_1_rounded,
                size: 36,
                tooltip: 'Toplantı Kodunu Paylaş',
                onPressed: onCopyCode,
              ),
              const SizedBox(width: 2),
              GhostIconButton(
                icon: Icons.people_alt_rounded,
                size: 36,
                tooltip: membersVisible
                    ? 'Üye listesini gizle'
                    : 'Üye listesini göster',
                active: membersVisible,
                onPressed: onToggleMembers,
              ),
            ],
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final narrow = constraints.maxWidth < 560;
                final itemCount =
                    participants.length + (participants.length == 1 ? 1 : 0);
                return GridView.builder(
                  padding: EdgeInsets.all(narrow ? 12 : 20),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: narrow ? 1 : 2,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 16 / 10,
                  ),
                  itemCount: itemCount,
                  itemBuilder: (context, index) {
                    if (index >= participants.length) {
                      return _InviteSlot(onCopyCode: onCopyCode);
                    }
                    final p = participants[index];
                    return _ParticipantTile(
                      name: p['name'] as String,
                      avatar: p['avatar'] as String?,
                      isMe: p['isMe'] == true,
                      speaking: p['speaking'] == true,
                      isMuted: isMuted,
                      isCameraOn: isCameraOn,
                      isScreenSharing: isScreenSharing,
                      renderer: localRenderer,
                      pulse: pulse,
                    );
                  },
                );
              },
            ),
          ),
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
        (isScreenSharing || isCameraOn) && isMe && renderer.srcObject != null;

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
                  mirror: isCameraOn && !isScreenSharing,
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
                  icon: isMe && isMuted
                      ? Icons.mic_off_rounded
                      : Icons.mic_rounded,
                  iconColor: isMe && isMuted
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

class _InviteSlot extends StatelessWidget {
  final VoidCallback onCopyCode;
  const _InviteSlot({required this.onCopyCode});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface.withOpacity(0.5),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.border),
      ),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                    color: AppColors.accentSoft, shape: BoxShape.circle),
                child: Icon(Icons.person_add_alt_1_rounded,
                    color: AppColors.accent, size: 22),
              ),
              const SizedBox(height: 10),
              Text(
                'Oda şu an sakin',
                style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 14),
              ),
              const SizedBox(height: 3),
              Text(
                'Arkadaşlarını odaya davet et',
                style:
                    TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
              ),
              const SizedBox(height: 12),
              GhostButton.secondary(
                label: 'Kodu Kopyala',
                icon: Icons.copy_rounded,
                compact: true,
                onPressed: onCopyCode,
              ),
            ],
          ),
        ),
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
            child: SingleChildScrollView(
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
                    tooltip:
                        isScreenSharing ? 'Paylaşımı Durdur' : 'Ekran Paylaş',
                    active: isScreenSharing,
                    onTap: onToggleScreenShare,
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
