import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/community_desk.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import 'community_hub.dart';
import 'server_common.dart';

/// Sunucu başlığı, katlanabilir kanal kategorileri ve alt kullanıcı panelinden
/// oluşan kanal kenar çubuğu.
class ChannelSidebar extends StatefulWidget {
  final GhostServer server;
  final List<GhostChannel> channels;
  final String? selectedChannelId;
  final GhostUserModel user;
  final bool isOwner;
  final bool isMuted;
  final bool isDeafened;
  final double width;

  final ValueChanged<String> onSelectChannel;
  final VoidCallback onCreateChannel;
  final VoidCallback onCopyCode;
  final VoidCallback onOpenSettings;
  final VoidCallback onLeave;
  final VoidCallback onToggleMute;
  final VoidCallback onToggleDeafen;
  final VoidCallback? onOpenGames;
  final bool gamesActive;

  const ChannelSidebar({
    super.key,
    required this.server,
    required this.channels,
    required this.selectedChannelId,
    required this.user,
    required this.isOwner,
    required this.isMuted,
    required this.isDeafened,
    required this.onSelectChannel,
    required this.onCreateChannel,
    required this.onCopyCode,
    required this.onOpenSettings,
    required this.onLeave,
    required this.onToggleMute,
    required this.onToggleDeafen,
    this.onOpenGames,
    this.gamesActive = false,
    this.width = 248,
  });

  @override
  State<ChannelSidebar> createState() => _ChannelSidebarState();
}

class _ChannelSidebarState extends State<ChannelSidebar> {
  final Set<String> _collapsed = {};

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

  void _toggle(String key) {
    setState(() {
      if (!_collapsed.remove(key)) _collapsed.add(key);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: widget.width,
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(right: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        children: [
          _ServerHeader(
            server: widget.server,
            isOwner: widget.isOwner,
            onCopyCode: widget.onCopyCode,
            onOpenSettings: widget.onOpenSettings,
            onLeave: widget.onLeave,
          ),
          Expanded(
            child: Builder(
              builder: (context) {
                final data = AppDataService.instance;
                final me = data.currentUser.uid;
                final mine = data
                    .getMembers(widget.server.id)
                    .where((m) => m.userId == me);
                final roleIds =
                    mine.isEmpty ? const <String>[] : mine.first.roleIds;
                final owner = widget.server.ownerId == me;
                final visible = widget.channels
                    .where((c) => CommunityDesk.instance.canView(
                          serverId: widget.server.id,
                          channelId: c.id,
                          uid: me,
                          roleIds: roleIds,
                          isOwner: owner,
                        ))
                    .toList();
                final cats =
                    CommunityDesk.instance.categories(widget.server.id);
                final textChannels =
                    visible.where((c) => c.type == 'text').toList();
                final voiceChannels =
                    visible.where((c) => c.type == 'voice').toList();

                final items = <Widget>[
                  _InviteRow(
                      code: widget.server.code, onTap: widget.onCopyCode),
                  if (widget.onOpenGames != null) ...[
                    const SizedBox(height: 8),
                    _ServerGamesShortcut(
                      selected: widget.gamesActive,
                      onTap: widget.onOpenGames!,
                    ),
                  ],
                  const SizedBox(height: 6),
                  if (cats.isEmpty) ...[
                    _CategorySection(
                      title: 'Metin Kanalları',
                      collapsed: _collapsed.contains('text'),
                      onToggle: () => _toggle('text'),
                      onAdd: owner ? widget.onCreateChannel : null,
                      channels: textChannels,
                      selectedChannelId: widget.selectedChannelId,
                      onSelect: widget.onSelectChannel,
                      user: widget.user,
                      isMuted: widget.isMuted,
                    ),
                    const SizedBox(height: 8),
                    _CategorySection(
                      title: 'Ses Kanalları',
                      collapsed: _collapsed.contains('voice'),
                      onToggle: () => _toggle('voice'),
                      onAdd: owner ? widget.onCreateChannel : null,
                      channels: voiceChannels,
                      selectedChannelId: widget.selectedChannelId,
                      onSelect: widget.onSelectChannel,
                      user: widget.user,
                      isMuted: widget.isMuted,
                    ),
                  ] else ...[
                    for (final cat in cats)
                      _CategorySection(
                        title: cat.name,
                        collapsed: _collapsed.contains(cat.id),
                        onToggle: () => _toggle(cat.id),
                        onAdd: owner ? widget.onCreateChannel : null,
                        channels: visible
                            .where((c) =>
                                CommunityDesk.instance
                                    .policy(widget.server.id, c.id)
                                    .categoryId ==
                                cat.id)
                            .toList(),
                        selectedChannelId: widget.selectedChannelId,
                        onSelect: widget.onSelectChannel,
                        user: widget.user,
                        isMuted: widget.isMuted,
                      ),
                    _CategorySection(
                      title: 'Diğer',
                      collapsed: _collapsed.contains('rest'),
                      onToggle: () => _toggle('rest'),
                      onAdd: owner ? widget.onCreateChannel : null,
                      channels: visible.where((c) {
                        final id = CommunityDesk.instance
                            .policy(widget.server.id, c.id)
                            .categoryId;
                        return id.isEmpty || cats.every((cat) => cat.id != id);
                      }).toList(),
                      selectedChannelId: widget.selectedChannelId,
                      onSelect: widget.onSelectChannel,
                      user: widget.user,
                      isMuted: widget.isMuted,
                    ),
                  ],
                ];

                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(8, 10, 8, 12),
                  itemCount: items.length,
                  itemBuilder: (context, index) => items[index],
                );
              },
            ),
          ),
          UserPanel(
            user: widget.user,
            isMuted: widget.isMuted,
            isDeafened: widget.isDeafened,
            onToggleMute: widget.onToggleMute,
            onToggleDeafen: widget.onToggleDeafen,
          ),
        ],
      ),
    );
  }
}

