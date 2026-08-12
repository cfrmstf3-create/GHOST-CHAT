import 'package:flutter/material.dart';

class AppColors {
  // Neon Purple & Gray Theme Colors
  static const Color primaryNeonPurple = Color(0xFF8A2BE2);
  static const Color secondaryNeonPurple = Color(0xFF9370DB);
  static const Color lightNeonPurple = Color(0xFFBA55D3);
  static const Color darkNeonPurple = Color(0xFF4B0082);
  
  // Gray Shades
  static const Color darkGray = Color(0xFF1C1C1E);
  static const Color mediumGray = Color(0xFF2C2C2E);
  static const Color lightGray = Color(0xFF3A3A3C);
  static const Color veryLightGray = Color(0xFF48484A);
  
  // Text Colors
  static const Color primaryText = Color(0xFFFFFFFF);
  static const Color secondaryText = Color(0xFFBBBBBB);
  static const Color hintText = Color(0xFF8E8E93);
  
  // Background Colors
  static const Color backgroundColor = darkGray;
  static const Color surfaceColor = mediumGray;
  static const Color cardColor = lightGray;
  
  // Status Colors
  static const Color successColor = Color(0xFF00FF00);
  static const Color errorColor = Color(0xFFFF3B30);
  static const Color warningColor = Color(0xFFFF9500);
  static const Color infoColor = Color(0xFF007AFF);
  
  // Chat Colors
  static const Color sentMessageColor = primaryNeonPurple;
  static const Color receivedMessageColor = veryLightGray;
  static const Color onlineIndicator = successColor;
  static const Color offlineIndicator = Color(0xFF8E8E93);
  
  // Gradient Colors
  static const Gradient neonGradient = LinearGradient(
    colors: [primaryNeonPurple, secondaryNeonPurple],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
  
  static const Gradient darkGradient = LinearGradient(
    colors: [darkGray, mediumGray],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );
  
  // Shimmer Colors
  static const Color shimmerBaseColor = lightGray;
  static const Color shimmerHighlightColor = veryLightGray;
}