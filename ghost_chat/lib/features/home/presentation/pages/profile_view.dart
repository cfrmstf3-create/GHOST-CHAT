import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/media_service.dart';
import '../../../../core/widgets/ghost_media_view.dart';
import '../../../../core/widgets/ghost_donation_dialog.dart';
import '../../../auth/presentation/pages/login_page.dart';

class ProfileView extends StatelessWidget {
  const ProfileView({super.key});

  static const List<String> availableAvatars = [
    '👻',
    '👾',
    '⚡',
    '👑',
    '🕶️',
    '💎',
    '🚀',
    '🛡️',
    '🔥',
    '🤖',
  ];

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final user = data.currentUser;
        final myPosts =
            data.posts.where((p) => p.authorUid == user.uid).toList();

        return Scaffold(
          backgroundColor: AppColors.backgroundColor,
          body: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Banner
                Container(
                  height: 180,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        AppColors.darkNeonPurple,
                        AppColors.primaryNeonPurple,
                        Colors.black87,
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Stack(
                    children: [
                      // Top Action Buttons
                      Positioned(
                        right: 20,
                        bottom: 16,
                        child: Row(
                          children: [
                            // Hesap Değiştir
                            OutlinedButton.icon(
                              onPressed: () => _showAccountSwitchDialog(context, data),
                              icon: const Icon(Icons.switch_account_rounded, size: 16),
                              label: const Text('Hesap Değiştir'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Colors.white70),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            // Profili Düzenle
                            ElevatedButton.icon(
                              onPressed: () => _showEditProfileDialog(context, data),
                              icon: const Icon(Icons.edit_rounded, size: 16),
                              label: const Text('Profili Düzenle'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primaryNeonPurple,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Avatar and Profile Info Section
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Transform.translate(
                        offset: const Offset(0, -45),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            // Profile Avatar with edit icon
                            GestureDetector(
                              onTap: () => _showAvatarPicker(context, data),
                              child: Stack(
                                children: [
                                  Container(
                                    width: 96,
                                    height: 96,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                          color: AppColors.backgroundColor,
                                          width: 4),
                                      gradient: AppColors.neonGradient,
                                      boxShadow: [
                                        BoxShadow(
                                          color: AppColors.primaryNeonPurple
                                              .withOpacity(0.5),
                                          blurRadius: 16,
                                        ),
                                      ],
                                    ),
                                    child: Center(
                                      child: user.profileImageUrl != null &&
                                              user.profileImageUrl!.isNotEmpty
                                          ? (user.profileImageUrl!.startsWith('http') ||
                                                  user.profileImageUrl!.startsWith('data:image') ||
                                                  user.profileImageUrl!.startsWith('/')
                                              ? ClipOval(
                                                  child: GhostMediaView(
                                                    imageSource:
                                                        user.profileImageUrl!,
                                                    width: 88,
                                                    height: 88,
                                                    borderRadius:
                                                        BorderRadius.circular(44),
                                                  ),
                                                )
                                              : Text(
                                                  user.profileImageUrl!,
                                                  style: const TextStyle(
                                                      fontSize: 48),
                                                ))
                                          : const Icon(Icons.person,
                                              color: Colors.white, size: 50),
                                    ),
                                  ),
                                  Positioned(
                                    bottom: 0,
                                    right: 0,
                                    child: Container(
                                      padding: const EdgeInsets.all(6),
                                      decoration: BoxDecoration(
                                        color: AppColors.primaryNeonPurple,
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(Icons.camera_alt,
                                          size: 14, color: Colors.white),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 18),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        user.fullName,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 22,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: AppColors.surfaceColor,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          user.badge,
                                          style: TextStyle(
                                              color: AppColors.lightNeonPurple,
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '@${user.username} · ${user.email}',
                                    style: TextStyle(
                                      color: AppColors.secondaryText,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Bio Section
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceColor,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                              color: AppColors.lightGray.withOpacity(0.5)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Biyografi (Bio)',
                                  style: TextStyle(
                                    color: AppColors.hintText,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                InkWell(
                                  onTap: () =>
                                      _showEditProfileDialog(context, data),
                                  child: Text(
                                    'Düzenle',
                                    style: TextStyle(
                                      color: AppColors.lightNeonPurple,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              user.bio.isNotEmpty
                                  ? user.bio
                                  : 'Henüz bir biyografi eklemediniz. "Profili Düzenle" butonuna basarak kendinizi tanıtın! ✍️',
                              style: TextStyle(
                                color: user.bio.isNotEmpty
                                    ? Colors.white
                                    : AppColors.secondaryText,
                                fontSize: 14,
                                fontStyle: user.bio.isNotEmpty
                                    ? FontStyle.normal
                                    : FontStyle.italic,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Stats Row
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 14),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceColor,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _buildStatItem('Gönderilerim', '${myPosts.length}'),
                            _buildDivider(),
                            _buildStatItem('Takipçi', '${user.followersCount}'),
                            _buildDivider(),
                            _buildStatItem('Takip Edilen', '${user.followingCount}'),
                            _buildDivider(),
                            _buildStatItem(
                              'Durum',
                              user.isOnline ? '🟢 Çevrimiçi' : '⚪ Hayalet Mod',
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Destekçi & Bağış Bannerı
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceColor,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: user.badge.contains('SUPPORTER')
                                ? const Color(0xFFFFD700).withOpacity(0.6)
                                : AppColors.primaryNeonPurple.withOpacity(0.4),
                          ),
                        ),
                        child: Row(
                          children: [
                            Text(
                              user.badge.contains('SUPPORTER') ? '👑' : '💖',
                              style: const TextStyle(fontSize: 24),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    user.badge.contains('SUPPORTER')
                                        ? '👑 Ghost Supporter Üyesi'
                                        : 'GHOST Geliştiriciye Destek Ol',
                                    style: TextStyle(
                                      color: user.badge.contains('SUPPORTER')
                                          ? const Color(0xFFFFD700)
                                          : AppColors.primaryText,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    user.badge.contains('SUPPORTER')
                                        ? 'Desteğinizle GHOST CHAT bağımsız ve sansürsüz kalıyor!'
                                        : 'Kripto veya IBAN ile bağış yap, özel rozet kazan!',
                                    style: TextStyle(
                                      color: AppColors.secondaryText,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            ElevatedButton.icon(
                              onPressed: () => GhostDonationDialog.show(context),
                              icon: const Icon(Icons.favorite_rounded, color: Colors.white, size: 14),
                              label: Text(
                                user.badge.contains('SUPPORTER') ? 'Detaylar' : 'Bağış Yap',
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: user.badge.contains('SUPPORTER')
                                    ? const Color(0xFFD97706)
                                    : AppColors.primaryNeonPurple,
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                minimumSize: const Size(0, 34),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),

                      // My Posts Section Header
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Paylaştığım Gönderiler',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            'Toplam: ${myPosts.length}',
                            style: TextStyle(
                                color: AppColors.hintText, fontSize: 13),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Posts List or Empty State
                      if (myPosts.isEmpty)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(40),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceColor,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                                color: AppColors.lightGray
                                    .withOpacity(0.5)),
                          ),
                          child: Column(
                            children: [
                              Icon(Icons.post_add_rounded,
                                  size: 48, color: AppColors.hintText),
                              const SizedBox(height: 14),
                              const Text(
                                'Henüz bir gönderi paylaşmadınız!',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Ana Akış sekmesinden fikirlerinizi toplulukla paylaşabilirsiniz.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: AppColors.secondaryText,
                                    fontSize: 13),
                              ),
                            ],
                          ),
                        )
                      else
                        ListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: myPosts.length,
                          itemBuilder: (context, index) {
                            final post = myPosts[index];
                            return Container(
                              margin: const EdgeInsets.only(bottom: 12),
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceColor,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                    color: AppColors.lightGray
                                        .withOpacity(0.6)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        post.tag ?? '#ghost',
                                        style: TextStyle(
                                            color: AppColors.lightNeonPurple,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.delete_outline,
                                            color: Colors.redAccent, size: 20),
                                        tooltip: 'Gönderiyi Sil',
                                        onPressed: () {
                                          data.deletePost(post.id);
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            const SnackBar(
                                                content: Text('Gönderi silindi.')),
                                          );
                                        },
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    post.content,
                                    style: const TextStyle(
                                        color: Colors.white, fontSize: 14.5),
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      const Icon(Icons.favorite,
                                          color: Colors.redAccent, size: 16),
                                      const SizedBox(width: 4),
                                      Text('${post.likesCount} Beğeni',
                                          style: const TextStyle(
                                              color: Colors.white70,
                                              fontSize: 12)),
                                      const SizedBox(width: 16),
                                      Icon(Icons.chat_bubble_outline,
                                          color: AppColors.hintText, size: 16),
                                      const SizedBox(width: 4),
                                      Text('${post.commentsCount} Yorum',
                                          style: const TextStyle(
                                              color: Colors.white70,
                                              fontSize: 12)),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      const SizedBox(height: 60),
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

  Widget _buildStatItem(String label, String value) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(color: AppColors.hintText, fontSize: 11),
        ),
      ],
    );
  }

  Widget _buildDivider() {
    return Container(width: 1, height: 24, color: AppColors.lightGray);
  }

  // --- DİALOGLAR: PROFİL DÜZENLE, AVATAR SEÇ, HESAP DEĞİŞTİR ---

  void _showAvatarPicker(BuildContext context, AppDataService data) {
    final customUrlCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceColor,
        title: const Text('Profil Fotoğrafı / Avatar Seç',
            style: TextStyle(color: Colors.white, fontSize: 18)),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Hayalet Karakterini Seç:',
                style: TextStyle(color: AppColors.secondaryText, fontSize: 13),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: availableAvatars.map((avatar) {
                  return InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      data.updateProfile(profileImageUrl: avatar);
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Avatar güncellendi! ✨')),
                      );
                    },
                    child: Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: AppColors.darkGray,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.lightGray),
                      ),
                      child: Center(
                        child: Text(avatar, style: const TextStyle(fontSize: 26)),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 20),
              Divider(color: AppColors.lightGray),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: () async {
                  final file = await MediaService.pickImage();
                  if (file != null) {
                    final url = await MediaService.processAndUploadImage(file);
                    if (url != null) {
                      data.updateProfile(profileImageUrl: url);
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Profil fotoğrafı güncellendi! ✨'),
                          backgroundColor: AppColors.primaryNeonPurple,
                        ),
                      );
                    }
                  }
                },
                icon: const Icon(Icons.file_upload_outlined, size: 18),
                label: const Text('Bilgisayardan Fotoğraf Seç'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryNeonPurple,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 42),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Veya Resim Bağlantısı (URL) Girin:',
                style: TextStyle(color: AppColors.secondaryText, fontSize: 13),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: customUrlCtrl,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: InputDecoration(
                  hintText: 'https://example.com/foto.jpg',
                  hintStyle: TextStyle(color: AppColors.hintText),
                  filled: true,
                  fillColor: AppColors.darkGray,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('İptal', style: TextStyle(color: AppColors.hintText)),
          ),
          ElevatedButton(
            onPressed: () {
              if (customUrlCtrl.text.trim().isNotEmpty) {
                data.updateProfile(profileImageUrl: customUrlCtrl.text.trim());
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Profil fotoğrafı güncellendi!')),
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryNeonPurple,
            ),
            child: const Text('Kaydet', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _showEditProfileDialog(BuildContext context, AppDataService data) {
    final nameCtrl = TextEditingController(text: data.currentUser.fullName);
    final bioCtrl = TextEditingController(text: data.currentUser.bio);
    final usernameCtrl = TextEditingController(text: data.currentUser.username);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceColor,
        title: const Text('Profili & Bio Düzenle',
            style: TextStyle(color: Colors.white)),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  labelText: 'İsim & Soyisim',
                  labelStyle: TextStyle(color: AppColors.hintText),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: usernameCtrl,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  labelText: 'Kullanıcı Adı',
                  labelStyle: TextStyle(color: AppColors.hintText),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: bioCtrl,
                maxLines: 3,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  labelText: 'Biyografi (Bio)',
                  labelStyle: TextStyle(color: AppColors.hintText),
                  hintText: 'Kendini kısaca tanıt...',
                  hintStyle: TextStyle(color: AppColors.hintText),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Vazgeç',
                style: TextStyle(color: AppColors.hintText)),
          ),
          ElevatedButton(
            onPressed: () {
              data.updateProfile(
                fullName: nameCtrl.text.trim(),
                username: usernameCtrl.text.trim(),
                bio: bioCtrl.text.trim(),
              );
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Profil başarıyla kaydedildi! ✨')),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryNeonPurple,
            ),
            child: const Text('Kaydet', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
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
              Text(
                'Kayıtlı hesaplarınız arasında anında geçiş yapabilir veya yeni bir hesapla giriş yapabilirsiniz.',
                style: TextStyle(color: AppColors.secondaryText, fontSize: 13),
              ),
              const SizedBox(height: 16),
              if (data.savedAccounts.isEmpty)
                Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('Başka kayıtlı hesap bulunmuyor.',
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
                  child: const Icon(Icons.add, color: Colors.white),
                ),
                title: const Text('Farklı Bir Hesapla Giriş Yap / Kaydol',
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
