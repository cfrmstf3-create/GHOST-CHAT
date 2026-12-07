import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/gif_picker_service.dart';

/// GIF arama ve tek tıkla kanala gönderme diyaloğu.
Future<String?> showGifPickerDialog(BuildContext context) async {
  return showDialog<String>(
    context: context,
    builder: (_) => const _GifPickerDialog(),
  );
}

class _GifPickerDialog extends StatefulWidget {
  const _GifPickerDialog();

  @override
  State<_GifPickerDialog> createState() => _GifPickerDialogState();
}

class _GifPickerDialogState extends State<_GifPickerDialog> {
  final _ctrl = TextEditingController();
  List<GifItem> _items = GifPickerService.builtInGifs;
  bool _loading = false;
  Timer? _debounce;
  int _seq = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    final seq = ++_seq;
    // Yerleşik katalog sonuçları anında; uzak (Tenor) sonuçları kısa bir
    // gecikmeyle gelir. Eski isteklerin yanıtı yeni sorguyu ezmez.
    setState(() {
      _items = GifPickerService.searchBuiltIn(q);
      _loading = q.trim().isNotEmpty;
    });
    if (q.trim().isEmpty) return;
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      final res = await GifPickerService.search(q);
      if (!mounted || seq != _seq) return;
      setState(() {
        _items = res;
        _loading = false;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text('GIF Seç & Gönder',
          style: TextStyle(color: AppColors.textPrimary, fontSize: 16)),
      content: SizedBox(
        width: 380,
        height: 340,
        child: Column(
          children: [
            TextField(
              controller: _ctrl,
              autofocus: true,
              onChanged: _onChanged,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                hintText: 'GIF ara (örn. gg, alkış, komik, ateş)',
                prefixIcon: Icon(Icons.gif_box_outlined, size: 20),
                isDense: true,
              ),
            ),
            SizedBox(
              height: 10,
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: LinearProgressIndicator(minHeight: 2),
                    )
                  : null,
            ),
            Expanded(
              child: _loading && _items.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : _items.isEmpty
                      ? Center(
                          child: Text('GIF bulunamadı.',
                              style: TextStyle(color: AppColors.textMuted)),
                        )
                      : GridView.builder(
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            crossAxisSpacing: 8,
                            mainAxisSpacing: 8,
                            childAspectRatio: 1.5,
                          ),
                          itemCount: _items.length,
                          itemBuilder: (_, i) {
                            final item = _items[i];
                            return InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => Navigator.of(context)
                                  .pop('![${item.title}](${item.url})'),
                              child: Tooltip(
                                message: item.title,
                                child: Container(
                                  clipBehavior: Clip.antiAlias,
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceAlt,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: AppColors.border),
                                  ),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      Image.network(
                                        item.url,
                                        fit: BoxFit.cover,
                                        gaplessPlayback: true,
                                        loadingBuilder: (_, child, progress) =>
                                            progress == null
                                                ? child
                                                : _GifPlaceholder(item: item),
                                        errorBuilder: (_, __, ___) =>
                                            _GifPlaceholder(item: item),
                                      ),
                                      Positioned(
                                        left: 0,
                                        right: 0,
                                        bottom: 0,
                                        child: Container(
                                          color: Colors.black54,
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 3),
                                          child: Text(
                                            item.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Kapat'),
        ),
      ],
    );
  }
}

class _GifPlaceholder extends StatelessWidget {
  final GifItem item;
  const _GifPlaceholder({required this.item});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Icon(Icons.gif_rounded, color: AppColors.accent, size: 34),
    );
  }
}
