import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/desktop_notification_service.dart';
import '../../../../core/services/firebase_auth_rest_service.dart';
import '../../../../core/services/ghost_guard_service.dart';
import '../../../auth/presentation/pages/login_page.dart';
import '../../../../core/widgets/ghost_donation_dialog.dart';
import '../../../admin/presentation/pages/admin_panel_view.dart';
import 'intro_view.dart';

class SettingsView extends StatefulWidget {
  const SettingsView({super.key});

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  final _fullNameCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  final _bioCtrl = TextEditingController();

  final _currentPasswordCtrl = TextEditingController();
  final _newPasswordCtrl = TextEditingController();

  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _savingProfile = false;
  bool _changingPassword = false;

  @override
  void initState() {
    super.initState();
    final user = AppDataService.instance.currentUser;
    _fullNameCtrl.text = user.fullName;
    _usernameCtrl.text = user.username;
    _bioCtrl.text = user.bio;
  }

  @override
  void dispose() {
    _fullNameCtrl.dispose();
    _usernameCtrl.dispose();
    _bioCtrl.dispose();
    _currentPasswordCtrl.dispose();
    _newPasswordCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveProfile() async {
    final fullName = _fullNameCtrl.text.trim();
    final username = _usernameCtrl.text.trim();
    final bio = _bioCtrl.text.trim();

    if (fullName.isEmpty || username.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ad ve kullanıcı adı boş bırakılamaz.')),
      );
      return;
    }

    setState(() => _savingProfile = true);
    try {
      AppDataService.instance.updateProfile(
        fullName: fullName,
        username: username,
        bio: bio,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ Profil başarıyla güncellendi!'),
            backgroundColor: AppColors.primaryNeonPurple,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Hata: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingProfile = false);
    }
  }

