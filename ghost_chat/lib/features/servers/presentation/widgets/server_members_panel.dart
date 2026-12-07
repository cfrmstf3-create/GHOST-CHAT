import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/voice_mesh_service.dart';
import 'community_hub.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import 'server_common.dart';

/// Sağdaki üye listesi (geniş ekranda panel, mobilde çekmece içeriği).
class ServerMembersPanel extends StatelessWidget {
  final GhostServer server;
  final double width;

  const ServerMembersPanel({super.key, required this.server, this.width = 240});

  @override
  Widget build(BuildContext context) {
    final data = AppDataService.instance;
    final members = data.getMembers(server.id);
    final owners = members.where((m) => m.roleIds.contains('owner')).toList();
    final others = members.where((m) => !m.roleIds.contains('owner')).toList();

    return Container(
      width: width,
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(left: BorderSide(color: AppColors.border)),
      ),
      child: members.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: data.hasCompletedInitialSync
                    ? Text(
                        'Bu sunucuda henüz üye yok.',
                        textAlign: TextAlign.center,
                        style:
                            TextStyle(color: AppColors.textMuted, fontSize: 13),
                      )
                    : const Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2.2),
                          ),
                          SizedBox(height: 12),
                          Text('Üyeler eşitleniyor…'),
                        ],
                      ),
              ),
            )
          : Builder(
              builder: (context) {
                final items = <Widget>[];
                if (owners.isNotEmpty) {
                  items.add(GhostSectionHeader(
                    title: 'Kurucu — ${owners.length}',
                    padding: const EdgeInsets.fromLTRB(8, 12, 8, 6),
                  ));
                  for (final m in owners) {
                    items.add(_MemberTile(member: m, isOwner: true));
                  }
                }
                if (others.isNotEmpty) {
                  items.add(GhostSectionHeader(
                    title: 'Üyeler — ${others.length}',
                    padding: const EdgeInsets.fromLTRB(8, 12, 8, 6),
                  ));
                  for (final m in others) {
                    items.add(_MemberTile(member: m, isOwner: false));
                  }
                }
                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
                  itemCount: items.length,
                  itemBuilder: (context, index) => items[index],
                );
              },
            ),
    );
  }
}

class _MemberTile extends StatelessWidget {
  final GhostMember member;
  final bool isOwner;
  const _MemberTile({required this.member, required this.isOwner});

  @override
  Widget build(BuildContext context) {
    final data = AppDataService.instance;
    final name = member.nickname.isNotEmpty
        ? member.nickname
        : data.getMemberNickname(member.serverId, member.userId);
    final display = name.isNotEmpty ? name : 'Üye';
    final isMe = member.userId == data.currentUser.uid;
    final memberUser = data.findUserByUid(member.userId);
    final presenceLabel = isMe
        ? (data.presence == 'busy'
            ? ' · meşgul'
            : (data.presence == 'invisible' ? ' · görünmez' : ''))
        : (memberUser?.presence == 'busy' ? ' · meşgul' : '');
    final isMemberOnline = isMe
        ? (data.currentUser.isOnline && !data.stealthMode)
        : (memberUser?.isRecentlyActive ?? false);

    final status =
        isMe ? data.currentUser.customStatus : (memberUser?.customStatus ?? '');
    return HoverBuilder(
      builder: (context, hovered) => InkWell(
        onTap: () => showMemberCard(context, member),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: hovered ? AppColors.surfaceAlt : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              GhostAvatar(
                imageUrl: avatarUrlFor(member.userId),
                name: display,
                size: 32,
                isOnline: isMemberOnline ? true : null,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            '$display$presenceLabel',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isOwner
                                  ? AppColors.textPrimary
                                  : AppColors.textSecondary,
                              fontSize: 13.5,
                              fontWeight:
                                  isOwner ? FontWeight.w600 : FontWeight.w500,
                            ),
                          ),
                        ),
                        if (member.customRank.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: AppColors.accent.withOpacity(0.18),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: AppColors.accent.withOpacity(0.45),
                                width: 0.7,
                              ),
                            ),
                            child: Text(
                              member.customRank,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppColors.accent,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (status.isNotEmpty)
                      Text(
                        status,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            TextStyle(color: AppColors.textMuted, fontSize: 11),
                      ),
                  ],
                ),
              ),
              if (!isMe &&
                  VoiceMeshService.instance.peers
                      .any((p) => p.uid == member.userId))
                IconButton(
                  tooltip: 'Yanına git',
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    for (final peer in VoiceMeshService.instance.peers) {
                      if (peer.uid == member.userId) {
                        VoiceMeshService.instance.walkToward(peer);
                        break;
                      }
                    }
                  },
                  icon: Icon(Icons.directions_walk_rounded,
                      size: 18, color: AppColors.accent),
                ),
              if (isOwner)
                const Tooltip(
                  message: 'Sunucu Sahibi',
                  child: Icon(Icons.workspace_premium_rounded,
                      size: 16, color: AppColors.warningColor),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
