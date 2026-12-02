import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import '../services/app_data_service.dart';
import '../services/payment_service.dart';
import 'ui/ghost_ui.dart';

class GhostDonationCard extends StatefulWidget {
  final bool isDialog;
  const GhostDonationCard({super.key, this.isDialog = false});

  @override
  State<GhostDonationCard> createState() => _GhostDonationCardState();
}

class _GhostDonationCardState extends State<GhostDonationCard> {
  static const Color _gold = Color(0xFFE0B341);

  // Ödeme planları
  static const List<Map<String, dynamic>> _donationPlans = [
    {
      'id': 'monthly',
      'title': '💎 Aylık Supporter',
      'price': '50₺',
      'period': '/ay',
      'description': 'Aylık yenilenen destek',
      'popular': false,
    },
    {
      'id': 'yearly',
      'title': '👑 Yıllık Supporter',
      'price': '300₺',
      'period': '/yıl',
      'description': '2 ay ücretsiz! (50₺ tasarruf)',
      'popular': true,
    },
    {
      'id': 'onetime',
      'title': '🎁 Tek Seferlik Bağış',
      'price': 'İstediğin kadar',
      'period': '',
      'description': 'Tek seferlik destek',
      'popular': false,
    },
  ];

  String? _selectedPlan = 'yearly';

