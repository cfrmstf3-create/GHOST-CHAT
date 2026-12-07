import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/chat/search_text.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/community_desk.dart';
import '../../../../core/services/community_rules.dart';
import '../../../../core/widgets/owned_controllers.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';

Future<void> showCommunityHub(BuildContext context, GhostServer server) async {
  await CommunityDesk.instance.ensureLoaded();
  await CommunityDesk.instance.pull(server.id);
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => _Hub(serverId: server.id),
  );
}

class _Hub extends StatelessWidget {
  final String serverId;
  const _Hub({required this.serverId});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        CommunityDesk.instance,
        AppDataService.instance,
      ]),
      builder: (context, _) {
        final data = AppDataService.instance;
        final desk = CommunityDesk.instance;
        final server = data.getServerById(serverId);
        if (server == null) return const SizedBox.shrink();
        final me = data.currentUser.uid;
        final owner = server.ownerId == me;
        final channels = data.getChannels(server.id);
        final roles = data.getRoles(server.id);
        return Dialog(
          backgroundColor: AppColors.surface,
          child: SizedBox(
            width: 520,
            height: 640,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('Topluluk',
                            style: TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 18,
                                fontWeight: FontWeight.w700)),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: Icon(Icons.close_rounded,
                            color: AppColors.textMuted),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                    children: [
                      _section('Doğrulama'),
                      Text(
                        desk.verification(server.id) == 'day'
                            ? 'Yeni üye bir gün yazamaz.'
                            : 'Herkes hemen yazabilir.',
                        style: TextStyle(
                            color: AppColors.textSecondary, fontSize: 13),
                      ),
                      if (owner)
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton(
                              onPressed: () => desk.setVerification(
                                  server.id, 'none', me, true),
                              child: const Text('Açık'),
                            ),
                            TextButton(
                              onPressed: () => desk.setVerification(
                                  server.id, 'day', me, true),
                              child: const Text('Bir gün bekle'),
                            ),
                          ],
                        ),
                      _section('Kelime filtresi'),
                      Text(desk.words(server.id).join(', ').isEmpty
                          ? 'Filtre yok.'
                          : desk.words(server.id).join(', ')),
                      if (owner)
                        TextButton(
                          onPressed: () =>
                              _ask(context, 'Virgülle kelimeler', (raw) {
                            desk.setWords(
                              server.id,
                              raw.split(','),
                              me,
                              true,
                            );
                          }),
                          child: const Text('Filtreyi yaz'),
                        ),
                      _section('Kategoriler'),
                      for (final cat in desk.categories(server.id))
                        Text(cat.name,
                            style: TextStyle(color: AppColors.textPrimary)),
                      if (owner)
                        TextButton(
                          onPressed: () =>
                              _ask(context, 'Kategori adı', (name) {
                            desk.addCategory(server.id, name, me, true);
                          }),
                          child: const Text('Kategori ekle'),
                        ),
                      _section('Kanal kuralı'),
                      if (owner)
                        TextButton(
                          onPressed: channels.isEmpty
                              ? null
                              : () => _channelRule(
                                  context, server, channels, roles, me),
                          child: const Text('Yavaş mod, tür ve yetki'),
                        ),
                      _section('Yasaklar'),
                      for (final ban in desk.bans(server.id))
                        Row(
                          children: [
                            Expanded(child: Text('${ban['uid']}')),
                            if (owner)
                              TextButton(
                                onPressed: () => desk.unban(
                                    server.id, '${ban['uid']}', me, true),
                                child: const Text('Kaldır'),
                              ),
                          ],
                        ),
                      _section('Denetim'),
                      for (final row in desk.auditOf(server.id).take(12))
                        Text(
                          '${row['action']} · ${row['target']}',
                          style: TextStyle(
                              color: AppColors.textSecondary, fontSize: 12.5),
                        ),
                      _section('Emoji ve çıkartma'),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final e in desk.emoji(server.id))
                            Text('${e.glyph} :${e.name}:'),
                          for (final s in desk.stickers(server.id))
                            Text(s.glyph),
                        ],
                      ),
                      if (owner)
                        Wrap(
                          children: [
                            TextButton(
                              onPressed: () =>
                                  _pair(context, 'Emoji adı', 'Simge', (a, b) {
                                desk.addEmoji(server.id, a, b, me, true);
                              }),
                              child: const Text('Emoji'),
                            ),
                            TextButton(
                              onPressed: () => _pair(
                                  context, 'Çıkartma adı', 'Simge', (a, b) {
                                desk.addSticker(server.id, a, b, me, true);
                              }),
                              child: const Text('Çıkartma'),
                            ),
                          ],
                        ),
                      _section('Etkinlik'),
                      for (final event in desk.events(server.id))
                        Text('${event['title']} · ${event['at']}',
                            style: TextStyle(
                                color: AppColors.textPrimary, fontSize: 13)),
                      if (owner)
                        TextButton(
                          onPressed: () =>
                              _ask(context, 'Etkinlik adı', (title) {
                            desk.addEvent(
                              serverId: server.id,
                              title: title,
                              at: DateTime.now().add(const Duration(days: 1)),
                              channelId:
                                  channels.isEmpty ? '' : channels.first.id,
                              description: '',
                              actor: me,
                              asOwner: true,
                            );
                          }),
                          child: const Text('Yarın için etkinlik'),
                        ),
                      _section('Davet'),
                      for (final invite in desk.invites(server.id))
                        Text(
                            '${invite.code} · ${invite.uses}/${invite.maxUses == 0 ? '∞' : invite.maxUses}'),
                      if (owner)
                        TextButton(
                          onPressed: () async {
                            final invite = await desk.createInvite(
                              serverId: server.id,
                              channelId:
                                  channels.isEmpty ? '' : channels.first.id,
                              maxUses: 5,
                              expiresIn: const Duration(days: 1),
                              actor: me,
                              asOwner: true,
                            );
                            await Clipboard.setData(
                                ClipboardData(text: invite.code));
                            if (context.mounted) {
                              showGhostToast(
                                  context, 'Davet kopyalandı: ${invite.code}');
                            }
                          },
                          child: const Text('1 gün, 5 kişilik davet'),
                        ),
                      _section('Şablon'),
                      if (owner)
                        TextButton(
                          onPressed: () => _ask(context, 'Şablon adı', (name) {
                            desk.saveTemplate(name, {
                              'channels': channels
                                  .map((c) => {
                                        'name': c.name,
                                        'type': c.type,
                                        'kind': desk.kindOf(server.id, c.id),
                                      })
                                  .toList(),
                              'roles': roles
                                  .map((r) => {
                                        'name': r.name,
                                        'channels': r.canManageChannels,
                                        'members': r.canManageMembers,
                                      })
                                  .toList(),
                              'categories': desk
                                  .categories(server.id)
                                  .map((c) => {'name': c.name})
                                  .toList(),
                            });
                          }),
                          child: const Text('Bu sunucuyu şablon yap'),
                        ),
                      for (final template in desk.templates())
                        TextButton(
                          onPressed: () => _applyTemplate(
                              context, data, server, template, owner),
                          child: Text('Uygula: ${template['name']}'),
                        ),
                      _section('Komut'),
                      for (final cmd in desk.commands(server.id))
                        Text('/${cmd['name']}'),
                      if (owner)
                        TextButton(
                          onPressed: () =>
                              _pair(context, 'Komut', 'Yanıt', (a, b) {
                            desk.addCommand(server.id, a, b, me, true);
                          }),
                          child: const Text('Eğik çizgi komutu'),
                        ),
                      _section('Webhook'),
                      for (final hook in desk.webhooks(server.id))
                        Text('${hook['name']}'),
                      if (owner)
                        TextButton(
                          onPressed: () async {
                            final channelId =
                                channels.isEmpty ? '' : channels.first.id;
                            final token = await desk.createWebhook(
                              serverId: server.id,
                              channelId: channelId,
                              name: 'Kapı',
                              ownerUid: me,
                              asOwner: true,
                            );
                            if (token != null) {
                              await Clipboard.setData(
                                  ClipboardData(text: token));
                            }
                            if (token != null && channelId.isNotEmpty) {
                              await AppDataService.instance.sendChannelMessage(
                                channelId,
                                'Webhook denemesi bu kanalda.',
                                asName: 'Kapı',
                              );
                            }
                            if (context.mounted) {
                              showGhostToast(
                                context,
                                token == null
                                    ? 'Webhook açılmadı.'
                                    : 'Anahtar kopyalandı. Deneme mesajı kanala düştü. Dışarıdan POST için Blaze planı gerekir.',
                              );
                            }
                          },
                          child: const Text('Webhook anahtarı'),
                        ),
                      _section('Gelen duyurular'),
                      TextButton(
                        onPressed: () async {
                          final ids =
                              data.getServers().map((s) => s.id).toList();
                          await desk.refreshInbox(ids);
                        },
                        child: const Text('Takip edilen duyuruları getir'),
                      ),
                      for (final row in desk.inbox().take(8))
                        Text('${row['serverName']}: ${row['text']}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 12.5)),
                      _section('Kayıtlı mesajlar'),
                      for (final row in desk.saved().take(8))
                        Text('${row['sender']}: ${row['text']}',
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _applyTemplate(
    BuildContext context,
    AppDataService data,
    GhostServer server,
    Map<String, dynamic> template,
    bool owner,
  ) {
    if (!owner) return;
    final body = template['body'];
    if (body is! Map) return;
    final channels = body['channels'];
    if (channels is List) {
      for (final raw in channels.whereType<Map>()) {
        final name = '${raw['name'] ?? ''}'.trim();
        if (name.isEmpty) continue;
        final type = '${raw['type'] ?? 'text'}' == 'voice' ? 'voice' : 'text';
        final id = data.createChannel(server.id, name, type);
        final kind = '${raw['kind'] ?? 'text'}';
        if (kind != 'text') {
          CommunityDesk.instance.setChannelRule(
            serverId: server.id,
            channelId: id,
            kind: kind,
            actor: data.currentUser.uid,
            asOwner: true,
          );
        }
      }
    }
    final roles = body['roles'];
    if (roles is List) {
      for (final raw in roles.whereType<Map>()) {
        data.createRole(
          server.id,
          name: '${raw['name'] ?? ''}',
          canManageChannels: raw['channels'] == true,
          canManageMembers: raw['members'] == true,
          canManageRoles: false,
        );
      }
    }
    final cats = body['categories'];
    if (cats is List) {
      for (final raw in cats.whereType<Map>()) {
        CommunityDesk.instance.addCategory(
          server.id,
          '${raw['name'] ?? ''}',
          data.currentUser.uid,
          true,
        );
      }
    }
    showGhostToast(context, 'Şablon bu sunucuya işlendi.');
  }
}

Widget _section(String title) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 4),
      child: Text(AppL10n.instance.s(title),
          style: TextStyle(
              color: AppColors.textMuted,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6)),
    );

