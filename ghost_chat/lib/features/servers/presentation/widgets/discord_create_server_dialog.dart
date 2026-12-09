import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../../../admin/presentation/pages/admin_panel_view.dart';
import 'server_common.dart';

class DiscordCreateServerDialog extends StatefulWidget {
  final Function(String serverId)? onServerCreated;

  const DiscordCreateServerDialog({super.key, this.onServerCreated});

  @override
  State<DiscordCreateServerDialog> createState() =>
      _DiscordCreateServerDialogState();
}

class _DiscordCreateServerDialogState extends State<DiscordCreateServerDialog> {
  int _step = 0; // 0: Şablon Seç, 1: Amaç Seç, 2: Kişiselleştir
  String _selectedTemplateKey = 'custom';
  String _selectedCategory = 'Topluluk';

  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _descCtrl = TextEditingController();
  final TextEditingController _firstMemberCtrl = TextEditingController();
  final TextEditingController _customBannerUrlCtrl = TextEditingController();

  String _selectedEmoji = '👾';
  String? _selectedImageUrl;
  String _selectedBannerUrl =
      'https://images.unsplash.com/photo-1508739773434-c26b3d09e071?w=800&q=80';

  static const List<Map<String, String>> _bannerPresets = [
    {
      'title': 'Cyber City',
      'emoji': '🌆',
      'url':
          'https://images.unsplash.com/photo-1508739773434-c26b3d09e071?w=800&q=80',
    },
    {
      'title': 'Deep Space',
      'emoji': '🌌',
      'url':
          'https://images.unsplash.com/photo-1506703719100-a0f3a48c0f86?w=800&q=80',
    },
    {
      'title': 'Gaming Neon',
      'emoji': '🎮',
      'url':
          'https://images.unsplash.com/photo-1550745165-9bc0b252726f?w=800&q=80',
    },
    {
      'title': 'Dark Nature',
      'emoji': '🏔️',
      'url':
          'https://images.unsplash.com/photo-1519681393784-d120267933ba?w=800&q=80',
    },
    {
      'title': 'Synthwave',
      'emoji': '⚡',
      'url':
          'https://images.unsplash.com/photo-1518770660439-4636190af475?w=800&q=80',
    },
    {
      'title': 'Neon Void',
      'emoji': '🔮',
      'url':
          'https://images.unsplash.com/photo-1557683316-973673baf926?w=800&q=80',
    },
  ];

  static const List<String> _emojis = [
    '👾',
    '🎮',
    '💻',
    '🎵',
    '⚡',
    '🚀',
    '🧠',
    '🔥',
    '🛡️',
    '💎',
    '🎯',
    '🌍',
    '🎧',
    '🍕',
    '🦊',
    '🐱',
    '🤖',
    '👑',
  ];

  @override
  void initState() {
    super.initState();
    final user = AppDataService.instance.currentUser;
    final displayName = user.fullName.isNotEmpty
        ? user.fullName
        : (user.username.isNotEmpty ? user.username : 'GHOST');
    _nameCtrl.text = '$displayName\'ın Sunucusu';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _firstMemberCtrl.dispose();
    _customBannerUrlCtrl.dispose();
    super.dispose();
  }

  void _applyTemplate(String key) {
    setState(() {
      _selectedTemplateKey = key;
      switch (key) {
        case 'gaming':
          _selectedCategory = 'Oyun';
          _selectedEmoji = '🎮';
          _selectedBannerUrl = _bannerPresets[2]['url']!;
          break;
        case 'study':
          _selectedCategory = 'Destek';
          _selectedEmoji = '📚';
          _selectedBannerUrl = _bannerPresets[3]['url']!;
          break;
        case 'friends':
          _selectedCategory = 'Sohbet';
          _selectedEmoji = '👥';
          _selectedBannerUrl = _bannerPresets[4]['url']!;
          break;
        case 'tech':
          _selectedCategory = 'Yazılım';
          _selectedEmoji = '💻';
          _selectedBannerUrl = _bannerPresets[0]['url']!;
          break;
        case 'music':
          _selectedCategory = 'Yayıncı';
          _selectedEmoji = '🎵';
          _selectedBannerUrl = _bannerPresets[1]['url']!;
          break;
        default:
          _selectedCategory = 'Topluluk';
          _selectedEmoji = '👾';
          _selectedBannerUrl = _bannerPresets[0]['url']!;
          break;
      }
      _step = 1;
    });
  }

