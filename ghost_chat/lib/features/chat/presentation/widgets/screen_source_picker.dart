import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';

/// Masaüstünde paylaşılacak ekranı veya pencereyi seçtiren diyalog.
/// Seçim yapılırsa kaynağı, iptal edilirse `null` döner.
Future<DesktopCapturerSource?> showScreenSourcePicker(
  BuildContext context,
  List<DesktopCapturerSource> sources,
) {
  return showDialog<DesktopCapturerSource>(
    context: context,
    builder: (_) => _ScreenSourcePicker(sources: sources),
  );
}

class _ScreenSourcePicker extends StatefulWidget {
  final List<DesktopCapturerSource> sources;
  const _ScreenSourcePicker({required this.sources});

  @override
  State<_ScreenSourcePicker> createState() => _ScreenSourcePickerState();
}

class _ScreenSourcePickerState extends State<_ScreenSourcePicker> {
  SourceType _tab = SourceType.Screen;
  DesktopCapturerSource? _selected;

  @override
  void initState() {
    super.initState();
    final screens = widget.sources.where((s) => s.type == SourceType.Screen).toList();
    if (screens.isNotEmpty) _selected = screens.first;
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.sources.where((s) => s.type == _tab).toList();
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 560),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Ekran paylaş',
                style: TextStyle(color: AppColors.textPrimary, fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                'Karşı tarafın görmesini istediğiniz ekranı veya pencereyi seçin.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  _tabButton('Ekranlar', SourceType.Screen),
                  const SizedBox(width: 8),
                  _tabButton('Pencereler', SourceType.Window),
                ],
              ),
              const SizedBox(height: 16),
              Expanded(
                child: items.isEmpty
                    ? const GhostEmptyState(
                        icon: Icons.desktop_access_disabled_rounded,
                        title: 'Kaynak bulunamadı',
                        message: 'Bu kategoride paylaşılabilir öğe yok.',
                      )
                    : GridView.builder(
                        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 220,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          childAspectRatio: 1.25,
                        ),
                        itemCount: items.length,
                        itemBuilder: (_, i) => _tile(items[i]),
                      ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  GhostButton.ghost(label: 'Vazgeç', onPressed: () => Navigator.pop(context)),
                  const SizedBox(width: 8),
                  GhostButton(
                    label: 'Paylaş',
                    icon: Icons.screen_share_rounded,
                    onPressed: _selected == null ? null : () => Navigator.pop(context, _selected),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tabButton(String label, SourceType type) {
    final active = _tab == type;
    return Material(
      color: active ? AppColors.accentSoft : Colors.transparent,
      borderRadius: BorderRadius.circular(AppRadius.pill),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.pill),
        onTap: () => setState(() => _tab = type),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Text(
            label,
            style: TextStyle(
              color: active ? AppColors.accent : AppColors.textSecondary,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }

  Widget _tile(DesktopCapturerSource s) {
    final selected = _selected?.id == s.id;
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.md),
      onTap: () => setState(() => _selected = s),
      onDoubleTap: () => Navigator.pop(context, s),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: AppColors.surfaceAlt,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(
            color: selected ? AppColors.accent : AppColors.border,
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.sm),
                child: Container(
                  color: Colors.black,
                  width: double.infinity,
                  child: s.thumbnail != null && s.thumbnail!.isNotEmpty
                      ? Image.memory(s.thumbnail!, fit: BoxFit.contain, gaplessPlayback: true)
                      : Icon(
                          s.type == SourceType.Screen ? Icons.monitor_rounded : Icons.web_asset_rounded,
                          color: AppColors.textMuted,
                          size: 36,
                        ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              s.name.isEmpty ? (s.type == SourceType.Screen ? 'Ekran' : 'Pencere') : s.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 12.5, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }
}
