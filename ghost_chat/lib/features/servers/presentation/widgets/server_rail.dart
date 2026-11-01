import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import 'server_common.dart';

/// En soldaki sunucu simgeleri sütunu.
class ServerRail extends StatelessWidget {
  final List<GhostServer> servers;
  final String? selectedServerId;
  final bool discoveryActive;
  final VoidCallback onDiscover;
  final ValueChanged<String> onSelectServer;
  final VoidCallback onCreateServer;
  final VoidCallback onJoinWithCode;

  const ServerRail({
    super.key,
    required this.servers,
    required this.selectedServerId,
    required this.discoveryActive,
    required this.onDiscover,
    required this.onSelectServer,
    required this.onCreateServer,
    required this.onJoinWithCode,
  });

  static const double width = 72;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      decoration: BoxDecoration(
        color: AppColors.background,
        border: Border(right: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 12),
          _RailItem(
            tooltip: 'Toplulukları Keşfet',
            selected: discoveryActive,
            onTap: onDiscover,
            accentWhenSelected: true,
            builder: (selected, hovered) => Icon(
              Icons.explore_rounded,
              size: 24,
              color: selected || hovered ? Colors.white : AppColors.accent,
            ),
          ),
          Container(
            width: 32,
            height: 2,
            margin: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.border,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
          Expanded(
            child: servers.isEmpty
                ? const SizedBox.shrink()
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: 8),
                    itemCount: servers.length,
                    itemBuilder: (context, index) {
                      final s = servers[index];
                      final isSelected =
                          !discoveryActive && s.id == selectedServerId;
                      return _RailItem(
                        tooltip: '${s.name} (${s.code})',
                        selected: isSelected,
                        onTap: () => onSelectServer(s.id),
                        builder: (selected, hovered) => ServerIcon(
                          server: s,
                          size: 46,
                          radius: selected || hovered ? 14 : 23,
                          background: AppColors.surfaceAlt,
                        ),
                      );
                    },
                  ),
          ),
          Container(
            width: 32,
            height: 2,
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: AppColors.border,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
          _RailItem(
            tooltip: 'Sunucu Kur',
            selected: false,
            onTap: onCreateServer,
            accentWhenSelected: true,
            builder: (_, hovered) => Icon(
              Icons.add_rounded,
              size: 26,
              color: hovered ? Colors.white : AppColors.successColor,
            ),
            hoverColor: AppColors.successColor,
          ),
          _RailItem(
            tooltip: 'Toplantı Kodu ile Katıl',
            selected: false,
            onTap: onJoinWithCode,
            accentWhenSelected: true,
            builder: (_, hovered) => Icon(
              Icons.vpn_key_rounded,
              size: 20,
              color: hovered ? Colors.white : AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;
  final Widget Function(bool selected, bool hovered) builder;

  /// İkon tipindeki öğelerde (keşfet / ekle) seçili ya da üzerine gelindiğinde
  /// arka plan vurgu rengine döner.
  final bool accentWhenSelected;
  final Color? hoverColor;

  const _RailItem({
    required this.tooltip,
    required this.selected,
    required this.onTap,
    required this.builder,
    this.accentWhenSelected = false,
    this.hoverColor,
  });

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      builder: (context, hovered) {
        final active = selected || hovered;
        final pillHeight = selected ? 36.0 : (hovered ? 18.0 : 0.0);
        Color? bg;
        if (accentWhenSelected) {
          bg = active ? (hoverColor ?? AppColors.accent) : AppColors.surfaceAlt;
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: SizedBox(
            height: 46,
            width: double.infinity,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned(
                  left: 0,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOut,
                    width: 4,
                    height: pillHeight,
                    decoration: BoxDecoration(
                      color: AppColors.textPrimary,
                      borderRadius: const BorderRadius.horizontal(
                          right: Radius.circular(4)),
                    ),
                  ),
                ),
                Tooltip(
                  message: tooltip,
                  preferBelow: false,
                  child: GestureDetector(
                    onTap: onTap,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        width: 46,
                        height: 46,
                        alignment: Alignment.center,
                        decoration: bg != null
                            ? BoxDecoration(
                                color: bg,
                                borderRadius:
                                    BorderRadius.circular(active ? 14 : 23),
                              )
                            : null,
                        child: builder(selected, hovered),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
