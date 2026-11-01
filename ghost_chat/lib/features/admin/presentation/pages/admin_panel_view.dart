import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/ghost_guard_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';

class AdminPanelView extends StatefulWidget {
  const AdminPanelView({super.key});

  /// Şifre doğrulaması ile Yönetici Paneline güvenli geçiş açar
  static void openWithAuth(BuildContext context) {
    final pwdCtrl = TextEditingController();
    bool obscure = true;
    String? errorText;

    void submit(BuildContext ctx, StateSetter setDs) {
      final input = pwdCtrl.text.trim();
      // Süper Yönetici Şifresi: Sm107138uu
      if (input == 'Sm107138uu') {
        Navigator.pop(ctx);
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const AdminPanelView()),
        );
      } else {
        setDs(() => errorText = 'Şifre hatalı. Erişim reddedildi.');
      }
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDs) => AlertDialog(
          title: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.accentSoft,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Icon(Icons.admin_panel_settings_outlined, color: AppColors.accent, size: 20),
              ),
              const SizedBox(width: 12),
              const Expanded(child: Text('Yönetici Girişi')),
            ],
          ),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Bu panel kullanıcı yönetimi, doğrulama rozeti ve yetki işlemlerini içerir. Devam etmek için yönetici şifresini girin.',
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 13.5, height: 1.45),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: pwdCtrl,
                  obscureText: obscure,
                  autofocus: true,
                  onSubmitted: (_) => submit(ctx, setDs),
                  style: TextStyle(color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    hintText: 'Yönetici şifresi',
                    errorText: errorText,
                    prefixIcon: const Icon(Icons.key_outlined, size: 20),
                    suffixIcon: IconButton(
                      tooltip: obscure ? 'Göster' : 'Gizle',
                      icon: Icon(
                        obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                        size: 18,
                      ),
                      onPressed: () => setDs(() => obscure = !obscure),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          actions: [
            GhostButton.ghost(label: 'İptal', compact: true, onPressed: () => Navigator.pop(ctx)),
            GhostButton(
              label: 'Konsolu Aç',
              compact: true,
              onPressed: () => submit(ctx, setDs),
            ),
          ],
        ),
      ),
    ).whenComplete(() {
      // Diyalog kapanış animasyonu bittikten sonra serbest bırak.
      Future.delayed(const Duration(milliseconds: 400), pwdCtrl.dispose);
    });
  }

  @override
  State<AdminPanelView> createState() => _AdminPanelViewState();
}

class _AdminPanelViewState extends State<AdminPanelView> {
  final _searchCtrl = TextEditingController();
  String _searchQuery = '';
  int _activeTab = 0; // 0: Kullanıcılar, 1: Güvenlik Tehdit Logları

  // Not: Bu değerler kullanıcı kayıtlarında saklandığı için birebir korunmalıdır.
  final List<String> _availableBadges = [
    '👑 KURUCU / ADMIN',
    '🛡️ MODERATÖR',
    '💻 SİBER GÜVENLİK UZMANI',
    '⚡ CORE DEVELOPER',
    '💎 PATRON / ELITE',
    '🔥 TOPLULUK LİDERİ',
    '🚀 BETA TESTER',
    '🎯 SİBER AJAN',
    '⭐ ONAYLI YAZILIMCI',
    '🌟 VIP ÜYE',
    '👾 GHOST HUNTER',
  ];

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final allUsers = [...data.allUsers, ...data.registeredUsers];
        // Tekil kullanıcılar
        final seen = <String>{};
        final users = allUsers.where((u) => seen.add(u.uid)).toList();

        final filteredUsers = users.where((u) {
          final q = _searchQuery.toLowerCase();
          return u.username.toLowerCase().contains(q) ||
              u.fullName.toLowerCase().contains(q) ||
              u.email.toLowerCase().contains(q) ||
              u.badge.toLowerCase().contains(q);
        }).toList();

