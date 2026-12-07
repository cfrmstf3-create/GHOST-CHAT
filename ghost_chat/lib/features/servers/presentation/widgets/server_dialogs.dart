import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/security/input_sanitizer.dart';
import '../../../../core/security/server_admin_policy.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/community_desk.dart';
import '../../../../core/services/firestore_service.dart';
import '../../../../core/services/media_service.dart';
import '../../../../core/widgets/owned_controllers.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../../../admin/presentation/pages/admin_panel_view.dart';
import 'server_common.dart';

/// Diyalog başlığı: ikon + başlık + kapatma.
class _DialogHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  const _DialogHeader({required this.icon, required this.title, this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: AppColors.accentSoft,
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: Icon(icon, color: AppColors.accent, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w700)),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(subtitle!,
                    style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                        height: 1.4)),
              ],
            ],
          ),
        ),
        GhostIconButton(
          icon: Icons.close_rounded,
          size: 32,
          tooltip: 'Kapat',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}

/// Ortak diyalog kabı.
class _GhostDialogShell extends StatelessWidget {
  final Widget header;
  final Widget body;
  final List<Widget> actions;
  const _GhostDialogShell({
    required this.header,
    required this.body,
    required this.actions,
  });

  static const double maxWidth = 440;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: maxWidth),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              const SizedBox(height: 20),
              body,
              const SizedBox(height: 22),
              OverflowBar(
                alignment: MainAxisAlignment.end,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: 8,
                overflowSpacing: 8,
                children: actions,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Kod satırı (kopyalama butonlu).
class CodeBox extends StatelessWidget {
  final String code;
  final String? label;
  const CodeBox({super.key, required this.code, this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.only(left: 14, right: 4),
      height: 48,
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Icon(Icons.vpn_key_rounded, size: 16, color: AppColors.textMuted),
          const SizedBox(width: 10),
          if (label != null) ...[
            Text(label!,
                style: TextStyle(color: AppColors.textMuted, fontSize: 12.5)),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: Text(
              code,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.4,
                fontSize: 15,
              ),
            ),
          ),
          GhostIconButton(
            icon: Icons.copy_rounded,
            size: 36,
            tooltip: 'Kodu Kopyala',
            onPressed: () => copyServerCode(context, code),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────── KANAL OLUŞTUR ───────────────────────────

/// Kanal oluşturma diyaloğu. Onaylanırsa `(ad, tür)` döner.
class CreateChannelDialog extends StatefulWidget {
  final Future<bool> Function()? adminCheck;

  const CreateChannelDialog({super.key, this.adminCheck});

  @override
  State<CreateChannelDialog> createState() => _CreateChannelDialogState();
}

class _CreateChannelDialogState extends State<CreateChannelDialog> {
  final TextEditingController _nameCtrl = TextEditingController();
  String _kind = 'text';
  String _world = 'fish';
  bool _isAdmin = false;
  bool _checkingAdmin = true;

  static const _worlds = <(String, String)>[
    ('fish', 'Balık iskelesi'),
    ('camp', 'Kamp ateşi'),
    ('library', 'Kütüphane'),
    ('grill', 'Mangal'),
    ('raki', 'Rakı masası'),
  ];

  @override
  void initState() {
    super.initState();
    _loadAdminStatus();
  }

  Future<void> _loadAdminStatus() async {
    var ok = false;
    try {
      ok = await (widget.adminCheck ?? AdminPanelView.isCurrentUserAdmin)();
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() {
      _isAdmin = ok;
      _checkingAdmin = false;
      if (!ok && _kind == 'world') {
        _kind = 'text';
      }
    });
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    if (_kind == 'world' && !_isAdmin) return;
    final voice = _kind == 'voice' || _kind == 'stage' || _kind == 'world';
    final type = voice ? 'voice' : 'text';
    final world = _kind == 'world' ? _world : '';
    final kind = _kind == 'world' || _kind == 'voice'
        ? 'voice'
        : (_kind == 'text' ? 'text' : _kind);
    Navigator.pop(context, (name, type, world, kind));
  }

  @override
  Widget build(BuildContext context) {
    return _GhostDialogShell(
      header: const _DialogHeader(
        icon: Icons.add_rounded,
        title: 'Kanal Oluştur',
        subtitle: 'Metin, düz ses ya da isteğe bağlı 3D oda.',
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('KANAL TÜRÜ',
              style: TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6)),
          const SizedBox(height: 8),
          _TypeOption(
            icon: Icons.tag_rounded,
            title: 'Metin',
            subtitle: 'Mesaj, bağlantı ve fikir paylaş',
            selected: _kind == 'text',
            onTap: () => setState(() => _kind = 'text'),
          ),
          const SizedBox(height: 8),
          _TypeOption(
            icon: Icons.volume_up_rounded,
            title: 'Ses & Toplantı',
            subtitle: 'Klasik sesli oda, kamera ve ekran paylaş',
            selected: _kind == 'voice',
            onTap: () => setState(() => _kind = 'voice'),
          ),
          const SizedBox(height: 8),
          _TypeOption(
            icon: Icons.campaign_rounded,
            title: 'Duyuru',
            subtitle: 'Takip eden sunuculara yayınlanır',
            selected: _kind == 'announcement',
            onTap: () => setState(() => _kind = 'announcement'),
          ),
          const SizedBox(height: 8),
          _TypeOption(
            icon: Icons.forum_rounded,
            title: 'Forum',
            subtitle: 'Her mesaj yeni bir konu açar',
            selected: _kind == 'forum',
            onTap: () => setState(() => _kind = 'forum'),
          ),
          const SizedBox(height: 8),
          _TypeOption(
            icon: Icons.mic_external_on_rounded,
            title: 'Sahne',
            subtitle: 'Söz verilmeden mikrofon kapalı',
            selected: _kind == 'stage',
            onTap: () => setState(() => _kind = 'stage'),
          ),
          const SizedBox(height: 8),
          _TypeOption(
            icon: Icons.view_in_ar_rounded,
            title: '3D oda',
            badge: 'Yakında (Admin Önizleme)',
            subtitle: _isAdmin
                ? 'Yürü, otur, yakınındakini daha yüksek duy'
                : (_checkingAdmin
                    ? 'Yönetici yetkisi kontrol ediliyor...'
                    : 'Yakında açılacak — şimdilik yalnızca admin önizlemesine açık'),
            selected: _isAdmin && _kind == 'world',
            enabled: _isAdmin,
            onTap: () => setState(() => _kind = 'world'),
          ),
          if (_isAdmin && _kind == 'world') ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final map in _worlds)
                  ChoiceChip(
                    label: Text(map.$2),
                    selected: _world == map.$1,
                    onSelected: (_) => setState(() => _world = map.$1),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 18),
          GhostTextField(
            controller: _nameCtrl,
            label: 'Kanal Adı',
            hint: _kind == 'text'
                ? 'yeni-kanal'
                : (_kind == 'world' ? 'İskele' : 'Sohbet Odası'),
            prefixIcon: _kind == 'text'
                ? Icons.tag_rounded
                : (_kind == 'world'
                    ? Icons.view_in_ar_rounded
                    : Icons.volume_up_rounded),
            autofocus: true,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        GhostButton.ghost(
            label: 'İptal',
            compact: true,
            onPressed: () => Navigator.pop(context)),
        GhostButton(
          label: 'Kanal Oluştur',
          compact: true,
          onPressed: _nameCtrl.text.trim().isEmpty ? null : _submit,
        ),
      ],
    );
  }
}

class _TypeOption extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? badge;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  const _TypeOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.badge,
    required this.selected,
    this.enabled = true,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final activeSelected = enabled && selected;
    return Opacity(
      opacity: enabled ? 1.0 : 0.62,
      child: Material(
        color: activeSelected ? AppColors.accentSoft : AppColors.surfaceAlt,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: BorderSide(
            color: activeSelected ? AppColors.accent : Colors.transparent,
          ),
        ),
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(icon, size: 22, color: AppColors.textSecondary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                          if (badge != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.primaryNeonPurple
                                    .withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: AppColors.primaryNeonPurple
                                      .withValues(alpha: 0.45),
                                ),
                              ),
                              child: Text(
                                badge!,
                                style: TextStyle(
                                  color: AppColors.primaryNeonPurple,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  !enabled
                      ? Icons.lock_outline_rounded
                      : (activeSelected
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded),
                  size: 20,
                  color:
                      activeSelected ? AppColors.accent : AppColors.textMuted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────── HIZLI TOPLANTI ───────────────────────────

/// Hızlı toplantı diyaloğu. Onaylanırsa oda adını döner.
class QuickMeetingDialog extends StatefulWidget {
  final String generatedCode;
  const QuickMeetingDialog({super.key, required this.generatedCode});

  @override
  State<QuickMeetingDialog> createState() => _QuickMeetingDialogState();
}

class _QuickMeetingDialogState extends State<QuickMeetingDialog> {
  late final TextEditingController _nameCtrl = TextEditingController(
      text: 'Anlık Toplantı #${widget.generatedCode.substring(0, 3)}');

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    return _GhostDialogShell(
      header: const _DialogHeader(
        icon: Icons.bolt_rounded,
        title: 'Hızlı Toplantı Başlat',
        subtitle: 'Anında bir ses odası aç ve kodu arkadaşlarınla paylaş.',
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GhostTextField(
            controller: _nameCtrl,
            label: 'Oda Adı',
            prefixIcon: Icons.meeting_room_outlined,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 6),
            child: Text('Katılım Kodu',
                style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600)),
          ),
          CodeBox(code: widget.generatedCode),
        ],
      ),
      actions: [
        GhostButton.ghost(
            label: 'İptal',
            compact: true,
            onPressed: () => Navigator.pop(context)),
        GhostButton(
          label: 'Başlat ve Katıl',
          icon: Icons.arrow_forward_rounded,
          compact: true,
          onPressed: _nameCtrl.text.trim().isEmpty ? null : _submit,
        ),
      ],
    );
  }
}

// ─────────────────────────── SUNUCU AYARLARI ───────────────────────────

class ServerSettingsDialog extends StatefulWidget {
  final GhostServer server;
  const ServerSettingsDialog({super.key, required this.server});

  @override
  State<ServerSettingsDialog> createState() => _ServerSettingsDialogState();
}

class _ServerSettingsDialogState extends State<ServerSettingsDialog> {
  bool _uploading = false;

  GhostServer get _server {
    for (final s in AppDataService.instance.getServers()) {
      if (s.id == widget.server.id) return s;
    }
    return widget.server;
  }

  bool get _isOwner =>
      _server.ownerId == AppDataService.instance.currentUser.uid;

  Future<void> _pickServerImage({required bool banner}) async {
    if (!_isOwner) {
      showGhostToast(context, 'Yalnızca sunucu sahibi görsel ekleyebilir.',
          type: GhostToastType.warning);
      return;
    }
    try {
      final file = await MediaService.pickImage();
      if (file == null) return;
      final problem = await FileSecurity.validateImageUpload(file);
      if (problem != null) {
        if (!mounted) return;
        showGhostToast(context, problem, type: GhostToastType.error);
        return;
      }
      final fileSize = await file.length();
      final limit = banner ? 5 * 1024 * 1024 : 2 * 1024 * 1024;
      if (fileSize > limit) {
        if (!mounted) return;
        showGhostToast(
          context,
          banner
              ? 'Banner en fazla 5 MB olabilir.'
              : 'Logo en fazla 2 MB olabilir.',
          type: GhostToastType.error,
        );
        return;
      }

      setState(() => _uploading = true);
      final url = banner
          ? await FirestoreService.uploadServerBanner(_server.id, file)
          : await FirestoreService.uploadServerLogo(_server.id, file);
      final stored = (url != null && url.isNotEmpty) ? url : file.path;
      if (banner) {
        AppDataService.instance.updateServerBanner(_server.id, stored);
      } else {
        AppDataService.instance.updateServerLogo(_server.id, stored);
      }
      if (!mounted) return;
      showGhostToast(
        context,
        url != null
            ? (banner ? 'Banner yüklendi.' : 'Logo yüklendi.')
            : 'Buluta gidemedi, görsel bu cihazda kaydedildi.',
        type: GhostToastType.success,
      );
    } catch (e) {
      debugPrint('Server image error: $e');
      if (!mounted) return;
      showGhostToast(context, 'Görsel eklenemedi.', type: GhostToastType.error);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _createRole() async {
    final nameCtrl = TextEditingController();
    var channels = false;
    var members = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => OwnedControllers(
        controllers: [nameCtrl],
        child: StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: const Text('Yeni rol'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  maxLength: ServerAdminPolicy.maxNameLength,
                  decoration: const InputDecoration(labelText: 'Rol adı'),
                ),
                CheckboxListTile(
                  value: channels,
                  onChanged: (v) => setLocal(() => channels = v ?? false),
                  title: const Text('Kanalları yönet'),
                  contentPadding: EdgeInsets.zero,
                ),
                CheckboxListTile(
                  value: members,
                  onChanged: (v) => setLocal(() => members = v ?? false),
                  title: const Text('Üyeleri yönet'),
                  contentPadding: EdgeInsets.zero,
                ),
              ],
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Vazgeç')),
              TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Oluştur')),
            ],
          ),
        ),
      ),
    );
    final name = nameCtrl.text;
    if (ok != true || !mounted) return;
    final err = AppDataService.instance.createRole(
      _server.id,
      name: name,
      canManageChannels: channels,
      canManageMembers: members,
      canManageRoles: false,
    );
    if (!mounted) return;
    showGhostToast(
      context,
      err ?? 'Rol oluşturuldu.',
      type: err == null ? GhostToastType.success : GhostToastType.error,
    );
  }

  Future<void> _createBot() async {
    final nameCtrl = TextEditingController();
    var canRead = true;
    var canSend = false;
    var canChannels = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => OwnedControllers(
        controllers: [nameCtrl],
        child: StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: const Text('Bot oluştur'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  maxLength: ServerAdminPolicy.maxNameLength,
                  decoration: const InputDecoration(labelText: 'Bot adı'),
                ),
                CheckboxListTile(
                  value: canRead,
                  onChanged: (v) => setLocal(() => canRead = v ?? false),
                  title: const Text('Mesajları okuyabilir'),
                  contentPadding: EdgeInsets.zero,
                ),
                CheckboxListTile(
                  value: canSend,
                  onChanged: (v) => setLocal(() => canSend = v ?? false),
                  title: const Text('Mesaj gönderebilir'),
                  contentPadding: EdgeInsets.zero,
                ),
                CheckboxListTile(
                  value: canChannels,
                  onChanged: (v) => setLocal(() => canChannels = v ?? false),
                  title: const Text('Kanalları yönetebilir'),
                  contentPadding: EdgeInsets.zero,
                ),
              ],
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Vazgeç')),
              TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Oluştur')),
            ],
          ),
        ),
      ),
    );
    final name = nameCtrl.text;
    if (ok != true || !mounted) return;
    final created = AppDataService.instance.createServerBot(
      _server.id,
      name: name,
      canRead: canRead,
      canSend: canSend,
      canManageChannels: canChannels,
    );
    if (!mounted) return;
    if (created == null) {
      showGhostToast(
          context, 'Bot oluşturulamadı. Adı kontrol et veya sınıra bak.',
          type: GhostToastType.error);
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${created.bot.name} anahtarı'),
        content: SelectableText(created.token),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: created.token));
              Navigator.pop(ctx);
            },
            child: const Text('Kopyala ve kapat'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) => _buildDialog(context),
    );
  }

  Widget _buildDialog(BuildContext context) {
    final data = AppDataService.instance;
    final server = _server;
    final channels = data.getChannels(server.id);
    final members = data.getMembers(server.id);
    final roles = data.getRoles(server.id);
    final bots = data.getBots(server.id);
    return _GhostDialogShell(
      header: Row(
        children: [
          ServerIcon(server: server, size: 44, radius: 12),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Sunucu Ayarları',
                    style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w700)),
                Text(server.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: AppColors.textSecondary, fontSize: 13)),
              ],
            ),
          ),
          GhostIconButton(
            icon: Icons.close_rounded,
            size: 32,
            tooltip: 'Kapat',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _InfoRow(label: 'Sunucu Adı', value: server.name),
          _InfoRow(label: 'Kategori', value: server.category),
          _InfoRow(label: 'Kanallar', value: '${channels.length}'),
          _InfoRow(label: 'Üyeler', value: '${members.length}'),
          const SizedBox(height: 18),

          // Banner Upload Section
          Text('BANNER GÖRSEL',
              style: TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6)),
          const SizedBox(height: 8),
          Container(
            height: 100,
            decoration: BoxDecoration(
              color: AppColors.surfaceAlt,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: AppColors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: server.bannerUrl != null
                ? Stack(
                    fit: StackFit.expand,
                    children: [
                      ServerBanner(
                          url: server.bannerUrl, height: 100, fade: false),
                      Positioned(
                        right: 8,
                        top: 8,
                        child: GhostButton.secondary(
                          label: 'Değiştir',
                          icon: Icons.edit_rounded,
                          compact: true,
                          onPressed: _uploading
                              ? null
                              : () => _pickServerImage(banner: true),
                        ),
                      ),
                    ],
                  )
                : Center(
                    child: GhostButton.secondary(
                      label: 'Dosyadan banner',
                      icon: Icons.add_photo_alternate_rounded,
                      compact: true,
                      onPressed: _uploading
                          ? null
                          : () => _pickServerImage(banner: true),
                    ),
                  ),
          ),
          const SizedBox(height: 6),
          Text('Yatay görsel önerilir (örn: 1200x300), max 5MB',
              style: TextStyle(color: AppColors.textMuted, fontSize: 11.5)),
          const SizedBox(height: 16),

          // Logo Upload Section
          Text('SUNUCU LOGOSU',
              style: TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6)),
          const SizedBox(height: 8),
          Row(
            children: [
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  color: AppColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: AppColors.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: server.logoUrl != null
                    ? Image(
                        image: ghostImageProvider(server.logoUrl)!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Icon(
                          Icons.image_outlined,
                          color: AppColors.textMuted,
                          size: 28,
                        ),
                      )
                    : Icon(
                        Icons.image_outlined,
                        color: AppColors.textMuted,
                        size: 28,
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GhostButton.secondary(
                      label: server.logoUrl != null
                          ? 'Logoyu değiştir'
                          : 'Dosyadan logo',
                      icon: Icons.upload_rounded,
                      compact: true,
                      onPressed: _uploading
                          ? null
                          : () => _pickServerImage(banner: false),
                    ),
                    const SizedBox(height: 6),
                    Text('Kare görsel önerilir (örn: 128x128), max 2MB',
                        style: TextStyle(
                            color: AppColors.textMuted, fontSize: 11.5)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 6),
            child: Text('Toplantı Kodu',
                style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600)),
          ),
          CodeBox(code: server.code),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text('ROLLER',
                    style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6)),
              ),
              if (_isOwner)
                GhostButton.secondary(
                  label: 'Rol',
                  icon: Icons.add_rounded,
                  compact: true,
                  onPressed: _createRole,
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (roles.isEmpty)
            Text('Henüz rol yok.',
                style: TextStyle(color: AppColors.textMuted, fontSize: 13))
          else
            for (final role in roles)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '${role.name} · ${[
                    if (role.canManageChannels) 'kanallar',
                    if (role.canManageMembers) 'üyeler',
                  ].join(', ')}',
                  style:
                      TextStyle(color: AppColors.textPrimary, fontSize: 13.5),
                ),
              ),
          if (_isOwner && members.length > 1) ...[
            const SizedBox(height: 8),
            Text('Yetki ver',
                style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600)),
            for (final member in members)
              if (member.userId != data.currentUser.uid && roles.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          data.findUserByUid(member.userId)?.fullName ??
                              member.nickname,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: AppColors.textPrimary, fontSize: 13.5),
                        ),
                      ),
                      DropdownButton<String>(
                        value: member.roleIds
                            .where((id) => roles.any((r) => r.id == id))
                            .cast<String?>()
                            .lastWhere((_) => true, orElse: () => null),
                        hint: const Text('Rol'),
                        items: [
                          for (final role in roles)
                            DropdownMenuItem(
                              value: role.id,
                              child: Text(role.name),
                            ),
                        ],
                        onChanged: (roleId) {
                          if (roleId == null) return;
                          final err = data.setMemberRole(
                            server.id,
                            member.userId,
                            roleId,
                            grant: true,
                          );
                          if (err != null && context.mounted) {
                            showGhostToast(context, err,
                                type: GhostToastType.error);
                          } else {
                            final fresh = data.getRoles(server.id);
                            final mods = data
                                .getMembers(server.id)
                                .where((person) => fresh.any((r) =>
                                    person.roleIds.contains(r.id) &&
                                    r.canManageMembers))
                                .map((person) => person.userId)
                                .toList();
                            CommunityDesk.instance
                                .syncModerators(server.id, mods);
                          }
                        },
                      ),
                    ],
                  ),
                ),
          ],
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text('BOTLAR',
                    style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6)),
              ),
              if (_isOwner)
                GhostButton.secondary(
                  label: 'Bot',
                  icon: Icons.smart_toy_outlined,
                  compact: true,
                  onPressed: _createBot,
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Anahtar bir kez gösterilir ve yalnızca özeti saklanır.',
            style: TextStyle(color: AppColors.textMuted, fontSize: 11.5),
          ),
          const SizedBox(height: 8),
          if (bots.isEmpty)
            Text('Henüz bot yok.',
                style: TextStyle(color: AppColors.textMuted, fontSize: 13))
          else
            for (final bot in bots)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading:
                    Icon(Icons.smart_toy_outlined, color: AppColors.accent),
                title: Text(bot.name,
                    style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w600)),
                subtitle: Text(
                  [
                    if (bot.canRead) 'okur',
                    if (bot.canSend) 'yazar',
                    if (bot.canManageChannels) 'kanallar',
                  ].join(' · '),
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
                trailing: _isOwner
                    ? IconButton(
                        tooltip: 'Sil',
                        icon: Icon(Icons.delete_outline_rounded,
                            color: AppColors.textMuted),
                        onPressed: () =>
                            data.deleteServerBot(server.id, bot.id),
                      )
                    : null,
              ),

          if (_uploading) ...[
            const SizedBox(height: 12),
            Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.accent,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('Yükleniyor...',
                      style:
                          TextStyle(color: AppColors.textMuted, fontSize: 12)),
                ],
              ),
            ),
          ],
        ],
      ),
      actions: [
        GhostButton.secondary(
            label: 'Kapat',
            compact: true,
            onPressed: () => Navigator.pop(context)),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: AppColors.border))),
      child: Row(
        children: [
          Text(label,
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13.5)),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────── SUNUCU ÖNİZLEME ───────────────────────────

/// Keşfet ekranından açılan sunucu önizleme alt sayfası.
class ServerPreviewSheet extends StatelessWidget {
  final GhostServer server;
  final bool isMember;
  final List<GhostChannel> channels;
  final VoidCallback onEnter;

  const ServerPreviewSheet({
    super.key,
    required this.server,
    required this.isMember,
    required this.channels,
    required this.onEnter,
  });

  @override
  Widget build(BuildContext context) {
    final hasBanner = ghostImageProvider(server.bannerUrl) != null;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hasBanner) ...[
                  ServerBanner(
                    url: server.bannerUrl,
                    height: 120,
                    fade: false,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                  ),
                  const SizedBox(height: 16),
                ],
                Row(
                  children: [
                    ServerIcon(server: server, size: 56, radius: 16),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  server.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color: AppColors.textPrimary,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 18),
                                ),
                              ),
                              if (server.isVerified) ...[
                                const SizedBox(width: 6),
                                Icon(Icons.verified_rounded,
                                    color: AppColors.accent, size: 18),
                              ],
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              GhostChip(label: server.category),
                              GhostChip(
                                label: '${server.onlineCount} çevrimiçi',
                                icon: Icons.circle,
                                color: AppColors.successColor,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  server.description.isNotEmpty
                      ? server.description
                      : 'Bu topluluk için henüz detaylı bir açıklama eklenmedi.',
                  style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 14,
                      height: 1.5),
                ),
                const SizedBox(height: 16),
                CodeBox(code: server.code, label: 'Katılım kodu'),
                const SizedBox(height: 18),
                GhostSectionHeader(
                  title: 'Kanallar (${channels.length})',
                  padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
                ),
                if (channels.isEmpty)
                  Text('Bu sunucuda henüz kanal yok.',
                      style:
                          TextStyle(color: AppColors.textMuted, fontSize: 13))
                else
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: channels
                        .map(
                          (c) => Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceAlt,
                              borderRadius: BorderRadius.circular(AppRadius.sm),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                    c.type == 'voice'
                                        ? Icons.volume_up_rounded
                                        : Icons.tag_rounded,
                                    size: 14,
                                    color: AppColors.textMuted),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(c.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          color: AppColors.textSecondary,
                                          fontSize: 12.5)),
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                  ),
                const SizedBox(height: 22),
                StatefulBuilder(
                  builder: (context, setLocal) {
                    final following =
                        AppDataService.instance.isFollowingServer(server.id);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: GhostButton.secondary(
                        label: following ? 'Takibi bırak' : 'Takip et',
                        icon: following
                            ? Icons.bookmark_rounded
                            : Icons.bookmark_border_rounded,
                        expand: true,
                        onPressed: () {
                          AppDataService.instance.toggleFollowServer(server.id);
                          setLocal(() {});
                        },
                      ),
                    );
                  },
                ),
                GhostButton(
                  label: isMember ? 'Sunucuya Gir' : 'Topluluğa Katıl',
                  icon:
                      isMember ? Icons.login_rounded : Icons.group_add_rounded,
                  expand: true,
                  onPressed: onEnter,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
