import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../constants/app_colors.dart';
import '../services/app_data_service.dart';

class GhostDonationCard extends StatefulWidget {
  final bool isDialog;
  const GhostDonationCard({super.key, this.isDialog = false});

  @override
  State<GhostDonationCard> createState() => _GhostDonationCardState();
}

class _GhostDonationCardState extends State<GhostDonationCard> {
  static const String officialIban = 'TR960001500158007391076368';
  static const String formattedIban = 'TR96 0001 5001 5800 7391 0763 68';

  void _copyToClipboard(BuildContext context, String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.check_circle_rounded, color: Colors.white, size: 18),
            const SizedBox(width: 8),
            Text('$label panoya kopyalandı! 🚀'),
          ],
        ),
        backgroundColor: AppColors.primaryNeonPurple,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final username = data.currentUser.username;
        final isSupporter = data.currentUser.badge.contains('SUPPORTER');

        return Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: AppColors.surfaceColor,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isSupporter
                  ? const Color(0xFFFFD700).withOpacity(0.8)
                  : AppColors.primaryNeonPurple.withOpacity(0.4),
              width: isSupporter ? 1.5 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: (isSupporter ? const Color(0xFFFFD700) : AppColors.primaryNeonPurple)
                    .withOpacity(0.12),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Başlık
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: isSupporter
                          ? const Color(0xFFFFD700).withOpacity(0.2)
                          : AppColors.primaryNeonPurple.withOpacity(0.2),
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      isSupporter ? '👑' : '💖',
                      style: const TextStyle(fontSize: 22),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'GHOST Geliştiriciye Destek & Bağış',
                              style: TextStyle(
                                color: AppColors.primaryText,
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            if (isSupporter) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFD700).withOpacity(0.2),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: const Color(0xFFFFD700), width: 0.8),
                                ),
                                child: const Text(
                                  'PATRON',
                                  style: TextStyle(
                                    color: Color(0xFFFFD700),
                                    fontSize: 9,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'GHOST CHAT projesini bağımsız, reklamsız ve sansürsüz tutmamıza destek olun',
                          style: TextStyle(color: AppColors.secondaryText, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // Resmi IBAN Kartı
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.darkGray,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppColors.primaryNeonPurple.withOpacity(0.4),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: const Color(0xFF00B4D8).withOpacity(0.15),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(Icons.account_balance_rounded,
                                  color: Color(0xFF00B4D8), size: 18),
                            ),
                            const SizedBox(width: 8),
                            const Text(
                              'Resmi Banka IBAN Hesabı (FAST / EFT)',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppColors.successColor.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            '7/24 FAST',
                            style: TextStyle(
                              color: AppColors.successColor,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // IBAN Numarası ve Kopyala Butonu
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceColor,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.lightGray.withOpacity(0.6)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'IBAN',
                                  style: TextStyle(color: AppColors.hintText, fontSize: 11),
                                ),
                                const SizedBox(height: 3),
                                SelectableText(
                                  formattedIban,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 0.8,
                                    fontFamily: 'monospace',
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => _copyToClipboard(context, officialIban, 'IBAN'),
                            icon: Icon(Icons.copy_rounded, color: AppColors.primaryNeonPurple, size: 20),
                            tooltip: 'IBAN Kopyala',
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Açıklama Satırı
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceColor,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.lightGray.withOpacity(0.6)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Havale/EFT Açıklaması',
                                  style: TextStyle(color: AppColors.hintText, fontSize: 11),
                                ),
                                const SizedBox(height: 2),
                                SelectableText(
                                  '@$username - Ghost Destek',
                                  style: TextStyle(
                                    color: AppColors.lightNeonPurple,
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => _copyToClipboard(
                                context, '@$username - Ghost Destek', 'Açıklama metni'),
                            icon: Icon(Icons.copy_rounded, color: AppColors.lightNeonPurple, size: 20),
                            tooltip: 'Açıklamayı Kopyala',
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Destekçi Rozeti Kartı & Butonu
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: (isSupporter ? const Color(0xFFFFD700) : AppColors.primaryNeonPurple)
                      .withOpacity(0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: (isSupporter ? const Color(0xFFFFD700) : AppColors.primaryNeonPurple)
                        .withOpacity(0.4),
                  ),
                ),
                child: Row(
                  children: [
                    Text(
                      isSupporter ? '👑' : '⭐',
                      style: const TextStyle(fontSize: 26),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isSupporter ? '👑 Destekçi Rozetiniz Aktif!' : '👑 Ghost Supporter Rozeti',
                            style: TextStyle(
                              color: isSupporter ? const Color(0xFFFFD700) : Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isSupporter
                                ? 'Profilinizde, mesajlarınızda ve ana akış gönderilerinizde altın taç rozetiniz parlıyor.'
                                : 'Bağış yaptıktan sonra rozetinizi profilinize ekleyebilirsiniz.',
                            style: TextStyle(color: AppColors.secondaryText, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: () {
                        final newBadge = isSupporter ? '' : '👑 GHOST SUPPORTER';
                        data.updateProfile(badge: newBadge);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              isSupporter
                                  ? 'Destekçi rozeti profilinizden kaldırıldı.'
                                  : '🎉 Tebrikler! 👑 GHOST SUPPORTER rozetiniz profilinize tanımlandı!',
                            ),
                            backgroundColor: isSupporter ? Colors.grey[800] : const Color(0xFFD97706),
                          ),
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isSupporter ? Colors.grey[800] : const Color(0xFFD97706),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      ),
                      child: Text(
                        isSupporter ? 'Kaldır' : 'Rozeti Al',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class GhostDonationDialog extends StatelessWidget {
  const GhostDonationDialog({super.key});

  static void show(BuildContext context) {
    showDialog(
      context: context,
      builder: (_) => const GhostDonationDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, color: Colors.white, size: 24),
                    style: IconButton.styleFrom(backgroundColor: Colors.black54),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const GhostDonationCard(isDialog: true),
            ],
          ),
        ),
      ),
    );
  }
}
