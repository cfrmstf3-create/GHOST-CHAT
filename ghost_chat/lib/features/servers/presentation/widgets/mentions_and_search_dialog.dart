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
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _MentionsSearchDialog(
      messages: messages,
      currentUsername: currentUsername,
      startOnMentions: startOnMentions,
    ),
  );
}

/// Diyalog kendi `TextEditingController`'ını yönetir; böylece kapanış
/// animasyonu sırasında controller dispose edilmiş olmaz.
class _MentionsSearchDialog extends StatefulWidget {
  final List<GhostChannelMessage> messages;
  final String currentUsername;
  final bool startOnMentions;

  const _MentionsSearchDialog({
    required this.messages,
    required this.currentUsername,
    required this.startOnMentions,
  });

  @override
  State<_MentionsSearchDialog> createState() => _MentionsSearchDialogState();
}

class _MentionsSearchDialogState extends State<_MentionsSearchDialog> {
  final _searchCtrl = TextEditingController();
  late int _tab = widget.startOnMentions ? 1 : 0;

  static const _maxResults = 300;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _displayName(GhostChannelMessage m) {
    final u = AppDataService.instance.findUserByUid(m.senderUid);
    final name = u?.fullName.trim() ?? '';
    return name;
  }

  List<GhostChannelMessage> _results() {
    final msgs = widget.messages;
    final out = <GhostChannelMessage>[];
    if (_tab == 1) {
      for (var i = msgs.length - 1; i >= 0 && out.length < _maxResults; i--) {
        if (MessageSearchFilter.mentionsUser(
            msgs[i].text, widget.currentUsername)) {
          out.add(msgs[i]);
        }
      }
      return out;
    }
    final parsed = MessageSearchFilter.parse(_searchCtrl.text);
    if (parsed.isEmpty) return out;
    for (var i = msgs.length - 1; i >= 0 && out.length < _maxResults; i--) {
      final m = msgs[i];
      if (MessageSearchFilter.matches(
        query: parsed,
        senderUsername: m.senderUsername,
        senderDisplayName: _displayName(m),
        text: m.text,
        timestamp: m.timestamp,
      )) {
        out.add(m);
      }
    }
    return out;
  }

  static String _two(int v) => v.toString().padLeft(2, '0');

  static String _when(DateTime t) {
    final l = t.toLocal();
    return '${_two(l.day)}.${_two(l.month)}.${l.year} ${_two(l.hour)}:${_two(l.minute)}';
  }

  Widget _help() {
    final style = TextStyle(color: AppColors.textMuted, fontSize: 12.5);
    final code = TextStyle(
      color: AppColors.textPrimary,
      fontSize: 12.5,
      fontFamily: 'monospace',
    );
    Widget row(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 150, child: Text(k, style: code)),
              Expanded(child: Text(v, style: style)),
            ],
          ),
        );
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Kelime yazın veya filtreleri birleştirin:', style: style),
          const SizedBox(height: 8),
          row('from:kullanici', 'Belirli bir kişinin mesajları'),
          row('has:image', 'Görsel içeren mesajlar'),
          row('has:link', 'Bağlantı içeren mesajlar'),
          row('has:file', 'Dosya içeren mesajlar'),
          row('after:2026-11-01', 'Bu tarihten sonra'),
          row('before:2026-12-01', 'Bu tarihe kadar (gün dahil)'),
          const SizedBox(height: 8),
          Text(
            'Büyük/küçük harf ve Türkçe karakter farkı gözetilmez '
            '(ör. "ISIK" → "ışık").',
            style: style,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final parsedEmpty =
        _tab == 0 && MessageSearchFilter.parse(_searchCtrl.text).isEmpty;
    final results = _results();

    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          ChoiceChip(
            selected: _tab == 0,
            label: const Text('Gelişmiş Ara'),
            onSelected: (_) => setState(() => _tab = 0),
          ),
          ChoiceChip(
            selected: _tab == 1,
            label: const Text('@Bahsedilenler'),
            onSelected: (_) => setState(() => _tab = 1),
          ),
        ],
      ),
      content: SizedBox(
        width: 440,
        height: 380,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_tab == 0) ...[
              TextField(
                controller: _searchCtrl,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'from:ali has:image has:link kelime',
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  suffixIcon: _searchCtrl.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18),
                          tooltip: 'Temizle',
                          onPressed: () => setState(_searchCtrl.clear),
                        ),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              if (!parsedEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    results.length >= _maxResults
                        ? 'İlk $_maxResults sonuç gösteriliyor'
                        : '${results.length} sonuç',
                    style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                  ),
                ),
            ],
            Expanded(
              child: parsedEmpty
                  ? _help()
                  : results.isEmpty
                      ? Center(
                          child: Text(
                            _tab == 1
                                ? 'Henüz seni etiketleyen mesaj yok.'
                                : 'Eşleşen mesaj bulunamadı.',
                            style: TextStyle(
                                color: AppColors.textMuted, fontSize: 13),
                          ),
                        )
                      : ListView.builder(
                          itemCount: results.length,
                          itemBuilder: (_, i) {
                            final m = results[i];
                            final display = _displayName(m);
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                display.isNotEmpty &&
                                        display != m.senderUsername
                                    ? '$display (@${m.senderUsername}) · ${_when(m.timestamp)}'
                                    : '${m.senderUsername} · ${_when(m.timestamp)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppColors.accent,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                m.text,
                                maxLines: 3,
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
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Kapat'),
        ),
      ],
    );
  }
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
  await showDialog<void>(
    context: context,
    builder: (_) => _ServerFoldersDialog(servers: servers),
  );
}

class _ServerFoldersDialog extends StatefulWidget {
  final List<GhostServer> servers;
  const _ServerFoldersDialog({required this.servers});

  @override
  State<_ServerFoldersDialog> createState() => _ServerFoldersDialogState();
}

class _ServerFoldersDialogState extends State<_ServerFoldersDialog> {
  static const colors = [
    0xFF7C3AED,
    0xFF06B6D4,
    0xFF22C55E,
    0xFFF59E0B,
    0xFFEF4444,
  ];
  final nameCtrl = TextEditingController();
  var pickedColor = colors.first;

  @override
  void dispose() {
    nameCtrl.dispose();
    super.dispose();
  }

  void setLocal(VoidCallback fn) => setState(fn);

  @override
  Widget build(BuildContext context) {
    final servers = widget.servers;
    return Builder(
      builder: (ctx) => ListenableBuilder(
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
    );
  }
}
