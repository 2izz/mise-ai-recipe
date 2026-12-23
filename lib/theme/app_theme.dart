import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Editorial culinary design system inspired by Mela and NYT Cooking:
/// - Fraunces editorial serif headings paired with Inter body & tabular numerals
/// - Warm Alabaster (#FAF8F5) / Pure White (#FFFFFF) surfaces with 0.5px hairline borders (#E6E0D6)
/// - Deep Espresso ink (#1C1917) and a single muted Terracotta accent (#C85A32)
/// - Matching warm dark editorial mode (#141210 / #1E1B18)
class AppTheme {
  // Primary Editorial Accent (Muted Terracotta)
  static const Color terracotta = Color(0xFFC85A32);
  static const Color terracottaDeep = Color(0xFFA84622);
  static const Color terracottaDarkMode = Color(0xFFDF7850);

  // Subtle Semantic Tones
  static const Color sage = Color(0xFF4E7A5B);
  static const Color sageDeep = Color(0xFF3A6046);
  static const Color ochre = Color(0xFFD4A34A);
  static const Color ochreInk = Color(0xFF5C4312);
  static const Color errorRed = Color(0xFFC0392B);
  static const Color errorRedDark = Color(0xFFE0665B);

  // Editorial Light Palette
  static const Color alabasterBg = Color(0xFFFAF8F5);
  static const Color pureWhite = Color(0xFFFFFFFF);
  static const Color warmStoneSurface = Color(0xFFF3EFE9);
  static const Color hairlineLight = Color(0xFFE6E0D6);
  static const Color espressoInk = Color(0xFF1C1917);
  static const Color mutedStone = Color(0xFF78716C);

  // Editorial Dark Palette
  static const Color charcoalBg = Color(0xFF141210);
  static const Color charcoalSurface = Color(0xFF1E1B18);
  static const Color charcoalSurfaceAlt = Color(0xFF282420);
  static const Color hairlineDark = Color(0xFF302B26);
  static const Color parchmentInk = Color(0xFFF5F2ED);
  static const Color warmGrayMuted = Color(0xFFA8A29E);

  // Legacy color aliases mapped cleanly onto the editorial palette
  static const Color coral = terracotta;
  static const Color coralDeep = terracottaDeep;
  static const Color matcha = sage;
  static const Color matchaDeep = sageDeep;
  static const Color butter = ochre;
  static const Color butterDeep = ochre;
  static const Color butterInk = ochreInk;
  static const Color creamBg = alabasterBg;
  static const Color creamSurface = pureWhite;
  static const Color creamSurfaceAlt = warmStoneSurface;
  static const Color toastedBorder = hairlineLight;
  static const Color espressoBg = charcoalBg;
  static const Color caramelSurface = charcoalSurface;
  static const Color caramelSurfaceAlt = charcoalSurfaceAlt;
  static const Color mochaBorder = hairlineDark;

  /// Crisp 0.5px hairline border color for the active brightness.
  static Color hairline(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark
        ? hairlineDark
        : hairlineLight;
  }

