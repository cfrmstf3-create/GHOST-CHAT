import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/security/e2ee_service.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/ghost_error_log.dart';
import '../../../../core/services/desktop_notification_service.dart';
import '../../../../core/services/desktop_tray_service.dart';
import '../../../../core/services/webrtc_service.dart';
import '../../../../core/services/firebase_auth_rest_service.dart';
import '../../../../core/services/ghost_guard_service.dart';
import '../../../../core/services/media_codec_optimizer.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import '../../../../core/widgets/ui/ghost_store_dialog.dart';
import '../../../auth/presentation/pages/login_page.dart';
import '../../../auth/presentation/pages/mfa_setup_page.dart';
import '../../../auth/presentation/pages/sessions_page.dart';
import '../../../auth/presentation/pages/biometric_setup_page.dart';
import '../../../../core/widgets/ghost_donation_dialog.dart';
import '../../../admin/presentation/pages/admin_panel_view.dart';
import '../../../market/presentation/pages/inventory_page.dart';
import 'intro_view.dart';
import 'kvkk_compliance_page.dart';

/// Ayarlar kategorisi tanımı.
class _SettingsSection {
  final int id;
  final String title;
  final String subtitle;
  final IconData icon;
  const _SettingsSection(this.id, this.title, this.subtitle, this.icon);
}

class _SettingsGroupDef {
  final String title;
  final List<_SettingsSection> sections;
  const _SettingsGroupDef(this.title, this.sections);
}

const List<_SettingsGroupDef> _settingsGroups = [
  _SettingsGroupDef('Kullanıcı Ayarları', [
    _SettingsSection(
        0, 'Hesabım', 'Hesap bilgileri ve şifre', Icons.person_outline_rounded),
    _SettingsSection(1, 'Profil', 'Görünen ad, kullanıcı adı ve biyografi',
        Icons.badge_outlined),
    _SettingsSection(2, 'Gizlilik ve Güvenlik', 'Görünürlük ve şifreleme',
        Icons.lock_outline_rounded),
  ]),
  _SettingsGroupDef('Uygulama Ayarları', [
    _SettingsSection(
        3, 'Görünüm', 'Tema ve yazı boyutu', Icons.palette_outlined),
    _SettingsSection(4, 'Ses ve Görüntü', 'Mikrofon, hoparlör ve ses işleme',
        Icons.mic_none_rounded),
    _SettingsSection(5, 'Bildirimler', 'Masaüstü bildirimleri ve sesler',
        Icons.notifications_none_rounded),
    _SettingsSection(6, 'Kısayollar ve Sistem',
        'Klavye kısayolları ve sistem tepsisi', Icons.keyboard_outlined),
    _SettingsSection(
        7, 'GHOST Guard', 'Güvenlik kalkanı', Icons.shield_outlined),
  ]),
  _SettingsGroupDef('Kişiselleştirme', [
    _SettingsSection(12, 'Market (Yakında)', 'Profil özelleştirmeleri ve efektler (Çok yakında)',
        Icons.lock_clock_outlined),
    _SettingsSection(
        13, 'Envanterim', 'Satın aldığın öğeler', Icons.inventory_2_outlined),
  ]),
  _SettingsGroupDef('Destek', [
    _SettingsSection(8, 'Tanıtım Turu', 'Uygulamayı adım adım keşfet',
        Icons.explore_outlined),
    _SettingsSection(9, 'Bağış ve Destek', 'Projeyi destekle',
        Icons.volunteer_activism_outlined),
    _SettingsSection(10, 'Yönetici Paneli', 'Yetkili erişimi',
        Icons.admin_panel_settings_outlined),
    _SettingsSection(
        11, 'Hakkında', 'Sürüm ve sistem bilgisi', Icons.info_outline_rounded),
  ]),
];

_SettingsSection _sectionById(int id) {
  for (final g in _settingsGroups) {
    for (final s in g.sections) {
      if (s.id == id) return s;
    }
  }
  return _settingsGroups.last.sections.last;
}

/// Tema seçenekleri ve önizleme renkleri (AppColors.setTheme ile birebir).
class _ThemeOption {
  final String value;
  final String title;
  final String subtitle;
  final Color bg;
  final Color surface;
  final Color card;
  final Color accent;
  final Color text;
  const _ThemeOption({
    required this.value,
    required this.title,
    required this.subtitle,
    required this.bg,
    required this.surface,
    required this.card,
    required this.accent,
    required this.text,
  });
}

const List<_ThemeOption> _themeOptions = [
  _ThemeOption(
    value: 'Normal',
    title: 'Normal',
    subtitle: 'Koyu, sade arayüz',
    bg: Color(0xFF0E0F13),
    surface: Color(0xFF16171D),
    card: Color(0xFF1E2028),
    accent: Color(0xFF7C5CFF),
    text: Color(0xFFF2F3F7),
  ),
  _ThemeOption(
    value: 'Beyaz',
    title: 'Beyaz',
    subtitle: 'Aydınlık, sade arayüz',
    bg: Color(0xFFF6F7FB),
    surface: Color(0xFFFFFFFF),
    card: Color(0xFFF0F1F6),
    accent: Color(0xFF6A4BFF),
    text: Color(0xFF14151A),
  ),
];

class SettingsView extends StatefulWidget {
  const SettingsView({super.key});

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  int _selectedTab = 0;

  /// Mobilde itilen bölüm sayfalarının yerel durum değişikliklerinde
  /// yeniden çizilmesi için kullanılır.
  final ValueNotifier<int> _localTick = ValueNotifier<int>(0);
  bool _isWide = true;

  final _fullNameCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  final _bioCtrl = TextEditingController();

  final _currentPasswordCtrl = TextEditingController();
  final _newPasswordCtrl = TextEditingController();

  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _savingProfile = false;
  bool _changingPassword = false;

  bool _testingMic = false;
  bool _hasAdminClaim = false;

  @override
  void initState() {
    super.initState();
    final user = AppDataService.instance.currentUser;
    _fullNameCtrl.text = user.fullName;
    _usernameCtrl.text = user.username;
    _bioCtrl.text = user.bio;
    AdminPanelView.isCurrentUserAdmin().then((isAdmin) {
      if (mounted && isAdmin != _hasAdminClaim) {
        setState(() => _hasAdminClaim = isAdmin);
      }
    });
  }

  @override
  void dispose() {
    _fullNameCtrl.dispose();
    _usernameCtrl.dispose();
    _bioCtrl.dispose();
    _currentPasswordCtrl.dispose();
    _newPasswordCtrl.dispose();
    _localTick.dispose();
    super.dispose();
  }

  /// setState + itilmiş mobil sayfaları yenile.
  void _update(VoidCallback fn) {
    if (!mounted) return;
    setState(fn);
    _localTick.value++;
  }