  Future<void> _changePassword() async {
    final currentPassword = _currentPasswordCtrl.text;
    final newPassword = _newPasswordCtrl.text;

    if (currentPassword.isEmpty || newPassword.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Lütfen her iki alanı da doldurun.')),
      );
      return;
    }
    if (newPassword.length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Yeni şifre en az 6 karakter olmalıdır.')),
      );
      return;
    }

    setState(() => _changingPassword = true);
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

      _currentPasswordCtrl.clear();
      _newPasswordCtrl.clear();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('🔐 Şifre başarıyla değiştirildi!'),
            backgroundColor: AppColors.primaryNeonPurple,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        final errText = e.toString().replaceFirst('Exception: ', '');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(errText),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _changingPassword = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final user = data.currentUser;
        final osName = kIsWeb
            ? 'Web Browser'
            : Platform.isLinux
                ? '🐧 Linux Desktop (X11 / Wayland)'
                : Platform.isWindows
                    ? '🪟 Windows Desktop (Win32 / DirectX)'
                    : Platform.operatingSystem;

        return Scaffold(
          backgroundColor: AppColors.backgroundColor,
          body: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ayarlar',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primaryText,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Hesap yönetimi, masaüstü görünümü ve sistem seçenekleri',
                  style: TextStyle(color: AppColors.secondaryText, fontSize: 13),
                ),
                const SizedBox(height: 24),

                // Aktif Hesap Kartı
                _buildSectionTitle('👤 Aktif Hesap'),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceColor,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: AppColors.primaryNeonPurple.withOpacity(0.3)),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 24,
                        backgroundColor: AppColors.primaryNeonPurple,
                        child: Text(
                          user.fullName.isNotEmpty
                              ? user.fullName.substring(0, 1)
                              : 'G',
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 18),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.fullName,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16),
                            ),
                            Text(
                              '@${user.username} · ${user.email}',
                              style: TextStyle(
                                  color: AppColors.hintText, fontSize: 12),
                            ),
                            if (user.bio.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                user.bio,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: AppColors.secondaryText,
                                    fontSize: 12),
                              ),
                            ],
                          ],
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _showAccountSwitchDialog(context, data),
                        icon: const Icon(Icons.switch_account_rounded, size: 16),
                        label: const Text('Hesap Değiştir'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.lightNeonPurple,
                          side: BorderSide(
                              color: AppColors.primaryNeonPurple),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // Profil Düzenle
                _buildSectionTitle('✏️ Profil Düzenle'),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceColor,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: AppColors.primaryNeonPurple.withOpacity(0.3)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildTextField(
                        controller: _fullNameCtrl,
                        label: 'Ad Soyad',
                        hint: 'Görünen adınız',
                        icon: Icons.person_outline,
                      ),
                      const SizedBox(height: 12),
                      _buildTextField(
                        controller: _usernameCtrl,
                        label: 'Kullanıcı Adı',
                        hint: 'örn: hayalet42',
                        icon: Icons.alternate_email,
                      ),
                      const SizedBox(height: 12),
                      _buildTextField(
                        controller: _bioCtrl,
                        label: 'Bio',
                        hint: 'Kendinizden kısaca bahsedin...',
                        icon: Icons.info_outline,
                        maxLines: 3,
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: _savingProfile ? null : _saveProfile,
                          icon: _savingProfile
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.save_rounded, size: 18),
                          label: const Text('Kaydet'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primaryNeonPurple,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // Şifre Değiştir
                _buildSectionTitle('🔐 Şifre Değiştir'),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceColor,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: AppColors.primaryNeonPurple.withOpacity(0.3)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Şifrenizi değiştirmek için mevcut şifrenizi girin.',
                        style: TextStyle(
                            color: AppColors.secondaryText, fontSize: 12),
                      ),
                      const SizedBox(height: 12),
                      _buildPasswordField(
                        controller: _currentPasswordCtrl,
                        label: 'Mevcut Şifre',
                        obscure: _obscureCurrent,
                        onToggle: () =>
                            setState(() => _obscureCurrent = !_obscureCurrent),
                      ),
                      const SizedBox(height: 12),
                      _buildPasswordField(
                        controller: _newPasswordCtrl,
                        label: 'Yeni Şifre',
                        obscure: _obscureNew,
                        onToggle: () =>
                            setState(() => _obscureNew = !_obscureNew),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed:
                              _changingPassword ? null : _changePassword,
                          icon: _changingPassword
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.lock_reset_rounded, size: 18),
                          label: const Text('Şifreyi Değiştir'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor:
                                Colors.deepOrange.withOpacity(0.8),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // Theme Settings Card
                _buildSectionTitle('🎨 Görünüm & Tema'),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceColor,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white.withOpacity(0.06)),
                  ),
                  child: Column(
                    children: [
                      _buildThemeOption(
                        context,
                        title: 'Gündüz (Açık) Modu ☀️',
                        subtitle: 'Aydınlık, ferah ve yüksek kontrastlı modern arayüz',
                        color: Colors.amberAccent,
                        selected: data.selectedTheme == 'Gündüz Modu',
                        onSelect: () => data.updateTheme('Gündüz Modu'),
                      ),
                      Divider(color: AppColors.lightGray, height: 16),
                      _buildThemeOption(
                        context,
                        title: 'Hayalet Moru (Varsayılan Neon) 🌙',
                        subtitle: 'Karanlık mor ve eflatun ışıltılı neon tema',
                        color: AppColors.primaryNeonPurple,
                        selected: data.selectedTheme == 'Neon Mor',
                        onSelect: () => data.updateTheme('Neon Mor'),
                      ),
                      Divider(color: AppColors.lightGray, height: 16),
                      _buildThemeOption(
                        context,
                        title: 'AMOLED Saf Siyah 🖤',
                        subtitle: 'OLED ekranlar için sıfır güç tüketen derin siyah',
                        color: Colors.deepPurpleAccent,
                        selected: data.selectedTheme == 'AMOLED',
                        onSelect: () => data.updateTheme('AMOLED'),
                      ),
                      Divider(color: AppColors.lightGray, height: 16),
                      _buildThemeOption(
                        context,
                        title: 'Siber Mavi 🌐',
                        subtitle: 'Tron tarzı siber mavi ve turkuaz vurgular',
                        color: Colors.cyanAccent,
                        selected: data.selectedTheme == 'Siber Mavi',
                        onSelect: () => data.updateTheme('Siber Mavi'),
                      ),
                      Divider(color: AppColors.lightGray, height: 16),
                      _buildThemeOption(
                        context,
                        title: 'Matrix Zümrüt 💚',
                        subtitle: 'Karanlık terminal yeşili ve siber güvenlik estetiği',
                        color: Colors.greenAccent,
                        selected: data.selectedTheme == 'Matrix Zümrüt',
                        onSelect: () => data.updateTheme('Matrix Zümrüt'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // GHOST Guard Siber Güvenlik Kalkanı
                _buildGhostGuardSection(),
                const SizedBox(height: 24),

                // Uygulama Tanıtım Turu Kartı
                _buildIntroTourCard(context),
                const SizedBox(height: 24),

                // Privacy & Ghost Mode Card
                _buildSectionTitle('🛡️ Gizlilik & Hayalet Modu'),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceColor,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Hayalet Görünmezlik Modu (Stealth)',
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          'Açık olduğunda diğer kullanıcılara çevrimdışı görünürsün.',
                          style: TextStyle(
                              color: AppColors.secondaryText, fontSize: 12),
                        ),
                        activeTrackColor: AppColors.primaryNeonPurple,
                        value: data.stealthMode,
                        onChanged: (val) => data.toggleStealthMode(val),
                      ),
                      Divider(color: AppColors.lightGray, height: 16),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Masaüstü Bildirimleri',
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          'Yeni mesaj veya etkileşim geldiğinde bildirim al.',
                          style: TextStyle(
                              color: AppColors.secondaryText, fontSize: 12),
                        ),
                        activeTrackColor: AppColors.primaryNeonPurple,
                        value: data.desktopNotifications,
                        onChanged: (val) => data.toggleNotifications(val),
                      ),
                      if (data.desktopNotifications) ...[
                        Divider(color: AppColors.lightGray, height: 1),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 10),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Masaüstü Entegrasyon Testi:',
                                style: TextStyle(
                                    color: AppColors.secondaryText,
                                    fontSize: 13),
                              ),
                              OutlinedButton.icon(
                                onPressed: () async {
                                  await DesktopNotificationService.showNotification(
                                    title: '👻 Ghost Chat',
                                    body:
                                        'Masaüstü bildirimleri sisteminizde başarıyla çalışıyor!',
                                  );
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                            '🔔 Test bildirimi sisteme iletildi!'),
                                        backgroundColor:
                                            AppColors.primaryNeonPurple,
                                        duration: Duration(seconds: 2),
                                      ),
                                    );
                                  }
                                },
                                icon: Icon(
                                    Icons.notifications_active_outlined,
                                    size: 16,
                                    color: AppColors.lightNeonPurple),
                                label: Text('Test Bildirimi Gönder',
                                    style: TextStyle(
                                        color: AppColors.lightNeonPurple,
                                        fontSize: 12)),
                                style: OutlinedButton.styleFrom(
                                  side: BorderSide(
                                      color: AppColors.primaryNeonPurple),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // 🛡️ Süper Yönetici Paneli (Şifreli Sm107138uu)
                _buildSectionTitle('👑 Sistem Yönetimi'),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.deepPurple.shade900.withOpacity(0.4),
                        Colors.black54,
                      ],
                    ),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.amberAccent.withOpacity(0.4)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.amberAccent.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.admin_panel_settings_rounded, color: Colors.amberAccent, size: 28),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Text(
                                  'Süper Yönetici Paneli',
                                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.redAccent.withOpacity(0.2),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: Colors.redAccent.withOpacity(0.5)),
                                  ),
                                  child: const Text('ŞİFRELİ', style: TextStyle(color: Colors.redAccent, fontSize: 9, fontWeight: FontWeight.bold)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Kullanıcı banlama/açma, mavi tik ve rozet verme yetkileri.',
                              style: TextStyle(color: AppColors.secondaryText, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        onPressed: () => AdminPanelView.openWithAuth(context),
                        icon: const Icon(Icons.key_rounded, size: 16),
                        label: const Text('Giriş Yap'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.amber.shade700,
                          foregroundColor: Colors.black,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                const GhostDonationCard(),
                const SizedBox(height: 24),

                // Logout Button
                Center(
                  child: ElevatedButton.icon(
                    onPressed: () {
                      data.logout();
                      Navigator.of(context).pushAndRemoveUntil(
                        MaterialPageRoute(builder: (context) => const LoginPage()),
                        (route) => false,
                      );
                    },
                    icon: const Icon(Icons.logout, size: 18),
                    label: const Text('Oturumu Kapat'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.redAccent.withOpacity(0.2),
                      foregroundColor: Colors.redAccent,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 24, vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: Colors.redAccent),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 40),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    int maxLines = 1,
  }) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      style: TextStyle(color: AppColors.primaryText),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon, color: AppColors.hintText, size: 20),
        labelStyle: TextStyle(color: AppColors.secondaryText),
        hintStyle: TextStyle(color: AppColors.hintText),
        filled: true,
        fillColor: AppColors.darkGray,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: AppColors.primaryNeonPurple),
        ),
      ),
    );
  }

  Widget _buildPasswordField({
    required TextEditingController controller,
    required String label,
    required bool obscure,
    required VoidCallback onToggle,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      style: TextStyle(color: AppColors.primaryText),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(Icons.lock_outline, color: AppColors.hintText, size: 20),
        suffixIcon: IconButton(
          icon: Icon(
            obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined,
            color: AppColors.hintText,
            size: 20,
          ),
          onPressed: onToggle,
        ),
        labelStyle: TextStyle(color: AppColors.secondaryText),
        filled: true,
        fillColor: AppColors.darkGray,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: AppColors.primaryNeonPurple),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.bold,
        color: AppColors.primaryText,
      ),
    );
  }

  Widget _buildThemeOption(
    BuildContext context, {
    required String title,
    required String subtitle,
    required Color color,
    required bool selected,
    required VoidCallback onSelect,
  }) {
    return InkWell(
      onTap: onSelect,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                        color: AppColors.secondaryText, fontSize: 12),
                  ),
                ],
              ),
            ),
            if (selected)
              Icon(Icons.check_circle,
                  color: AppColors.lightNeonPurple, size: 22),
          ],
        ),
      ),
    );
  }

  Widget _buildGhostGuardSection() {
    return AnimatedBuilder(
      animation: GhostGuardService.instance,
      builder: (context, _) {
        final guard = GhostGuardService.instance;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSectionTitle('🛡️ GHOST Guard™ Siber Güvenlik Kalkanı'),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: const Color(0xFF0F172A).withOpacity(0.9),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: guard.isShieldActive
                      ? const Color(0xFF10B981).withOpacity(0.6)
                      : Colors.redAccent.withOpacity(0.5),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: guard.isShieldActive
                        ? const Color(0xFF10B981).withOpacity(0.15)
                        : Colors.redAccent.withOpacity(0.15),
                    blurRadius: 18,
                    spreadRadius: 2,
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Üst Kalkan Durumu
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: guard.isShieldActive
                              ? const Color(0xFF10B981).withOpacity(0.2)
                              : Colors.redAccent.withOpacity(0.2),
                        ),
                        child: Icon(
                          guard.isShieldActive
                              ? Icons.shield_rounded
                              : Icons.gpp_bad_rounded,
                          color: guard.isShieldActive
                              ? const Color(0xFF10B981)
                              : Colors.redAccent,
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              guard.isShieldActive
                                  ? 'GHOST GUARD AKTİF 🛡️'
                                  : 'KALKAN DEVRE DIŞI ⚠️',
                              style: TextStyle(
                                color: guard.isShieldActive
                                    ? const Color(0xFF10B981)
                                    : Colors.redAccent,
                                fontWeight: FontWeight.w900,
                                fontSize: 15,
                                letterSpacing: 0.5,
                              ),
                            ),
                            Text(
                              'DDoS, Oltalama & Müstehcenlik Koruması',
                              style: TextStyle(
                                  color: AppColors.secondaryText, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: guard.isShieldActive,
                        activeColor: const Color(0xFF10B981),
                        onChanged: (val) => guard.toggleShield(val),
                      ),
                    ],
                  ),
                  Divider(color: AppColors.lightGray, height: 24),

                  // Canlı İstatistik Rozetleri
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                          decoration: BoxDecoration(
                            color: Colors.black26,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.white10),
                          ),
                          child: Column(
                            children: [
                              Text(
                                '${guard.blockedLinksCount}',
                                style: const TextStyle(
                                    color: Colors.amberAccent,
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 2),
                              const Text('Zararlı Link',
                                  style: TextStyle(color: Colors.white70, fontSize: 10)),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                          decoration: BoxDecoration(
                            color: Colors.black26,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.white10),
                          ),
                          child: Column(
                            children: [
                              Text(
                                '${guard.mitigatedFloodsCount}',
                                style: const TextStyle(
                                    color: Color(0xFF10B981),
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 2),
                              const Text('DDoS / Flood',
                                  style: TextStyle(color: Colors.white70, fontSize: 10)),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                          decoration: BoxDecoration(
                            color: Colors.black26,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.white10),
                          ),
                          child: Column(
                            children: [
                              Text(
                                '${guard.totalScannedCount}',
                                style: const TextStyle(
                                    color: Colors.cyanAccent,
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 2),
                              const Text('Taranan',
                                  style: TextStyle(color: Colors.white70, fontSize: 10)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Kalkan Anahtarları
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Oltalama (Phishing) & IP Logger Engeli',
                        style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                    subtitle: Text('Grabify, sahte hediye ve truva atı linklerini otomatik tespit edip engeller.',
                        style: TextStyle(color: AppColors.secondaryText, fontSize: 11)),
                    activeColor: const Color(0xFF10B981),
                    value: guard.antiPhishingEnabled,
                    onChanged: guard.isShieldActive ? (v) => guard.toggleAntiPhishing(v) : null,
                  ),
                  const Divider(color: Colors.white10, height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('DDoS & Mesaj Taşkını (Flood) Filtresi',
                        style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                    subtitle: Text('Hızlı spam ve istemci dondurma taşkınlarını mikro-düzeyde filtreler.',
                        style: TextStyle(color: AppColors.secondaryText, fontSize: 11)),
                    activeColor: const Color(0xFF10B981),
                    value: guard.antiFloodEnabled,
                    onChanged: guard.isShieldActive ? (v) => guard.toggleAntiFlood(v) : null,
                  ),
                  const Divider(color: Colors.white10, height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Hassas & Müstehcen Medya Sansürü',
                        style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                    subtitle: Text('Uygunsuz görselleri otomatik bulanıklaştırıp onaya sunar.',
                        style: TextStyle(color: AppColors.secondaryText, fontSize: 11)),
                    activeColor: const Color(0xFF10B981),
                    value: guard.nsfwFilterEnabled,
                    onChanged: guard.isShieldActive ? (v) => guard.toggleNsfwFilter(v) : null,
                  ),
                  const SizedBox(height: 12),

                  // Koruma Düzeyi Seçici
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.black38,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        const Text('Güvenlik Modu: ',
                            style: TextStyle(color: Colors.white70, fontSize: 12)),
                        const Spacer(),
                        SegmentedButton<GuardMode>(
                          style: SegmentedButton.styleFrom(
                            selectedBackgroundColor: const Color(0xFF10B981),
                            selectedForegroundColor: Colors.white,
                            foregroundColor: Colors.white70,
                            textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                          ),
                          segments: const [
                            ButtonSegment(value: GuardMode.standard, label: Text('Normal')),
                            ButtonSegment(value: GuardMode.high, label: Text('Yüksek')),
                            ButtonSegment(value: GuardMode.paranoid, label: Text('Paranoyak')),
                          ],
                          selected: {guard.guardMode},
                          onSelectionChanged: (set) => guard.setGuardMode(set.first),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Uçtan Uca Şifreleme (E2EE) Bilgilendirmesi
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.primaryNeonPurple.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.primaryNeonPurple.withOpacity(0.3)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.lock_rounded, color: AppColors.lightNeonPurple, size: 20),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '256-Bit Uçtan Uca Şifreleme Aktif: Tüm özel mesajlarınız, aramalarınız ve medya gönderimleriniz cihazınızda şifrelenir. Ghost sunucuları dahil 3. şahıslar verileri okuyamaz.',
                            style: TextStyle(color: Colors.white, fontSize: 11, height: 1.4),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildIntroTourCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            AppColors.primaryNeonPurple.withOpacity(0.2),
            const Color(0xFF007CF0).withOpacity(0.2),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primaryNeonPurple.withOpacity(0.4)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: AppColors.neonGradient,
            ),
            child: const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Uygulama Tanıtım Turu',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                Text(
                  'Ghost Chat\'in tüm gizlilik ve WebRTC özelliklerini keşfet.',
                  style: TextStyle(color: AppColors.secondaryText, fontSize: 12),
                ),
              ],
            ),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const IntroView()),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryNeonPurple,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('İncele', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(color: AppColors.secondaryText, fontSize: 13),
        ),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
      ],
    );
  }

  void _showAccountSwitchDialog(BuildContext context, AppDataService data) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceColor,
        title: Row(
          children: [
            Icon(Icons.switch_account_rounded,
                color: AppColors.lightNeonPurple),
            SizedBox(width: 8),
            Text('Hesap Değiştir', style: TextStyle(color: Colors.white)),
          ],
        ),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (data.savedAccounts.isEmpty)
                Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('Kayıtlı başka hesap yok.',
                      style: TextStyle(color: AppColors.hintText)),
                )
              else
                ...data.savedAccounts.map((account) {
                  final isCurrent = account.uid == data.currentUser.uid;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: isCurrent
                          ? AppColors.primaryNeonPurple.withOpacity(0.2)
                          : AppColors.darkGray,
                      borderRadius: BorderRadius.circular(10),
                      border: isCurrent
                          ? Border.all(color: AppColors.primaryNeonPurple)
                          : null,
                    ),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: AppColors.primaryNeonPurple,
                        child: Text(
                          account.fullName.isNotEmpty
                              ? account.fullName.substring(0, 1)
                              : '?',
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                      title: Text(account.fullName,
                          style: const TextStyle(color: Colors.white)),
                      subtitle: Text('@${account.username}',
                          style: TextStyle(
                              color: AppColors.hintText, fontSize: 12)),
                      trailing: isCurrent
                          ? Icon(Icons.check_circle,
                              color: AppColors.lightNeonPurple)
                          : null,
                      onTap: () {
                        if (!isCurrent) {
                          data.switchAccount(account);
                          Navigator.pop(ctx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                                content: Text(
                                    '${account.fullName} hesabına geçildi!')),
                          );
                        }
                      },
                    ),
                  );
                }),
              const SizedBox(height: 12),
              Divider(color: AppColors.lightGray),
              const SizedBox(height: 8),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.darkGray,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.person_add_rounded, color: Colors.white),
                ),
                title: const Text('Farklı Bir Hesapla Giriş / Kayıt',
                    style: TextStyle(color: Colors.white, fontSize: 14)),
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.of(context).pushAndRemoveUntil(
                    MaterialPageRoute(builder: (context) => const LoginPage()),
                    (route) => false,
                  );
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Kapat', style: TextStyle(color: AppColors.hintText)),
          ),
        ],
      ),
    );
  }
}


