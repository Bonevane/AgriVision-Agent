import 'package:flutter/material.dart';

/// "Fasal": the farmer build's design system, following Material 3 Expressive.
/// Drafts: https://claude.ai/artifact/QG9XNC43kLLMpYiF5Q8u5U (design system board).
///
/// Urdu rules baked in here (docs/UX_AUDIT.md 11.3):
/// - Noto Naskh Arabic for all Urdu. It has one weight here, so hierarchy comes
///   from size and colour; never ask for bold Urdu.
/// - Line height about 1.75: Naskh marks above and below clip with tighter lines.
/// - No letter-spacing (it breaks the joined letters).
/// - Numbers and Latin names in Google Sans Flex (see [Num] in fasal_widgets.dart).

class Fasal {
  static const urduFont = 'NotoNaskhArabic';
  static const latinFont = 'GoogleSansFlex';

  /// Google Sans Flex without the space glyph, first in Urdu text (see _textTheme).
  static const latinInUrduFont = 'GoogleSansFlexUrdu';

  // Colour roles (light). Tonal green from a field-green seed, wheat-gold tertiary.
  static const primary = Color(0xFF2E6B36);
  static const onPrimary = Colors.white;
  static const primaryContainer = Color(0xFFB4F0B0);
  static const onPrimaryContainer = Color(0xFF002106);
  static const secondary = Color(0xFF52634F);
  static const secondaryContainer = Color(0xFFD5E8CF);
  static const onSecondaryContainer = Color(0xFF111F0F);
  static const tertiary = Color(0xFF7A5900);
  static const tertiaryContainer = Color(0xFFFFDF9C);
  static const onTertiaryContainer = Color(0xFF261A00);
  static const error = Color(0xFFBA1A1A);
  static const errorContainer = Color(0xFFFFDAD6);
  static const onErrorContainer = Color(0xFF410002);
  static const surface = Color(0xFFF8FAF0);
  static const surfaceContainerLow = Color(0xFFF2F5EA);
  static const surfaceContainer = Color(0xFFECEFE4);
  static const surfaceContainerHigh = Color(0xFFE6E9DF);
  static const onSurface = Color(0xFF191D16);
  static const onSurfaceVariant = Color(0xFF43493F);
  static const outline = Color(0xFF73796E);
  static const outlineVariant = Color(0xFFC3C8BB);

  // Water (irrigation, location): a blue that differs in lightness from green.
  static const water = Color(0xFF2F5E8F);
  static const waterContainer = Color(0xFFD3E4FF);
  static const onWaterContainer = Color(0xFF001C38);

  static const colorScheme = ColorScheme(
    brightness: Brightness.light,
    primary: primary,
    onPrimary: onPrimary,
    primaryContainer: primaryContainer,
    onPrimaryContainer: onPrimaryContainer,
    secondary: secondary,
    onSecondary: Colors.white,
    secondaryContainer: secondaryContainer,
    onSecondaryContainer: onSecondaryContainer,
    tertiary: tertiary,
    onTertiary: Colors.white,
    tertiaryContainer: tertiaryContainer,
    onTertiaryContainer: onTertiaryContainer,
    error: error,
    onError: Colors.white,
    errorContainer: errorContainer,
    onErrorContainer: onErrorContainer,
    surface: surface,
    onSurface: onSurface,
    onSurfaceVariant: onSurfaceVariant,
    surfaceContainerLowest: Colors.white,
    surfaceContainerLow: surfaceContainerLow,
    surfaceContainer: surfaceContainer,
    surfaceContainerHigh: surfaceContainerHigh,
    surfaceContainerHighest: Color(0xFFE0E4D9),
    outline: outline,
    outlineVariant: outlineVariant,
    inverseSurface: Color(0xFF2E322A),
    onInverseSurface: Color(0xFFEFF2E7),
    inversePrimary: Color(0xFF98D89A),
  );

  /// Line height for Urdu text.
  static const urduHeight = 1.75;

  static bool isUrdu(BuildContext context) => Localizations.localeOf(context).languageCode == 'ur';
}

/// Spacing scale in dp. Tight inside a group (a title and its line under it),
/// generous between groups, so a screen reads as a few clear blocks instead of
/// one column of text.
class Space {
  static const xs = 4.0;
  static const s = 8.0;
  static const m = 12.0;
  static const l = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;
}

