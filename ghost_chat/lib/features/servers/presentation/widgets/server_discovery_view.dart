import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import 'server_common.dart';

/// Toplulukları keşfet sayfası: kod ile bağlanma, arama, kategori ve kartlar.
class ServerDiscoveryView extends StatelessWidget {
  final List<GhostServer> servers;
  final bool Function(GhostServer server) isMember;
  final TextEditingController meetingCodeController;
  final TextEditingController searchController;
  final List<String> categories;
  final String selectedCategory;
  final ValueChanged<String> onCategorySelected;
  final VoidCallback onSearchChanged;
  final VoidCallback onConnect;
  final VoidCallback onQuickMeeting;
  final VoidCallback onCreateServer;
  final ValueChanged<GhostServer> onOpenServer;
  final List<GhostServer> mine;
  final ValueChanged<GhostServer> onOpenMine;
  final bool compact;

  /// Uzak sunucu araması sürerken true; arama kutusunun altında ince bir
  /// ilerleme çubuğu gösterilir ve "bulunamadı" ekranı ertelenir.
  final bool searching;

  const ServerDiscoveryView({
    super.key,
    required this.servers,
    required this.isMember,
    required this.meetingCodeController,
    required this.searchController,
    required this.categories,
    required this.selectedCategory,
    required this.onCategorySelected,
    required this.onSearchChanged,
    required this.onConnect,
    required this.onQuickMeeting,
    required this.onCreateServer,
    required this.onOpenServer,
    this.mine = const [],
    required this.onOpenMine,
    this.compact = false,
    this.searching = false,
  });

  @override
  Widget build(BuildContext context) {
    final hPad = compact ? 16.0 : 32.0;
    final hasQuery = searchController.text.trim().isNotEmpty;
    return Container(
      color: AppColors.background,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1160),
                child: Padding(
                  padding:
                      EdgeInsets.fromLTRB(hPad, compact ? 12 : 28, hPad, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _HeroCard(
                        compact: compact,
                        controller: meetingCodeController,
                        onConnect: onConnect,
                        onQuickMeeting: onQuickMeeting,
                        onCreateServer: onCreateServer,
                      ),
                      if (mine.isNotEmpty) ...[
                        SizedBox(height: compact ? 18 : 22),
                        Text(
                          'Sunucularım',
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          height: 78,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: mine.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(width: 10),
                            itemBuilder: (context, i) {
                              final server = mine[i];
                              return _MineServerChip(
                                server: server,
                                onTap: () => onOpenMine(server),
                              );
                            },
                          ),
                        ),
                      ],
                      SizedBox(height: compact ? 16 : 22),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Topluluklar',
                                  style: TextStyle(
                                    color: AppColors.textPrimary,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  hasQuery
                                      ? '${servers.length} sonuç'
                                      : '${servers.length} topluluk listeleniyor',
                                  style: TextStyle(
                                      color: AppColors.textMuted,
                                      fontSize: 12.5),
                                ),
                              ],
                            ),
                          ),
                          if (!compact)
                            SizedBox(
                              width: 320,
                              child: _SearchBox(
                                  controller: searchController,
                                  onChanged: onSearchChanged),
                            ),
                        ],
                      ),
                      if (compact) ...[
                        const SizedBox(height: 12),
                        _SearchBox(
                            controller: searchController,
                            onChanged: onSearchChanged),
                      ],
                      if (searching)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: ClipRRect(
                            borderRadius: BorderRadius.all(Radius.circular(2)),
                            child: LinearProgressIndicator(minHeight: 2),
                          ),
                        ),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 36,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: categories.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (context, i) {
                            final cat = categories[i];
                            return _CategoryChip(
                              label: cat,
                              selected: cat == selectedCategory,
                              onTap: () => onCategorySelected(cat),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 18),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (servers.isEmpty && searching)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: Text(
                    'Topluluklar aranıyor…',
                    style:
                        TextStyle(color: AppColors.textMuted, fontSize: 13.5),
                  ),
                ),
              ),
            )
          else if (servers.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: GhostEmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'Eşleşen topluluk bulunamadı',
                  message: hasQuery
                      ? '"${searchController.text.trim()}" için '
                          '${selectedCategory == 'Tümü' ? '' : '"$selectedCategory" kategorisinde '}'
                          'sunucu bulunamadı. Adı, açıklaması, kodu veya etiketiyle aramayı deneyin.'
                      : '"$selectedCategory" kategorisinde henüz sunucu yok.',
                  action: GhostButton.secondary(
                    label: 'Yeni Sunucu Kur',
                    icon: Icons.add_rounded,
                    compact: true,
                    onPressed: onCreateServer,
                  ),
                ),
              ),
            )
          else
            SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1160),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 32),
                    child: GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 380,
                        mainAxisExtent: 214,
                        crossAxisSpacing: 14,
                        mainAxisSpacing: 14,
                      ),
                      itemCount: servers.length,
                      itemBuilder: (context, index) {
                        final s = servers[index];
                        return _CommunityCard(
                          server: s,
                          isMember: isMember(s),
                          onTap: () => onOpenServer(s),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MineServerChip extends StatelessWidget {
  final GhostServer server;
  final VoidCallback onTap;
  const _MineServerChip({required this.server, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          width: 168,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.accentSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  server.iconEmoji.isEmpty ? '#' : server.iconEmoji,
                  style: const TextStyle(fontSize: 16),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      server.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    Text(
                      '${server.onlineCount} çevrimiçi',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11.5,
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
  }
}

class _HeroCard extends StatelessWidget {
  final bool compact;
  final TextEditingController controller;
  final VoidCallback onConnect;
  final VoidCallback onQuickMeeting;
  final VoidCallback onCreateServer;

  const _HeroCard({
    required this.compact,
    required this.controller,
    required this.onConnect,
    required this.onQuickMeeting,
    required this.onCreateServer,
  });

  @override
  Widget build(BuildContext context) {
    final codeField = Container(
      height: 48,
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          const SizedBox(width: 12),
          Icon(Icons.vpn_key_rounded, size: 18, color: AppColors.textMuted),
          Expanded(
            child: TextField(
              controller: controller,
              textCapitalization: TextCapitalization.characters,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.2,
              ),
              cursorColor: AppColors.accent,
              decoration: InputDecoration(
                hintText: '1C7-C05D-DA0',
                hintStyle: TextStyle(
                    color: AppColors.textMuted,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w500),
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
              ),
              onSubmitted: (_) => onConnect(),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(5),
            child: GhostButton(
                label: 'Bağlan', compact: true, onPressed: onConnect),
          ),
        ],
      ),
    );

    final actions = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        GhostButton.secondary(
          label: 'Hızlı Toplantı Başlat',
          icon: Icons.bolt_rounded,
          compact: true,
          onPressed: onQuickMeeting,
        ),
        GhostButton.secondary(
          label: 'Yeni Sunucu Kur',
          icon: Icons.add_rounded,
          compact: true,
          onPressed: onCreateServer,
        ),
      ],
    );

    final intro = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Toplulukları keşfet',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: compact ? 20 : 24,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Bir topluluğa katıl, toplantı kodu ile bağlan ya da kendi sunucunu kur.',
          style: TextStyle(
              color: AppColors.textSecondary, fontSize: 14, height: 1.45),
        ),
      ],
    );

    final codeBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Toplantı kodu ile bağlan',
          style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12.5,
              fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        codeField,
        const SizedBox(height: 12),
        actions,
      ],
    );

    return GhostCard(
      padding: EdgeInsets.all(compact ? 16 : 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          intro,
          const SizedBox(height: 18),
          codeBlock,
        ],
      ),
    );
  }
}