  /// Build sidebar items for desktop layout.
  List<Widget> _buildDesktopSidebarItems(GhostUserModel user) {
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
        child: Text(
          AppL10n.of(context).s('Ayarlar'),
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 20,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
          ),
        ),
      ),
      GhostListTile(
        dense: true,
        leading: GhostAvatar(
          imageUrl: user.profileImageUrl,
          name: user.fullName,
          size: 34,
        ),
        title: user.fullName.isNotEmpty ? user.fullName : 'Kullanıcı',
        subtitle: '@${user.username}',
        onTap: () => _openSection(1),
      ),
      for (final group in _settingsGroups) ...[
        GhostSectionHeader(
          title: group.title,
          padding: const EdgeInsets.fromLTRB(12, 18, 12, 6),
        ),
        for (final s in group.sections)
          // Admin panelini yalnızca admin kullanıcılara göster
          if (s.id != 10 || _hasAdminClaim)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: GhostListTile(
                dense: true,
                icon: s.icon,
                title: s.title,
                selected: _selectedTab == s.id,
                iconColor: _selectedTab == s.id ? AppColors.accent : null,
                onTap: () => _openSection(s.id),
              ),
            ),
      ],
      const SizedBox(height: 12),
      Divider(color: AppColors.border, height: 1),
      const SizedBox(height: 8),
      GhostListTile(
        dense: true,
        icon: Icons.logout_rounded,
        title: 'Çıkış Yap',
        variant: GhostButtonVariant.danger,
        onTap: _confirmLogout,
      ),
    ];
  }

  Future<void> _saveProfile() async {
    final fullName = _fullNameCtrl.text.trim();
    final username = _usernameCtrl.text.trim();
    final bio = _bioCtrl.text.trim();

    if (fullName.isEmpty || username.isEmpty) {
      showGhostToast(context, 'Ad ve kullanıcı adı boş bırakılamaz.',
          type: GhostToastType.warning);
      return;
    }

    _update(() => _savingProfile = true);
    try {
      AppDataService.instance.updateProfile(
        fullName: fullName,
        username: username,
        bio: bio,
      );
      if (mounted) {
        showGhostToast(context, 'Profil başarıyla güncellendi.',
            type: GhostToastType.success);
      }
    } catch (e) {
      if (mounted) {
        showGhostToast(context, 'Hata: $e', type: GhostToastType.error);
      }
    } finally {
      _update(() => _savingProfile = false);
    }
  }

  Future<void> _changePassword() async {
    final currentPassword = _currentPasswordCtrl.text;
    final newPassword = _newPasswordCtrl.text;

    if (currentPassword.isEmpty || newPassword.isEmpty) {
      showGhostToast(context, 'Lütfen her iki alanı da doldurun.',
          type: GhostToastType.warning);
      return;
    }
    if (newPassword.length < 6) {
      showGhostToast(context, 'Yeni şifre en az 6 karakter olmalıdır.',
          type: GhostToastType.warning);
      return;
    }

    _update(() => _changingPassword = true);
    try {
      final user = AppDataService.instance.currentUser;
      final email = user.email.isNotEmpty
          ? user.email
          : (FirebaseAuth.instance.currentUser?.email ?? '');

      if (email.isEmpty) {
        throw Exception('Kullanıcı e-posta adresi bulunamadı.');
      }

      await FirebaseAuthRestService.changePassword(
        email: email,
        currentPassword: currentPassword,
        newPassword: newPassword,
      );

      if (mounted) {
        _currentPasswordCtrl.clear();
        _newPasswordCtrl.clear();
        showGhostToast(context, 'Şifreniz başarıyla değiştirildi.',
            type: GhostToastType.success);
      }
    } catch (e) {
      if (mounted) {
        showGhostToast(context, 'Şifre değiştirilemedi: $e',
            type: GhostToastType.error);
      }
    } finally {
      _update(() => _changingPassword = false);
    }
  }

  Future<void> _confirmLogout() async {
    final ok = await showGhostConfirm(
      context,
      title: 'Çıkış yapılsın mı?',
      message:
          'Bu cihazdaki oturumunuz kapatılacak. Tekrar giriş yapmanız gerekecek.',
      confirmLabel: 'Çıkış Yap',
      variant: GhostButtonVariant.danger,
    );
    if (!ok || !mounted) return;
    AppDataService.instance.logout();
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (context) => const LoginPage()),
      (route) => false,
    );
  }

  /// Geniş ekranda sağ paneli değiştirir, mobilde bölümü yeni sayfa olarak açar.
  void _openSection(int id) {
    if (_isWide) {
      if (mounted) setState(() => _selectedTab = id);
      return;
    }
    _selectedTab = id;
    final section = _sectionById(id);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _SettingsSectionPage(
          title: section.title,
          listenable: Listenable.merge([AppDataService.instance, _localTick]),
          builder: (ctx) {
            final data = AppDataService.instance;
            return _buildTabContent(id, data, data.currentUser,
                showHeading: false);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final user = data.currentUser;

        return LayoutBuilder(
          builder: (context, constraints) {
            _isWide = constraints.maxWidth >= 760;
            return _isWide
                ? _buildDesktopLayout(data, user)
                : _buildMobileLayout(data, user);
          },
        );
      },
    );
  }

  // ──────────────────────────── GENİŞ EKRAN ────────────────────────────────
  Widget _buildDesktopLayout(AppDataService data, GhostUserModel user) {
    final canPop = Navigator.of(context).canPop();
    final desktopItems = _buildDesktopSidebarItems(user);
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 264,
            decoration: BoxDecoration(
              color: AppColors.surface,
              border: Border(right: BorderSide(color: AppColors.border)),
            ),
            child: SafeArea(
              right: false,
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 20, 12, 20),
                itemCount: desktopItems.length,
                itemBuilder: (context, index) {
                  return desktopItems[index];
                },
              ),
            ),
          ),
          Expanded(
            child: Stack(
              children: [
                SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(40, 36, 40, 48),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: _buildTabContent(_selectedTab, data, user),
                    ),
                  ),
                ),
                if (canPop)
                  Positioned(
                    top: 20,
                    right: 20,
                    child: GhostIconButton(
                      icon: Icons.close_rounded,
                      tooltip: 'Kapat',
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ──────────────────────────── MOBİL ──────────────────────────────────────
  Widget _buildMobileLayout(AppDataService data, GhostUserModel user) {
    final mobileItems = _buildMobileSidebarItems(data, user);
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          itemCount: mobileItems.length,
          itemBuilder: (context, index) {
            return mobileItems[index];
          },
        ),
      ),
    );
  }

  /// Build sidebar items for mobile layout.
  List<Widget> _buildMobileSidebarItems(
      AppDataService data, GhostUserModel user) {
    return [
      const SizedBox(height: 12),
      GhostCard(
        padding: const EdgeInsets.all(AppSpacing.lg),
        onTap: () => _openSection(0),
        child: Row(
          children: [
            GhostAvatar(
              imageUrl: user.profileImageUrl,
              name: user.fullName,
              size: 52,
              isOnline: !data.stealthMode,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    user.fullName.isNotEmpty ? user.fullName : 'Kullanıcı',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '@${user.username}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(color: AppColors.textSecondary, fontSize: 13),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
          ],
        ),
      ),
      for (final group in _settingsGroups) ...[
        GhostSectionHeader(title: group.title),
        GhostCard(
          padding: const EdgeInsets.all(AppSpacing.xs),
          child: Column(
            children: [
              for (final s in group.sections)
                if (s.id != 10 || _hasAdminClaim)
                  GhostListTile(
                    icon: s.icon,
                    title: s.title,
                    subtitle: s.subtitle,
                    trailing: Icon(Icons.chevron_right_rounded,
                        color: AppColors.textMuted),
                    onTap: () => _openSection(s.id),
                  ),
            ],
          ),
        ),
      ],
      const SizedBox(height: AppSpacing.xl),
      GhostCard(
        padding: const EdgeInsets.all(AppSpacing.xs),
        child: GhostListTile(
          icon: Icons.logout_rounded,
          title: 'Çıkış Yap',
          variant: GhostButtonVariant.danger,
          onTap: _confirmLogout,
        ),
      ),
    ];
  }

  // ──────────────────────────── BÖLÜM İÇERİKLERİ ───────────────────────────
  Widget _buildTabContent(
      int tabIndex, AppDataService data, GhostUserModel user,
      {bool showHeading = true}) {
    final section = _sectionById(tabIndex);
    final Widget body;
    switch (tabIndex) {
      case 0:
        body = _buildMyAccountTab(data, user);
        break;
      case 1:
        body = _buildUserProfileTab(data, user);
        break;
      case 2:
        body = _buildPrivacyTab(data, user);
        break;
      case 3:
        body = _buildAppearanceTab(data, user);
        break;
      case 4:
        body = _buildVoiceVideoTab(data, user);
        break;
      case 5:
        body = _buildNotificationsTab(data, user);
        break;
      case 6:
        body = _buildKeybindsTab(data, user);
        break;
      case 7:
        body = _buildGhostGuardSection();
        break;
      case 8:
        body = _buildIntroTourCard(context);
        break;
      case 9:
        body = const GhostDonationCard();
        break;
      case 10:
        body = _buildAdminSection();
        break;
      case 11:
        body = _buildAboutTab();
        break;
      case 12:
        body = _buildMarketNavCard(context);
        break;
      case 13:
        body = _buildInventoryNavCard(context);
        break;
      default:
        body = _buildAboutTab();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showHeading) ...[
          Text(
            AppL10n.of(context).s(section.title),
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 24,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            AppL10n.of(context).s(section.subtitle),
            style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
          ),
          const SizedBox(height: AppSpacing.xl),
        ],
        body,
      ],
    );
  }

  // ── 0. HESABIM ──────────────────────────────────────────────────────────────
  Widget _buildMyAccountTab(AppDataService data, GhostUserModel user) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GhostCard(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Row(
            children: [
              GhostAvatar(
                imageUrl: user.profileImageUrl,
                name: user.fullName,
                size: 64,
                isOnline: !data.stealthMode,
              ),
              const SizedBox(width: AppSpacing.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user.fullName.isNotEmpty ? user.fullName : 'Kullanıcı',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '@${user.username}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: AppColors.textSecondary, fontSize: 13.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              GhostButton.secondary(
                label: 'Profili Düzenle',
                icon: Icons.edit_outlined,
                compact: true,
                onPressed: () => _openSection(1),
              ),
            ],
          ),
        ),
        _SettingsGroup(
          title: 'Hesap Bilgileri',
          children: [
            _FieldRow(
              label: 'Görünen ad',
              value: user.fullName,
              actionLabel: 'Düzenle',
              onAction: () => _openSection(1),
            ),
            _FieldRow(
              label: 'Kullanıcı adı',
              value: '@${user.username}',
              actionLabel: 'Düzenle',
              onAction: () => _openSection(1),
            ),
            _FieldRow(
              label: 'E-posta',
              value: user.email.isNotEmpty ? user.email : 'Belirtilmedi',
            ),
            _FieldRow(
              label: 'Hesap durumu',
              value:
                  data.stealthMode ? 'Aktif · Görünmez' : 'Aktif · Çevrimiçi',
              actionLabel: 'Hesap Değiştir',
              onAction: () => _showAccountSwitchDialog(context, data),
            ),
          ],
        ),
        _SettingsGroup(
          title: 'Şifre',
          description:
              'Şifrenizi değiştirmek için mevcut şifrenizi doğrulayın.',
          padded: true,
          children: [
            GhostTextField(
              controller: _currentPasswordCtrl,
              label: 'Mevcut şifre',
              hint: '••••••••',
              prefixIcon: Icons.lock_outline_rounded,
              obscure: _obscureCurrent,
              textInputAction: TextInputAction.next,
              suffix: IconButton(
                tooltip: _obscureCurrent ? 'Göster' : 'Gizle',
                icon: Icon(
                  _obscureCurrent
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 18,
                ),
                onPressed: () =>
                    _update(() => _obscureCurrent = !_obscureCurrent),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            GhostTextField(
              controller: _newPasswordCtrl,
              label: 'Yeni şifre',
              hint: 'En az 6 karakter',
              prefixIcon: Icons.key_outlined,
              obscure: _obscureNew,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) {
                if (!_changingPassword) _changePassword();
              },
              suffix: IconButton(
                tooltip: _obscureNew ? 'Göster' : 'Gizle',
                icon: Icon(
                  _obscureNew
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 18,
                ),
                onPressed: () => _update(() => _obscureNew = !_obscureNew),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Align(
              alignment: Alignment.centerRight,
              child: GhostButton(
                label: 'Şifreyi Değiştir',
                loading: _changingPassword,
                onPressed: _changingPassword ? null : _changePassword,
              ),
            ),
          ],
        ),
        _SettingsGroup(
          title: 'Oturum ve Hesap Yönetimi',
          children: [
            GhostListTile(
              icon: Icons.logout_rounded,
              title: 'Çıkış Yap',
              subtitle: 'Bu cihazdaki oturumu kapat',
              variant: GhostButtonVariant.danger,
              onTap: _confirmLogout,
            ),
            GhostListTile(
              icon: Icons.delete_forever_rounded,
              title: 'Hesabımı Kalıcı Olarak Sil',
              subtitle:
                  'Profilini, gönderilerini ve şifreli anahtar yedeklerini geri alınamaz şekilde siler',
              variant: GhostButtonVariant.danger,
              onTap: () => _showDeleteAccountDialog(context, user),
            ),
          ],
        ),
      ],
    );
  }

  // ── 1. PROFİL ───────────────────────────────────────────────────────────────
  Widget _buildUserProfileTab(AppDataService data, GhostUserModel user) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SettingsGroup(
          title: 'Herkese Açık Profil',
          description:
              'Toplulukta diğer kullanıcıların seni nasıl göreceğini belirle.',
          padded: true,
          first: true,
          children: [
            Row(
              children: [
                GhostAvatar(
                    imageUrl: user.profileImageUrl,
                    name: user.fullName,
                    size: 56),
                const SizedBox(width: AppSpacing.lg),
                Expanded(
                  child: Text(
                    'Profil fotoğrafını profil sayfandan değiştirebilirsin.',
                    style:
                        TextStyle(color: AppColors.textSecondary, fontSize: 13),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            GhostTextField(
              controller: _fullNameCtrl,
              label: 'Görünen ad',
              hint: 'Adınız ve soyadınız',
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: AppSpacing.md),
            GhostTextField(
              controller: _usernameCtrl,
              label: 'Kullanıcı adı',
              hint: 'kullaniciadi',
              prefixIcon: Icons.alternate_email_rounded,
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: AppSpacing.md),
            GhostTextField(
              controller: _bioCtrl,
              label: 'Hakkımda',
              hint: 'Kendinden kısaca bahset...',
              maxLines: 3,
              minLines: 3,
            ),
            const SizedBox(height: AppSpacing.lg),
            Align(
              alignment: Alignment.centerRight,
              child: GhostButton(
                label: 'Değişiklikleri Kaydet',
                icon: Icons.check_rounded,
                loading: _savingProfile,
                onPressed: _savingProfile ? null : _saveProfile,
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ── 2. GİZLİLİK VE GÜVENLİK ─────────────────────────────────────────────────
  Widget _buildPrivacyTab(AppDataService data, GhostUserModel user) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SettingsGroup(
          title: 'Görünürlük',
          first: true,
          children: [
            _SwitchRow(
              title: 'Çevrimiçi',
              subtitle: 'Aramalar ve bildirimler gelir.',
              value: data.presence == 'online',
              onChanged: (val) {
                if (val) data.setPresence('online');
              },
            ),
            _SwitchRow(
              title: 'Meşgul',
              subtitle: 'Arama ve masaüstü bildirimi susar.',
              value: data.presence == 'busy',
              onChanged: (val) {
                if (val) data.setPresence('busy');
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: TextField(
                decoration: const InputDecoration(labelText: 'Özel durum'),
                controller: TextEditingController(text: data.currentUser.customStatus),
                onSubmitted: (value) => data.setCustomStatus(value, data.currentUser.activity),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                decoration: const InputDecoration(labelText: 'Ne yapıyorsun'),
                controller: TextEditingController(text: data.currentUser.activity),
                onSubmitted: (value) => data.setCustomStatus(data.currentUser.customStatus, value),
              ),
            ),
            AnimatedBuilder(
              animation: GhostErrorLog.instance,
              builder: (context, _) {
                final lines = GhostErrorLog.instance.items;
                if (lines.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: Text('Kayıtlı hata yok.',
                        style: TextStyle(color: AppColors.textMuted, fontSize: 12.5)),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final line in lines.take(6))
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 2, 16, 2),
                        child: Text(line,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                      ),
                  ],
                );
              },
            ),
            _SwitchRow(
              title: 'Görünmez',
              subtitle: 'Diğerlerine çevrimdışı görünürsün.',
              value: data.presence == 'invisible',
              onChanged: (val) {
                if (val) data.setPresence('invisible');
              },
            ),
          ],
        ),
        const _SettingsGroup(
          title: 'Şifreleme ve Mesajlar',
          children: [
            _SwitchRow(
              title: 'Uçtan uca şifreleme',
              subtitle: 'Mesajlar cihazında gönderilmeden önce şifrelenir.',
              value: true,
              trailingOverride: GhostChip(
                label: 'Her zaman açık',
                icon: Icons.lock_rounded,
                color: AppColors.successColor,
              ),
            ),
            _SwitchRow(
              title: 'Sunucu üyelerinden doğrudan mesaj',
              subtitle:
                  'Ortak sunucudaki kişiler sana özel mesaj yazabilir.',
              value: true,
              trailingOverride: GhostChip(
                label: 'Her zaman açık',
                icon: Icons.forum_outlined,
                color: AppColors.successColor,
              ),
            ),
          ],
        ),
        _SettingsGroup(
          title: 'Bağlantı Güvenliği',
          children: [
            _SwitchRow(
              title: 'Kötü amaçlı bağlantı koruması',
              subtitle:
                  'Sohbetteki bağlantıları tara ve güvenli olmayan URL\'ler için uyar',
              value: data.urlProtectionEnabled,
              onChanged: (val) => data.toggleUrlProtection(val),
            ),
          ],
        ),
        _SettingsGroup(
          title: 'Medya Koruması',
          children: [
            _SwitchRow(
              title: 'Ekran görüntüsü koruması',
              subtitle: 'Sohbet ekranında ekran görüntüsünü engelle',
              value: data.screenshotProtectionEnabled,
              onChanged: (val) => data.toggleScreenshotProtection(val),
            ),
            _SwitchRow(
              title: 'Görsel filigranı',
              subtitle: 'Gönderilen görsellere görünmez kullanıcı damgası ekle',
              value: data.watermarkingEnabled,
              onChanged: (val) => data.toggleWatermarking(val),
            ),
          ],
        ),
        _SettingsGroup(
          title: 'İçerik Filtresi ve Yapay Zeka Moderasyonu',
          children: [
            _SwitchRow(
              title: 'Yapay Zeka Destekli Aktif Moderasyon',
              subtitle:
                  'Spam, şiddet, kripto dolandırıcılığı ve sahte doğrulama botlarını ML + rapor analiziyle tespit et',
              value: data.aiModerationEnabled,
              onChanged: (val) => data.toggleAiModeration(val),
            ),
            _SwitchRow(
              title: 'Bot ve Spam Filtresi',
              subtitle: 'Şüpheli içerikleri ve bot hesaplarını otomatik gizle',
              value: data.spamFilterEnabled,
              onChanged: (val) => data.toggleSpamFilter(val),
            ),
          ],
        ),
        _SettingsGroup(
          title: 'Aramalar ve Davet Gizliliği',
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Aramalarda IP Adresini Koruma (Eşler Arası / P2P)',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'P2P seçeneğini "Hiç kimse" veya "Kişilerim" yaparak aramaları sunucu rölesi (Relay/SFU) üzerinden yönlendirebilir ve IP adresinizi gizleyebilirsiniz.',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final opt in const [
                        (CallP2PPolicy.nobody, 'Hiç kimse (IP Gizle)'),
                        (CallP2PPolicy.contacts, 'Kişilerim'),
                        (CallP2PPolicy.everyone, 'Herkes'),
                      ])
                        ChoiceChip(
                          label: Text(opt.$2),
                          selected: data.callP2PPolicy == opt.$1,
                          onSelected: (_) => data.setCallP2PPolicy(opt.$1),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: AppColors.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Grup ve Kanal Davetleri',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Tanımadığınız kişilerin sizi spam veya dolandırıcılık gruplarına eklemesini önlemek için davetleri kısıtlayın.',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final opt in const [
                        (GroupInvitePolicy.contacts, 'Kişilerim'),
                        (GroupInvitePolicy.nobody, 'Hiç kimse'),
                        (GroupInvitePolicy.everyone, 'Herkes'),
                      ])
                        ChoiceChip(
                          label: Text(opt.$2),
                          selected: data.groupInvitePolicy == opt.$1,
                          onSelected: (_) => data.setGroupInvitePolicy(opt.$1),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: AppColors.border),
            _SwitchRow(
              title: 'Geçici Sunucu Kuyruğu & Yerel Depolama (WhatsApp Modu)',
              subtitle:
                  'Teslim edilen mesajlar cihazdaki yerel veritabanında tutulur, sunucudaki geçici teslimat kuyruğundan silinir.',
              value: data.ephemeralDeliveryEnabled,
              onChanged: (val) => data.toggleEphemeralDelivery(val),
            ),
          ],
        ),
        _SettingsGroup(
          title: 'Kimlik Doğrulama ve Güvenlik',
          children: [
            GhostListTile(
              icon: Icons.security_rounded,
              title: 'İki faktörlü doğrulama',
              subtitle: 'TOTP kodu ile hesabını koru',
              trailing:
                  Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const MfaSetupPage()),
              ),
            ),
            GhostListTile(
              icon: Icons.devices_rounded,
              title: 'Cihazlar (Etkin Oturumlar)',
              subtitle:
                  'Hesabının açık olduğu cihazları gör ve tanımadıklarını anında sonlandır',
              trailing:
                  Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SessionsPage()),
              ),
            ),
            GhostListTile(
              icon: Icons.fingerprint_rounded,
              title: 'Biyometrik giriş',
              subtitle: 'Parmak izi veya yüz tanıma ile giriş yap',
              trailing:
                  Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const BiometricSetupPage()),
              ),
            ),
            GhostListTile(
              icon: Icons.policy_outlined,
              title: 'KVKK Aydınlatma, Açık Rıza ve Veri Hakları',
              subtitle:
                  'Aydınlatma metni, rızayı geri çekme, veri indirme, Madde 11 başvuru ve hesap silme',
              trailing:
                  Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const KvkkCompliancePage()),
              ),
            ),
            GhostListTile(
              icon: Icons.phonelink_lock_rounded,
              title: 'Çoklu cihaz E2EE anahtar eşitleme',
              subtitle:
                  'Şifreli mesajları hem telefon hem bilgisayarda okumak için anahtarını yedekle/yükle',
              trailing:
                  Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
              onTap: () => _showE2EEKeySyncDialog(context),
            ),
          ],
        ),
      ],
    );
  }

  // ── 3. GÖRÜNÜM ──────────────────────────────────────────────────────────────
  Widget _buildAppearanceTab(AppDataService data, GhostUserModel user) {
    final light = AppColors.isLightThemeName(data.selectedTheme);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const GhostSectionHeader(
            title: 'Tema', padding: EdgeInsets.fromLTRB(4, 0, 4, 8)),
        LayoutBuilder(
          builder: (context, c) {
            const spacing = AppSpacing.md;
            final cols = c.maxWidth >= 520 ? 2 : 1;
            final w = (c.maxWidth - spacing * (cols - 1)) / cols;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                for (final t in _themeOptions)
                  SizedBox(
                    width: w,
                    child: _ThemeSwatch(
                      option: t,
                      selected: AppColors.isLightThemeName(t.value) == light,
                      onTap: () => data.updateTheme(t.value),
                    ),
                  ),
              ],
            );
          },
        ),
        _SettingsGroup(
          title: AppL10n.instance.tr('Uygulama Dili', 'App Language'),
          children: [
            GhostListTile(
              icon: Icons.translate_rounded,
              title: 'Türkçe',
              subtitle: 'Varsayılan arayüz dili',
              selected: !AppL10n.instance.isEnglish,
              trailing: !AppL10n.instance.isEnglish
                  ? Icon(Icons.check_circle_rounded,
                      color: AppColors.accent, size: 20)
                  : null,
              onTap: () => AppL10n.instance.setLanguage('tr'),
            ),
            GhostListTile(
              icon: Icons.language_rounded,
              title: 'English',
              subtitle: 'International UI language (Take Off / Global)',
              selected: AppL10n.instance.isEnglish,
              trailing: AppL10n.instance.isEnglish
                  ? Icon(Icons.check_circle_rounded,
                      color: AppColors.accent, size: 20)
                  : null,
              onTap: () => AppL10n.instance.setLanguage('en'),
            ),
          ],
        ),
        _SettingsGroup(
          title: 'Sohbet Yazı Boyutu',
          padded: true,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Yazı boyutu',
                      style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600)),
                ),
                Text('${data.chatFontSize.toInt()} px',
                    style: TextStyle(
                        color: AppColors.accent,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600)),
              ],
            ),
            Slider(
              value: data.chatFontSize,
              min: 12.0,
              max: 20.0,
              divisions: 8,
              onChanged: data.setChatFontSize,
            ),
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: AppColors.surfaceAlt,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Text(
                'Örnek mesaj: GHOST CHAT ile her şey çok akıcı!',
                style: TextStyle(
                    color: AppColors.textPrimary, fontSize: data.chatFontSize),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ── 4. SES VE GÖRÜNTÜ ───────────────────────────────────────────────────────
  Widget _buildVoiceVideoTab(AppDataService data, GhostUserModel user) {
    Widget volume(String label, IconData icon, double value,
        ValueChanged<double> onChanged) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: AppColors.textSecondary),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(label,
                    style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600)),
              ),
              Text('%${value.round()}',
                  style:
                      TextStyle(color: AppColors.textSecondary, fontSize: 13)),
            ],
          ),
          Slider(value: value, max: 100, onChanged: onChanged),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SettingsGroup(
          title: 'Ses Seviyeleri',
          padded: true,
          first: true,
          children: [
            volume('Giriş sesi (mikrofon)', Icons.mic_none_rounded,
                data.micVolume, data.setMicVolume),
            const SizedBox(height: AppSpacing.sm),
            volume('Çıkış sesi (hoparlör)', Icons.volume_up_outlined,
                data.speakerVolume, data.setSpeakerVolume),
            const SizedBox(height: AppSpacing.md),
            Align(
              alignment: Alignment.centerLeft,
              child: GhostButton.secondary(
                label: _testingMic ? 'Mikrofon dinleniyor…' : 'Mikrofonu Test Et',
                icon: Icons.mic_rounded,
                compact: true,
                loading: _testingMic,
                onPressed: _testingMic ? null : _testMicrophone,
              ),
            ),
          ],
        ),
        _SettingsGroup(
          title: 'Ses İşleme',
          children: [
            _SwitchRow(
              title: 'Yankı engelleme',
              subtitle:
                  'Hoparlörden gelen sesin mikrofona yankılanmasını önler.',
              value: data.echoCancellation,
              onChanged: data.setEchoCancellation,
            ),
            _SwitchRow(
              title: 'Gürültü engelleme',
              subtitle:
                  'Klavye sesi ve ortam gürültüsünü filtreler. Sonraki odaya girişte uygulanır.',
              value: data.noiseSuppression,
              onChanged: data.setNoiseSuppression,
            ),
            _SwitchRow(
              title: 'Otomatik ses kazancı',
              subtitle: 'Ses seviyeni otomatik olarak dengeler.',
              value: data.autoGain,
              onChanged: data.setAutoGain,
            ),
          ],
        ),
        AnimatedBuilder(
          animation: MediaCodecOptimizer.instance,
          builder: (context, _) {
            final codecOpt = MediaCodecOptimizer.instance;
            return _SettingsGroup(
              title: 'Medya Motoru (Opus / AV1 / VP9 / VP8 / AI)',
              children: [
                _SwitchRow(
                  title: 'Opus Düşük Gecikme + FEC/DTX',
                  subtitle:
                      'Sesli sohbetlerde 10ms paketleme, paket kaybı onarımı ve sessizlikte bant tasarrufu.',
                  value: codecOpt.opusLowLatency,
                  onChanged: codecOpt.setOpusLowLatency,
                ),
                _SwitchRow(
                  title: 'AI Gürültü Engelleme (Krisp / RNNoise Modu)',
                  subtitle:
                      'Derin öğrenme tabanlı arka plan klavye, fan ve ortam gürültüsü bastırma.',
                  value: codecOpt.aiNoiseSuppression,
                  onChanged: codecOpt.setAiNoiseSuppression,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Tercih Edilen Video & Ekran Paylaşımı Kodeki',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final opt in const [
                            (PreferredVideoCodec.av1, 'AV1 (En yüksek verimlilik)'),
                            (PreferredVideoCodec.vp9, 'VP9 (Dengeli)'),
                            (PreferredVideoCodec.vp8, 'VP8 (Maksimum uyumluluk)'),
                          ])
                            ChoiceChip(
                              label: Text(opt.$2),
                              selected: codecOpt.preferredVideoCodec == opt.$1,
                              onSelected: (_) =>
                                  codecOpt.setPreferredVideoCodec(opt.$1),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  // ── 5. BİLDİRİMLER ──────────────────────────────────────────────────────────
  Widget _buildNotificationsTab(AppDataService data, GhostUserModel user) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SettingsGroup(
          title: 'Bildirimler',
          first: true,
          children: [
            _SwitchRow(
              title: 'Masaüstü bildirimleri',
              subtitle: 'Yeni mesaj ve arama bildirimlerini göster.',
              value: data.desktopNotifications,
              onChanged: (v) => data.toggleNotifications(v),
            ),
            _SwitchRow(
              title: 'Mesaj sesi',
              subtitle: 'Gelen her mesaj için bildirim sesi çal.',
              value: data.messageSounds,
              onChanged: data.setMessageSounds,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        Align(
          alignment: Alignment.centerLeft,
          child: GhostButton.secondary(
            label: 'Test Bildirimi Gönder',
            icon: Icons.notifications_active_outlined,
            compact: true,
            onPressed: () {
              DesktopNotificationService.showNotification(
                title: 'GHOST Bot',
                body: 'Bildirimler sorunsuz çalışıyor.',
              );
            },
          ),
        ),
      ],
    );
  }

  // ── 6. KISAYOLLAR VE SİSTEM ─────────────────────────────────────────────────
  Future<void> _testMicrophone() async {
    _update(() => _testingMic = true);
    final ok = await WebRTCService.probeMicrophone();
    if (!mounted) return;
    _update(() => _testingMic = false);
    showGhostToast(
      context,
      ok ? 'Mikrofon açıldı ve hemen serbest bırakıldı.' : 'Mikrofon açılamadı.',
      type: ok ? GhostToastType.success : GhostToastType.error,
    );
  }

  Widget _buildKeybindsTab(AppDataService data, GhostUserModel user) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SettingsGroup(
          title: 'Klavye Kısayolları',
          description: 'GHOST CHAT odaktayken sunucu ekranında çalışır.',
          first: true,
          children: [
            _SwitchRow(
              title: 'Bas-konuş',
              subtitle: 'Alt + Boşluk basılıyken mikrofon açılır.',
              value: data.pushToTalk,
              onChanged: data.setPushToTalk,
            ),
            _KeybindRow(
              action: 'Bas-konuş',
              keys: ['Alt', 'Boşluk'],
            ),
            _KeybindRow(
                action: 'Mikrofonu aç / kapat', keys: ['Ctrl', 'Shift', 'M']),
            _KeybindRow(action: 'Sağırlaştır', keys: ['Ctrl', 'Shift', 'D']),
          ],
        ),
        _SettingsGroup(
          title: 'Pencere',
          padded: true,
          children: [
            Text(
              'Pencereyi arka plana alır. Bildirimler gelmeye devam eder.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: AppSpacing.md),
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  GhostButton.secondary(
                    label: 'Arka plana al',
                    icon: Icons.vertical_align_bottom_rounded,
                    compact: true,
                    onPressed: () =>
                        DesktopTrayService.instance.minimizeToTray(),
                  ),
                  GhostButton.secondary(
                    label: 'Uygulamadan çık',
                    icon: Icons.close_rounded,
                    compact: true,
                    onPressed: () => DesktopTrayService.instance.quit(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ── 7. GHOST GUARD ──────────────────────────────────────────────────────────
  Widget _buildGhostGuardSection() {
    return AnimatedBuilder(
      animation: GhostGuardService.instance,
      builder: (context, _) {
        final guard = GhostGuardService.instance;
        final active = guard.isShieldActive;
        final color = active ? AppColors.successColor : AppColors.errorColor;
        return GhostCard(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: color.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Icon(
                  active ? Icons.shield_rounded : Icons.gpp_bad_outlined,
                  color: color,
                  size: 24,
                ),
              ),
              const SizedBox(width: AppSpacing.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            'Güvenlik kalkanı',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        GhostChip(
                            label: active ? 'Aktif' : 'Devre dışı',
                            color: color),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Şifreli mesajlar, bağlantı taraması ve hız sınırlama canlı olarak izlenir.',
                      style: TextStyle(
                          color: AppColors.textSecondary, fontSize: 13),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Switch(
                value: active,
                onChanged: (v) => guard.toggleShield(v),
              ),
            ],
          ),
        );
      },
    );
  }

  // ── 8. TANITIM TURU ─────────────────────────────────────────────────────────
  Widget _buildIntroTourCard(BuildContext context) {
    return _ActionCard(
      icon: Icons.explore_outlined,
      title: 'Tanıtım turunu başlat',
      description:
          'Gizlilik, sesli görüşme ve sunucu özelliklerini adım adım öğren.',
      action: GhostButton(
        label: 'Turu Başlat',
        compact: true,
        onPressed: () {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const IntroView()),
          );
        },
      ),
    );
  }

  // ── 10. YÖNETİCİ PANELİ ─────────────────────────────────────────────────────
  Widget _buildAdminSection() {
    return _ActionCard(
      icon: Icons.admin_panel_settings_outlined,
      title: 'Yönetici konsolu',
      description:
          'Kullanıcı yasaklama, rozet yönetimi ve güvenlik kayıtları. Yönetici şifresi gerekir.',
      action: GhostButton.secondary(
        label: 'Giriş Yap',
        icon: Icons.lock_open_rounded,
        compact: true,
        onPressed: () => AdminPanelView.openWithAuth(context),
      ),
    );
  }

  // ── 12. MARKET ──────────────────────────────────────────────────────────────
  Widget _buildMarketNavCard(BuildContext context) {
    return _ActionCard(
      icon: Icons.lock_clock_outlined,
      title: 'Market (Çok Yakında)',
      description:
          'GHOSTECH Dijital Market ve Özelleştirme Altyapısı v2.6 sürümünde sizlerle olacaktır.',
      action: GhostButton.secondary(
        label: 'Kilitli · Yakında',
        icon: Icons.lock_rounded,
        compact: true,
        onPressed: () => showGhostStoreComingSoonDialog(context),
      ),
    );
  }

  // ── 13. ENVANTER ────────────────────────────────────────────────────────────
  Widget _buildInventoryNavCard(BuildContext context) {
    return _ActionCard(
      icon: Icons.inventory_2_outlined,
      title: 'Envanterim',
      description: 'Sahip olduğun öğeleri gör, kuşan veya çıkar.',
      action: GhostButton(
        label: 'Envanteri Aç',
        icon: Icons.arrow_forward_rounded,
        compact: true,
        onPressed: () {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const InventoryPage()),
          );
        },
      ),
    );
  }

  // ── 11. HAKKINDA ────────────────────────────────────────────────────────────
  Widget _buildAboutTab() {
    final osName = kIsWeb
        ? 'Web Tarayıcı'
        : Platform.isLinux
            ? 'Linux'
            : Platform.isWindows
                ? 'Windows'
                : Platform.operatingSystem;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SettingsGroup(
          title: 'Uygulama',
          first: true,
          children: [
            const _FieldRow(
                label: 'Uygulama', value: 'GHOST CHAT', inline: true),
            const _FieldRow(label: 'Sürüm', value: '1.0.0+7', inline: true),
            _FieldRow(label: 'İşletim sistemi', value: osName, inline: true),
            const _FieldRow(
                label: 'Şifreleme',
                value: 'X25519 + AES-256-GCM (E2EE)',
                inline: true),
          ],
        ),
        _SettingsGroup(
          title: 'Resmi Bağlantılar & Yasal Metinler',
          children: [
            GhostListTile(
              icon: Icons.public_rounded,
              title: 'Resmi Web Sitesi',
              subtitle: AppL10n.websiteUrl,
              trailing:
                  Icon(Icons.open_in_new_rounded, color: AppColors.textMuted, size: 18),
              onTap: () => _launchExternalUrl(AppL10n.websiteUrl),
            ),
            GhostListTile(
              icon: Icons.privacy_tip_outlined,
              title: 'Gizlilik Politikası (Privacy Policy)',
              subtitle: 'Veri işleme ve sıfır-güven gizlilik ilkeleri',
              trailing:
                  Icon(Icons.open_in_new_rounded, color: AppColors.textMuted, size: 18),
              onTap: () => _launchExternalUrl(AppL10n.privacyUrl),
            ),
            GhostListTile(
              icon: Icons.gavel_rounded,
              title: 'Kullanım Koşulları (Terms of Service)',
              subtitle: 'Topluluk kuralları ve hizmet şartları',
              trailing:
                  Icon(Icons.open_in_new_rounded, color: AppColors.textMuted, size: 18),
              onTap: () => _launchExternalUrl(AppL10n.termsUrl),
            ),
            GhostListTile(
              icon: Icons.verified_user_outlined,
              title: 'KVKK Aydınlatma Metni',
              subtitle: '6698 sayılı KVKK kapsamında haklarınız',
              trailing:
                  Icon(Icons.open_in_new_rounded, color: AppColors.textMuted, size: 18),
              onTap: () => _launchExternalUrl(AppL10n.kvkkUrl),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _launchExternalUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  void _showE2EEKeySyncDialog(BuildContext context) {
    final passCtrl = TextEditingController();
    bool busy = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDs) => AlertDialog(
          title: const Text('Çoklu Cihaz E2EE Anahtar Eşitleme'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Kurtarma parolanız cihazınızda PBKDF2-SHA256 (100.000 iterasyon) ile türetilir ve anahtarınız AES-256-GCM ile şifrelenir. Sunucu parolanızı veya ham anahtarınızı asla göremez.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                GhostTextField(
                  controller: passCtrl,
                  label: 'Kurtarma parolası (en az 6 karakter)',
                  hint: '••••••••',
                  obscure: true,
                  prefixIcon: Icons.vpn_key_outlined,
                  enabled: !busy,
                ),
              ],
            ),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          actions: [
            GhostButton.ghost(
              label: 'Kapat',
              compact: true,
              onPressed: busy ? null : () => Navigator.pop(ctx),
            ),
            GhostButton.secondary(
              label: 'Yedeği Bu Cihaza Yükle',
              compact: true,
              loading: busy,
              onPressed: busy
                  ? null
                  : () async {
                      setDs(() => busy = true);
                      try {
                        await E2EEService.instance
                            .restoreIdentityKey(passCtrl.text);
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        if (context.mounted) {
                          showGhostToast(
                            context,
                            'Şifreleme anahtarı bu cihaza başarıyla eşitlendi!',
                            type: GhostToastType.success,
                          );
                        }
                      } catch (e) {
                        if (ctx.mounted) setDs(() => busy = false);
                        if (context.mounted) {
                          showGhostToast(context, '$e',
                              type: GhostToastType.error);
                        }
                      }
                    },
            ),
            GhostButton(
              label: 'Buluta Şifreli Yedekle',
              compact: true,
              loading: busy,
              onPressed: busy
                  ? null
                  : () async {
                      setDs(() => busy = true);
                      try {
                        await E2EEService.instance
                            .backupIdentityKey(passCtrl.text);
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        if (context.mounted) {
                          showGhostToast(
                            context,
                            'Anahtar uçtan uca şifrelenerek yedeklendi!',
                            type: GhostToastType.success,
                          );
                        }
                      } catch (e) {
                        if (ctx.mounted) setDs(() => busy = false);
                        if (context.mounted) {
                          showGhostToast(context, '$e',
                              type: GhostToastType.error);
                        }
                      }
                    },
            ),
          ],
        ),
      ),
    ).whenComplete(() {
      Future.delayed(const Duration(milliseconds: 300), passCtrl.dispose);
    });
  }

  void _showDeleteAccountDialog(BuildContext context, GhostUserModel user) {
    final pwdCtrl = TextEditingController();
    bool deleting = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDs) => AlertDialog(
          title: const Text('Hesabı Kalıcı Olarak Sil'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Bu işlem geri alınamaz. Profiliniz (@${user.username}), gönderileriniz, MFA ayarlarınız ve şifreli anahtar yedekleriniz kalıcı olarak silinecektir.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13.5,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                GhostTextField(
                  controller: pwdCtrl,
                  label: 'Onay için hesap şifreniz (varsa)',
                  hint: '••••••••',
                  obscure: true,
                  prefixIcon: Icons.lock_outline_rounded,
                  enabled: !deleting,
                ),
              ],
            ),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          actions: [
            GhostButton.ghost(
              label: 'Vazgeç',
              compact: true,
              onPressed: deleting ? null : () => Navigator.pop(ctx),
            ),
            GhostButton.danger(
              label: 'Kalıcı Olarak Sil',
              icon: Icons.delete_forever_rounded,
              compact: true,
              loading: deleting,
              onPressed: deleting
                  ? null
                  : () async {
                      setDs(() => deleting = true);
                      try {
                        await FirebaseAuthRestService.deleteAccountPermanently(
                          uid: user.uid,
                          email: user.email,
                          password: pwdCtrl.text.trim().isEmpty
                              ? null
                              : pwdCtrl.text,
                        );
                        AppDataService.instance.logout();
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        if (!context.mounted) return;
                        Navigator.of(context).pushAndRemoveUntil(
                          MaterialPageRoute(builder: (_) => const LoginPage()),
                          (route) => false,
                        );
                      } catch (e) {
                        if (ctx.mounted) setDs(() => deleting = false);
                        if (context.mounted) {
                          showGhostToast(
                            context,
                            e.toString().replaceAll('Exception: ', ''),
                            type: GhostToastType.error,
                          );
                        }
                      }
                    },
            ),
          ],
        ),
      ),
    ).whenComplete(() {
      Future.delayed(const Duration(milliseconds: 300), pwdCtrl.dispose);
    });
  }

  // ──────────────────────────── HESAP DEĞİŞTİR ─────────────────────────────
  void _showAccountSwitchDialog(BuildContext context, AppDataService data) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hesap Değiştir'),
        contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        content: SizedBox(
          width: 380,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (data.savedAccounts.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text('Kayıtlı başka hesap yok.',
                        style: TextStyle(color: AppColors.textSecondary)),
                  )
                else
                  ...data.savedAccounts.map((account) {
                    final isCurrent = account.uid == data.currentUser.uid;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: GhostListTile(
                        dense: true,
                        selected: isCurrent,
                        leading: GhostAvatar(
                          imageUrl: account.profileImageUrl,
                          name: account.fullName,
                          size: 36,
                        ),
                        title: account.fullName,
                        subtitle: '@${account.username}',
                        trailing: isCurrent
                            ? Icon(Icons.check_circle_rounded,
                                color: AppColors.accent, size: 20)
                            : null,
                        onTap: () {
                          if (!isCurrent) {
                            data.switchAccount(account);
                            Navigator.pop(ctx);
                            showGhostToast(context,
                                '${account.fullName} hesabına geçildi.',
                                type: GhostToastType.success);
                          }
                        },
                      ),
                    );
                  }),
                Divider(color: AppColors.border, height: 16),
                GhostListTile(
                  dense: true,
                  icon: Icons.person_add_alt_1_outlined,
                  title: 'Başka bir hesapla giriş yap',
                  onTap: () {
                    Navigator.pop(ctx);
                    Navigator.of(context).pushAndRemoveUntil(
                      MaterialPageRoute(
                          builder: (context) => const LoginPage()),
                      (route) => false,
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        actions: [
          GhostButton.ghost(
              label: 'Kapat',
              compact: true,
              onPressed: () => Navigator.pop(ctx)),
        ],
      ),
    );
  }
}

