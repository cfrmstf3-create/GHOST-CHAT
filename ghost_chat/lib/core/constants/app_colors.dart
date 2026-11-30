import 'package:flutter/material.dart';

/// GHOST CHAT tasarım sistemi renk paleti.
///
/// Alan adları geriye dönük uyumluluk için korunmuştur (`primaryNeonPurple`
/// vb.), ancak değerler sade, profesyonel ve kontrastı yüksek bir palete
/// göre ayarlanmıştır. Yeni kodda semantik isimleri tercih edin:
/// [accent], [background], [surface], [surfaceAlt], [border], [textPrimary]...
class AppColors {
  static String currentTheme = 'Normal';
  static bool isLight = false;

  // ---------------- Vurgu (Accent) ----------------
  static Color primaryNeonPurple = const Color(0xFF7C5CFF);
  static Color secondaryNeonPurple = const Color(0xFF6A4BFF);
  static Color lightNeonPurple = const Color(0xFFA996FF);
  static Color darkNeonPurple = const Color(0xFF3E2A99);

  // ---------------- Yüzeyler ----------------
  static Color darkGray = const Color(0xFF0E0F13);
  static Color mediumGray = const Color(0xFF16171D);
  static Color lightGray = const Color(0xFF1E2028);
  static Color veryLightGray = const Color(0xFF2A2C36);

  static Color backgroundColor = const Color(0xFF0E0F13);
  static Color surfaceColor = const Color(0xFF16171D);
  static Color cardColor = const Color(0xFF1E2028);

  /// İnce ayırıcı / kenarlık rengi
  static Color borderColor = const Color(0xFF262833);

  // ---------------- Metin ----------------
  static Color primaryText = const Color(0xFFF2F3F7);
  static Color secondaryText = const Color(0xFFA3A6B4);
  static Color hintText = const Color(0xFF6B6F80);

  // ---------------- Durum ----------------
  static const Color successColor = Color(0xFF22C55E);
  static const Color errorColor = Color(0xFFEF4444);
  static const Color warningColor = Color(0xFFF59E0B);
  static const Color infoColor = Color(0xFF3B82F6);

  // ---------------- Sohbet ----------------
  static Color sentMessageColor = const Color(0xFF6A4BFF);
  static Color receivedMessageColor = const Color(0xFF1E2028);
  static const Color onlineIndicator = successColor;
  static const Color offlineIndicator = Color(0xFF6B6F80);

  // ---------------- Gradyanlar ----------------
  static Gradient neonGradient = const LinearGradient(
    colors: [Color(0xFF8B6CFF), Color(0xFF5B3DF5)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static Gradient darkGradient = const LinearGradient(
    colors: [Color(0xFF0E0F13), Color(0xFF16171D)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  static Color shimmerBaseColor = const Color(0xFF1E2028);
  static Color shimmerHighlightColor = const Color(0xFF2A2C36);

  // ---------------- Semantik takma adlar ----------------
  static Color get accent => primaryNeonPurple;
  static Color get accentSoft => primaryNeonPurple.withOpacity(isLight ? 0.10 : 0.14);
  static Color get background => backgroundColor;
  static Color get surface => surfaceColor;
  static Color get surfaceAlt => cardColor;
  static Color get surfaceHover => veryLightGray;
  static Color get border => borderColor;
  static Color get textPrimary => primaryText;
  static Color get textSecondary => secondaryText;
  static Color get textMuted => hintText;

  static void _apply({
    required Color accent,
    required Color accentAlt,
    required Color accentLight,
    required Color accentDark,
    required Color bg,
    required Color surface,
    required Color card,
    required Color hover,
    required Color border,
    required Color text,
    required Color text2,
    required Color hint,
    required Color sent,
    required Color received,
    required List<Color> gradient,
    bool light = false,
  }) {
    isLight = light;
    primaryNeonPurple = accent;
    secondaryNeonPurple = accentAlt;
    lightNeonPurple = accentLight;
    darkNeonPurple = accentDark;

    darkGray = bg;
    mediumGray = surface;
    lightGray = card;
    veryLightGray = hover;

    backgroundColor = bg;
    surfaceColor = surface;
    cardColor = card;
    borderColor = border;

    primaryText = text;
    secondaryText = text2;
    hintText = hint;

    sentMessageColor = sent;
    receivedMessageColor = received;

    neonGradient = LinearGradient(
      colors: gradient,
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );
    darkGradient = LinearGradient(
      colors: [bg, surface],
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
    );
    shimmerBaseColor = card;
    shimmerHighlightColor = hover;
  }

  /// Kayıtlı eski tema adlarını Normal veya Beyaz'a indirger.
  static bool isLightThemeName(String themeName) {
    final lower = themeName.toLowerCase();
    return lower.contains('beyaz') ||
        lower.contains('gündüz') ||
        lower.contains('açık') ||
        lower.contains('light') ||
        lower.contains('white');
  }

  /// Seçili temaya göre paleti günceller. Yalnızca Normal ve Beyaz vardır.
  static void setTheme(String themeName) {
    final light = isLightThemeName(themeName);
    currentTheme = light ? 'Beyaz' : 'Normal';

    if (light) {
      _apply(
        light: true,
        accent: const Color(0xFF6A4BFF),
        accentAlt: const Color(0xFF5B3DF5),
        accentLight: const Color(0xFF8B6CFF),
        accentDark: const Color(0xFF3E2A99),
        bg: const Color(0xFFF6F7FB),
        surface: const Color(0xFFFFFFFF),
        card: const Color(0xFFF0F1F6),
        hover: const Color(0xFFE6E8F0),
        border: const Color(0xFFE3E5EC),
        text: const Color(0xFF14151A),
        text2: const Color(0xFF555A6B),
        hint: const Color(0xFF8D92A3),
        sent: const Color(0xFF6A4BFF),
        received: const Color(0xFFEDEEF4),
        gradient: const [Color(0xFF8B6CFF), Color(0xFF5B3DF5)],
      );
    } else {
      _apply(
        accent: const Color(0xFF7C5CFF),
        accentAlt: const Color(0xFF6A4BFF),
        accentLight: const Color(0xFFA996FF),
        accentDark: const Color(0xFF3E2A99),
        bg: const Color(0xFF0E0F13),
        surface: const Color(0xFF16171D),
        card: const Color(0xFF1E2028),
        hover: const Color(0xFF2A2C36),
        border: const Color(0xFF262833),
        text: const Color(0xFFF2F3F7),
        text2: const Color(0xFFA3A6B4),
        hint: const Color(0xFF6B6F80),
        sent: const Color(0xFF6A4BFF),
        received: const Color(0xFF1E2028),
        gradient: const [Color(0xFF8B6CFF), Color(0xFF5B3DF5)],
      );
    }
  }
}