  Future<void> _proceedToPayment(BuildContext context, String planId) async {
    final userId = AppDataService.instance.currentUser.uid;
    final userEmail = AppDataService.instance.currentUser.email;
    final userName = AppDataService.instance.currentUser.fullName.isNotEmpty
        ? AppDataService.instance.currentUser.fullName
        : AppDataService.instance.currentUser.username;

    showGhostToast(
      context,
      'Ödeme sayfası hazırlanıyor...',
      type: GhostToastType.info,
    );

    try {
      // PaymentService ile İyzico ödeme başlat
      final success = await PaymentService.initiatePayment(
        planId: planId,
        userId: userId,
        userEmail: userEmail,
        userName: userName,
      );

      if (!success && context.mounted) {
        showGhostToast(
          context,
          'Ödeme sayfası açılamadı. Lütfen tarayıcınızı kontrol edin.',
          type: GhostToastType.warning,
        );
      }
    } catch (e) {
      debugPrint('Ödeme hatası: $e');
      if (context.mounted) {
        final errorMessage = e.toString().contains('unauthenticated')
            ? 'Lütfen önce giriş yapın.'
            : e.toString().contains('Ödeme sistemi şu an hazırlanıyor')
                ? 'Ödeme sistemi şu an hazırlanıyor. Lütfen daha sonra tekrar deneyin.\n\nTest için: İyzico sandbox API keys\'leri henüz yapılandırılmadı.'
                : 'Ödeme işlemi başlatılamadı: ${e.toString()}';

        showGhostToast(
          context,
          errorMessage,
          type: GhostToastType.error,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppDataService.instance,
      builder: (context, _) {
        final data = AppDataService.instance;
        final isSupporter = data.currentUser.badge.contains('SUPPORTER');

        return GhostCard(
          padding: const EdgeInsets.all(AppSpacing.xl),
          radius: widget.isDialog ? AppRadius.xl : AppRadius.lg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Başlık
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColors.accentSoft,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    child: Icon(Icons.volunteer_activism_outlined,
                        color: AppColors.accent, size: 22),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'GHOST CHAT\'i destekle',
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 17,
                              ),
                            ),
                            if (isSupporter)
                              const GhostChip(
                                  label: 'Destekçi',
                                  icon: Icons.star_rounded,
                                  color: _gold),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Projeyi bağımsız ve reklamsız tutmamıza yardımcı olun. Tüm bağışlar geliştirme ve sunucu masraflarına harcanır.',
                          style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 13,
                              height: 1.45),
                        ),
                      ],
                    ),
                  ),
                  if (widget.isDialog) ...[
                    const SizedBox(width: AppSpacing.sm),
                    GhostIconButton(
                      icon: Icons.close_rounded,
                      tooltip: 'Kapat',
                      size: 36,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: AppSpacing.xl),

              // Bağış planları
              Text(
                'Destek Planı Seç',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: AppSpacing.md),

              // Plan seçenekleri
              ..._donationPlans.map((plan) {
                final isSelected = _selectedPlan == plan['id'];
                final isPopular = plan['popular'] as bool;

                return Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: GestureDetector(
                    onTap: () => setState(() => _selectedPlan = plan['id']),
                    child: Container(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? AppColors.primaryNeonPurple.withOpacity(0.1)
                            : AppColors.surfaceAlt,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        border: Border.all(
                          color: isSelected
                              ? AppColors.primaryNeonPurple
                              : AppColors.border,
                          width: isSelected ? 2 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          // Radio button
                          Container(
                            width: 20,
                            height: 20,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isSelected
                                    ? AppColors.primaryNeonPurple
                                    : AppColors.border,
                                width: 2,
                              ),
                            ),
                            child: isSelected
                                ? Center(
                                    child: Container(
                                      width: 10,
                                      height: 10,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: AppColors.primaryNeonPurple,
                                      ),
                                    ),
                                  )
                                : null,
                          ),
                          const SizedBox(width: AppSpacing.md),

                          // Plan detayları
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      plan['title'],
                                      style: TextStyle(
                                        color: AppColors.textPrimary,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 15,
                                      ),
                                    ),
                                    if (isPopular) ...[
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: _gold.withOpacity(0.2),
                                          borderRadius:
                                              BorderRadius.circular(12),
                                        ),
                                        child: Text(
                                          'POPÜLER',
                                          style: TextStyle(
                                            color: _gold,
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  plan['description'],
                                  style: TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // Fiyat
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                plan['price'],
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                              if ((plan['period'] as String).isNotEmpty)
                                Text(
                                  plan['period'],
                                  style: TextStyle(
                                    color: AppColors.textMuted,
                                    fontSize: 11,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),

              const SizedBox(height: AppSpacing.xl),

              // Ödemeye geç butonu
              GhostButton(
                label: PaymentService.isEnabled ? 'Ödemeye Geç' : 'Yakında',
                icon: PaymentService.isEnabled
                    ? Icons.arrow_forward_rounded
                    : Icons.schedule_rounded,
                onPressed: (PaymentService.isEnabled && _selectedPlan != null)
                    ? () => _proceedToPayment(context, _selectedPlan!)
                    : null,
              ),

              const SizedBox(height: AppSpacing.xl),

              // Destekçi rozeti
              Container(
                padding: const EdgeInsets.all(AppSpacing.lg),
                decoration: BoxDecoration(
                  color: AppColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(
                      color: isSupporter
                          ? _gold.withOpacity(0.5)
                          : AppColors.border),
                ),
                child: LayoutBuilder(
                  builder: (context, c) {
                    final info = Row(
                      children: [
                        Icon(
                          isSupporter
                              ? Icons.workspace_premium_rounded
                              : Icons.workspace_premium_outlined,
                          color: isSupporter ? _gold : AppColors.textSecondary,
                          size: 26,
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isSupporter
                                    ? 'Destekçi rozetin aktif'
                                    : 'Ghost Supporter rozeti',
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                isSupporter
                                    ? 'Rozetin profilinde, mesajlarında ve gönderilerinde görünüyor.'
                                    : 'Bağış yaptıktan sonra rozetini profiline ekleyebilirsin.',
                                style: TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 12.5),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                    final button = GhostButton.secondary(
                      label: isSupporter ? 'Aktif' : 'Rozeti Al',
                      compact: true,
                      // Badge can only be granted after payment verification from backend
                      // Button is disabled until payment system is fully integrated
                      onPressed: null,
                    );
                    if (c.maxWidth < 380) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          info,
                          const SizedBox(height: AppSpacing.md),
                          Align(
                              alignment: Alignment.centerRight, child: button),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: info),
                        const SizedBox(width: AppSpacing.md),
                        button,
                      ],
                    );
                  },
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
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: const SingleChildScrollView(
          child: GhostDonationCard(isDialog: true),
        ),
      ),
    );
  }
}
