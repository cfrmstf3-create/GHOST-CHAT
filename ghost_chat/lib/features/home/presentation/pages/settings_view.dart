import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/desktop_notification_service.dart';
import '../../../../core/services/firebase_auth_rest_service.dart';
import '../../../auth/presentation/pages/login_page.dart';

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
          const SnackBar(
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
          const SnackBar(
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
                const Text(
                  'Ayarlar',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primaryText,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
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
                              style: const TextStyle(
                                  color: AppColors.hintText, fontSize: 12),
                            ),
                            if (user.bio.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                user.bio,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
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
                          side: const BorderSide(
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
                      const Text(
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
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    children: [
                      _buildThemeOption(
                        context,
                        title: 'Hayalet Moru (Varsayılan Neon)',
                        subtitle: 'Karanlık mor ve eflatun ışıltılı tema',
                        color: AppColors.primaryNeonPurple,
                        selected: data.selectedTheme == 'Neon Mor',
                        onSelect: () => data.updateTheme('Neon Mor'),
                      ),
                      const Divider(color: AppColors.lightGray, height: 16),
                      _buildThemeOption(
                        context,
                        title: 'Siber Mavi',
                        subtitle: 'Tron tarzı siber mavi vurgular',
                        color: Colors.cyanAccent,
                        selected: data.selectedTheme == 'Siber Mavi',
                        onSelect: () => data.updateTheme('Siber Mavi'),
                      ),
                      const Divider(color: AppColors.lightGray, height: 16),
                      _buildThemeOption(
                        context,
                        title: 'Matrix Zümrüt',
                        subtitle: 'Karanlık terminal yeşili',
                        color: Colors.greenAccent,
                        selected: data.selectedTheme == 'Matrix Zümrüt',
                        onSelect: () => data.updateTheme('Matrix Zümrüt'),
                      ),
                    ],
                  ),
                ),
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
                        subtitle: const Text(
                          'Açık olduğunda diğer kullanıcılara çevrimdışı görünürsün.',
                          style: TextStyle(
                              color: AppColors.secondaryText, fontSize: 12),
                        ),
                        activeTrackColor: AppColors.primaryNeonPurple,
                        value: data.stealthMode,
                        onChanged: (val) => data.toggleStealthMode(val),
                      ),
                      const Divider(color: AppColors.lightGray, height: 16),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Masaüstü Bildirimleri',
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600),
                        ),
                        subtitle: const Text(
                          'Yeni mesaj veya etkileşim geldiğinde bildirim al.',
                          style: TextStyle(
                              color: AppColors.secondaryText, fontSize: 12),
                        ),
                        activeTrackColor: AppColors.primaryNeonPurple,
                        value: data.desktopNotifications,
                        onChanged: (val) => data.toggleNotifications(val),
                      ),
                      if (data.desktopNotifications) ...[
                        const Divider(color: AppColors.lightGray, height: 1),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 10),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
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
                                      const SnackBar(
                                        content: Text(
                                            '🔔 Test bildirimi sisteme iletildi!'),
                                        backgroundColor:
                                            AppColors.primaryNeonPurple,
                                        duration: Duration(seconds: 2),
                                      ),
                                    );
                                  }
                                },
                                icon: const Icon(
                                    Icons.notifications_active_outlined,
                                    size: 16,
                                    color: AppColors.lightNeonPurple),
                                label: const Text('Test Bildirimi Gönder',
                                    style: TextStyle(
                                        color: AppColors.lightNeonPurple,
                                        fontSize: 12)),
                                style: OutlinedButton.styleFrom(
                                  side: const BorderSide(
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

                // System & Platform Diagnostics Card
                _buildSectionTitle('💻 Sistem & Platform Bilgisi'),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceColor,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: AppColors.primaryNeonPurple
                            .withOpacity(0.3)),
                  ),
                  child: Column(
                    children: [
                      _buildInfoRow('İşletim Sistemi', osName),
                      const SizedBox(height: 10),
                      _buildInfoRow('GUI Motoru', 'Flutter Desktop (Impeller GL / DirectX)'),
                      const SizedBox(height: 10),
                      _buildInfoRow('Platform Hedefi', 'Linux x86_64 & Windows x64'),
                      const SizedBox(height: 10),
                      _buildInfoRow('Uygulama Sürümü', '1.0.0+1 (Ghost Chat Desktop)'),
                      const SizedBox(height: 10),
                      _buildInfoRow('Firebase Durumu', '🔥 ghost-chat-ae9f9 Bağlı'),
                    ],
                  ),
                ),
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
      style: const TextStyle(color: AppColors.primaryText),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon, color: AppColors.hintText, size: 20),
        labelStyle: const TextStyle(color: AppColors.secondaryText),
        hintStyle: const TextStyle(color: AppColors.hintText),
        filled: true,
        fillColor: AppColors.darkGray,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.primaryNeonPurple),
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
      style: const TextStyle(color: AppColors.primaryText),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: const Icon(Icons.lock_outline, color: AppColors.hintText, size: 20),
        suffixIcon: IconButton(
          icon: Icon(
            obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined,
            color: AppColors.hintText,
            size: 20,
          ),
          onPressed: onToggle,
        ),
        labelStyle: const TextStyle(color: AppColors.secondaryText),
        filled: true,
        fillColor: AppColors.darkGray,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.primaryNeonPurple),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: const TextStyle(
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
                    style: const TextStyle(
                        color: AppColors.secondaryText, fontSize: 12),
                  ),
                ],
              ),
            ),
            if (selected)
              const Icon(Icons.check_circle,
                  color: AppColors.lightNeonPurple, size: 22),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(color: AppColors.secondaryText, fontSize: 13),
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
        title: const Row(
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
                const Padding(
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
                          style: const TextStyle(
                              color: AppColors.hintText, fontSize: 12)),
                      trailing: isCurrent
                          ? const Icon(Icons.check_circle,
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
              const Divider(color: AppColors.lightGray),
              const SizedBox(height: 8),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: const BoxDecoration(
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
            child: const Text('Kapat', style: TextStyle(color: AppColors.hintText)),
          ),
        ],
      ),
    );
  }
}
