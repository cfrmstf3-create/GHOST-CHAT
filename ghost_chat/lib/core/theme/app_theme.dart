import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_colors.dart';

/// Tasarım ölçüleri: tüm ekranlarda tutarlı boşluk ve köşe yarıçapı.
class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

class ThemeRadius {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double pill = 999;
}

/// Radius constants — alias for [ThemeRadius], used broadly across the codebase.
class AppRadius {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double pill = 999;
  // Additional variants referenced in some files
  static const double card = 16;
  static const double small = 8;
}

class AppTheme {
  /// Mevcut [AppColors] paletinden tam bir ThemeData üretir.
  static ThemeData _build() {
    final light = AppColors.isLight;
    final brightness = light ? Brightness.light : Brightness.dark;

    final base = light
        ? ThemeData.light(useMaterial3: true)
        : ThemeData.dark(useMaterial3: true);
    final textTheme = GoogleFonts.interTextTheme(base.textTheme).apply(
      bodyColor: AppColors.primaryText,
      displayColor: AppColors.primaryText,
    );

    final scheme = ColorScheme(
      brightness: brightness,
      primary: AppColors.primaryNeonPurple,
      onPrimary: Colors.white,
      primaryContainer: AppColors.accentSoft,
      onPrimaryContainer: AppColors.primaryNeonPurple,
      secondary: AppColors.secondaryNeonPurple,
      onSecondary: Colors.white,
      surface: AppColors.surfaceColor,
      onSurface: AppColors.primaryText,
      surfaceContainerHighest: AppColors.cardColor,
      onSurfaceVariant: AppColors.secondaryText,
      outline: AppColors.borderColor,
      outlineVariant: AppColors.borderColor,
      error: AppColors.errorColor,
      onError: Colors.white,
    );

    final roundedMd = RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ThemeRadius.md));

    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.backgroundColor,
      canvasColor: AppColors.backgroundColor,
      cardColor: AppColors.surfaceColor,
      dividerColor: AppColors.borderColor,
      hintColor: AppColors.hintText,
      splashFactory: InkSparkle.splashFactory,
      textTheme: textTheme.copyWith(
        displayLarge: textTheme.displayLarge?.copyWith(
            fontSize: 32, fontWeight: FontWeight.w700, letterSpacing: -0.5),
        displayMedium: textTheme.displayMedium?.copyWith(
            fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.5),
        displaySmall: textTheme.displaySmall?.copyWith(
            fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: -0.3),
        headlineLarge: textTheme.headlineLarge
            ?.copyWith(fontSize: 22, fontWeight: FontWeight.w700),
        headlineMedium: textTheme.headlineMedium
            ?.copyWith(fontSize: 20, fontWeight: FontWeight.w600),
        headlineSmall: textTheme.headlineSmall
            ?.copyWith(fontSize: 18, fontWeight: FontWeight.w600),
        titleLarge: textTheme.titleLarge
            ?.copyWith(fontSize: 17, fontWeight: FontWeight.w600),
        titleMedium: textTheme.titleMedium
            ?.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
        titleSmall: textTheme.titleSmall?.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColors.secondaryText),
        bodyLarge: textTheme.bodyLarge?.copyWith(fontSize: 15, height: 1.45),
        bodyMedium: textTheme.bodyMedium?.copyWith(fontSize: 14, height: 1.45),
        bodySmall: textTheme.bodySmall
            ?.copyWith(fontSize: 12, color: AppColors.secondaryText),
        labelLarge: textTheme.labelLarge
            ?.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
        labelMedium: textTheme.labelMedium?.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: AppColors.secondaryText),
        labelSmall: textTheme.labelSmall?.copyWith(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: AppColors.hintText,
            letterSpacing: 0.4),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.backgroundColor,
        surfaceTintColor: Colors.transparent,
        foregroundColor: AppColors.primaryText,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle:
            light ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
        titleTextStyle: GoogleFonts.inter(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: AppColors.primaryText,
        ),
        iconTheme: IconThemeData(color: AppColors.primaryText, size: 22),
      ),
      iconTheme: IconThemeData(color: AppColors.secondaryText, size: 22),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primaryNeonPurple,
          foregroundColor: Colors.white,
          disabledBackgroundColor: AppColors.cardColor,
          elevation: 0,
          minimumSize: const Size(64, 46),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: roundedMd,
          textStyle:
              GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.primaryNeonPurple,
          foregroundColor: Colors.white,
          minimumSize: const Size(64, 46),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: roundedMd,
          textStyle:
              GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.primaryText,
          side: BorderSide(color: AppColors.borderColor),
          minimumSize: const Size(64, 46),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: roundedMd,
          textStyle:
              GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.primaryNeonPurple,
          shape: roundedMd,
          textStyle:
              GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: AppColors.secondaryText,
          shape: roundedMd,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.cardColor,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        hintStyle: TextStyle(color: AppColors.hintText, fontSize: 14),
        labelStyle: TextStyle(color: AppColors.secondaryText, fontSize: 14),
        floatingLabelStyle: TextStyle(color: AppColors.primaryNeonPurple),
        prefixIconColor: AppColors.hintText,
        suffixIconColor: AppColors.hintText,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ThemeRadius.md),
          borderSide: BorderSide(color: AppColors.borderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ThemeRadius.md),
          borderSide: BorderSide(color: AppColors.borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ThemeRadius.md),
          borderSide:
              BorderSide(color: AppColors.primaryNeonPurple, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ThemeRadius.md),
          borderSide: const BorderSide(color: AppColors.errorColor),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ThemeRadius.md),
          borderSide: const BorderSide(color: AppColors.errorColor, width: 1.5),
        ),
      ),
      cardTheme: CardThemeData(
        color: AppColors.surfaceColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ThemeRadius.lg),
          side: BorderSide(color: AppColors.borderColor),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surfaceColor,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ThemeRadius.xl),
          side: BorderSide(color: AppColors.borderColor),
        ),
        titleTextStyle: GoogleFonts.inter(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.primaryText),
        contentTextStyle: GoogleFonts.inter(
            fontSize: 14, color: AppColors.secondaryText, height: 1.45),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: AppColors.surfaceColor,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: AppColors.surfaceColor,
        showDragHandle: true,
        dragHandleColor: AppColors.veryLightGray,
        shape: const RoundedRectangleBorder(
          borderRadius:
              BorderRadius.vertical(top: Radius.circular(ThemeRadius.xl)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: AppColors.cardColor,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ThemeRadius.md),
          side: BorderSide(color: AppColors.borderColor),
        ),
        textStyle:
            GoogleFonts.inter(fontSize: 14, color: AppColors.primaryText),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor:
            light ? const Color(0xFF1E2028) : AppColors.veryLightGray,
        contentTextStyle: GoogleFonts.inter(
            fontSize: 14, color: Colors.white, fontWeight: FontWeight.w500),
        actionTextColor: AppColors.lightNeonPurple,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ThemeRadius.md)),
        elevation: 4,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: light ? const Color(0xFF1E2028) : AppColors.veryLightGray,
          borderRadius: BorderRadius.circular(ThemeRadius.sm),
        ),
        textStyle: GoogleFonts.inter(
            fontSize: 12, color: Colors.white, fontWeight: FontWeight.w500),
        waitDuration: const Duration(milliseconds: 400),
      ),
      dividerTheme: DividerThemeData(
          color: AppColors.borderColor, thickness: 1, space: 1),
      listTileTheme: ListTileThemeData(
        iconColor: AppColors.secondaryText,
        textColor: AppColors.primaryText,
        shape: roundedMd,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? Colors.white
              : AppColors.secondaryText,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? AppColors.primaryNeonPurple
              : AppColors.cardColor,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? Colors.transparent
              : AppColors.borderColor,
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? AppColors.primaryNeonPurple
              : Colors.transparent,
        ),
        side: BorderSide(color: AppColors.hintText, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? AppColors.primaryNeonPurple
              : AppColors.hintText,
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: AppColors.primaryNeonPurple,
        inactiveTrackColor: AppColors.cardColor,
        thumbColor: Colors.white,
        overlayColor: AppColors.accentSoft,
        trackHeight: 4,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: AppColors.primaryNeonPurple,
        linearTrackColor: AppColors.cardColor,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: AppColors.primaryText,
        unselectedLabelColor: AppColors.hintText,
        indicatorColor: AppColors.primaryNeonPurple,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: AppColors.borderColor,
        labelStyle:
            GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w600),
        unselectedLabelStyle:
            GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w500),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.surfaceColor,
        surfaceTintColor: Colors.transparent,
        indicatorColor: AppColors.accentSoft,
        height: 64,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => GoogleFonts.inter(
            fontSize: 11,
            fontWeight: s.contains(WidgetState.selected)
                ? FontWeight.w600
                : FontWeight.w500,
            color: s.contains(WidgetState.selected)
                ? AppColors.primaryText
                : AppColors.hintText,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(
            size: 22,
            color: s.contains(WidgetState.selected)
                ? AppColors.primaryNeonPurple
                : AppColors.hintText,
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: AppColors.surfaceColor,
        indicatorColor: AppColors.accentSoft,
        selectedIconTheme: IconThemeData(color: AppColors.primaryNeonPurple),
        unselectedIconTheme: IconThemeData(color: AppColors.hintText),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.cardColor,
        selectedColor: AppColors.accentSoft,
        side: BorderSide(color: AppColors.borderColor),
        labelStyle: GoogleFonts.inter(
            fontSize: 13,
            color: AppColors.primaryText,
            fontWeight: FontWeight.w500),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ThemeRadius.pill)),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: AppColors.primaryNeonPurple,
        foregroundColor: Colors.white,
        elevation: 2,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ThemeRadius.lg)),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.all(AppColors.veryLightGray),
        radius: const Radius.circular(8),
        thickness: WidgetStateProperty.all(6),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.linux: FadeUpwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      }),
    );
  }

  static ThemeData get darkTheme {
    AppColors.setTheme('Normal');
    return _build();
  }

  static ThemeData get lightTheme {
    AppColors.setTheme('Beyaz');
    return _build();
  }

  static ThemeData getThemeByName(String themeName) {
    AppColors.setTheme(themeName);
    return _build();
  }
}