// =====================================================================
// YARDIMCI BİLEŞENLER
// =====================================================================

/// Mobilde itilen bölüm sayfası.
class _SettingsSectionPage extends StatelessWidget {
  final String title;
  final Listenable listenable;
  final WidgetBuilder builder;

  const _SettingsSectionPage({
    required this.title,
    required this.listenable,
    required this.builder,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        top: false,
        child: AnimatedBuilder(
          animation: listenable,
          builder: (ctx, _) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            child: builder(ctx),
          ),
        ),
      ),
    );
  }
}

/// Başlıklı ayar grubu: başlık + açıklama + kart içinde satırlar.
class _SettingsGroup extends StatelessWidget {
  final String title;
  final String? description;
  final List<Widget> children;

  /// true ise çocuklar tek bir dolgulu alan içinde, ayırıcısız çizilir
  /// (form alanları için). false ise her çocuk arasına ayırıcı eklenir.
  final bool padded;
  final bool first;

  const _SettingsGroup({
    required this.title,
    required this.children,
    this.description,
    this.padded = false,
    this.first = false,
  });

  @override
  Widget build(BuildContext context) {
    final List<Widget> rows;
    if (padded) {
      rows = children;
    } else {
      rows = [];
      for (var i = 0; i < children.length; i++) {
        if (i > 0) {
          rows.add(Divider(
              color: AppColors.border, height: 1, indent: 16, endIndent: 16));
        }
        rows.add(children[i]);
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GhostSectionHeader(
          title: title,
          padding: EdgeInsets.fromLTRB(
              4, first ? 0 : 24, 4, description == null ? 8 : 4),
        ),
        if (description != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
            child: Text(
              description!,
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
          ),
        GhostCard(
          padding:
              padded ? const EdgeInsets.all(AppSpacing.lg) : EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: rows,
          ),
        ),
      ],
    );
  }
}

