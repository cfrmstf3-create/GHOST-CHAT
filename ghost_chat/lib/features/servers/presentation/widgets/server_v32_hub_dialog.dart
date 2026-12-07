import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/bot_api_service.dart';
import '../../../../core/services/process_presence_service.dart';
import '../../../../core/services/server_governance_service.dart';
import '../../../../core/widgets/game_overlay_hud.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';

/// v3.2 Sunucu Yönetimi, Kişiselleştirme, Oyuncu & Bot Portalı Merkezi.
Future<void> showServerV32HubDialog(
  BuildContext context, {
  required GhostServer server,
  required GhostChannel channel,
  required List<GhostChannelMessage> messages,
}) async {
  await showDialog<void>(
    context: context,
    builder: (_) => _ServerV32HubDialog(
      server: server,
      channel: channel,
      messages: messages,
    ),
  );
}

class _ServerV32HubDialog extends StatefulWidget {
  final GhostServer server;
  final GhostChannel channel;
  final List<GhostChannelMessage> messages;

  const _ServerV32HubDialog({
    required this.server,
    required this.channel,
    required this.messages,
  });

  @override
  State<_ServerV32HubDialog> createState() => _ServerV32HubDialogState();
}

class _ServerV32HubDialogState extends State<_ServerV32HubDialog> {
  int _tab = 0; // 0: Yönetim, 1: Şablon & İstatistik, 2: Oyuncu & Bot
  final _nickCtrl = TextEditingController();
  final _botNameCtrl = TextEditingController();
  final _botTriggerCtrl = TextEditingController(text: '!selam');
  final _botReplyCtrl = TextEditingController(text: 'Merhaba! Ghost Bot aktif 🤖');
  final _tplImportCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final me = AppDataService.instance.currentUser;
    _nickCtrl.text =
        ServerGovernanceService.instance.nicknameOf(widget.server.id, me.uid) ??
            '';
  }

  @override
  void dispose() {
    _nickCtrl.dispose();
    _botNameCtrl.dispose();
    _botTriggerCtrl.dispose();
    _botReplyCtrl.dispose();
    _tplImportCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gov = ServerGovernanceService.instance;
    final me = AppDataService.instance.currentUser;
    final channels = AppDataService.instance.getChannels(widget.server.id);

    return ListenableBuilder(
      listenable: Listenable.merge([
        gov,
        BotApiService.instance,
        ProcessPresenceService.instance,
        GameOverlayController.instance,
      ]),
      builder: (context, _) {
        return AlertDialog(
          backgroundColor: AppColors.surface,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoiceChip(
                selected: _tab == 0,
                label: const Text('Yönetim & Nick'),
                onSelected: (_) => setState(() => _tab = 0),
              ),
              ChoiceChip(
                selected: _tab == 1,
                label: const Text('Şablon & İstatistik'),
                onSelected: (_) => setState(() => _tab = 1),
              ),
              ChoiceChip(
                selected: _tab == 2,
                label: const Text('Oyuncu & Botlar'),
                onSelected: (_) => setState(() => _tab = 2),
              ),
            ],
          ),
          content: SizedBox(
            width: 420,
            height: 390,
            child: SingleChildScrollView(
              child: _tab == 0
                  ? _buildGovernanceTab(gov, me)
                  : _tab == 1
                      ? _buildTemplateAndInsightsTab(channels)
                      : _buildGamerAndBotsTab(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Kapat'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildGovernanceTab(ServerGovernanceService gov, GhostUserModel me) {
    final memberOverride = gov.overrideFor(widget.channel.id, 'Üye');
    final onboarding = gov.onboardingFor(widget.server.id);
    final users = AppDataService.instance.allUsers
        .where((u) => u.uid != me.uid)
        .take(5)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Sunucu İçi Takma Adın',
            style: TextStyle(
                color: AppColors.textPrimary, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _nickCtrl,
                decoration: const InputDecoration(
                  hintText: 'Bu sunucudaki görünen adın',
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () async {
                await gov.setNickname(
                    widget.server.id, me.uid, _nickCtrl.text);
                if (mounted) {
                  showGhostToast(context, 'Sunucu takma adı güncellendi.');
                }
              },
              child: const Text('Kaydet'),
            ),
          ],
        ),
        const Divider(height: 22),
        Text('#${widget.channel.name} · Kanal İzin Matrisi (Üye Rolü)',
            style: TextStyle(
                color: AppColors.textPrimary, fontWeight: FontWeight.w700)),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Mesaj Yazabilir'),
          value: memberOverride.canSend,
          onChanged: (v) => gov.setChannelOverride(
            widget.channel.id,
            'Üye',
            ChannelPermissionOverride(
              canSend: v,
              canAttach: memberOverride.canAttach,
              canSpeak: memberOverride.canSpeak,
            ),
          ),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Dosya / GIF Ekleyebilir'),
          value: memberOverride.canAttach,
          onChanged: (v) => gov.setChannelOverride(
            widget.channel.id,
            'Üye',
            ChannelPermissionOverride(
              canSend: memberOverride.canSend,
              canAttach: v,
              canSpeak: memberOverride.canSpeak,
            ),
          ),
        ),
        const Divider(height: 18),
        Text('Onboarding Kuralları',
            style: TextStyle(
                color: AppColors.textPrimary, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(onboarding.rulesText,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          children: [
            for (final r in onboarding.selfAssignableRoles)
              Chip(label: Text(r, style: const TextStyle(fontSize: 11.5))),
          ],
        ),
        if (users.isNotEmpty) ...[
          const Divider(height: 18),
          Text('Üye Zaman Aşımı (Timeout)',
              style: TextStyle(
                  color: AppColors.textPrimary, fontWeight: FontWeight.w700)),
          for (final u in users)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(u.username),
              subtitle: gov.isTimedOut(widget.server.id, u.uid)
                  ? Text(
                      'Susturuldu (${gov.timeoutRemaining(widget.server.id, u.uid).inMinutes} dk kaldı)',
                      style: const TextStyle(
                          color: Colors.orangeAccent, fontSize: 11.5))
                  : null,
              trailing: TextButton(
                onPressed: () {
                  if (gov.isTimedOut(widget.server.id, u.uid)) {
                    gov.clearTimeout(widget.server.id, u.uid);
                  } else {
                    gov.timeoutMember(
                        widget.server.id, u.uid, const Duration(minutes: 5));
                  }
                },
                child: Text(gov.isTimedOut(widget.server.id, u.uid)
                    ? 'Kaldır'
                    : '5 dk Timeout'),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildTemplateAndInsightsTab(List<GhostChannel> channels) {
    final insights = ServerGovernanceService.computeInsights([
      for (final m in widget.messages)
        (channelId: m.channelId, senderUid: m.senderUid),
    ]);
    final templateCode = ServerGovernanceService.exportTemplate(
      serverName: widget.server.name,
      channels: [
        for (final c in channels) {'name': c.name, 'type': c.type},
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Sunucu İstatistikleri (Insights)',
            style: TextStyle(
                color: AppColors.textPrimary, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _statBox('Toplam Mesaj', '${insights.totalMessages}'),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _statBox('Aktif Yazar', '${insights.uniqueAuthors}'),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _statBox('Kanal Sayısı', '${channels.length}'),
            ),
          ],
        ),
        const Divider(height: 24),
        Text('Sunucu Şablonu Dışa Aktar',
            style: TextStyle(
                color: AppColors.textPrimary, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        FilledButton.icon(
          icon: const Icon(Icons.copy_rounded, size: 16),
          label: const Text('Şablon Kodunu Kopyala'),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: templateCode));
            showGhostToast(context, 'Sunucu şablonu kopyalandı!');
          },
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _tplImportCtrl,
          decoration: const InputDecoration(
            labelText: 'Şablon Kodu İçe Aktar (GHOST-TPL-...)',
            isDense: true,
          ),
        ),
        const SizedBox(height: 6),
        TextButton(
          onPressed: () {
            final parsed =
                ServerGovernanceService.importTemplate(_tplImportCtrl.text);
            showGhostToast(
              context,
              parsed == null
                  ? 'Geçersiz şablon kodu.'
                  : 'Şablon okundu: ${parsed['name']} (${(parsed['channels'] as List).length} kanal)',
            );
          },
          child: const Text('Şablonu Doğrula'),
        ),
      ],
    );
  }

  Widget _buildGamerAndBotsTab() {
    final presence = ProcessPresenceService.instance;
    final overlay = GameOverlayController.instance;
    final bots = BotApiService.instance.botsForServer(widget.server.id);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Otomatik Oyun / Uygulama Algılama'),
          subtitle: Text(presence.detected != null
              ? 'Algılandı: ${presence.detected!.emoji} ${presence.detected!.name}'
              : 'Masaüstünde açık oyunları otomatik profile yazar'),
          value: presence.isEnabled,
          onChanged: presence.setEnabled,
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Oyun İçi Katman (Game Overlay HUD)'),
          subtitle: const Text('Ses odasında konuşanları üst köşede gösterir'),
          value: overlay.enabled,
          onChanged: overlay.setEnabled,
        ),
        const Divider(height: 20),
        Text('🤖 3. Parti Bot API & Geliştirici Portalı',
            style: TextStyle(
                color: AppColors.textPrimary, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        TextField(
          controller: _botNameCtrl,
          decoration: const InputDecoration(
            labelText: 'Bot Adı',
            hintText: 'Örn. ModBot',
            isDense: true,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _botTriggerCtrl,
                decoration:
                    const InputDecoration(labelText: 'Komut', isDense: true),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              flex: 2,
              child: TextField(
                controller: _botReplyCtrl,
                decoration: const InputDecoration(
                    labelText: 'Otomatik Yanıt', isDense: true),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        FilledButton.icon(
          icon: const Icon(Icons.smart_toy_outlined, size: 16),
          label: const Text('Bot & Token Oluştur'),
          onPressed: () async {
            final bot = await BotApiService.instance.createBot(
              serverId: widget.server.id,
              name: _botNameCtrl.text,
              triggerPrefix: _botTriggerCtrl.text,
              autoReply: _botReplyCtrl.text,
            );
            _botNameCtrl.clear();
            if (mounted) {
              Clipboard.setData(ClipboardData(text: bot.token));
              final warnings = BotApiService.auditBotSafety(bot);
              showGhostToast(
                context,
                warnings.isEmpty
                    ? 'Bot oluşturuldu, token kopyalandı!'
                    : '⚠️ Bot uyarısı: ${warnings.first}',
                type: warnings.isEmpty
                    ? GhostToastType.success
                    : GhostToastType.warning,
              );
            }
          },
        ),
        const SizedBox(height: 8),
        for (final b in bots)
          Builder(builder: (_) {
            final warnings = BotApiService.auditBotSafety(b);
            final preview =
                b.token.length > 12 ? '${b.token.substring(0, 12)}...' : b.token;
            return ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: warnings.isNotEmpty
                  ? const Icon(Icons.warning_amber_rounded,
                      color: Colors.amber, size: 20)
                  : const Icon(Icons.smart_toy_outlined, size: 20),
              title: Text('${b.name} (${b.triggerPrefix})'),
              subtitle: Text(
                warnings.isEmpty
                    ? 'Token: $preview'
                    : '⚠️ ${warnings.first}',
                style: TextStyle(
                  color: warnings.isEmpty ? AppColors.textMuted : Colors.amber,
                  fontSize: 11.5,
                ),
              ),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline, size: 18),
                onPressed: () => BotApiService.instance.deleteBot(b.id),
              ),
            );
          }),
      ],
    );
  }

  Widget _statBox(String label, String value) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Text(value,
              style: TextStyle(
                  color: AppColors.accent,
                  fontSize: 18,
                  fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(label,
              style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
        ],
      ),
    );
  }
}
