import 'package:flutter/material.dart';

import '../../../../core/chat/decision_card.dart';
import '../../../../core/chat/search_text.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/security/explicit_content_guard.dart';
import '../../../../core/services/ai_moderation_service.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/group_dm_service.dart';
import 'decision_card_view.dart';
import '../../../../core/services/voice_mesh_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';

/// Sunucu kurmadan 2–10 kişilik özel Grup DM oluşturma, sohbet ve grup araması diyaloğu.
Future<void> showGroupDmDialog(BuildContext context) async {
  await GroupDmService.instance.load();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (_) => const _GroupDmDialog(),
  );
}

class _GroupDmDialog extends StatefulWidget {
  const _GroupDmDialog();

  @override
  State<_GroupDmDialog> createState() => _GroupDmDialogState();
}

class _GroupDmDialogState extends State<_GroupDmDialog> {
  final _nameCtrl = TextEditingController();
  final _msgCtrl = TextEditingController();
  final _memberSearchCtrl = TextEditingController();
  final Set<String> _pickedUids = {};
  String? _selectedGroupId;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _msgCtrl.dispose();
    _memberSearchCtrl.dispose();
    super.dispose();
  }

  /// Seçilenler her zaman görünür; geri kalanlar arama kutusuna göre süzülür.
  List<GhostUserModel> _visibleMembers(List<GhostUserModel> users) {
    final tokens = SearchText.tokens(_memberSearchCtrl.text);
    final picked = users.where((u) => _pickedUids.contains(u.uid));
    final rest = users.where((u) =>
        !_pickedUids.contains(u.uid) &&
        (tokens.isEmpty ||
            SearchText.matchesAll(tokens, [u.username, u.fullName])));
    return [...picked, ...rest.take(tokens.isEmpty ? 12 : 30)];
  }

  @override
  Widget build(BuildContext context) {
    final data = AppDataService.instance;
    final me = data.currentUser;
    final allUsers = data.allUsers
        .where((u) => u.uid != me.uid)
        .where((u) =>
            data.groupInvitePolicy == GroupInvitePolicy.everyone ||
            data.isFollowing(u.uid) ||
            data.isMutualFollow(u.uid))
        .toList();

    return ListenableBuilder(
      listenable: GroupDmService.instance,
      builder: (context, _) {
        final groups = GroupDmService.instance.groups;
        final active =
            groups.where((g) => g.id == _selectedGroupId).firstOrNull;

        return AlertDialog(
          backgroundColor: AppColors.surface,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Row(
            children: [
              const Icon(Icons.groups_rounded, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  active == null ? 'Grup DM\'leri (2–10 Kişi)' : active.name,
                  style: TextStyle(color: AppColors.textPrimary, fontSize: 16),
                ),
              ),
              if (active != null) ...[
                IconButton(
                  tooltip: 'Grup Sesli Araması Başlat',
                  icon: const Icon(Icons.call_rounded,
                      color: Color(0xFF4ADE80), size: 20),
                  onPressed: () async {
                    await VoiceMeshService.instance.joinRoom(
                      channelId: active.voiceChannelId,
                      uid: me.uid,
                      name: me.fullName.isNotEmpty ? me.fullName : me.username,
                      avatar: me.profileImageUrl,
                    );
                    if (context.mounted) {
                      showGhostToast(
                          context, 'Grup araması başlatıldı: ${active.name}');
                    }
                  },
                ),
                IconButton(
                  tooltip: 'Listeye Dön',
                  icon: const Icon(Icons.arrow_back_rounded, size: 20),
                  onPressed: () => setState(() => _selectedGroupId = null),
                ),
              ],
            ],
          ),
          content: SizedBox(
            width: 400,
            height: 360,
            child: active != null
                ? _buildGroupChat(active, me)
                : _buildGroupListAndCreate(groups, allUsers, me),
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

  Widget _buildGroupListAndCreate(
    List<GroupDm> groups,
    List<GhostUserModel> users,
    GhostUserModel me,
  ) {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(
              labelText: 'Yeni Grup Adı',
              hintText: 'Örn. Akşam Ekibi',
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _memberSearchCtrl,
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              hintText: 'Üye ara (ad veya kullanıcı adı)',
              prefixIcon: Icon(Icons.person_search_rounded, size: 18),
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          if (users.isEmpty)
            Text(
              'Davet edilebilecek kişi yok. Önce birkaç kişiyi takip edin.',
              style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
            )
          else if (_visibleMembers(users).isEmpty)
            Text(
              'Aramayla eşleşen kişi yok.',
              style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
            ),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final u in _visibleMembers(users))
                FilterChip(
                  selected: _pickedUids.contains(u.uid),
                  label: Text(u.username),
                  onSelected: (sel) => setState(() {
                    if (sel &&
                        _pickedUids.length < GroupDmService.maxMembers - 1) {
                      _pickedUids.add(u.uid);
                    } else {
                      _pickedUids.remove(u.uid);
                    }
                  }),
                ),
            ],
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Grup DM Oluştur'),
            onPressed: () async {
              final data = AppDataService.instance;
              if (data.groupInvitePolicy == GroupInvitePolicy.nobody &&
                  _pickedUids.isNotEmpty) {
                showGhostToast(
                  context,
                  'Grup davet politikanız "Hiç kimse" olarak ayarlı. Ayarlar > Gizlilik\'ten değiştirebilirsiniz.',
                  type: GhostToastType.warning,
                );
                return;
              }
              final verdict =
                  AiModerationService.instance.analyzeContent(_nameCtrl.text);
              if (verdict.shouldBlock) {
                showGhostToast(
                  context,
                  '🛡️ Grup adı güvenlik filtresi tarafından engellendi.',
                  type: GhostToastType.error,
                );
                return;
              }
              final g = await GroupDmService.instance.createGroup(
                name: _nameCtrl.text,
                memberUids: [me.uid, ..._pickedUids],
              );
              if (!mounted) return;
              _nameCtrl.clear();
              _memberSearchCtrl.clear();
              _pickedUids.clear();
              setState(() => _selectedGroupId = g.id);
            },
          ),
          const Divider(height: 24),
          if (groups.isEmpty)
            Text('Henüz grup DM yok.',
                style: TextStyle(color: AppColors.textMuted, fontSize: 13))
          else
            for (final g in groups)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const CircleAvatar(
                    radius: 16, child: Icon(Icons.group, size: 16)),
                title: Text(g.name,
                    style: TextStyle(color: AppColors.textPrimary)),
                subtitle: Text(
                    '${g.memberUids.length} üye · ${g.messages.length} mesaj',
                    style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  onPressed: () => GroupDmService.instance.deleteGroup(g.id),
                ),
                onTap: () => setState(() => _selectedGroupId = g.id),
              ),
        ],
      ),
    );
  }

  Widget _buildGroupChat(GroupDm group, GhostUserModel me) {
    return Column(
      children: [
        Expanded(
          child: group.messages.isEmpty
              ? Center(
                  child: Text(
                      'İlk mesajı gönder veya üstten grup araması başlat!',
                      style: TextStyle(
                          color: AppColors.textMuted, fontSize: 12.5)),
                )
              : ListView.builder(
                  itemCount: group.messages.length,
                  itemBuilder: (_, i) {
                    final m = group.messages[i];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceAlt,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(m.senderName,
                                style: TextStyle(
                                    color: AppColors.accent,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700)),
                            const SizedBox(height: 2),
                            if (DecisionCard.tryParse(m.text) != null)
                              DecisionCardView(
                                card: DecisionCard.tryParse(m.text)!,
                                votes: m.votes,
                                myUid: me.uid,
                                pinned: m.pinned,
                                onVote: (index) => GroupDmService.instance.vote(
                                  groupId: group.id,
                                  messageId: m.id,
                                  uid: me.uid,
                                  option: index,
                                ),
                              )
                            else
                              Text(m.text,
                                  style: TextStyle(
                                      color: AppColors.textPrimary,
                                      fontSize: 13.5)),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            IconButton(
              tooltip: 'Karar kartı',
              onPressed: () async {
                final encoded = await showDecisionCardSheet(context);
                if (encoded == null) return;
                final ok = await GroupDmService.instance.sendMessage(
                  groupId: group.id,
                  senderUid: me.uid,
                  senderName: me.username.isEmpty ? 'Ben' : me.username,
                  text: encoded,
                );
                if (!ok && mounted) {
                  showGhostToast(
                    context,
                    'Kart gönderilemedi.',
                    type: GhostToastType.error,
                  );
                }
              },
              icon: Icon(Icons.how_to_vote_rounded, color: AppColors.accent),
            ),
            Expanded(
              child: TextField(
                controller: _msgCtrl,
                decoration: const InputDecoration(
                  hintText: 'Gruba mesaj yaz...',
                  isDense: true,
                ),
                onSubmitted: (_) => _send(group, me),
              ),
            ),
            IconButton.filled(
              icon: const Icon(Icons.send_rounded, size: 18),
              onPressed: () => _send(group, me),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _send(GroupDm group, GhostUserModel me) async {
    if (ExplicitContentGuard.textIsExplicit(_msgCtrl.text)) {
      showGhostToast(
        context,
        const ExplicitContentException().message,
        type: GhostToastType.error,
      );
      return;
    }
    final ok = await GroupDmService.instance.sendMessage(
      groupId: group.id,
      senderUid: me.uid,
      senderName: me.username.isEmpty ? 'Ben' : me.username,
      text: _msgCtrl.text,
    );
    if (ok) _msgCtrl.clear();
  }
}