Future<void> _ask(
    BuildContext context, String label, ValueChanged<String> onOk) async {
  final ctrl = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => OwnedControllers(
      controllers: [ctrl],
      child: AlertDialog(
        title: Text(label),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          onSubmitted: (_) => Navigator.pop(ctx, true),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Vazgeç')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Tamam')),
        ],
      ),
    ),
  );
  final text = ctrl.text;
  if (ok == true) onOk(text);
}

Future<void> _pair(
  BuildContext context,
  String a,
  String b,
  void Function(String, String) onOk,
) async {
  final first = TextEditingController();
  final second = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => OwnedControllers(
      controllers: [first, second],
      child: AlertDialog(
        title: Text(a),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
                controller: first, decoration: InputDecoration(labelText: a)),
            TextField(
                controller: second, decoration: InputDecoration(labelText: b)),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Vazgeç')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Tamam')),
        ],
      ),
    ),
  );
  final left = first.text;
  final right = second.text;
  if (ok == true) onOk(left, right);
}

Future<void> _channelRule(
  BuildContext context,
  GhostServer server,
  List<GhostChannel> channels,
  List<GhostRole> roles,
  String actor,
) async {
  var channelId = channels.first.id;
  var kind = 'text';
  var slow = 0;
  var roleId = roles.isEmpty ? '' : roles.first.id;
  var send = 0;
  var categoryId = '';
  final cats = CommunityDesk.instance.categories(server.id);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        title: const Text('Kanal kuralı'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButton<String>(
              value: channelId,
              isExpanded: true,
              items: [
                for (final ch in channels)
                  DropdownMenuItem(value: ch.id, child: Text(ch.name)),
              ],
              onChanged: (v) => setLocal(() => channelId = v ?? channelId),
            ),
            DropdownButton<String>(
              value: kind,
              isExpanded: true,
              items: const [
                DropdownMenuItem(value: 'text', child: Text('Metin')),
                DropdownMenuItem(value: 'announcement', child: Text('Duyuru')),
                DropdownMenuItem(value: 'forum', child: Text('Forum')),
                DropdownMenuItem(value: 'stage', child: Text('Sahne')),
              ],
              onChanged: (v) => setLocal(() => kind = v ?? kind),
            ),
            DropdownButton<int>(
              value: slow,
              isExpanded: true,
              items: const [
                DropdownMenuItem(value: 0, child: Text('Yavaş mod yok')),
                DropdownMenuItem(value: 5, child: Text('5 saniye')),
                DropdownMenuItem(value: 30, child: Text('30 saniye')),
                DropdownMenuItem(value: 60, child: Text('1 dakika')),
              ],
              onChanged: (v) => setLocal(() => slow = v ?? 0),
            ),
            if (roles.isNotEmpty)
              DropdownButton<String>(
                value: roleId.isEmpty ? null : roleId,
                isExpanded: true,
                hint: const Text('Rol'),
                items: [
                  for (final role in roles)
                    DropdownMenuItem(value: role.id, child: Text(role.name)),
                ],
                onChanged: (v) => setLocal(() => roleId = v ?? ''),
              ),
            if (cats.isNotEmpty)
              DropdownButton<String>(
                value: categoryId.isEmpty ? null : categoryId,
                isExpanded: true,
                hint: const Text('Kategori'),
                items: [
                  for (final cat in cats)
                    DropdownMenuItem(value: cat.id, child: Text(cat.name)),
                ],
                onChanged: (v) => setLocal(() => categoryId = v ?? ''),
              ),
            DropdownButton<int>(
              value: send,
              isExpanded: true,
              items: const [
                DropdownMenuItem(value: 0, child: Text('Yazma: miras')),
                DropdownMenuItem(value: 1, child: Text('Yazma: izin')),
                DropdownMenuItem(value: -1, child: Text('Yazma: yasak')),
              ],
              onChanged: (v) => setLocal(() => send = v ?? 0),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Vazgeç')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Kaydet')),
        ],
      ),
    ),
  );
  if (ok != true) return;
  await CommunityDesk.instance.setChannelRule(
    serverId: server.id,
    channelId: channelId,
    kind: kind,
    categoryId: categoryId.isEmpty ? null : categoryId,
    slowSeconds: slow,
    overwrite: roleId.isEmpty
        ? null
        : DeskOverwrite(
            target: 'role:$roleId', send: send, view: send < 0 ? -1 : 0),
    actor: actor,
    asOwner: true,
  );
}

