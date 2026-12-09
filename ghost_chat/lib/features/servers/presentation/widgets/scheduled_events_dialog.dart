import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/scheduled_event_service.dart';
import '../../../../core/widgets/owned_controllers.dart';

/// Sunucu Planlı Etkinlikleri (Scheduled Events) diyaloğu.
Future<void> showScheduledEventsDialog(
  BuildContext context, {
  required String serverId,
}) async {
  await ScheduledEventService.instance.load();
  if (!context.mounted) return;
  final titleCtrl = TextEditingController();
  final locCtrl = TextEditingController(text: 'Ses Odası');
  var hoursAhead = 2;

  await showDialog<void>(
    context: context,
    builder: (ctx) => OwnedControllers(
      controllers: [titleCtrl, locCtrl],
      child: StatefulBuilder(
        builder: (ctx, setLocal) => ListenableBuilder(
          listenable: ScheduledEventService.instance,
          builder: (ctx, _) {
            final uid = AppDataService.instance.currentUser.uid;
            final events =
                ScheduledEventService.instance.eventsForServer(serverId);

            return AlertDialog(
              backgroundColor: AppColors.surface,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18)),
              title: Row(
                children: [
                  const Icon(Icons.event_rounded, size: 22),
                  const SizedBox(width: 8),
                  Text('Planlı Etkinlikler',
                      style: TextStyle(
                          color: AppColors.textPrimary, fontSize: 16)),
                ],
              ),
              content: SizedBox(
                width: 390,
                height: 360,
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: titleCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Etkinlik Başlığı',
                          hintText: 'Örn. Cuma 21:00 Turnuva',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: locCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Konum / Kanal',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          DropdownButton<int>(
                            value: hoursAhead,
                            items: const [
                              DropdownMenuItem(
                                  value: 0, child: Text('Şimdi (Hemen)')),
                              DropdownMenuItem(
                                  value: 1, child: Text('+1 saat')),
                              DropdownMenuItem(
                                  value: 2, child: Text('+2 saat')),
                              DropdownMenuItem(
                                  value: 6, child: Text('+6 saat')),
                              DropdownMenuItem(value: 24, child: Text('Yarın')),
                            ],
                            onChanged: (v) =>
                                setLocal(() => hoursAhead = v ?? 0),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            icon: const Icon(Icons.play_arrow_rounded, size: 18),
                            label: const Text('Hemen Başlat (Katılımcı Bekle)'),
                            onPressed: () async {
                              final rawTitle = titleCtrl.text.trim();
                              await ScheduledEventService.instance.createEvent(
                                serverId: serverId,
                                title: rawTitle.isEmpty
                                    ? 'Canlı Etkinlik · Katılımcı Bekleniyor'
                                    : '$rawTitle (Katılımcı Bekleniyor)',
                                location: locCtrl.text,
                                startsAt: DateTime.now(),
                                creatorUid: uid,
                              );
                              titleCtrl.clear();
                            },
                          ),
                          OutlinedButton.icon(
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('İleri Tarihe Planla'),
                            onPressed: () async {
                              if (titleCtrl.text.trim().isEmpty) return;
                              await ScheduledEventService.instance.createEvent(
                                serverId: serverId,
                                title: titleCtrl.text,
                                location: locCtrl.text,
                                startsAt: DateTime.now()
                                    .add(Duration(hours: hoursAhead)),
                                creatorUid: uid,
                              );
                              titleCtrl.clear();
                            },
                          ),
                        ],
                      ),
                      const Divider(height: 22),
                      if (events.isEmpty)
                        Text('Yaklaşan etkinlik yok.',
                            style: TextStyle(
                                color: AppColors.textMuted, fontSize: 13))
                      else
                        for (final ev in events)
                          Card(
                            color: AppColors.surfaceAlt,
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              title: Text(ev.title,
                                  style: TextStyle(
                                      color: AppColors.textPrimary,
                                      fontWeight: FontWeight.w600)),
                              subtitle: Text(
                                '${ev.location} · ${ev.timeUntil.inHours}s ${ev.timeUntil.inMinutes % 60}dk kaldı · ${ev.interestedUids.length} kişi ilgili',
                                style: TextStyle(
                                    color: AppColors.textMuted, fontSize: 12),
                              ),
                              trailing: TextButton(
                                onPressed: () => ScheduledEventService.instance
                                    .toggleInterested(ev.id, uid),
                                child: Text(
                                  ev.interestedUids.contains(uid)
                                      ? 'İlgileniyorum ✓'
                                      : 'İlgilen',
                                ),
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Kapat'),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