  List<Map<String, String>> _getChannelsForTemplate(String key) {
    switch (key) {
      case 'gaming':
        return [
          {'name': 'oyun-sohbet', 'type': 'text'},
          {'name': 'klipler-ve-medya', 'type': 'text'},
          {'name': 'duyurular', 'type': 'text'},
          {'name': 'Lobi Ses', 'type': 'voice'},
          {'name': 'Takım Odası 1', 'type': 'voice'},
          {'name': 'Takım Odası 2', 'type': 'voice'},
        ];
      case 'study':
        return [
          {'name': 'duyurular', 'type': 'text'},
          {'name': 'ders-notları', 'type': 'text'},
          {'name': 'soru-cevap', 'type': 'text'},
          {'name': 'Kütüphane (Sessiz)', 'type': 'voice'},
          {'name': 'Çalışma Odası', 'type': 'voice'},
        ];
      case 'friends':
        return [
          {'name': 'muhabbet', 'type': 'text'},
          {'name': 'müzik-ve-botlar', 'type': 'text'},
          {'name': 'fotoğraflar', 'type': 'text'},
          {'name': 'Sohbet Odası', 'type': 'voice'},
          {'name': 'Oyun Odası', 'type': 'voice'},
        ];
      case 'tech':
        return [
          {'name': 'genel-teknoloji', 'type': 'text'},
          {'name': 'kod-paylaşımı', 'type': 'text'},
          {'name': 'projeler-ve-fikirler', 'type': 'text'},
          {'name': 'Pair Programming', 'type': 'voice'},
          {'name': 'Teknik Toplantı', 'type': 'voice'},
        ];
      case 'music':
        return [
          {'name': 'duyurular', 'type': 'text'},
          {'name': 'şarkı-önerileri', 'type': 'text'},
          {'name': 'eserler-ve-beatler', 'type': 'text'},
          {'name': 'Jam Session', 'type': 'voice'},
          {'name': 'Dinleme Odası', 'type': 'voice'},
        ];
      default:
        return [
          {'name': 'genel', 'type': 'text'},
          {'name': 'duyurular', 'type': 'text'},
          {'name': 'ses-odası', 'type': 'voice'},
        ];
    }
  }

  Future<void> _submitCreate() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;

