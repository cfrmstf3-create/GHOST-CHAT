import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../services/custom_status_service.dart';
import 'owned_controllers.dart';

Future<void> showCustomStatusDialog(BuildContext context) async {
  final current = CustomStatusService.instance.current;
  final textCtrl = TextEditingController(text: current?.text ?? '');
  var activity = current?.activity ?? 'Oynuyor';
  var emoji = current?.emoji ?? '🎮';
  var hours = 1; // 0 = süresiz

  const activities = <(String, String)>[
    ('Oynuyor', '🎮'),
    ('Dinliyor', '🎧'),
    ('İzliyor', '🎬'),
    ('Kodluyor', '💻'),
    ('Özel', '✨'),
  ];

  await showDialog<void>(
    context: context,
    builder: (ctx) => OwnedControllers(
      controllers: [textCtrl],
      child: StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: AppColors.surface,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Text(
            'Özel Durum Ayarla',
            style: TextStyle(color: AppColors.textPrimary, fontSize: 17),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final item in activities)
                      ChoiceChip(
                        label: Text('${item.$2} ${item.$1}'),
                        selected: activity == item.$1,
                        onSelected: (_) => setLocal(() {
                          activity = item.$1;
                          emoji = item.$2;
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: textCtrl,
                  maxLength: 60,
                  decoration: InputDecoration(
                    labelText: 'Ne yapıyorsun?',
                    hintText: 'Örn. Valorant · Spotify · Ghost Chat',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  initialValue: hours,
                  decoration: InputDecoration(
                    labelText: 'Otomatik Temizle',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  items: const [
                    DropdownMenuItem(value: 1, child: Text('1 saat sonra')),
                    DropdownMenuItem(value: 4, child: Text('4 saat sonra')),
                    DropdownMenuItem(value: 24, child: Text('Bugün bitince')),
                    DropdownMenuItem(value: 0, child: Text('Temizleme')),
                  ],
                  onChanged: (v) => setLocal(() => hours = v ?? 1),
                ),
              ],
            ),
          ),
          actions: [
            if (current != null)
              TextButton(
                onPressed: () async {
                  await CustomStatusService.instance.clear();
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: const Text('Temizle',
                    style: TextStyle(color: Colors.redAccent)),
              ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('İptal'),
            ),
            FilledButton(
              onPressed: () async {
                final text = textCtrl.text.trim();
                if (text.isEmpty) {
                  await CustomStatusService.instance.clear();
                } else {
                  await CustomStatusService.instance.setStatus(
                    CustomStatus(
                      emoji: emoji,
                      activity: activity,
                      text: text,
                      expiresAt: hours > 0
                          ? DateTime.now().add(Duration(hours: hours))
                          : null,
                    ),
                  );
                }
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('Kaydet'),
            ),
          ],
        ),
      ),
    ),
  );
}