        final bannedCount = users.where((u) => u.isBanned).length;
        final verifiedCount = users.where((u) => u.isVerified).length;
        final threatCount = GhostGuardService.threatHistory.length;

        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            leading: IconButton(
              tooltip: 'Geri',
              icon: const Icon(Icons.arrow_back_rounded),
              onPressed: () => Navigator.of(context).pop(),
            ),
            titleSpacing: 0,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Yönetici Paneli'),
                Text(
                  'Yetkili oturum açık',
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 12, fontWeight: FontWeight.w400),
                ),
              ],
            ),
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1080),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // İstatistik kartları
                    LayoutBuilder(
                      builder: (context, c) {
                        final cols = c.maxWidth >= 760 ? 4 : 2;
                        const gap = AppSpacing.md;
                        final w = (c.maxWidth - gap * (cols - 1)) / cols;
                        return Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: [
                            SizedBox(
                              width: w,
                              child: _StatCard(
                                label: 'Toplam kullanıcı',
                                value: '${users.length}',
                                icon: Icons.people_outline_rounded,
                                color: AppColors.accent,
                              ),
                            ),
                            SizedBox(
                              width: w,
                              child: _StatCard(
                                label: 'Doğrulanmış',
                                value: '$verifiedCount',
                                icon: Icons.verified_outlined,
                                color: AppColors.infoColor,
                              ),
                            ),
                            SizedBox(
                              width: w,
                              child: _StatCard(
                                label: 'Yasaklı',
                                value: '$bannedCount',
                                icon: Icons.block_rounded,
                                color: AppColors.errorColor,
                              ),
                            ),
                            SizedBox(
                              width: w,
                              child: _StatCard(
                                label: 'Engellenen tehdit',
                                value: '$threatCount',
                                icon: Icons.shield_outlined,
                                color: AppColors.warningColor,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: AppSpacing.xl),

                    // Sekmeler
                    _SegmentedTabs(
                      selected: _activeTab,
                      labels: const ['Kullanıcılar', 'Güvenlik Kayıtları'],
                      icons: const [Icons.manage_accounts_outlined, Icons.security_outlined],
                      onChanged: (i) => setState(() => _activeTab = i),
                    ),
                    const SizedBox(height: AppSpacing.lg),

                    if (_activeTab == 0) ...[
                      Row(
                        children: [
                          Expanded(
                            child: GhostSearchField(
                              controller: _searchCtrl,
                              hint: 'Kullanıcı adı, isim, e-posta veya rozet ara',
                              onChanged: (val) => setState(() => _searchQuery = val),
                            ),
                          ),
                        ],
                      ),
                      GhostSectionHeader(
                        title: 'Kullanıcılar',
                        trailing: Text(
                          '${filteredUsers.length} sonuç',
                          style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                        ),
                      ),
                      if (filteredUsers.isEmpty)
                        const GhostCard(
                          child: GhostEmptyState(
                            icon: Icons.person_search_outlined,
                            title: 'Kullanıcı bulunamadı',
                            message: 'Arama ölçütlerini değiştirip tekrar deneyin.',
                          ),
                        )
                      else
                        GhostCard(
                          padding: EdgeInsets.zero,
                          child: Column(
                            children: [
                              for (var i = 0; i < filteredUsers.length; i++) ...[
                                if (i > 0) Divider(color: AppColors.border, height: 1),
                                _buildUserRow(context, filteredUsers[i], data),
                              ],
                            ],
                          ),
                        ),
                    ] else ...[
                      _buildSecurityLogsTab(),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmToggleBan(GhostUserModel u, AppDataService data) async {
    final isBanned = u.isBanned;
    final ok = await showGhostConfirm(
      context,
      title: isBanned ? 'Yasak kaldırılsın mı?' : 'Kullanıcı yasaklansın mı?',
      message: isBanned
          ? '@${u.username} yeniden uygulamayı kullanabilecek.'
          : '@${u.username} uygulamaya erişemeyecek. Bu işlemi daha sonra geri alabilirsiniz.',
      confirmLabel: isBanned ? 'Yasağı Kaldır' : 'Yasakla',
      destructive: !isBanned,
    );
    if (!ok) return;
    data.toggleUserBan(u.uid);
  }

  Widget _buildUserRow(BuildContext context, GhostUserModel u, AppDataService data) {
    final isBanned = u.isBanned;
    final isVerified = u.isVerified;
    final hasBadge = u.badge.isNotEmpty;
    final shortUid = u.uid.length > 8 ? '${u.uid.substring(0, 8)}…' : u.uid;

    final info = Row(
      children: [
        GhostAvatar(imageUrl: u.profileImageUrl, name: u.fullName, size: 40),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      u.fullName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: 14.5,
                      ),
                    ),
                  ),
                  if (isVerified) ...[
                    const SizedBox(width: 4),
                    const Icon(Icons.verified_rounded, color: AppColors.infoColor, size: 16),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '@${u.username} · $shortUid',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppColors.textMuted, fontSize: 12),
              ),
              if (hasBadge || isBanned) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (isBanned) const GhostChip(label: 'Yasaklı', color: AppColors.errorColor),
                    if (hasBadge) GhostChip(label: u.badge),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );

    final actions = Wrap(
      spacing: 6,
      runSpacing: 6,
      alignment: WrapAlignment.end,
      children: [
        GhostButton.secondary(
          label: isVerified ? 'Doğrulamayı Kaldır' : 'Doğrula',
          icon: isVerified ? Icons.remove_done_rounded : Icons.verified_outlined,
          compact: true,
          onPressed: () => data.toggleUserVerification(u.uid),
        ),
        GhostButton.secondary(
          label: 'Rozet',
          icon: Icons.workspace_premium_outlined,
          compact: true,
          onPressed: () => _showBadgeDialog(context, u, data),
        ),
        isBanned
            ? GhostButton.secondary(
                label: 'Yasağı Kaldır',
                icon: Icons.lock_open_rounded,
                compact: true,
                onPressed: () => _confirmToggleBan(u, data),
              )
            : GhostButton.danger(
                label: 'Yasakla',
                icon: Icons.block_rounded,
                compact: true,
                onPressed: () => _confirmToggleBan(u, data),
              ),
      ],
    );

    return Container(
      color: isBanned ? AppColors.errorColor.withOpacity(0.04) : null,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: LayoutBuilder(
        builder: (context, c) {
          if (c.maxWidth < 680) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                info,
                const SizedBox(height: AppSpacing.md),
                Align(alignment: Alignment.centerLeft, child: actions),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: info),
              const SizedBox(width: AppSpacing.lg),
              actions,
            ],
          );
        },
      ),
    );
  }

  void _showBadgeDialog(BuildContext context, GhostUserModel u, AppDataService data) {
    final customCtrl = TextEditingController(text: u.badge);

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Rozet ata: ${u.fullName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  GhostIconButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Kapat',
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Hazır rozetlerden birini seçin veya özel bir unvan girin.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 16),

              // Rozet listesi
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _availableBadges.map((badge) {
                  final isSelected = u.badge == badge;
                  return ChoiceChip(
                    label: Text(
                      badge,
                      style: TextStyle(
                        color: isSelected ? Colors.white : AppColors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    selected: isSelected,
                    showCheckmark: false,
                    selectedColor: AppColors.accent,
                    backgroundColor: AppColors.surfaceAlt,
                    side: BorderSide(color: isSelected ? AppColors.accent : AppColors.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
                    onSelected: (selected) {
                      data.setUserBadge(u.uid, selected ? badge : '');
                      Navigator.pop(ctx);
                      showGhostToast(
                        context,
                        '${u.fullName} kullanıcısına "$badge" rozeti tanımlandı.',
                        type: GhostToastType.success,
                      );
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 20),

              // Özel rozet
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: GhostTextField(
                      controller: customCtrl,
                      label: 'Özel rozet / unvan',
                      hint: 'Örn. Topluluk Moderatörü',
                      onSubmitted: (_) {
                        final text = customCtrl.text.trim();
                        data.setUserBadge(u.uid, text);
                        Navigator.pop(ctx);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  GhostButton(
                    label: 'Kaydet',
                    onPressed: () {
                      final text = customCtrl.text.trim();
                      data.setUserBadge(u.uid, text);
                      Navigator.pop(ctx);
                    },
                  ),
                ],
              ),
              if (u.badge.isNotEmpty) ...[
                const SizedBox(height: 12),
                GhostButton.ghost(
                  label: 'Mevcut rozeti kaldır',
                  icon: Icons.delete_outline_rounded,
                  compact: true,
                  onPressed: () {
                    data.setUserBadge(u.uid, '');
                    Navigator.pop(ctx);
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    ).whenComplete(() {
      Future.delayed(const Duration(milliseconds: 400), customCtrl.dispose);
    });
  }

  // 2. Güvenlik Logları Sekmesi
  Widget _buildSecurityLogsTab() {
    final threats = GhostGuardService.threatHistory;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GhostCard(
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.successColor.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: const Icon(Icons.verified_user_outlined, color: AppColors.successColor, size: 22),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'GHOST Guard izleme',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: 14.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Oltalama tespiti, XSS temizleme, hız sınırlama ve E2EE anahtar doğrulaması canlı olarak izlenir.',
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        GhostSectionHeader(
          title: 'Engellenen son tehditler',
          trailing: Text(
            '${threats.length} kayıt',
            style: TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
        ),
        if (threats.isEmpty)
          const GhostCard(
            child: GhostEmptyState(
              icon: Icons.check_circle_outline_rounded,
              title: 'Aktif tehdit yok',
              message: 'GHOST Guard tüm mesajları ve bağlantıları denetliyor.',
            ),
          )
        else
          GhostCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < threats.length; i++) ...[
                  if (i > 0) Divider(color: AppColors.border, height: 1),
                  _buildThreatRow(threats[i]),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildThreatRow(GhostThreatLog t) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded, color: AppColors.errorColor, size: 20),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t.targetUrl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontFamily: 'monospace',
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  t.reason,
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Text(
            '${t.timestamp.hour.toString().padLeft(2, '0')}:${t.timestamp.minute.toString().padLeft(2, '0')}',
            style: TextStyle(color: AppColors.textMuted, fontSize: 12, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return GhostCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                ),
              ),
              Icon(icon, color: color, size: 18),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            value,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 26,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentedTabs extends StatelessWidget {
  final int selected;
  final List<String> labels;
  final List<IconData> icons;
  final ValueChanged<int> onChanged;

  const _SegmentedTabs({
    required this.selected,
    required this.labels,
    required this.icons,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < labels.length; i++)
              Material(
                color: selected == i ? AppColors.surfaceAlt : Colors.transparent,
                borderRadius: BorderRadius.circular(AppRadius.sm),
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  onTap: () => onChanged(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icons[i],
                            size: 16, color: selected == i ? AppColors.textPrimary : AppColors.textMuted),
                        const SizedBox(width: 8),
                        Text(
                          labels[i],
                          style: TextStyle(
                            color: selected == i ? AppColors.textPrimary : AppColors.textSecondary,
                            fontWeight: selected == i ? FontWeight.w600 : FontWeight.w500,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