/// Başlık + açıklama + anahtar satırı. [onChanged] null ise yalnızca
/// bilgi amaçlı (değiştirilemez) gösterilir.
class _SwitchRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget? trailingOverride;

  const _SwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    this.onChanged,
    this.trailingOverride,
  });

  @override
  Widget build(BuildContext context) {
    final interactive = onChanged != null && trailingOverride == null;
    return InkWell(
      onTap: interactive ? () => onChanged!(!value) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AppL10n.of(context).s(title),
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    AppL10n.of(context).s(subtitle),
                    style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12.5,
                        height: 1.35),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.lg),
            trailingOverride ?? Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

/// Etiket / değer satırı, isteğe bağlı eylem butonu.
class _FieldRow extends StatelessWidget {
  final String label;
  final String value;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// true: etiket solda, değer sağda tek satır.
  final bool inline;

  const _FieldRow({
    required this.label,
    required this.value,
    this.actionLabel,
    this.onAction,
    this.inline = false,
  });

  @override
  Widget build(BuildContext context) {
    if (inline) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Text(label,
                style:
                    TextStyle(color: AppColors.textSecondary, fontSize: 13.5)),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.right,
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: TextStyle(
                        color: AppColors.textSecondary, fontSize: 12.5)),
                const SizedBox(height: 3),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(width: AppSpacing.md),
            GhostButton.secondary(
                label: actionLabel!, compact: true, onPressed: onAction),
          ],
        ],
      ),
    );
  }
}