class _SearchBox extends StatelessWidget {
  final TextEditingController controller;
  final VoidCallback onChanged;
  const _SearchBox({required this.controller, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: TextField(
        controller: controller,
        onChanged: (_) => onChanged(),
        onSubmitted: (_) => onChanged(),
        textInputAction: TextInputAction.search,
        style: TextStyle(color: AppColors.textPrimary, fontSize: 14),
        cursorColor: AppColors.accent,
        decoration: InputDecoration(
          hintText: 'Topluluk veya sunucu ara',
          prefixIcon: const Icon(Icons.search_rounded, size: 20),
          suffixIcon: controller.text.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.close_rounded, size: 18),
                  tooltip: 'Temizle',
                  onPressed: () {
                    controller.clear();
                    onChanged();
                  },
                )
              : null,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
        ),
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _CategoryChip(
      {required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.textPrimary : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.pill),
        side:
            BorderSide(color: selected ? Colors.transparent : AppColors.border),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color:
                    selected ? AppColors.background : AppColors.textSecondary,
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CommunityCard extends StatelessWidget {
  final GhostServer server;
  final bool isMember;
  final VoidCallback onTap;

  const _CommunityCard(
      {required this.server, required this.isMember, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          color: hovered ? AppColors.surfaceAlt : AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: AppColors.border),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            hoverColor: Colors.transparent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 92,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      ServerBanner(
                          url: server.bannerUrl, height: 64, fade: false),
                      Positioned(
                        left: 14,
                        top: 34,
                        child: Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: hovered
                                ? AppColors.surfaceAlt
                                : AppColors.surface,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child:
                              ServerIcon(server: server, size: 48, radius: 13),
                        ),
                      ),
                      if (isMember)
                        const Positioned(
                          right: 10,
                          top: 70,
                          child: GhostChip(
                            label: 'Üyesin',
                            icon: Icons.check_rounded,
                            color: AppColors.successColor,
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                server.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (server.isVerified) ...[
                              const SizedBox(width: 5),
                              Icon(Icons.verified_rounded,
                                  size: 15, color: AppColors.accent),
                            ],
                          ],
                        ),
                        const SizedBox(height: 4),
                        Expanded(
                          child: Text(
                            server.description.isNotEmpty
                                ? server.description
                                : 'Ghost Chat Topluluğu',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 12.5,
                                height: 1.4),
                          ),
                        ),
                        Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: AppColors.onlineIndicator,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '${server.onlineCount} çevrimiçi',
                              style: TextStyle(
                                  color: AppColors.textSecondary, fontSize: 12),
                            ),
                            const SizedBox(width: 12),
                            Icon(Icons.people_alt_outlined,
                                size: 13, color: AppColors.textMuted),
                            const SizedBox(width: 4),
                            Text(
                              '${server.memberCount}',
                              style: TextStyle(
                                  color: AppColors.textMuted, fontSize: 12),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                server.category,
                                textAlign: TextAlign.right,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: AppColors.textMuted,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500),
                              ),
                            ),
                          ],
                        ),
                      ],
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