class _ServerGamesShortcut extends StatelessWidget {
  final bool selected;
  final VoidCallback onTap;
  const _ServerGamesShortcut({required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color:
            selected ? AppColors.accent.withOpacity(.12) : AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
            child: Row(
              children: [
                Icon(Icons.sports_esports_rounded,
                    size: 19,
                    color:
                        selected ? AppColors.accent : AppColors.textSecondary),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Oyun etkinlikleri',
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          )),
                      Text('Düz Okey · 101 · Tavla',
                          style: TextStyle(
                              color: AppColors.textMuted, fontSize: 10.5)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded,
                    size: 18, color: AppColors.textMuted),
              ],
            ),
          ),
        ),
      );
}

// ─────────────────────────────── BAŞLIK ───────────────────────────────

class _ServerHeader extends StatelessWidget {
  final GhostServer server;
  final bool isOwner;
  final VoidCallback onCopyCode;
  final VoidCallback onOpenSettings;
  final VoidCallback onLeave;

  const _ServerHeader({
    required this.server,
    required this.isOwner,
    required this.onCopyCode,
    required this.onOpenSettings,
    required this.onLeave,
  });

  @override
  Widget build(BuildContext context) {
    final hasBanner = ghostImageProvider(server.bannerUrl) != null;

    final titleRow = Row(
      children: [
        Flexible(
          child: Text(
            server.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: hasBanner ? Colors.white : AppColors.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
          ),
        ),
        if (server.isVerified) ...[
          const SizedBox(width: 5),
          Icon(Icons.verified_rounded,
              size: 15, color: hasBanner ? Colors.white : AppColors.accent),
        ],
        const SizedBox(width: 4),
        Icon(
          Icons.keyboard_arrow_down_rounded,
          size: 20,
          color: hasBanner ? Colors.white : AppColors.textSecondary,
        ),
      ],
    );

    final menu = PopupMenuButton<String>(
      tooltip: 'Sunucu menüsü',
      position: PopupMenuPosition.under,
      offset: const Offset(8, 4),
      onSelected: (val) {
        if (val == 'settings') {
          onOpenSettings();
        } else if (val == 'community') {
          showCommunityHub(context, server);
        } else if (val == 'copy_code') {
          onCopyCode();
        } else if (val == 'leave') {
          onLeave();
        }
      },
      itemBuilder: (ctx) => [
        _menuItem('copy_code', Icons.person_add_alt_1_rounded,
            'Davet Kodunu Kopyala'),
        _menuItem('community', Icons.hub_rounded, 'Topluluk'),
        if (isOwner)
          _menuItem('settings', Icons.settings_rounded, 'Sunucu Ayarları'),
        if (!isOwner) ...[
          const PopupMenuDivider(),
          _menuItem('leave', Icons.logout_rounded, 'Sunucudan Ayrıl',
              variant: GhostButtonVariant.danger),
        ],
      ],
      child: hasBanner
          ? SizedBox(
              height: 112,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ServerBanner(url: server.bannerUrl, height: 112),
                  Positioned(
                    left: 14,
                    right: 10,
                    bottom: 12,
                    child: titleRow,
                  ),
                ],
              ),
            )
          : Container(
              height: 56,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.centerLeft,
              child: titleRow,
            ),
    );

    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: menu,
    );
  }

  PopupMenuItem<String> _menuItem(String value, IconData icon, String label,
      {bool destructive = false, GhostButtonVariant? variant}) {
    final isDestructive = destructive || variant == GhostButtonVariant.danger;
    final color = isDestructive ? AppColors.errorColor : AppColors.textPrimary;
    return PopupMenuItem<String>(
      value: value,
      height: 42,
      child: Row(
        children: [
          Expanded(
            child: Text(label,
                style: TextStyle(
                    color: color, fontSize: 13.5, fontWeight: FontWeight.w500)),
          ),
          const SizedBox(width: 16),
          Icon(icon,
              size: 18,
              color:
                  destructive ? AppColors.errorColor : AppColors.textSecondary),
        ],
      ),
    );
  }
}

