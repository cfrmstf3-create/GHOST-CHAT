import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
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
  const CreateChannelDialog({super.key});

  @override
  State<CreateChannelDialog> createState() => _CreateChannelDialogState();
}

class _CreateChannelDialogState extends State<CreateChannelDialog> {
  final TextEditingController _nameCtrl = TextEditingController();
  String _channelType = 'text';

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(context, (name, _channelType));
  }

  @override
  Widget build(BuildContext context) {
    return _GhostDialogShell(
      header: const _DialogHeader(
        icon: Icons.add_rounded,
        title: 'Kanal Oluştur',
        subtitle: 'Metin kanalı veya ses & toplantı odası ekle.',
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
            selected: _channelType == 'text',
            onTap: () => setState(() => _channelType = 'text'),
          ),
          const SizedBox(height: 8),
          _TypeOption(
            icon: Icons.volume_up_rounded,
            title: 'Ses & Toplantı',
            subtitle: 'Sesli konuş, kamera ve ekran paylaş',
            selected: _channelType == 'voice',
            onTap: () => setState(() => _channelType = 'voice'),
          ),
          const SizedBox(height: 18),
          GhostTextField(
            controller: _nameCtrl,
            label: 'Kanal Adı',
            hint: _channelType == 'text' ? 'yeni-kanal' : 'Sohbet Odası',
            prefixIcon: _channelType == 'text'
                ? Icons.tag_rounded
                : Icons.volume_up_rounded,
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
  final bool selected;
  final VoidCallback onTap;

  const _TypeOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.accentSoft : AppColors.surfaceAlt,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side:
            BorderSide(color: selected ? AppColors.accent : Colors.transparent),
      ),
      child: InkWell(
        onTap: onTap,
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
                    Text(title,
                        style: TextStyle(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                            fontSize: 14)),
                    Text(subtitle,
                        style: TextStyle(
                            color: AppColors.textSecondary, fontSize: 12.5)),
                  ],
                ),
              ),
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 20,
                color: selected ? AppColors.accent : AppColors.textMuted,
              ),
            ],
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

class ServerSettingsDialog extends StatelessWidget {
  final GhostServer server;
  const ServerSettingsDialog({super.key, required this.server});

  @override
  Widget build(BuildContext context) {
    final channels = AppDataService.instance.getChannels(server.id);
    final members = AppDataService.instance.getMembers(server.id);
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
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 6),
            child: Text('Toplantı Kodu',
                style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600)),
          ),
          CodeBox(code: server.code),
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
