import 'package:flutter/material.dart';
import '../constants/app_colors.dart';

/// Resmi GHOSTECH logosu (assets/images/ghostech_logo.png).
///
/// Uygulamadaki tüm logo noktaları (splash, giriş, yan menü) bu widget'ı
/// kullanır; böylece logo tek bir yerden yönetilir.
/// [size] genişlik/yükseklik, [showText] altına "GHOST CHAT" yazısı ekler.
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
    final logo = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(size * 0.22),
        border: Border.all(
          color: AppColors.primaryNeonPurple.withOpacity(0.55),
          width: size > 60 ? 2 : 1,
        ),
        boxShadow: glow
            ? [
                BoxShadow(
                  color: AppColors.primaryNeonPurple.withOpacity(0.45),
                  blurRadius: size * 0.18,
                  spreadRadius: size * 0.01,
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.22),
        child: Image.asset(
          assetPath,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, __, ___) => Icon(
            Icons.shield_rounded,
            color: AppColors.lightNeonPurple,
            size: size * 0.6,
          ),
        ),
      ),
    );

    if (!showText) return logo;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        logo,
        SizedBox(height: size * 0.1),
        Text(
          'GHOST CHAT',
          style: TextStyle(
            color: Colors.white,
            fontSize: size * 0.16,
            fontWeight: FontWeight.w900,
            letterSpacing: size * 0.02,
          ),
        ),
      ],
    );
  }
}
