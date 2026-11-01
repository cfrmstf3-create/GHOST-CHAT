import 'package:flutter/material.dart';
import '../constants/app_colors.dart';

/// Resmi GHOSTECH logosu (assets/images/ghostech_logo.png).
///
/// Uygulamadaki tüm logo noktaları (splash, giriş, yan menü) bu widget'ı
/// kullanır; böylece logo tek bir yerden yönetilir.
/// [size] genişlik/yükseklik, [showText] altına "GHOST CHAT" yazısı ekler,
/// [glow] logonun altına yumuşak bir gölge verir.
class GhostLogo extends StatelessWidget {
  static const String assetPath = 'assets/images/ghostech_logo.png';

  final double size;
  final bool showText;
  final bool glow;

  const GhostLogo({
    super.key,
    this.size = 120,
    this.showText = true,
    this.glow = true,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size * 0.24);
    final logo = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: radius,
        border: Border.all(
          color: Colors.white.withOpacity(AppColors.isLight ? 0.0 : 0.08),
          width: 1,
        ),
        boxShadow: glow
            ? [
                BoxShadow(
                  color: Colors.black.withOpacity(AppColors.isLight ? 0.12 : 0.35),
                  blurRadius: size * 0.16,
                  offset: Offset(0, size * 0.05),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Image.asset(
          assetPath,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, __, ___) => Icon(
            Icons.shield_rounded,
            color: AppColors.accent,
            size: size * 0.55,
          ),
        ),
      ),
    );

    if (!showText) return logo;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        logo,
        SizedBox(height: size * 0.12),
        Text(
          'GHOST CHAT',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: size * 0.15,
            fontWeight: FontWeight.w700,
            letterSpacing: size * 0.012,
          ),
        ),
      ],
    );
  }
}