Future<void> showMemberCard(BuildContext context, GhostMember member) async {
  await CommunityDesk.instance.ensureLoaded();
  if (!context.mounted) return;
  final data = AppDataService.instance;
  final note = TextEditingController(
      text: CommunityDesk.instance.noteFor(member.userId));
  final nickCtrl = TextEditingController(text: member.nickname);
  final rankCtrl = TextEditingController(text: member.customRank);
  final user = data.findUserByUid(member.userId);
  final mine =
      data.getServersForUser(data.currentUser.uid).map((s) => s.id).toSet();
  final theirs = data.getServersForUser(member.userId);
  final mutual = theirs.where((s) => mine.contains(s.id)).toList();
  final server = data.getServerById(member.serverId);
  final owner = server?.ownerId == data.currentUser.uid;
  final myMember = data
      .getMembers(member.serverId)
      .where((m) => m.userId == data.currentUser.uid);
  final myRoles = data.getRoles(member.serverId);
  final canMod = owner ||
      myMember.any((m) =>
          myRoles.any((r) => m.roleIds.contains(r.id) && r.canManageMembers));
  final targetOwner = server?.ownerId == member.userId;
  await showDialog<void>(
    context: context,
    builder: (ctx) => OwnedControllers(
      controllers: [note, nickCtrl, rankCtrl],
      child: AlertDialog(
        title: Row(
          children: [
            Expanded(
              child: Text(member.nickname.isNotEmpty
                  ? member.nickname
                  : (user?.fullName.isNotEmpty == true
                      ? user!.fullName
                      : 'Üye')),
            ),
            if (member.customRank.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.accent.withOpacity(0.16),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  member.customRank,
                  style: TextStyle(
                    color: AppColors.accent,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
        content: SizedBox(
          width: 380,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(user?.customStatus.isNotEmpty == true
                    ? user!.customStatus
                    : (user?.activity.isNotEmpty == true
                        ? user!.activity
                        : 'Durum yok')),
                const SizedBox(height: 8),
                Text('Roller: ${member.roleIds.join(', ')}'),
                const SizedBox(height: 6),
                Text('Ortak sunucu: ${mutual.map((s) => s.name).join(', ')}'),
                if (owner || canMod) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: nickCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Sunucu içi takma ad (yalnızca bu sunucuda)',
                      hintText: 'Örn: Kaptan',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: rankCtrl,
                    decoration: const InputDecoration(
                      labelText:
                          'Sunucu içi özel rütbe adı (yalnızca bu sunucuda)',
                      hintText: 'Örn: Baş Moderatör, VIP, Komutan',
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: note,
                  decoration:
                      const InputDecoration(labelText: 'Bu kişi hakkında not'),
                ),
              ],
            ),
          ),
        ),
        actions: [
          if (canMod &&
              !targetOwner &&
              member.userId != data.currentUser.uid) ...[
            TextButton(
              onPressed: () {
                data.removeMember(member.serverId, member.userId);
                Navigator.pop(ctx);
              },
              child: const Text('Sunucudan At'),
            ),
            PopupMenuButton<Duration>(
              tooltip: 'Süreli Banla',
              onSelected: (dur) async {
                final label = dur.inDays >= 1
                    ? '${dur.inDays} gün süreli ban'
                    : (dur.inHours >= 1
                        ? '${dur.inHours} saat süreli ban'
                        : '${dur.inMinutes} dk süreli ban');
                await CommunityDesk.instance.timeout(
                  serverId: member.serverId,
                  uid: member.userId,
                  length: dur,
                  actor: data.currentUser.uid,
                  asOwner: owner,
                );
                await CommunityDesk.instance.ban(
                  serverId: member.serverId,
                  uid: member.userId,
                  reason: label,
                  actor: data.currentUser.uid,
                  asOwner: owner,
                );
                data.removeMember(member.serverId, member.userId);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                    value: Duration(minutes: 10),
                    child: Text('10 dakika süreli ban')),
                PopupMenuItem(
                    value: Duration(hours: 1),
                    child: Text('1 saat süreli ban')),
                PopupMenuItem(
                    value: Duration(hours: 24),
                    child: Text('24 saat süreli ban')),
                PopupMenuItem(
                    value: Duration(days: 7), child: Text('7 gün süreli ban')),
              ],
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Text(
                  'Süreli Banla',
                  style: TextStyle(
                    color: AppColors.warningColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            TextButton(
              onPressed: () async {
                await CommunityDesk.instance.ban(
                  serverId: member.serverId,
                  uid: member.userId,
                  reason: 'Kalıcı ban',
                  actor: data.currentUser.uid,
                  asOwner: owner,
                );
                data.removeMember(member.serverId, member.userId);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: Text(
                'Kalıcı Banla',
                style: TextStyle(color: AppColors.errorColor),
              ),
            ),
          ],
          TextButton(
            onPressed: () async {
              CommunityDesk.instance.setNote(member.userId, note.text);
              if (owner || canMod) {
                await data.updateMemberServerIdentity(
                  serverId: member.serverId,
                  userId: member.userId,
                  nickname: nickCtrl.text,
                  customRank: rankCtrl.text,
                );
              }
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Kaydet'),
          ),
        ],
      ),
    ),
  );
}

/// Sunucunun tüm metin kanallarındaki mesajlarda arar. Bir sonuca
/// dokunulursa `(channelId, query)` döner; çağıran o kanalı açıp aramayı
/// uygulayabilir.
Future<({String channelId, String query})?> showServerSearch(
    BuildContext context, String serverId) {
  return showDialog<({String channelId, String query})>(
    context: context,
    builder: (_) => _ServerSearchDialog(serverId: serverId),
  );
}

class _ServerSearchDialog extends StatefulWidget {
  final String serverId;
  const _ServerSearchDialog({required this.serverId});

  @override
  State<_ServerSearchDialog> createState() => _ServerSearchDialogState();
}

class _ServerSearchDialogState extends State<_ServerSearchDialog> {
  final _ctrl = TextEditingController();
  static const _maxHits = 80;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  List<({GhostChannel channel, GhostChannelMessage message})> _hits(
      List<String> tokens) {
    final out = <({GhostChannel channel, GhostChannelMessage message})>[];
    if (tokens.isEmpty) return out;
    final data = AppDataService.instance;
    for (final channel in data.getChannels(widget.serverId)) {
      if (channel.type == 'voice') continue;
      for (final message in data.getChannelMessages(channel.id)) {
        final sender = data.findUserByUid(message.senderUid);
        if (SearchText.matchesAll(tokens, [
          message.text,
          message.senderUsername,
          sender?.fullName,
          channel.name,
        ])) {
          out.add((channel: channel, message: message));
        }
      }
    }
    out.sort((a, b) => b.message.timestamp.compareTo(a.message.timestamp));
    return out.length > _maxHits ? out.sublist(0, _maxHits) : out;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = SearchText.tokens(_ctrl.text);
    final hits = _hits(tokens);
    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: const Text('Sunucuda ara'),
      content: SizedBox(
        width: 440,
        height: 380,
        child: Column(
          children: [
            TextField(
              controller: _ctrl,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Mesaj, kişi veya kanal adı',
                prefixIcon: const Icon(Icons.search_rounded, size: 18),
                suffixIcon: _ctrl.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        tooltip: 'Temizle',
                        onPressed: () => setState(_ctrl.clear),
                      ),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: tokens.isEmpty
                  ? Center(
                      child: Text(
                        'Bu sunucunun tüm kanallarındaki mesajlarda arar.',
                        textAlign: TextAlign.center,
                        style:
                            TextStyle(color: AppColors.textMuted, fontSize: 13),
                      ),
                    )
                  : hits.isEmpty
                      ? Center(
                          child: Text(
                            'Eşleşen mesaj bulunamadı.',
                            style: TextStyle(
                                color: AppColors.textMuted, fontSize: 13),
                          ),
                        )
                      : ListView.builder(
                          itemCount: hits.length,
                          itemBuilder: (_, i) {
                            final hit = hits[i];
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(Icons.tag_rounded,
                                  size: 18, color: AppColors.textMuted),
                              title: Text(
                                hit.message.text,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: AppColors.textPrimary, fontSize: 13),
                              ),
                              subtitle: Text(
                                '#${hit.channel.name} · ${hit.message.senderUsername}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: AppColors.textMuted, fontSize: 12),
                              ),
                              onTap: () => Navigator.pop(context, (
                                channelId: hit.channel.id,
                                query: _ctrl.text.trim(),
                              )),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Kapat'),
        ),
      ],
    );
  }
}

Future<String?> pickForwardChannel(BuildContext context, String serverId) {
  final channels = AppDataService.instance
      .getChannels(serverId)
      .where((c) => c.type == 'text')
      .toList();
  return showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('İlet'),
      children: [
        for (final channel in channels)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, channel.id),
            child: Text('#${channel.name}'),
          ),
      ],
    ),
  );
}

Future<void> showGroupChats(BuildContext context) async {
  await CommunityDesk.instance.ensureLoaded();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => const _Groups(),
  );
}

class _Groups extends StatefulWidget {
  const _Groups();

  @override
  State<_Groups> createState() => _GroupsState();
}

class _GroupsState extends State<_Groups> {
  String? _open;
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final desk = CommunityDesk.instance;
    final groups = desk.groups();
    final open = groups.where((g) => g['id'] == _open).toList();
    final messages = open.isEmpty || open.first['messages'] is! List
        ? const <Map>[]
        : (open.first['messages'] as List);
    return AnimatedBuilder(
      animation: desk,
      builder: (context, _) => AlertDialog(
        title: const Text('Grup sohbeti'),
        content: SizedBox(
          width: 420,
          height: 420,
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _create,
                  child: const Text('Yeni grup'),
                ),
              ),
              SizedBox(
                height: 72,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final group in desk.groups())
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text('${group['name']}'),
                          selected: group['id'] == _open,
                          onSelected: (_) async {
                            final id = '${group['id']}';
                            setState(() => _open = id);
                            await CommunityDesk.instance.loadGroupLines(id);
                          },
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  children: [
                    for (final raw in messages)
                      if (raw is Map) Text('${raw['sender']}: ${raw['text']}'),
                  ],
                ),
              ),
              if (_open != null)
                Row(
                  children: [
                    Expanded(child: TextField(controller: _text)),
                    IconButton(
                      onPressed: () {
                        desk.sendGroup(
                          _open!,
                          AppDataService.instance.currentUser.username,
                          _text.text,
                        );
                        _text.clear();
                      },
                      icon: const Icon(Icons.send_rounded),
                    ),
                  ],
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Kapat')),
        ],
      ),
    );
  }

  Future<void> _create() async {
    final name = TextEditingController();
    final picked = <String>{};
    final people = AppDataService.instance.allUsers.take(24).toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Grup'),
          content: SizedBox(
            width: 320,
            height: 280,
            child: Column(
              children: [
                TextField(
                    controller: name,
                    decoration: const InputDecoration(labelText: 'Ad')),
                Expanded(
                  child: ListView(
                    children: [
                      for (final person in people)
                        CheckboxListTile(
                          value: picked.contains(person.uid),
                          onChanged: (v) => setLocal(() {
                            if (v == true) {
                              picked.add(person.uid);
                            } else {
                              picked.remove(person.uid);
                            }
                          }),
                          title: Text(person.fullName.isNotEmpty
                              ? person.fullName
                              : person.username),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Vazgeç')),
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Aç')),
          ],
        ),
      ),
    );
    final title = name.text;
    name.dispose();
    if (ok != true || title.trim().length < 2 || picked.isEmpty) return;
    final id = await CommunityDesk.instance.createGroup(title, [
      AppDataService.instance.currentUser.uid,
      ...picked,
    ]);
    if (mounted) setState(() => _open = id);
  }
}
