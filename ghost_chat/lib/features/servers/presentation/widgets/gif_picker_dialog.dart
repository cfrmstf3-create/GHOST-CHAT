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

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _search(String q) async {
    setState(() => _loading = true);
    final res = await GifPickerService.search(q);
    if (!mounted) return;
    setState(() {
      _items = res;
      _loading = false;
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
              onChanged: _search,
              decoration: const InputDecoration(
                hintText: 'GIF ara (örn. gg, alkış, komik, ateş)',
                prefixIcon: Icon(Icons.gif_box_outlined, size: 20),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _loading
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
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceAlt,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: AppColors.border),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.gif_rounded,
                                        color: AppColors.accent, size: 30),
                                    const SizedBox(height: 4),
                                    Text(
                                      item.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: AppColors.textPrimary,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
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
