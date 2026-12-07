import 'package:flutter/material.dart';
import '../../constants/app_colors.dart';
import 'ghost_ui.dart';

/// Mağaza / Market bölümlerine tıklandığında açılan şık 'Çok Yakında' kilit diyaloğu
void showGhostStoreComingSoonDialog(BuildContext context) {
  showDialog(
    context: context,
    builder: (ctx) => const _GhostStoreComingSoonDialog(),
  );
}

class _GhostStoreComingSoonDialog extends StatelessWidget {
  const _GhostStoreComingSoonDialog();

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 440),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.xl),
          border: Border.all(
            color: AppColors.primaryNeonPurple.withOpacity(0.35),
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: AppColors.primaryNeonPurple.withOpacity(0.18),
              blurRadius: 36,
              spreadRadius: 2,
            ),
            BoxShadow(
              color: Colors.black.withOpacity(0.7),
              blurRadius: 24,
            ),
          ],
        ),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Kilit İkonu ve Neon Efekti
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: [
                    AppColors.primaryNeonPurple.withOpacity(0.25),
                    const Color(0xFFEF4444).withOpacity(0.15),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                border: Border.all(
                  color: AppColors.primaryNeonPurple.withOpacity(0.4),
                  width: 1.5,
                ),
              ),
              child: Center(
                child: Icon(
                  Icons.lock_rounded,
                  size: 38,
                  color: AppColors.primaryNeonPurple,
                ),
              ),
            ),
            const SizedBox(height: 18),

            // Durum etiketi
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.primaryNeonPurple.withOpacity(0.14),
                borderRadius: BorderRadius.circular(AppRadius.pill),
                border: Border.all(
                  color: AppColors.primaryNeonPurple.withOpacity(0.3),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(0xFFF59E0B),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    'GELİŞTİRME AŞAMASINDA · v2.6',
                    style: TextStyle(
                      color: AppColors.primaryNeonPurple,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Başlık
            Text(
              'Mağaza Çok Yakında!',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 8),

            // Açıklama
            Text(
              'GHOSTECH Dijital Market ve Özelleştirme Altyapısı son güvenlik testlerinden geçiyor. Bir sonraki güncellemede sizlerle olacak.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13.5,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 20),

            // Neler Geliyor Kartları
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surfaceAlt,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: [
                  _featureRow(
                    Icons.palette_outlined,
                    'Özel Profil Temaları & Rozetler',
                    'Kişiselleştirilmiş rozet ve çerçeveler',
                  ),
                  const SizedBox(height: 10),
                  _featureRow(
                    Icons.auto_awesome_rounded,
                    'Hareketli Neon & Parıltı Efektleri',
                    'Sohbet ve profil içi animasyonlar',
                  ),
                  const SizedBox(height: 10),
                  _featureRow(
                    Icons.rocket_launch_outlined,
                    'Sunucu Takviyeleri & Özel İfadeler',
                    'Topluluğunu öne çıkaran avantajlar',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),

            // Tamamdır Butonu
            SizedBox(
              width: double.infinity,
              child: GhostButton(
                label: 'Harika, Anladım',
                icon: Icons.check_rounded,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _featureRow(IconData icon, String title, String subtitle) {
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: AppColors.primaryNeonPurple.withOpacity(0.12),
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          child: Icon(icon, size: 18, color: AppColors.primaryNeonPurple),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                subtitle,
                style: TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
