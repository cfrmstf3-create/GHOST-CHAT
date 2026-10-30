import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/ghost_guard_service.dart';

class AdminPanelView extends StatefulWidget {
  const AdminPanelView({super.key});

  /// Şifre doğrulaması ile Yönetici Paneline güvenli geçiş açar
  static void openWithAuth(BuildContext context) {
    final pwdCtrl = TextEditingController();
    bool obscure = true;
    String? errorText;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDs) => AlertDialog(
          backgroundColor: AppColors.surfaceColor,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: AppColors.primaryNeonPurple.withOpacity(0.6), width: 1.5),
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.primaryNeonPurple.withOpacity(0.2),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.admin_panel_settings_rounded,
                    color: Colors.redAccent, size: 24),
              ),
              const SizedBox(width: 10),
              const Text(
                'Süper Yönetici Girişi',
                style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Bu panel sistem seviyesinde kullanıcı yönetimi, mavi tik onaylama ve yetki rozetlerini içerir. Devam etmek için yönetici ana şifresini girin.',
                style: TextStyle(color: AppColors.secondaryText, fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: pwdCtrl,
                obscureText: obscure,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                decoration: InputDecoration(
                  labelText: 'Yönetici Şifresi',
                  labelStyle: TextStyle(color: AppColors.hintText),
                  errorText: errorText,
                  prefixIcon: const Icon(Icons.key_rounded, color: Colors.redAccent),
                  suffixIcon: IconButton(
                    icon: Icon(
                      obscure ? Icons.visibility : Icons.visibility_off,
                      color: Colors.white70,
                    ),
                    onPressed: () => setDs(() => obscure = !obscure),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('İptal', style: TextStyle(color: AppColors.hintText)),
            ),
            ElevatedButton(
              onPressed: () {
                final input = pwdCtrl.text.trim();
                // Süper Yönetici Şifresi: Sm107138uu
                if (input == 'Sm107138uu') {
                  Navigator.pop(ctx);
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const AdminPanelView()),
                  );
                } else {
                  setDs(() => errorText = 'Hatalı Yönetici Şifresi! Erişim Reddedildi.');
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text('Konsolu Aç 🛡️', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  State<AdminPanelView> createState() => _AdminPanelViewState();
}

class _AdminPanelViewState extends State<AdminPanelView> {
  final _searchCtrl = TextEditingController();
  String _searchQuery = '';
  int _activeTab = 0; // 0: Kullanıcılar, 1: Güvenlik Tehdit Logları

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

        return Scaffold(
          backgroundColor: AppColors.backgroundColor,
          appBar: AppBar(
            backgroundColor: AppColors.surfaceColor,
            elevation: 0,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
              onPressed: () => Navigator.of(context).pop(),
            ),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.redAccent.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.shield_rounded, color: Colors.redAccent, size: 20),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'SÜPER YÖNETİCİ PANELİ',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      'Root Erişim Yetkisi: Aktif (Sm107138uu)',
                      style: TextStyle(color: AppColors.successColor, fontSize: 11),
                    ),
                  ],
                ),
              ],
            ),
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // İstatistik Kartları Grid
                Row(
                  children: [
                    _buildStatCard('Toplam Kullanıcı', '${users.length}', Icons.people_rounded,
                        AppColors.primaryNeonPurple),
                    const SizedBox(width: 12),
                    _buildStatCard('Mavi Tikli', '$verifiedCount', Icons.verified_rounded,
                        const Color(0xFF00E5FF)),
                    const SizedBox(width: 12),
                    _buildStatCard(
                        'Banlanan', '$bannedCount', Icons.block_rounded, Colors.redAccent),
                  ],
                ),
                const SizedBox(height: 18),

                // Sekmeler
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceColor,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _buildTabButton(0, '👥 Kullanıcı Yönetimi', Icons.manage_accounts_rounded),
                      ),
                      Expanded(
                        child: _buildTabButton(1, '🛡️ Ghost Guard Güvenlik Logları', Icons.security_rounded),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                if (_activeTab == 0) ...[
                  // Arama Kutusu
                  TextField(
                    controller: _searchCtrl,
                    onChanged: (val) => setState(() => _searchQuery = val),
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      hintText: 'Kullanıcı adı, isim veya rozet ara...',
                      hintStyle: TextStyle(color: AppColors.hintText, fontSize: 13),
                      prefixIcon: Icon(Icons.search_rounded, color: AppColors.lightNeonPurple),
                      filled: true,
                      fillColor: AppColors.surfaceColor,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Kullanıcı Listesi
                  Text(
                    'Kullanıcılar (${filteredUsers.length})',
                    style: TextStyle(
                      color: AppColors.primaryText,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 10),

                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: filteredUsers.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final u = filteredUsers[index];
                      return _buildUserManagementCard(context, u, data);
                    },
                  ),
                ] else ...[
                  _buildSecurityLogsTab(),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTabButton(int index, String label, IconData icon) {
    final isSelected = _activeTab == index;
    return GestureDetector(
      onTap: () => setState(() => _activeTab = index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primaryNeonPurple : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16, color: isSelected ? Colors.white : AppColors.hintText),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                color: isSelected ? Colors.white : AppColors.secondaryText,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatCard(String label, String value, IconData icon, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surfaceColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withOpacity(0.3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Icon(icon, color: color, size: 20),
                Text(
                  value,
                  style: TextStyle(color: color, fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: TextStyle(color: AppColors.secondaryText, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUserManagementCard(
    BuildContext context,
    GhostUserModel u,
    AppDataService data,
  ) {
    final isBanned = u.isBanned;
    final isVerified = u.isVerified;
    final hasBadge = u.badge.isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isBanned
              ? Colors.redAccent.withOpacity(0.7)
              : AppColors.lightGray.withOpacity(0.4),
          width: isBanned ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Avatar
              CircleAvatar(
                radius: 22,
                backgroundColor: AppColors.darkGray,
                child: Text(
                  u.fullName.isNotEmpty ? u.fullName[0].toUpperCase() : 'G',
                  style: TextStyle(
                    color: AppColors.primaryNeonPurple,
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
              ),
              const SizedBox(width: 12),

              // Bilgiler
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            u.fullName,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (isVerified) ...[
                          const SizedBox(width: 4),
                          const Icon(Icons.verified_rounded, color: Color(0xFF00E5FF), size: 16),
                        ],
                        if (isBanned) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.redAccent.withOpacity(0.2),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: Colors.redAccent, width: 0.8),
                            ),
                            child: const Text(
                              'BANLANDI',
                              style: TextStyle(color: Colors.redAccent, fontSize: 9, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '@${u.username} · UID: ${u.uid.length > 8 ? u.uid.substring(0, 8) : u.uid}...',
                      style: TextStyle(color: AppColors.hintText, fontSize: 11),
                    ),
                    if (hasBadge) ...[
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.primaryNeonPurple.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: AppColors.primaryNeonPurple.withOpacity(0.5), width: 0.8),
                        ),
                        child: Text(
                          u.badge,
                          style: TextStyle(
                            color: AppColors.lightNeonPurple,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(color: Colors.white10, height: 1),
          const SizedBox(height: 10),

          // Yönetici Eylemleri
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              // Mavi Tik Ver / Kaldır
              OutlinedButton.icon(
                onPressed: () => data.toggleUserVerification(u.uid),
                icon: Icon(
                  isVerified ? Icons.cancel_outlined : Icons.verified_rounded,
                  color: isVerified ? Colors.white60 : const Color(0xFF00E5FF),
                  size: 14,
                ),
                label: Text(
                  isVerified ? 'Mavi Tiki Kaldır' : 'Mavi Tik Ver',
                  style: TextStyle(
                    color: isVerified ? Colors.white60 : const Color(0xFF00E5FF),
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(
                    color: isVerified ? Colors.white24 : const Color(0xFF00E5FF),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: const Size(0, 32),
                ),
              ),

              // Yetki / Rozet Ver
              ElevatedButton.icon(
                onPressed: () => _showBadgeDialog(context, u, data),
                icon: const Icon(Icons.workspace_premium_rounded, color: Colors.white, size: 14),
                label: const Text(
                  'Rozet & Yetki Ver',
                  style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryNeonPurple,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: const Size(0, 32),
                ),
              ),

              // Banla / Banı Aç
              ElevatedButton.icon(
                onPressed: () => data.toggleUserBan(u.uid),
                icon: Icon(
                  isBanned ? Icons.check_circle_outline : Icons.block_rounded,
                  color: Colors.white,
                  size: 14,
                ),
                label: Text(
                  isBanned ? 'Banı Kaldır' : 'Kullanıcıyı Banla',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: isBanned ? AppColors.successColor : Colors.redAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: const Size(0, 32),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showBadgeDialog(BuildContext context, GhostUserModel u, AppDataService data) {
    final customCtrl = TextEditingController(text: u.badge);

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surfaceColor,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '👑 ${u.fullName} için Rozet Seç',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white70),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Önceden tanımlı resmi rozetlerden birini seçin veya özel bir unvan girin:',
              style: TextStyle(color: AppColors.secondaryText, fontSize: 12),
            ),
            const SizedBox(height: 14),

            // Rozet Chip Listesi
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _availableBadges.map((badge) {
                final isSelected = u.badge == badge;
                return ChoiceChip(
                  label: Text(
                    badge,
                    style: TextStyle(
                      color: isSelected ? Colors.white : AppColors.secondaryText,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  selected: isSelected,
                  selectedColor: AppColors.primaryNeonPurple,
                  backgroundColor: AppColors.darkGray,
                  onSelected: (selected) {
                    data.setUserBadge(u.uid, selected ? badge : '');
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('✅ ${u.fullName} kullanıcısına "$badge" rozeti tanımlandı!'),
                        backgroundColor: AppColors.primaryNeonPurple,
                      ),
                    );
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 16),

            // Özel Rozet Girişi
            TextField(
              controller: customCtrl,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                labelText: 'Özel Rozet / Ünvan Yaz',
                labelStyle: TextStyle(color: AppColors.hintText),
                suffixIcon: IconButton(
                  icon: Icon(Icons.check_circle_rounded, color: AppColors.primaryNeonPurple),
                  onPressed: () {
                    final text = customCtrl.text.trim();
                    data.setUserBadge(u.uid, text);
                    Navigator.pop(ctx);
                  },
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (u.badge.isNotEmpty)
              TextButton.icon(
                onPressed: () {
                  data.setUserBadge(u.uid, '');
                  Navigator.pop(ctx);
                },
                icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 16),
                label: const Text('Mevcut Rozeti Kaldır', style: TextStyle(color: Colors.redAccent)),
              ),
          ],
        ),
      ),
    );
  }

  // 2. Güvenlik Logları Sekmesi
  Widget _buildSecurityLogsTab() {
    final threats = GhostGuardService.threatHistory;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF0F1B14),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF00FF66).withOpacity(0.5)),
          ),
          child: Row(
            children: [
              const Icon(Icons.verified_user_rounded, color: Color(0xFF00FF66), size: 28),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'GHOST GUARD v2.0 ÇEKİRDEK GÜVENLİK KONSOLU',
                      style: TextStyle(
                        color: Color(0xFF00FF66),
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Oltalama tespiti, XSS sanitizasyonu, DDoS rate-limiter ve E2EE anahtar doğrulaması canlı olarak izlenmektedir.',
                      style: TextStyle(color: AppColors.secondaryText, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        Text(
          'Engellenen Son Tehditler (${threats.length})',
          style: TextStyle(
            color: AppColors.primaryText,
            fontWeight: FontWeight.bold,
            fontSize: 15,
          ),
        ),
        const SizedBox(height: 10),

        if (threats.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: AppColors.surfaceColor,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Center(
              child: Column(
                children: [
                  const Icon(Icons.check_circle_rounded, color: Color(0xFF00FF66), size: 36),
                  const SizedBox(height: 8),
                  const Text('Şu an aktif bir tehdit bulunmuyor.',
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text('Ghost Guard kalkanı tüm mesajları ve bağlantıları denetliyor.',
                      style: TextStyle(color: AppColors.secondaryText, fontSize: 12)),
                ],
              ),
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: threats.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final t = threats[index];
              return Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceColor,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.redAccent.withOpacity(0.4)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded, color: Colors.redAccent, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t.targetUrl,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontFamily: 'monospace',
                              fontSize: 12,
                            ),
                          ),
                          Text(
                            t.reason,
                            style: const TextStyle(color: Colors.redAccent, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '${t.timestamp.hour.toString().padLeft(2, '0')}:${t.timestamp.minute.toString().padLeft(2, '0')}',
                      style: TextStyle(color: AppColors.hintText, fontSize: 11),
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}
