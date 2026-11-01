import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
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
                child: Text(
                  'Bu sunucuda henüz üye yok.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
              children: [
                if (owners.isNotEmpty) ...[
                  GhostSectionHeader(
                    title: 'Kurucu — ${owners.length}',
                    padding: const EdgeInsets.fromLTRB(8, 12, 8, 6),
                  ),
                  for (final m in owners) _MemberTile(member: m, isOwner: true),
                ],
                if (others.isNotEmpty) ...[
                  GhostSectionHeader(
                    title: 'Üyeler — ${others.length}',
                    padding: const EdgeInsets.fromLTRB(8, 12, 8, 6),
                  ),
                  for (final m in others)
                    _MemberTile(member: m, isOwner: false),
                ],
              ],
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

    return HoverBuilder(
      builder: (context, hovered) => Container(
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
              isOnline: isMe ? true : null,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                display,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color:
                      isOwner ? AppColors.textPrimary : AppColors.textSecondary,
                  fontSize: 13.5,
                  fontWeight: isOwner ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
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
    );
  }
}