class _InviteRow extends StatelessWidget {
  final String code;
  final VoidCallback onTap;
  const _InviteRow({required this.code, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceAlt,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.sm),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(
            children: [
              Icon(Icons.person_add_alt_1_rounded,
                  size: 16, color: AppColors.accent),
              const SizedBox(width: 8),
              Text(
                'Davet Et',
                style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  code,
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.copy_rounded, size: 14, color: AppColors.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────── KATEGORİ ───────────────────────────────

class _CategorySection extends StatelessWidget {
  final String title;
  final bool collapsed;
  final VoidCallback onToggle;
  final VoidCallback? onAdd;
  final List<GhostChannel> channels;
  final String? selectedChannelId;
  final ValueChanged<String> onSelect;
  final GhostUserModel user;
  final bool isMuted;

  const _CategorySection({
    required this.title,
    required this.collapsed,
    required this.onToggle,
    required this.onAdd,
    required this.channels,
    required this.selectedChannelId,
    required this.onSelect,
    required this.user,
    required this.isMuted,
  });

  @override
  Widget build(BuildContext context) {
    // Katlanmışken yalnızca seçili kanal görünür kalır (Discord davranışı).
    final visible = collapsed
        ? channels.where((c) => c.id == selectedChannelId).toList()
        : channels;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HoverBuilder(
          builder: (context, hovered) => InkWell(
            onTap: onToggle,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(2, 10, 4, 4),
              child: Row(
                children: [
                  AnimatedRotation(
                    turns: collapsed ? -0.25 : 0,
                    duration: const Duration(milliseconds: 150),
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 16,
                      color:
                          hovered ? AppColors.textPrimary : AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    child: Text(
                      title.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: hovered
                            ? AppColors.textPrimary
                            : AppColors.textMuted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                  if (onAdd != null)
                    Tooltip(
                      message: 'Kanal Oluştur',
                      child: InkWell(
                        onTap: onAdd,
                        borderRadius: BorderRadius.circular(4),
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: Icon(Icons.add_rounded,
                              size: 18, color: AppColors.textMuted),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (!collapsed && channels.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 4, 8, 4),
            child: Text(
              'Henüz kanal yok',
              style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
            ),
          ),
        for (final ch in visible) ...[
          _ChannelTile(
            channel: ch,
            selected: ch.id == selectedChannelId,
            onTap: () => onSelect(ch.id),
          ),
          // Bağlı olunan ses kanalının altında katılımcıyı göster
          if (ch.type == 'voice' && ch.id == selectedChannelId)
            Padding(
              padding: const EdgeInsets.fromLTRB(34, 2, 8, 6),
              child: Row(
                children: [
                  GhostAvatar(
                    imageUrl: user.profileImageUrl,
                    name: user.fullName.isNotEmpty
                        ? user.fullName
                        : user.username,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      user.username.isNotEmpty ? user.username : 'Sen',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: AppColors.textSecondary, fontSize: 12.5),
                    ),
                  ),
                  if (isMuted)
                    Icon(Icons.mic_off_rounded,
                        size: 14, color: AppColors.textMuted),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

class _ChannelTile extends StatelessWidget {
  final GhostChannel channel;
  final bool selected;
  final VoidCallback onTap;

  const _ChannelTile(
      {required this.channel, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isVoice = channel.type == 'voice';
    final isWorld = channel.isWorld;
    final kind = CommunityDesk.instance.kindOf(channel.serverId, channel.id);
    final unreadCount =
        AppDataService.instance.getUnreadCountForChannel(channel.id);

    return HoverBuilder(
      builder: (context, hovered) {
        final fg = selected
            ? AppColors.textPrimary
            : (hovered
                ? AppColors.textPrimary.withOpacity(0.85)
                : AppColors.textSecondary);
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: Material(
            color: selected
                ? AppColors.surfaceHover
                : (hovered ? AppColors.surfaceAlt : Colors.transparent),
            borderRadius: BorderRadius.circular(6),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(6),
              hoverColor: Colors.transparent,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                child: Row(
                  children: [
                    Icon(
                      kind == 'announcement'
                          ? Icons.campaign_rounded
                          : kind == 'forum'
                              ? Icons.forum_rounded
                              : kind == 'stage'
                                  ? Icons.mic_external_on_rounded
                                  : isWorld
                                      ? Icons.view_in_ar_rounded
                                      : (isVoice
                                          ? Icons.volume_up_rounded
                                          : Icons.tag_rounded),
                      size: 19,
                      color: selected
                          ? AppColors.textSecondary
                          : AppColors.textMuted,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        channel.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: fg,
                          fontSize: 14,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                    ),
                    if (isWorld)
                      Tooltip(
                        message: '3D oda · Yakında (Admin Önizleme)',
                        child: Container(
                          margin: const EdgeInsets.only(left: 4),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1.5),
                          decoration: BoxDecoration(
                            color:
                                AppColors.primaryNeonPurple.withOpacity(0.18),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color:
                                  AppColors.primaryNeonPurple.withOpacity(0.45),
                            ),
                          ),
                          child: Text(
                            'Yakında',
                            style: TextStyle(
                              color: AppColors.primaryNeonPurple,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.2,
                            ),
                          ),
                        ),
                      ),
                    // Unread badge
                    if (AppDataService.instance.isChannelMuted(channel.id))
                      Icon(Icons.notifications_off_rounded,
                          size: 14, color: AppColors.textMuted),
                    if (unreadCount > 0 &&
                        !selected &&
                        !AppDataService.instance.isChannelMuted(channel.id))
                      Container(
                        margin: const EdgeInsets.only(left: 4),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.errorColor,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          unreadCount > 99 ? '99+' : '$unreadCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            height: 1.2,
                          ),
                        ),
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

// ─────────────────────────────── KULLANICI PANELİ ───────────────────────────────

class UserPanel extends StatelessWidget {
  final GhostUserModel user;
  final bool isMuted;
  final bool isDeafened;
  final VoidCallback onToggleMute;
  final VoidCallback onToggleDeafen;

  const UserPanel({
    super.key,
    required this.user,
    required this.isMuted,
    required this.isDeafened,
    required this.onToggleMute,
    required this.onToggleDeafen,
  });

  @override
  Widget build(BuildContext context) {
    final displayName =
        user.fullName.isNotEmpty ? user.fullName : user.username;
    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: AppColors.background,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          GhostAvatar(
            imageUrl: user.profileImageUrl,
            name: displayName.isNotEmpty ? displayName : 'G',
            size: 34,
            isOnline: user.isOnline ? true : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.username.isNotEmpty ? user.username : 'Kullanıcı',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 13),
                ),
                const SizedBox(height: 1),
                Text(
                  'Çevrimiçi',
                  maxLines: 1,
                  style: TextStyle(color: AppColors.textMuted, fontSize: 11.5),
                ),
              ],
            ),
          ),
          GhostIconButton(
            icon: isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
            size: 32,
            color: isMuted ? AppColors.errorColor : AppColors.textSecondary,
            tooltip: isMuted ? 'Mikrofonu Aç' : 'Mikrofonu Kapat',
            onPressed: onToggleMute,
          ),
          GhostIconButton(
            icon:
                isDeafened ? Icons.headset_off_rounded : Icons.headset_rounded,
            size: 32,
            color: isDeafened ? AppColors.errorColor : AppColors.textSecondary,
            tooltip: isDeafened ? 'Sesi Aç' : 'Sağırlaştır',
            onPressed: onToggleDeafen,
          ),
        ],
      ),
    );
  }
}
