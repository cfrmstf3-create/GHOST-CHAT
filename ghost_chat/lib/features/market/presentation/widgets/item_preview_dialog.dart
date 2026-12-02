import 'package:flutter/material.dart';
import 'package:country_flags/country_flags.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/models/market_item_model.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/market_service.dart';
import '../../../../core/services/payment_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';

/// Ürün önizleme ve satın alma diyaloğu.
class ItemPreviewDialog extends StatefulWidget {
  final MarketItemModel item;
  final bool isOwned;

  const ItemPreviewDialog({
    super.key,
    required this.item,
    this.isOwned = false,
  });

  @override
  State<ItemPreviewDialog> createState() => _ItemPreviewDialogState();
}

class _ItemPreviewDialogState extends State<ItemPreviewDialog> {
  bool _loading = false;

  Color get _rarityColor {
    switch (widget.item.rarity) {
      case MarketItemRarity.free:
        return const Color(0xFF4CAF50);
      case MarketItemRarity.common:
        return const Color(0xFF9E9E9E);
      case MarketItemRarity.rare:
        return const Color(0xFF2196F3);
      case MarketItemRarity.epic:
        return const Color(0xFF9C27B0);
      case MarketItemRarity.legendary:
        return const Color(0xFFFF9800);
    }
  }

  String get _rarityName {
    switch (widget.item.rarity) {
      case MarketItemRarity.free:
        return 'BEDAVA';
      case MarketItemRarity.common:
        return 'YAYGIN';
      case MarketItemRarity.rare:
        return 'NADİR';
      case MarketItemRarity.epic:
        return 'EPİK';
      case MarketItemRarity.legendary:
        return 'EFSANE';
    }
  }

