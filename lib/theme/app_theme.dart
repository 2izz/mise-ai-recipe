import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Cozy "Kawaii Café" design system for Mise AI — inspired by Duolingo's
/// tactile warmth and charming Japanese/Korean café aesthetics.
class AppTheme {
  // Brand & Café Accents
  static const Color coral = Color(0xFFFF6B6B);
  static const Color coralDeep = Color(0xFFE05252);
  static const Color coralSoft = Color(0xFFFFE5E5);
  static const Color matcha = Color(0xFF6BCB77);
  static const Color matchaDeep = Color(0xFF4CA858);
  static const Color butter = Color(0xFFFFD93D);
  static const Color butterDeep = Color(0xFFE0B81D);
  static const Color butterInk = Color(0xFF664800);
  static const Color berry = Color(0xFFFF85A1);

  // Cozy Cream Palette (Default Light Mode)
  static const Color creamBg = Color(0xFFFFF9F2);
  static const Color creamSurface = Color(0xFFFFFFFF);
  static const Color creamSurfaceAlt = Color(0xFFFFF1E2);
  static const Color toastedBorder = Color(0xFFF0E4D7);
  static const Color toastedBottomBorder = Color(0xFFE3D0BC);
  static const Color cocoaInk = Color(0xFF33261F);
  static const Color latteMuted = Color(0xFF8B7668);

  // Cozy Espresso Palette (Dark Mode)
  static const Color espressoBg = Color(0xFF1E1916);
  static const Color caramelSurface = Color(0xFF2A231F);
  static const Color caramelSurfaceAlt = Color(0xFF372E28);
  static const Color mochaBorder = Color(0xFF473B34);
  static const Color mochaBottomBorder = Color(0xFF14100E);
  static const Color creamInk = Color(0xFFFFF6EC);
  static const Color caramelMuted = Color(0xFFBCA89A);

  /// Tactile 3D bottom lip color for Bento cards and bubbly pills.
  static Color cardBottomLip(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark
        ? mochaBottomBorder
        : toastedBottomBorder;
  }