    final firstMember = _firstMemberCtrl.text.trim().replaceFirst('@', '');
    if (firstMember.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Sunucu kurmak için en az 1 kişi (@kullaniciadi) eklemelisin (min. 2 kişi).',
          ),
        ),
      );
      return;
    }

    final currentUid = AppDataService.instance.currentUser.uid;
    final ownedCount = AppDataService.instance
        .getServers()
        .where((s) => s.ownerId == currentUid)
        .length;
    final isAdmin = await AdminPanelView.isCurrentUserAdmin();
    final maxAllowed = isAdmin ? 50 : 3;
    if (!mounted) return;
    if (ownedCount >= maxAllowed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isAdmin
                ? 'Yönetici sunucu limitine ($maxAllowed) ulaştın.'
                : 'Normal kullanıcılar en fazla 3 sunucu kurabilir.',
          ),
        ),
      );
      return;
    }

    final matches = await AppDataService.instance.searchUsers(firstMember);
    if (!mounted) return;
    final lowerTarget = firstMember.toLowerCase();
    final invited = matches.where((u) => u.uid != currentUid).toList();
    final exactMatch = invited.where(
      (u) => u.username.toLowerCase() == lowerTarget,
    );
    final selectedMember = exactMatch.isNotEmpty
        ? exactMatch.first
        : (invited.isNotEmpty ? invited.first : null);
    if (selectedMember == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '@$firstMember kullanıcısı bulunamadı. Geçerli bir GHOST CHAT kullanıcı adı gir.',
          ),
        ),
      );
      return;
    }

    final channels = _getChannelsForTemplate(_selectedTemplateKey);

    AppDataService.instance.createServer(
      name,
      _selectedEmoji,
      _descCtrl.text.trim(),
      category: _selectedCategory,
      imageUrl: _selectedImageUrl,
      bannerUrl: _selectedBannerUrl,
      customChannels: channels,
      initialMemberIds: [selectedMember.uid],
    );

    Navigator.of(context).pop();

    final servers = AppDataService.instance.getServers();
    if (servers.isNotEmpty && widget.onServerCreated != null) {
      widget.onServerCreated!(servers.last.id);
    }
  }

  void _showCustomBannerDialog() {
    _customBannerUrlCtrl.text = _selectedBannerUrl;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Özel kapak görseli'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Sunucu kapağı (banner) için doğrudan bir görsel URL\'si gir.',
                style:
                    TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
              ),
              const SizedBox(height: 12),
              GhostTextField(
                controller: _customBannerUrlCtrl,
                autofocus: true,
                hint: 'https://ornek.com/banner.jpg',
                prefixIcon: Icons.link_rounded,
                keyboardType: TextInputType.url,
              ),
            ],
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          GhostButton.ghost(
            label: 'İptal',
            compact: true,
            onPressed: () => Navigator.pop(ctx),
          ),
          GhostButton(
            label: 'Uygula',
            compact: true,
            onPressed: () {
              final url = _customBannerUrlCtrl.text.trim();
              if (url.isNotEmpty) {
                setState(() => _selectedBannerUrl = url);
              }
              Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
  }

  static const List<String> _stepTitles = [
    'Sunucunu oluştur',
    'Sunucun hakkında',
    'Sunucunu kişiselleştir',
  ];

  static const List<String> _stepSubtitles = [
    'Sunucun, arkadaşlarınla takıldığın yerdir. Bir şablon seç veya sıfırdan başla.',
    'Yeni sunucunu doğru yapılandırmana yardımcı olmak için biraz daha bilgi ver.',
    'İsim, simge ve kapak görseli seçerek sunucuna kimlik kazandır.',
  ];

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500, maxHeight: 720),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Başlık
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 16, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ADIM ${_step + 1} / 3',
                          style: TextStyle(
                            color: AppColors.accent,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _stepTitles[_step.clamp(0, 2)],
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _stepSubtitles[_step.clamp(0, 2)],
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 13.5,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  GhostIconButton(
                    icon: Icons.close_rounded,
                    size: 34,
                    tooltip: 'Kapat',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
              child: _StepIndicator(step: _step),
            ),

            // Adım içeriği
            Flexible(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: SingleChildScrollView(
                  key: ValueKey(_step),
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
                  child: _buildCurrentStep(),
                ),
              ),
            ),

            // Alt çubuk
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              decoration: BoxDecoration(
                color: AppColors.background.withOpacity(0.5),
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: Row(
                children: [
                  if (_step > 0)
                    GhostButton.ghost(
                      label: 'Geri',
                      icon: Icons.arrow_back_rounded,
                      compact: true,
                      onPressed: () => setState(() => _step--),
                    )
                  else
                    GhostButton.ghost(
                      label: 'Vazgeç',
                      compact: true,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: _step == 1
                          ? GhostButton.ghost(
                              label: 'Bu soruyu geç',
                              compact: true,
                              onPressed: () => setState(() => _step = 2),
                            )
                          : _step == 2
                              ? GhostButton(
                                  label: 'Sunucuyu Oluştur',
                                  compact: true,
                                  onPressed: _nameCtrl.text.trim().isEmpty
                                      ? null
                                      : _submitCreate,
                                )
                              : const SizedBox.shrink(),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCurrentStep() {
    switch (_step) {
      case 0:
        return _buildTemplateStep();
      case 1:
        return _buildPurposeStep();
      case 2:
      default:
        return _buildCustomizeStep();
    }
  }

  // ── ADIM 0: ŞABLON SEÇİMİ ──────────────────────────────────────────────────
  Widget _buildTemplateStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _OptionCard(
          icon: Icons.auto_awesome_rounded,
          title: 'Kendim oluşturacağım',
          subtitle: 'Sıfırdan, sade bir sunucu kur',
          highlighted: true,
          onTap: () => _applyTemplate('custom'),
        ),
        const GhostSectionHeader(
          title: 'Bir şablondan başla',
          padding: EdgeInsets.fromLTRB(2, 20, 2, 8),
        ),
        _OptionCard(
          icon: Icons.sports_esports_rounded,
          title: 'Oyun',
          subtitle: 'Klipler, oyun sohbeti ve takım ses odaları',
          onTap: () => _applyTemplate('gaming'),
        ),
        const SizedBox(height: 8),
        _OptionCard(
          icon: Icons.school_rounded,
          title: 'Okul Kulübü & Çalışma',
          subtitle: 'Ders notları, ödev yardımı ve sessiz kütüphane',
          onTap: () => _applyTemplate('study'),
        ),
        const SizedBox(height: 8),
        _OptionCard(
          icon: Icons.groups_rounded,
          title: 'Arkadaşlar & Topluluk',
          subtitle: 'Günlük muhabbet, müzik ve fotoğraf paylaşımı',
          onTap: () => _applyTemplate('friends'),
        ),
        const SizedBox(height: 8),
        _OptionCard(
          icon: Icons.code_rounded,
          title: 'Yazılım & Teknoloji',
          subtitle: 'Kod paylaşımı, projeler ve geliştirici odaları',
          onTap: () => _applyTemplate('tech'),
        ),
        const SizedBox(height: 8),
        _OptionCard(
          icon: Icons.music_note_rounded,
          title: 'Müzik & Sanat',
          subtitle: 'Beat paylaşımı, çizimler ve ortak jam session',
          onTap: () => _applyTemplate('music'),
        ),
      ],
    );
  }

  // ── ADIM 1: AMAÇ BELİRLEME ────────────────────────────────────────────────
  Widget _buildPurposeStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _OptionCard(
          icon: Icons.favorite_rounded,
          title: 'Ben ve arkadaşlarım için',
          subtitle: 'Küçük, samimi ve özel bir arkadaş grubu',
          onTap: () {
            setState(() {
              _selectedCategory = 'Arkadaşlarım';
              _step = 2;
            });
          },
        ),
        const SizedBox(height: 10),
        _OptionCard(
          icon: Icons.public_rounded,
          title: 'Bir kulüp veya büyük topluluk için',
          subtitle: 'Herkese açık, roller ve kurallar içeren topluluk',
          onTap: () {
            setState(() {
              _selectedCategory = 'Topluluk';
              _step = 2;
            });
          },
        ),
      ],
    );
  }

  // ── ADIM 2: KİŞİSELLEŞTİRME ───────────────────────────────────────────────

  static const Map<String, String> _categoryLabels = {
    'Topluluk': 'Topluluk',
    'Arkadaşlarım': 'Arkadaşlarım',
    'Oyun': 'Oyun',
    'Yazılım': 'Yazılım',
    'Sohbet': 'Sohbet',
    'Destek': 'Destek & Eğitim',
    'Yayıncı': 'Yayıncı & Medya',
  };

  Widget _sectionLabel(String text, {Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text.toUpperCase(),
              style: TextStyle(
                color: AppColors.textMuted,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
              ),
            ),
          ),
          if (trailing != null) trailing,
        ],
      ),
    );
  }

  Widget _buildCustomizeStep() {
    final previewName =
        _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : 'Sunucu Adı';
    final categoryKeys = _categoryLabels.keys.toList();
    if (!categoryKeys.contains(_selectedCategory)) {
      categoryKeys.add(_selectedCategory);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Canlı önizleme
        Container(
          decoration: BoxDecoration(
            color: AppColors.surfaceAlt,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: AppColors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ServerBanner(url: _selectedBannerUrl, height: 96, fade: false),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      alignment: Alignment.center,
                      child: Text(_selectedEmoji,
                          style: const TextStyle(fontSize: 24, height: 1)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            previewName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${_categoryLabels[_selectedCategory] ?? _selectedCategory} • 1 çevrimiçi',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: AppColors.textSecondary, fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Sunucu adı
        GhostTextField(
          controller: _nameCtrl,
          label: 'Sunucu Adı',
          hint: 'Sunucu Adı',
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 18),

        // Simge
        _sectionLabel('Sunucu Simgesi'),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: _emojis.map((e) {
            final isSel = e == _selectedEmoji;
            return Material(
              color: isSel ? AppColors.accentSoft : AppColors.surfaceAlt,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.sm),
                side: BorderSide(
                  color: isSel ? AppColors.accent : Colors.transparent,
                  width: 1.5,
                ),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadius.sm),
                onTap: () => setState(() => _selectedEmoji = e),
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: Center(
                    child: Text(e,
                        style: const TextStyle(fontSize: 20, height: 1)),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 18),

        // Kapak görseli
        _sectionLabel(
          'Kapak Görseli',
          trailing: InkWell(
            onTap: _showCustomBannerDialog,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.link_rounded, size: 15, color: AppColors.accent),
                  const SizedBox(width: 4),
                  Text(
                    'Özel URL',
                    style: TextStyle(
                      color: AppColors.accent,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        SizedBox(
          height: 60,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _bannerPresets.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, idx) {
              final bp = _bannerPresets[idx];
              final isSel = bp['url'] == _selectedBannerUrl;
              return Tooltip(
                message: bp['title']!,
                child: GestureDetector(
                  onTap: () => setState(() => _selectedBannerUrl = bp['url']!),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      width: 96,
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(AppRadius.sm + 2),
                        border: Border.all(
                          color: isSel ? AppColors.accent : AppColors.border,
                          width: isSel ? 2 : 1,
                        ),
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ServerBanner(
                            url: bp['url'],
                            height: 56,
                            fade: false,
                            borderRadius:
                                BorderRadius.circular(AppRadius.sm - 1),
                          ),
                          if (isSel)
                            Positioned(
                              top: 4,
                              right: 4,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: AppColors.accent,
                                  shape: BoxShape.circle,
                                ),
                                padding: const EdgeInsets.all(2),
                                child: const Icon(Icons.check_rounded,
                                    color: Colors.white, size: 12),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 18),

        // Kategori
        _sectionLabel('Kategori'),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: categoryKeys.map((key) {
            final isSel = key == _selectedCategory;
            return Material(
              color: isSel ? AppColors.accentSoft : AppColors.surfaceAlt,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.pill),
                side: BorderSide(
                  color: isSel ? AppColors.accent : Colors.transparent,
                ),
              ),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () => setState(() => _selectedCategory = key),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  child: Text(
                    _categoryLabels[key] ?? key,
                    style: TextStyle(
                      color: isSel ? AppColors.accent : AppColors.textSecondary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 18),

        // Açıklama
        GhostTextField(
          controller: _descCtrl,
          label: 'Açıklama (isteğe bağlı)',
          hint: 'Sunucun ne hakkında? Kısa bir açıklama gir...',
          maxLines: 3,
          minLines: 2,
        ),
        const SizedBox(height: 14),
        // Zorunlu ilk üye (Min. 2 kişilik sunucu)
        GhostTextField(
          controller: _firstMemberCtrl,
          label: 'İlk Üye Daveti (Zorunlu · Min. 2 Kişi)',
          hint: '@arkadas_kullaniciadi',
        ),
        const SizedBox(height: 12),
        Text(
          'Normal kullanıcılar en fazla 3 sunucu açabilir. Bir sunucu oluşturarak GHOST CHAT Topluluk Kuralları\'nı kabul etmiş olursun.',
          style: TextStyle(color: AppColors.textMuted, fontSize: 11.5),
        ),
      ],
    );
  }
}

class _StepIndicator extends StatelessWidget {
  final int step;
  const _StepIndicator({required this.step});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: List.generate(3, (i) {
        return Expanded(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            height: 4,
            margin: EdgeInsets.only(right: i < 2 ? 6 : 0),
            decoration: BoxDecoration(
              color: i <= step ? AppColors.accent : AppColors.surfaceAlt,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        );
      }),
    );
  }
}

class _OptionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool highlighted;

  const _OptionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      builder: (context, hovered) => Material(
        color: hovered ? AppColors.surfaceHover : AppColors.surfaceAlt,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: BorderSide(
            color: highlighted
                ? AppColors.accent.withOpacity(0.6)
                : AppColors.border,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.md),
          hoverColor: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color:
                        highlighted ? AppColors.accent : AppColors.accentSoft,
                    borderRadius: BorderRadius.circular(AppRadius.sm + 2),
                  ),
                  child: Icon(
                    icon,
                    size: 20,
                    color: highlighted ? Colors.white : AppColors.accent,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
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
                Icon(Icons.chevron_right_rounded,
                    color: AppColors.textMuted, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