/// Klavye kısayolu satırı.
class _KeybindRow extends StatelessWidget {
  final String action;
  final List<String> keys;
  const _KeybindRow({required this.action, required this.keys});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: Text(action,
                style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500)),
          ),
          const SizedBox(width: AppSpacing.md),
          Wrap(
            spacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (var i = 0; i < keys.length; i++) ...[
                if (i > 0)
                  Text('+',
                      style:
                          TextStyle(color: AppColors.textMuted, fontSize: 12)),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceAlt,
                    borderRadius: BorderRadius.circular(6),
                    border: Border(
                      top: BorderSide(color: AppColors.border),
                      left: BorderSide(color: AppColors.border),
                      right: BorderSide(color: AppColors.border),
                      bottom: BorderSide(color: AppColors.border, width: 2),
                    ),
                  ),
                  child: Text(
                    keys[i],
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// İkon + başlık + açıklama + eylem butonu içeren kart.
class _ActionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final Widget action;

  const _ActionCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.action,
  });

  @override
  Widget build(BuildContext context) {
    return GhostCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: LayoutBuilder(
        builder: (context, c) {
          final narrow = c.maxWidth < 420;
          final info = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.accentSoft,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Icon(icon, color: AppColors.accent, size: 22),
              ),
              const SizedBox(width: AppSpacing.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text(description,
                        style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 13,
                            height: 1.4)),
                  ],
                ),
              ),
            ],
          );
          if (narrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                info,
                const SizedBox(height: AppSpacing.lg),
                Align(alignment: Alignment.centerRight, child: action),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: info),
              const SizedBox(width: AppSpacing.lg),
              action,
            ],
          );
        },
      ),
    );
  }
}

