import 'package:flutter/material.dart';
import 'package:country_flags/country_flags.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/models/market_item_model.dart';

/// Market ürün kartı — Steam-tarzı minimal ve kompakt tasarım.
class MarketItemCard extends StatefulWidget {
  final MarketItemModel item;
  final bool isOwned;
  final VoidCallback? onTap;

  const MarketItemCard({
    super.key,
    required this.item,
    this.isOwned = false,
    this.onTap,
  });

  @override
  State<MarketItemCard> createState() => _MarketItemCardState();
}

class _MarketItemCardState extends State<MarketItemCard> {
  bool _isHovered = false;

  Color get _rarityColor {
    switch (widget.item.rarity) {
      case MarketItemRarity.free:
        return const Color(0xFFB0BEC5); // Gri-beyaz (bedava)
      case MarketItemRarity.common:
        return const Color(0xFF9E9E9E); // Gri
      case MarketItemRarity.rare:
        return const Color(0xFF2196F3); // Mavi
      case MarketItemRarity.epic:
        return const Color(0xFF9C27B0); // Mor
      case MarketItemRarity.legendary:
        return const Color(0xFFFF9800); // Turuncu/Altın
    }
  }

  String get _rarityLabel {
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

  IconData get _effectIcon {
    final n = widget.item.name.toLowerCase();
    if (n.contains('ateş') || n.contains('ejderha') || n.contains('alev')) {
      return Icons.local_fire_department_rounded;
    } else if (n.contains('kar') || n.contains('buz')) {
      return Icons.ac_unit_rounded;
    } else if (n.contains('kalp')) {
      return Icons.favorite_rounded;
    } else if (n.contains('yıldız')) {
      return Icons.star_rounded;
    } else if (n.contains('konfeti') || n.contains('parti')) {
      return Icons.celebration_rounded;
    } else if (n.contains('elektrik') || n.contains('yıldırım')) {
      return Icons.bolt_rounded;
    } else if (n.contains('neon') || n.contains('halo')) {
      return Icons.brightness_high_rounded;
    } else if (n.contains('aurora')) {
      return Icons.auto_awesome_rounded;
    } else if (n.contains('parıltı')) {
      return Icons.lens_blur_rounded;
    }
    return Icons.auto_awesome_rounded;
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) {
        if (mounted) setState(() => _isHovered = true);
      },
      onExit: (_) {
        if (mounted) setState(() => _isHovered = false);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        transform: Matrix4.identity()..scale(_isHovered ? 1.05 : 1.0),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFF1E1E2E),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: _isHovered
                      ? _rarityColor.withOpacity(0.6)
                      : _rarityColor.withOpacity(0.3),
                  width: _isHovered ? 2 : 1,
                ),
                boxShadow: _isHovered
                    ? [
                        BoxShadow(
                          color: _rarityColor.withOpacity(0.4),
                          blurRadius: 12,
                          spreadRadius: 2,
                        ),
                      ]
                    : null,
              ),
              child: Stack(
                children: [
                  // ── Ana içerik ──
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Önizleme alanı (120px sabit)
                      SizedBox(
                        height: 120,
                        child: ClipRRect(
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(7),
                          ),
                          child: _buildPreview(),
                        ),
                      ),

                      // Alt bilgi alanı
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              // İsim
                              Text(
                                widget.item.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  height: 1.2,
                                ),
                              ),

                              // Fiyat / Sahiplik
                              if (widget.isOwned)
                                Row(
                                  children: [
                                    Icon(Icons.check_circle,
                                        color: Colors.greenAccent, size: 14),
                                    const SizedBox(width: 4),
                                    const Text(
                                      'SAHİP',
                                      style: TextStyle(
                                        color: Colors.greenAccent,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                )
                              else if (widget.item.isFree ||
                                  widget.item.price == 0)
                                const Text(
                                  'BEDAVA',
                                  style: TextStyle(
                                    color: Color(0xFF4CAF50),
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                )
                              else
                                Text(
                                  '${widget.item.price.toStringAsFixed(0)} ₺',
                                  style: TextStyle(
                                    color: AppColors.accent,
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),

                  // ── Rarity badge (sağ üst köşe) ──
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _rarityColor,
                        boxShadow: [
                          BoxShadow(
                            color: _rarityColor.withOpacity(0.6),
                            blurRadius: 6,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                      child: Center(
                        child: Text(
                          _rarityLabel[0], // İlk harf (B, Y, N, E, E)
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ),

                  // ── OWNED overlay badge ──
                  if (widget.isOwned)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.greenAccent.withOpacity(0.9),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          'SAHİP',
                          style: TextStyle(
                            color: Colors.black,
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPreview() {
    // ── BAYRAK ──────────────────────────────────────────────────────
    if (widget.item.type == MarketItemType.countryFlag) {
      return Tooltip(
        message: 'Profil rozetiniz olarak kullanın',
        child: Container(
          color: const Color(0xFF252538),
          child: Center(
            child: CountryFlag.fromCountryCode(
              widget.item.assetPath,
              height: 60,
              width: 90,
              shape: const RoundedRectangle(6),
            ),
          ),
        ),
      );
    }

    // ── EFEKTler ────────────────────────────────────────────────────
    if (widget.item.isAnimated) {
      return Container(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            colors: [
              _rarityColor.withOpacity(0.45),
              _rarityColor.withOpacity(0.05),
            ],
            radius: 0.9,
          ),
        ),
        child: Center(
          child: Icon(_effectIcon, size: 48, color: _rarityColor),
        ),
      );
    }

    // ── ARKA PLAN ────────────────────────────────────────────────────
    return Image.asset(
      widget.item.assetPath,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              _rarityColor.withOpacity(0.5),
              _rarityColor.withOpacity(0.1),
            ],
          ),
        ),
        child: Center(
          child: Icon(Icons.image_rounded,
              size: 36, color: _rarityColor.withOpacity(0.8)),
        ),
      ),
    );
  }
}