  /// Editorial elevated card decoration: pure white (or warm charcoal) surface,
  /// crisp 0.5px hairline border, and subtle diffused elevation (blurRadius 16, 4% black).
  static BoxDecoration editorialCard(
    BuildContext context, {
    Color? color,
    Color? borderColor,
    double radius = 16,
    bool elevated = true,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return BoxDecoration(
      color: color ?? theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: borderColor ?? (isDark ? hairlineDark : hairlineLight),
        width: 0.5,
      ),
      boxShadow: elevated
          ? [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.04),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ]
          : null,
    );
  }

  /// Unified card helper forwarding to [editorialCard] for clean consistency.
  static BoxDecoration bentoDecoration(
    BuildContext context, {
    Color? color,
    Color? borderColor,
    Color? lipColor,
    double radius = 16,
    double bottomDepth = 0,
  }) {
    return editorialCard(
      context,
      color: color,
      borderColor: borderColor,
      radius: radius,
    );
  }

  static Color cardBottomLip(BuildContext context) => Colors.transparent;

  /// Understated text style with tabular numerals for measurements and countdowns.
  static TextStyle tabular(TextStyle? base) {
    return (base ?? const TextStyle()).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  /// Kept empty intentionally so category tags stay crisp, editorial, and uncluttered.
  static String categoryEmoji(String category) => '';

  static ThemeData light() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: ColorScheme.fromSeed(
        seedColor: terracotta,
        brightness: Brightness.light,
        primary: terracotta,
        onPrimary: Colors.white,
        secondary: sage,
        onSecondary: Colors.white,
        tertiary: ochre,
        onTertiary: ochreInk,
        error: errorRed,
        onError: Colors.white,
        surface: pureWhite,
        onSurface: espressoInk,
        surfaceContainerHighest: warmStoneSurface,
        outlineVariant: hairlineLight,
      ),
      scaffoldBackgroundColor: alabasterBg,
    );

    final textTheme = _buildTextTheme(base.textTheme, espressoInk, mutedStone);

    return base.copyWith(
      textTheme: textTheme,
      dividerTheme: const DividerThemeData(
        color: hairlineLight,
        thickness: 0.5,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: alabasterBg,
        foregroundColor: espressoInk,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.headlineSmall,
      ),
      cardTheme: CardThemeData(
        color: pureWhite,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: hairlineLight, width: 0.5),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: pureWhite,
        hintStyle: textTheme.bodyMedium?.copyWith(color: mutedStone),
        labelStyle: textTheme.bodyMedium?.copyWith(color: mutedStone),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: hairlineLight, width: 1.0),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: hairlineLight, width: 1.0),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: terracotta, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: errorRed, width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: errorRed, width: 1.8),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        side: const BorderSide(color: hairlineLight, width: 0.5),
        backgroundColor: pureWhite,
        labelStyle: textTheme.labelMedium?.copyWith(color: espressoInk),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: terracotta,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: GoogleFonts.inter(
            fontWeight: FontWeight.w600,
            fontSize: 15,
            letterSpacing: -0.1,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: espressoInk,
          backgroundColor: pureWhite,
          side: const BorderSide(color: hairlineLight, width: 1.0),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: GoogleFonts.inter(
            fontWeight: FontWeight.w600,
            fontSize: 14.5,
            letterSpacing: -0.1,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: espressoInk,
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: alabasterBg),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  static ThemeData dark() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(
        seedColor: terracottaDarkMode,
        brightness: Brightness.dark,
        primary: terracottaDarkMode,
        onPrimary: const Color(0xFF1A0D08),
        secondary: const Color(0xFF6FA37E),
        onSecondary: const Color(0xFF0E2115),
        tertiary: const Color(0xFFE0B866),
        onTertiary: const Color(0xFF2B1F06),
        error: errorRedDark,
        onError: const Color(0xFF280B08),
        surface: charcoalSurface,
        onSurface: parchmentInk,
        surfaceContainerHighest: charcoalSurfaceAlt,
        outlineVariant: hairlineDark,
      ),
      scaffoldBackgroundColor: charcoalBg,
    );

    final textTheme = _buildTextTheme(base.textTheme, parchmentInk, warmGrayMuted);

    return base.copyWith(
      textTheme: textTheme,
      dividerTheme: const DividerThemeData(
        color: hairlineDark,
        thickness: 0.5,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: charcoalBg,
        foregroundColor: parchmentInk,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.headlineSmall,
      ),
      cardTheme: CardThemeData(
        color: charcoalSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: hairlineDark, width: 0.5),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: charcoalSurface,
        hintStyle: textTheme.bodyMedium?.copyWith(color: warmGrayMuted),
        labelStyle: textTheme.bodyMedium?.copyWith(color: warmGrayMuted),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: hairlineDark, width: 1.0),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: hairlineDark, width: 1.0),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: terracottaDarkMode, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: errorRedDark, width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: errorRedDark, width: 1.8),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        side: const BorderSide(color: hairlineDark, width: 0.5),
        backgroundColor: charcoalSurface,
        labelStyle: textTheme.labelMedium?.copyWith(color: parchmentInk),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: terracottaDarkMode,
          foregroundColor: const Color(0xFF1A0D08),
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: GoogleFonts.inter(
            fontWeight: FontWeight.w600,
            fontSize: 15,
            letterSpacing: -0.1,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: parchmentInk,
          backgroundColor: charcoalSurface,
          side: const BorderSide(color: hairlineDark, width: 1.0),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: GoogleFonts.inter(
            fontWeight: FontWeight.w600,
            fontSize: 14.5,
            letterSpacing: -0.1,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: charcoalSurfaceAlt,
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: parchmentInk),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  static TextTheme _buildTextTheme(TextTheme base, Color ink, Color muted) {
    final bodyBase = GoogleFonts.interTextTheme(base);

    return bodyBase.copyWith(
      displaySmall: GoogleFonts.fraunces(
        fontSize: 30,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.6,
        color: ink,
        height: 1.12,
      ),
      headlineMedium: GoogleFonts.fraunces(
        fontSize: 24,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.4,
        color: ink,
        height: 1.18,
      ),
      headlineSmall: GoogleFonts.fraunces(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
        color: ink,
        height: 1.22,
      ),
      titleLarge: GoogleFonts.fraunces(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        color: ink,
        height: 1.25,
      ),
      titleMedium: GoogleFonts.inter(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
        color: ink,
      ),
      bodyLarge: GoogleFonts.inter(
        fontSize: 16,
        fontWeight: FontWeight.w400,
        color: ink,
        height: 1.55,
      ),
      bodyMedium: GoogleFonts.inter(
        fontSize: 14.5,
        fontWeight: FontWeight.w400,
        color: ink,
        height: 1.5,
      ),
      bodySmall: GoogleFonts.inter(
        fontSize: 12.5,
        fontWeight: FontWeight.w400,
        color: muted,
        height: 1.4,
      ),
      labelLarge: GoogleFonts.inter(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
        color: ink,
      ),
      labelMedium: GoogleFonts.inter(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: muted,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}