/// Tema önizleme kartı: mini arayüz çizimi + ad.
class _ThemeSwatch extends StatelessWidget {
  final _ThemeOption option;
  final bool selected;
  final VoidCallback onTap;

  const _ThemeSwatch(
      {required this.option, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = option;
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        side: BorderSide(
          color: selected ? AppColors.accent : AppColors.border,
          width: selected ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Mini arayüz önizlemesi
              AspectRatio(
                aspectRatio: 16 / 10,
                child: Container(
                  decoration: BoxDecoration(
                    color: t.bg,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    border: Border.all(color: t.card),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        width: 18,
                        color: t.surface,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          children: [
                            _dot(t.accent, 8),
                            const SizedBox(height: 4),
                            _dot(t.card, 8),
                            const SizedBox(height: 4),
                            _dot(t.card, 8),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _bar(t.text.withOpacity(0.85), 0.45, 4),
                              const SizedBox(height: 6),
                              _bubble(t.card, Alignment.centerLeft, 0.6),
                              const SizedBox(height: 4),
                              _bubble(t.accent, Alignment.centerRight, 0.5),
                              const Spacer(),
                              Container(
                                height: 8,
                                decoration: BoxDecoration(
                                  color: t.surface,
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(color: t.card),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  children: [
                    Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                          color: t.accent, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        t.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (selected)
                      Icon(Icons.check_circle_rounded,
                          size: 18, color: AppColors.accent),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 2, 4, 4),
                child: Text(
                  t.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppColors.textMuted, fontSize: 11.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _dot(Color c, double s) => Container(
        width: s,
        height: s,
        decoration:
            BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)),
      );

  static Widget _bar(Color c, double widthFactor, double h) =>
      FractionallySizedBox(
        widthFactor: widthFactor,
        child: Container(
          height: h,
          decoration:
              BoxDecoration(color: c, borderRadius: BorderRadius.circular(2)),
        ),
      );

  static Widget _bubble(Color c, Alignment a, double widthFactor) => Align(
        alignment: a,
        child: FractionallySizedBox(
          widthFactor: widthFactor,
          child: Container(
            height: 9,
            decoration:
                BoxDecoration(color: c, borderRadius: BorderRadius.circular(4)),
          ),
        ),
      );
}
