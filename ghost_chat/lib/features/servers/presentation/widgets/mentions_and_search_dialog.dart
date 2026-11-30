import 'package:flutter/material.dart';

import '../../../../core/chat/message_search_filter.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/channel_mute_service.dart';
import '../../../../core/services/server_folder_service.dart';

/// Gelişmiş Mesaj Arama (`from:`, `has:image`, `has:link`, `has:file`) ve
/// `@Bahsedilenler` (Mentions) gelen kutusu diyaloğu.
Future<void> showMentionsAndSearchDialog(
  BuildContext context, {
  required List<GhostChannelMessage> messages,
  required String currentUsername,
  bool startOnMentions = false,
}) async {
  final searchCtrl = TextEditingController();
  var tab = startOnMentions ? 1 : 0;

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        final parsed = MessageSearchFilter.parse(searchCtrl.text);
        final results = tab == 1
            ? messages
                .where((m) =>
                    MessageSearchFilter.mentionsUser(m.text, currentUsername))
                .toList()
            : messages
                .where((m) => MessageSearchFilter.matches(
                      query: parsed,
                      senderUsername: m.senderUsername,
                      text: m.text,
                      timestamp: m.timestamp,
                    ))
                .toList();

        return AlertDialog(
          backgroundColor: AppColors.surface,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Row(
            children: [
              ChoiceChip(
                selected: tab == 0,
                label: const Text('Gelişmiş Ara'),
                onSelected: (_) => setLocal(() => tab = 0),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                selected: tab == 1,
                label: const Text('@Bahsedilenler'),
                onSelected: (_) => setLocal(() => tab = 1),
              ),
            ],
          ),
          content: SizedBox(
            width: 400,
            height: 360,
            child: Column(
              children: [
                if (tab == 0) ...[
                  TextField(
                    controller: searchCtrl,
                    onChanged: (_) => setLocal(() {}),
                    decoration: const InputDecoration(
                      hintText: 'from:ali has:image has:link kelime',
                      prefixIcon: Icon(Icons.search_rounded, size: 18),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Expanded(
                  child: results.isEmpty
                      ? Center(
                          child: Text(
                            tab == 1
                                ? 'Henüz seni etiketleyen mesaj yok.'
                                : 'Eşleşen mesaj bulunamadı.',
                            style: TextStyle(
                                color: AppColors.textMuted, fontSize: 13),
                          ),
                        )
                      : ListView.builder(
                          itemCount: results.length,
                          itemBuilder: (_, i) {
                            final m = results[results.length - 1 - i];
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                m.senderUsername,
                                style: TextStyle(
                                  color: AppColors.accent,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                m.text,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: AppColors.textPrimary, fontSize: 13),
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
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Kapat'),
            ),
          ],
        );
      },
    ),
  );
  searchCtrl.dispose();
}

/// Süreli kanal/sunucu susturma seçici (15 dk / 1 sa / 8 sa / 24 sa / süresiz).
Future<void> showChannelMuteDialog(
  BuildContext context, {
  required String targetId,
  required String title,
}) async {
  final svc = ChannelMuteService.instance;
  final muted = svc.isMuted(targetId);

  await showDialog<void>(
    context: context,
    builder: (ctx) => SimpleDialog(
      backgroundColor: AppColors.surface,
      title: Text(
        muted ? '$title · Susturmayı Kaldır' : '$title · Bildirimleri Sustur',
        style: TextStyle(color: AppColors.textPrimary, fontSize: 15.5),
      ),
      children: [
        if (muted)
          SimpleDialogOption(
            onPressed: () async {
              await svc.unmute(targetId);
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('🔔 Bildirimleri Tekrar Aç'),
          ),
        SimpleDialogOption(
          onPressed: () async {
            await svc.mute(targetId, duration: const Duration(minutes: 15));
            if (ctx.mounted) Navigator.of(ctx).pop();
          },
          child: const Text('🔇 15 dakika sustur'),
        ),
        SimpleDialogOption(
          onPressed: () async {
            await svc.mute(targetId, duration: const Duration(hours: 1));
            if (ctx.mounted) Navigator.of(ctx).pop();
          },
          child: const Text('🔇 1 saat sustur'),
        ),
        SimpleDialogOption(
          onPressed: () async {
            await svc.mute(targetId, duration: const Duration(hours: 8));
            if (ctx.mounted) Navigator.of(ctx).pop();
          },
          child: const Text('🔇 8 saat sustur'),
        ),
        SimpleDialogOption(
          onPressed: () async {
            await svc.mute(targetId, duration: null);
            if (ctx.mounted) Navigator.of(ctx).pop();
          },
          child: const Text('🔇 Ben açana kadar sustur'),
        ),
      ],
    ),
  );
}

/// Sunucu Klasörleri (Server Folders) yönetim diyaloğu.
Future<void> showServerFoldersDialog(
  BuildContext context, {
  required List<GhostServer> servers,
}) async {
  await ServerFolderService.instance.load();
  if (!context.mounted) return;
  final nameCtrl = TextEditingController();
  const colors = [0xFF7C3AED, 0xFF06B6D4, 0xFF22C55E, 0xFFF59E0B, 0xFFEF4444];
  var pickedColor = colors.first;

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => ListenableBuilder(
        listenable: ServerFolderService.instance,
        builder: (ctx, _) {
          final folders = ServerFolderService.instance.folders;
          return AlertDialog(
            backgroundColor: AppColors.surface,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            title: Text('Sunucu Klasörleri',
                style: TextStyle(color: AppColors.textPrimary, fontSize: 16)),
            content: SizedBox(
              width: 390,
              height: 360,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: nameCtrl,
                            decoration: const InputDecoration(
                              hintText: 'Yeni klasör (örn. Oyun)',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () async {
                            if (nameCtrl.text.trim().isEmpty) return;
                            await ServerFolderService.instance.createFolder(
                              name: nameCtrl.text,
                              colorValue: pickedColor,
                            );
                            nameCtrl.clear();
                          },
                          child: const Text('Ekle'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final c in colors)
                          GestureDetector(
                            onTap: () => setLocal(() => pickedColor = c),
                            child: CircleAvatar(
                              radius: 12,
                              backgroundColor: Color(c),
                              child: pickedColor == c
                                  ? const Icon(Icons.check,
                                      size: 14, color: Colors.white)
                                  : null,
                            ),
                          ),
                      ],
                    ),
                    const Divider(height: 20),
                    if (folders.isEmpty)
                      Text('Henüz klasör oluşturulmadı.',
                          style: TextStyle(
                              color: AppColors.textMuted, fontSize: 13))
                    else
                      for (final f in folders)
                        ExpansionTile(
                          leading: Icon(Icons.folder_rounded,
                              color: Color(f.colorValue)),
                          title: Text('${f.name} (${f.serverIds.length})'),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline, size: 18),
                            onPressed: () =>
                                ServerFolderService.instance.deleteFolder(f.id),
                          ),
                          children: [
                            Wrap(
                              spacing: 6,
                              children: [
                                for (final s in servers)
                                  FilterChip(
                                    selected: f.serverIds.contains(s.id),
                                    label: Text(s.name),
                                    onSelected: (_) => ServerFolderService
                                        .instance
                                        .toggleServerInFolder(f.id, s.id),
                                  ),
                              ],
                            ),
                          ],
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
  );
  nameCtrl.dispose();
}