  Future<void> _handlePurchase() async {
    if (_loading) return;

    // Firebase offline olabilir, AppDataService'den bilgi al
    final currentUser = AppDataService.instance.currentUser;
    final userId = currentUser.uid;

    if (userId.isEmpty) {
      if (mounted) {
        _showErrorFeedback('Lütfen giriş yapın');
      }
      return;
    }

    setState(() => _loading = true);

    try {
      final marketService = MarketService.instance;

      if (widget.item.isFree || widget.item.price == 0) {
        // Ücretsiz ürünü doğrudan ekle
        await marketService.purchaseFreeItem(userId, widget.item);
        if (mounted) {
          _showSuccessFeedback('${widget.item.name} envanterine eklendi!');
          await Future.delayed(const Duration(milliseconds: 1500));
          if (mounted) Navigator.of(context).pop();
        }
      } else {
        // Ücretli ürün için İyzico ödeme entegrasyonu
        debugPrint('🔵 Market satın alma başladı: ${widget.item.name}');

        try {
          debugPrint('🔵 PaymentService.initiatePayment çağrılıyor...');

          // Tek seferlik bağış olarak gönder
          final success = await PaymentService.initiatePayment(
            planId: 'onetime',
            userId: userId,
            userEmail: currentUser.email.isNotEmpty
                ? currentUser.email
                : 'user@ghostchat.app',
            userName: currentUser.fullName.isNotEmpty
                ? currentUser.fullName
                : currentUser.username,
          );

          debugPrint('🔵 PaymentService döndü: success=$success');

          if (mounted) {
            if (success) {
              debugPrint('✅ Başarılı! SnackBar gösteriliyor');
              _showSuccessFeedback(
                  '✅ İyzico ödeme sayfası tarayıcıda açıldı!\n\n'
                  '💡 ${widget.item.name} için ${widget.item.price}₺ ödeme yapın.\n'
                  'Ödeme tamamlandıktan sonra ürün envanterinize eklenecek.');
              await Future.delayed(const Duration(milliseconds: 2500));
              if (mounted) Navigator.of(context).pop();
            } else {
              debugPrint('❌ Success=false, hata gösteriliyor');
              _showErrorFeedback(
                  'İyzico ödeme sayfası açılamadı. Tarayıcınızı kontrol edin.');
            }
          }
        } catch (e) {
          debugPrint('❌ Exception yakalandı: $e');
          if (mounted) {
            final errorMsg = e.toString().contains('Backend yanıt vermiyor')
                ? 'Backend hazırlanıyor. Lütfen 30 saniye bekleyip tekrar deneyin.'
                : 'Ödeme başlatılamadı: ${e.toString()}';
            _showErrorFeedback(errorMsg);
          }
        }
      }
    } catch (e) {
      if (mounted) {
        _showErrorFeedback('Satın alma başarısız: ${e.toString()}');
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  void _showSuccessFeedback(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.check_circle, color: Colors.white),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF4CAF50),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _showErrorFeedback(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.error_outline, color: Colors.white),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: const Color(0xFFF44336),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _handleEquip() async {
    if (_loading) return;

    final user = AppDataService.instance.currentUser;
    if (user.uid.isEmpty) return;

    setState(() => _loading = true);

    try {
      final marketService = MarketService.instance;
      final isEquipped = marketService.isEquipped(widget.item.id);

      if (isEquipped) {
        await marketService.unequipItem(user.uid, widget.item.id);
        if (mounted) {
          showGhostToast(context, '${widget.item.name} çıkarıldı',
              type: GhostToastType.success);
          Navigator.of(context).pop();
        }
      } else {
        await marketService.equipItem(
            user.uid, widget.item.id, widget.item.type);
        if (mounted) {
          showGhostToast(context, '${widget.item.name} kuşanıldı',
              type: GhostToastType.success);
          Navigator.of(context).pop();
        }
      }
    } catch (e) {
      if (mounted) {
        showGhostToast(context, 'Hata: $e', type: GhostToastType.error);
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Başlık
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.item.name,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  GhostIconButton(
                    icon: Icons.close_rounded,
                    onPressed: () => Navigator.of(context).pop(),
                    size: 32,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // Önizleme
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.surfaceAlt,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(
                        color: _rarityColor.withOpacity(0.3), width: 2),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _buildPreview(),
                ),
              ),
              const SizedBox(height: 16),
              // Nadirlik ve fiyat
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: _rarityColor.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                      border: Border.all(
                          color: _rarityColor.withOpacity(0.5), width: 1),
                    ),
                    child: Text(
                      _rarityName,
                      style: TextStyle(
                        color: _rarityColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (widget.item.isFree || widget.item.price == 0)
                    Text(
                      'BEDAVA',
                      style: TextStyle(
                        color: const Color(0xFF4CAF50),
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    )
                  else
                    Text(
                      '${widget.item.price.toStringAsFixed(0)}₺',
                      style: TextStyle(
                        color: AppColors.accent,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              // Açıklama
              Text(
                widget.item.type == MarketItemType.countryFlag
                    ? '${widget.item.description}\n\n'
                        '🌍 Bayraklar, profilinizde hangi ülkeden olduğunuzu gösterir. '
                        'Satın alıp kullandığınızda, profil resminizin yanında küçük bir bayrak ikonu görünür.'
                    : widget.item.description,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 20),
              // Aksiyon butonları
              if (widget.isOwned) ...[
                AnimatedBuilder(
                  animation: MarketService.instance,
                  builder: (context, _) {
                    final isEquipped =
                        MarketService.instance.isEquipped(widget.item.id);
                    return GhostButton(
                      label: isEquipped ? 'Çıkar' : 'Kullan',
                      icon: isEquipped
                          ? Icons.close_rounded
                          : Icons.check_rounded,
                      expand: true,
                      loading: _loading,
                      onPressed: _loading ? null : _handleEquip,
                    );
                  },
                ),
              ] else ...[
                GhostButton(
                  label: (widget.item.isFree || widget.item.price == 0)
                      ? 'Bedava Al'
                      : !PaymentService.isEnabled
                          ? 'Yakında'
                          : 'Satın Al (${widget.item.price.toStringAsFixed(0)}₺)',
                  icon: (widget.item.isFree || widget.item.price == 0)
                      ? Icons.card_giftcard_rounded
                      : !PaymentService.isEnabled
                          ? Icons.schedule_rounded
                          : Icons.shopping_cart_rounded,
                  expand: true,
                  loading: _loading,
                  onPressed: (_loading ||
                          (!PaymentService.isEnabled &&
                              !(widget.item.isFree || widget.item.price == 0)))
                      ? null
                      : _handlePurchase,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPreview() {
    // Bayrak
    if (widget.item.type == MarketItemType.countryFlag) {
      return Center(
        child: CountryFlag.fromCountryCode(
          widget.item.assetPath,
          height: 120,
          width: 180,
          shape: const RoundedRectangle(12),
        ),
      );
    }

    // Animasyonlu efekt — renkli ikon önizleme
    if (widget.item.isAnimated) {
      return Container(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            colors: [
              _rarityColor.withOpacity(0.5),
              _rarityColor.withOpacity(0.05),
            ],
          ),
        ),
        child: Center(
          child: Icon(
            Icons.auto_awesome_rounded,
            size: 80,
            color: _rarityColor,
          ),
        ),
      );
    }

    // Arka plan — gerçek resmi göster
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.asset(
        widget.item.assetPath,
        fit: BoxFit.cover,
        errorBuilder: (ctx, err, st) => Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                _rarityColor.withOpacity(0.4),
                _rarityColor.withOpacity(0.1),
              ],
            ),
          ),
          child: Center(
            child: Icon(Icons.image_outlined,
                size: 80, color: _rarityColor.withOpacity(0.7)),
          ),
        ),
      ),
    );
  }
}