  /// Cozy café border decoration with subtle 3D Duolingo-style bottom depth.
  static BoxDecoration bentoDecoration(
    BuildContext context, {
    Color? color,
    Color? borderColor,
    Color? lipColor,
    double radius = 24,
    double bottomDepth = 4,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bg = color ?? theme.colorScheme.surface;
    final border = borderColor ?? (isDark ? mochaBorder : toastedBorder);
    final lip = lipColor ?? (isDark ? mochaBottomBorder : toastedBottomBorder);

    return BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: border, width: 1.5),
      boxShadow: [
        BoxShadow(
          color: lip,
          offset: Offset(0, bottomDepth),
          blurRadius: 0,
        ),
        BoxShadow(
          color: (isDark ? Colors.black : const Color(0xFF8D6B4F))
              .withValues(alpha: isDark ? 0.25 : 0.06),
          offset: const Offset(0, 10),
          blurRadius: 18,
          spreadRadius: -4,
        ),
      ],
    );
  }

  /// Maps recipe categories to playful food emojis for category chips & badges.
  static String categoryEmoji(String category) {
    final c = category.toLowerCase().trim();
    if (c == 'all') return '✨';
    if (c.contains('chicken')) return '🍗';
    if (c.contains('baking') || c.contains('cake') || c.contains('bread')) {
      return '🍰';
    }
    if (c.contains('dessert') || c.contains('sweet') || c.contains('cookie')) {
      return '🍪';
    }
    if (c.contains('quick') || c.contains('fast')) return '⚡';
    if (c.contains('asian') || c.contains('noodle') || c.contains('ramen')) {
      return '🍜';
    }
    if (c.contains('seafood') || c.contains('fish') || c.contains('salmon')) {
      return '🐟';
    }
    if (c.contains('pasta') || c.contains('italian')) return '🍝';
    if (c.contains('protein')) return '💪';
    if (c.contains('one-pan') || c.contains('skillet')) return '🍳';
    if (c.contains('veg') || c.contains('salad')) return '🥗';
    if (c.contains('weekend') || c.contains('brunch')) return '🥞';
    if (c.contains('breakfast')) return '🥐';
    if (c.contains('soup') || c.contains('stew')) return '🍲';
    return '🍽️';
  }

  static ThemeData light() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: ColorScheme.fromSeed(
        seedColor: coral,
        brightness: Brightness.light,
        primary: coral,
        onPrimary: Colors.white,
        secondary: matcha,
        onSecondary: const Color(0xFF0E3315),
        tertiary: butter,
        onTertiary: butterInk,
        surface: creamSurface,
        onSurface: cocoaInk,
        surfaceContainerHighest: creamSurfaceAlt,
        outlineVariant: toastedBorder,
      ),
      scaffoldBackgroundColor: creamBg,
    );

    final textTheme = _buildTextTheme(base.textTheme, cocoaInk, latteMuted);

    return base.copyWith(
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: creamBg,
        foregroundColor: cocoaInk,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.headlineSmall,
      ),
      cardTheme: CardThemeData(
        color: creamSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: toastedBorder, width: 1.5),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: creamSurface,
        hintStyle: textTheme.bodyMedium?.copyWith(color: latteMuted),
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: const BorderSide(color: toastedBorder, width: 1.5),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: const BorderSide(color: toastedBorder, width: 1.5),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: const BorderSide(color: coral, width: 2),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        side: const BorderSide(color: toastedBorder, width: 1.3),
        backgroundColor: creamSurface,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: coral,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          textStyle: GoogleFonts.fredoka(
            fontWeight: FontWeight.w600,
            fontSize: 15.5,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: cocoaInk,
          backgroundColor: creamSurface,
          side: const BorderSide(color: toastedBorder, width: 1.6),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          textStyle: GoogleFonts.fredoka(
            fontWeight: FontWeight.w600,
            fontSize: 14.5,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: cocoaInk,
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: creamBg),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  static ThemeData dark() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(
        seedColor: coral,
        brightness: Brightness.dark,
        primary: const Color(0xFFFF7B7B),
        onPrimary: const Color(0xFF2B0E0E),
        secondary: const Color(0xFF7BD886),
        onSecondary: const Color(0xFF0C2B12),
        tertiary: const Color(0xFFFFE066),
        onTertiary: const Color(0xFF473200),
        surface: caramelSurface,
        onSurface: creamInk,
        surfaceContainerHighest: caramelSurfaceAlt,
        outlineVariant: mochaBorder,
      ),
      scaffoldBackgroundColor: espressoBg,
    );

    final textTheme = _buildTextTheme(base.textTheme, creamInk, caramelMuted);

    return base.copyWith(
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: espressoBg,
        foregroundColor: creamInk,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.headlineSmall,
      ),
      cardTheme: CardThemeData(
        color: caramelSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: mochaBorder, width: 1.5),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: caramelSurface,
        hintStyle: textTheme.bodyMedium?.copyWith(color: caramelMuted),
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: const BorderSide(color: mochaBorder, width: 1.5),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: const BorderSide(color: mochaBorder, width: 1.5),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: const BorderSide(color: Color(0xFFFF7B7B), width: 2),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        side: const BorderSide(color: mochaBorder, width: 1.3),
        backgroundColor: caramelSurface,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFFFF7B7B),
          foregroundColor: const Color(0xFF2B0E0E),
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          textStyle: GoogleFonts.fredoka(
            fontWeight: FontWeight.w600,
            fontSize: 15.5,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: creamInk,
          backgroundColor: caramelSurface,
          side: const BorderSide(color: mochaBorder, width: 1.6),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          textStyle: GoogleFonts.fredoka(
            fontWeight: FontWeight.w600,
            fontSize: 14.5,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: caramelSurfaceAlt,
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: creamInk),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  static TextTheme _buildTextTheme(TextTheme base, Color ink, Color muted) {
    final bodyBase = GoogleFonts.plusJakartaSansTextTheme(base);

    return bodyBase.copyWith(
      displaySmall: GoogleFonts.fredoka(
        fontSize: 28,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
        color: ink,
        height: 1.15,
      ),
      headlineMedium: GoogleFonts.fredoka(
        fontSize: 23,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        color: ink,
        height: 1.2,
      ),
      headlineSmall: GoogleFonts.fredoka(
        fontSize: 19.5,
        fontWeight: FontWeight.w600,
        color: ink,
        height: 1.25,
      ),
      titleLarge: GoogleFonts.fredoka(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: ink,
      ),
      titleMedium: GoogleFonts.plusJakartaSans(
        fontSize: 15.5,
        fontWeight: FontWeight.w700,
        color: ink,
      ),
      bodyLarge: GoogleFonts.plusJakartaSans(
        fontSize: 16,
        fontWeight: FontWeight.w500,
        color: ink,
        height: 1.5,
      ),
      bodyMedium: GoogleFonts.plusJakartaSans(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: ink,
        height: 1.45,
      ),
      bodySmall: GoogleFonts.plusJakartaSans(
        fontSize: 12.5,
        fontWeight: FontWeight.w500,
        color: muted,
        height: 1.35,
      ),
      labelLarge: GoogleFonts.fredoka(
        fontSize: 14.5,
        fontWeight: FontWeight.w600,
        color: ink,
      ),
      labelMedium: GoogleFonts.plusJakartaSans(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: muted,
      ),
    );
  }
}