/// The type scale. Urdu sizes run about 10% larger than Latin ones because
/// Naskh reads smaller at the same point size.
TextTheme _textTheme({required bool urdu}) {
  // Google Sans Flex first in both languages: it is subset to Latin, so Urdu
  // letters fall through to Noto Naskh Arabic while digits and Latin names ("Nativo",
  // "2026") stay in Google Sans Flex. Naskh's own Latin glyphs never show.
  // In Urdu the first font also has no space glyph, so word spacing is
  // Noto Naskh Arabic's (Google Sans Flex's space is too wide for Urdu).
  final family = urdu ? Fasal.latinInUrduFont : Fasal.latinFont;
  const fallback = [Fasal.urduFont];
  final h = urdu ? Fasal.urduHeight : 1.45;
  final scale = urdu ? 1.1 : 1.0;
  TextStyle s(double size, {FontWeight latinWeight = FontWeight.w400, double? height}) => TextStyle(
        fontFamily: family,
        fontFamilyFallback: fallback,
        fontSize: size * scale,
        // The Urdu font has one weight: asking for bold would fake it. Latin gets weights.
        fontWeight: urdu ? FontWeight.w400 : latinWeight,
        height: height ?? h,
        letterSpacing: 0,
        color: Fasal.onSurface,
      );
  return TextTheme(
    displayLarge: s(48, latinWeight: FontWeight.w600, height: urdu ? 1.5 : 1.1),
    displayMedium: s(40, latinWeight: FontWeight.w600, height: urdu ? 1.5 : 1.1),
    displaySmall: s(34, latinWeight: FontWeight.w600, height: urdu ? 1.5 : 1.15),
    headlineLarge: s(30, latinWeight: FontWeight.w600, height: urdu ? 1.5 : 1.2),
    headlineMedium: s(27, latinWeight: FontWeight.w600, height: urdu ? 1.5 : 1.2),
    headlineSmall: s(24, latinWeight: FontWeight.w600, height: urdu ? 1.5 : 1.25),
    titleLarge: s(21, latinWeight: FontWeight.w600, height: urdu ? null : 1.3),
    titleMedium: s(18, latinWeight: FontWeight.w600, height: urdu ? null : 1.3),
    titleSmall: s(16, latinWeight: FontWeight.w600, height: urdu ? null : 1.3),
    bodyLarge: s(17),
    bodyMedium: s(15.5),
    bodySmall: s(14),
    labelLarge: s(16, latinWeight: FontWeight.w600),
    labelMedium: s(14, latinWeight: FontWeight.w600),
    labelSmall: s(13, latinWeight: FontWeight.w600),
  );
}

/// Digits in Google Sans Flex at [base]'s size, with a normal line height.
TextStyle numStyleFor(TextStyle base) => base.copyWith(fontFamily: Fasal.latinFont, height: 1.2);

ThemeData fasalTheme(Locale locale) {
  final urdu = locale.languageCode == 'ur';
  final text = _textTheme(urdu: urdu);
  const cs = Fasal.colorScheme;
  const stadium = StadiumBorder();
  return ThemeData(
    useMaterial3: true,
    colorScheme: cs,
    scaffoldBackgroundColor: cs.surface,
    textTheme: text,
    fontFamily: urdu ? Fasal.latinInUrduFont : Fasal.latinFont,
    iconTheme: const IconThemeData(size: 24, weight: 500, opticalSize: 24, color: Fasal.onSurfaceVariant),
    appBarTheme: AppBarTheme(
      backgroundColor: cs.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: text.headlineSmall,
      iconTheme: const IconThemeData(color: Fasal.onSurface, weight: 500),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 64),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        shape: stadium,
        textStyle: text.titleLarge,
        iconSize: 26,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(52, 52),
        shape: stadium,
        side: const BorderSide(color: Fasal.outlineVariant),
        foregroundColor: Fasal.onSurface,
        textStyle: text.titleMedium,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(48, 48), textStyle: text.titleMedium),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      side: const BorderSide(color: Fasal.outlineVariant),
      labelStyle: text.bodyLarge,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: cs.surfaceContainer,
      indicatorColor: cs.secondaryContainer,
      indicatorShape: stadium,
      height: urdu ? 84 : 76,
      labelTextStyle: WidgetStatePropertyAll(text.bodyMedium!.copyWith(height: urdu ? 1.7 : 1.2)),
      iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
            size: 24,
            fill: states.contains(WidgetState.selected) ? 1 : 0,
            color: states.contains(WidgetState.selected) ? Fasal.onSecondaryContainer : Fasal.onSurfaceVariant,
          )),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      contentTextStyle: text.bodyLarge!.copyWith(color: cs.onInverseSurface),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      titleTextStyle: text.headlineSmall,
      contentTextStyle: text.bodyLarge,
    ),
    // The calendar packs text into fixed-height cells: the Urdu 1.75 line
    // height overflows them, so the picker uses tighter lines.
    datePickerTheme: DatePickerThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      headerHeadlineStyle: text.headlineMedium!.copyWith(height: urdu ? 1.45 : 1.2),
      headerHelpStyle: text.titleSmall!.copyWith(height: urdu ? 1.4 : 1.2),
      weekdayStyle: text.bodyMedium!.copyWith(height: urdu ? 1.3 : 1.2),
      dayStyle: numStyleFor(text.bodyLarge!),
      yearStyle: numStyleFor(text.bodyLarge!),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Fasal.surface,
      showDragHandle: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(32))),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
    }),
  );
}
