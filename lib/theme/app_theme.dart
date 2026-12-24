import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

/// The app's colours for one brightness.
///
/// Read them with `context.colors` so widgets repaint when the phone switches
/// between light and dark. Every text and graphic colour here meets 4.5:1 on
/// the surfaces of its own theme (checked in `test/app_theme_test.dart`).
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.background,
    required this.surface,
    required this.surfaceLow,
    required this.surfaceElevated,
    required this.surfaceHigh,
    required this.border,
    required this.borderSubtle,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.accent,
    required this.accentSoft,
    required this.onAccent,
    required this.accentContainer,
    required this.onAccentContainer,
    required this.protein,
    required this.onProtein,
    required this.proteinContainer,
    required this.onProteinContainer,
    required this.carbs,
    required this.fat,
    required this.warning,
    required this.danger,
    required this.onDanger,
    required this.dangerSoft,
    required this.dangerContainer,
    required this.onDangerContainer,
  });

  /// Sunset palette on dark surfaces.
  static const AppColors dark = AppColors(
    background: Color(0xFF0B0D10),
    surface: Color(0xFF151921),
    surfaceLow: Color(0xFF11151C),
    surfaceElevated: Color(0xFF1B202B),
    surfaceHigh: Color(0xFF222836),
    border: Color(0xFF262D3B),
    borderSubtle: Color(0xFF1C222D),
    textPrimary: Color(0xFFF5F7FA),
    textSecondary: Color(0xFF98A2B3),
    textMuted: Color(0xFF828C9D),
    accent: Color(0xFFFF8A5C),
    accentSoft: Color(0x26FF8A5C),
    onAccent: Color(0xFF2E1206),
    accentContainer: Color(0xFF3D2015),
    onAccentContainer: Color(0xFFFFD0BD),
    protein: Color(0xFF3FDCC4),
    onProtein: Color(0xFF04251F),
    proteinContainer: Color(0xFF12362F),
    onProteinContainer: Color(0xFFC5F5EC),
    carbs: Color(0xFFFFCB47),
    fat: Color(0xFFE58BFF),
    warning: Color(0xFFFFCB47),
    danger: Color(0xFFF87171),
    onDanger: Color(0xFF450A0A),
    dangerSoft: Color(0x26EF4444),
    dangerContainer: Color(0xFF7F1D1D),
    onDangerContainer: Color(0xFFFEF2F2),
  );

  /// Sunset palette on light surfaces.
  static const AppColors light = AppColors(
    background: Color(0xFFF6F7F9),
    surface: Color(0xFFFFFFFF),
    surfaceLow: Color(0xFFF0F2F5),
    surfaceElevated: Color(0xFFF0F2F5),
    surfaceHigh: Color(0xFFE7EAEF),
    border: Color(0xFFD9DEE6),
    borderSubtle: Color(0xFFE7EAEF),
    textPrimary: Color(0xFF12161C),
    textSecondary: Color(0xFF566070),
    textMuted: Color(0xFF616C7C),
    accent: Color(0xFFC2410C),
    accentSoft: Color(0x1FC2410C),
    onAccent: Color(0xFFFFFFFF),
    accentContainer: Color(0xFFFDE4D9),
    onAccentContainer: Color(0xFF6B2406),
    protein: Color(0xFF0A7D6C),
    onProtein: Color(0xFFFFFFFF),
    proteinContainer: Color(0xFFD8F1EC),
    onProteinContainer: Color(0xFF064A40),
    carbs: Color(0xFF8F6400),
    fat: Color(0xFFA93BD1),
    warning: Color(0xFF8F6400),
    danger: Color(0xFFC8261A),
    onDanger: Color(0xFFFFFFFF),
    dangerSoft: Color(0x1FC8261A),
    dangerContainer: Color(0xFFFEE4E2),
    onDangerContainer: Color(0xFF7A271A),
  );

  static AppColors of(BuildContext context) =>
      Theme.of(context).extension<AppColors>() ?? dark;

  final Color background;
  final Color surface;
  final Color surfaceLow;
  final Color surfaceElevated;
  final Color surfaceHigh;
  final Color border;
  final Color borderSubtle;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color accent;
  final Color accentSoft;
  final Color onAccent;
  final Color accentContainer;
  final Color onAccentContainer;
  final Color protein;
  final Color onProtein;
  final Color proteinContainer;
  final Color onProteinContainer;
  final Color carbs;
  final Color fat;
  final Color warning;
  final Color danger;
  final Color onDanger;
  final Color dangerSoft;
  final Color dangerContainer;
  final Color onDangerContainer;

  /// The two palettes are fixed, so there is nothing to override.
  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      background: mix(background, other.background),
      surface: mix(surface, other.surface),
      surfaceLow: mix(surfaceLow, other.surfaceLow),
      surfaceElevated: mix(surfaceElevated, other.surfaceElevated),
      surfaceHigh: mix(surfaceHigh, other.surfaceHigh),
      border: mix(border, other.border),
      borderSubtle: mix(borderSubtle, other.borderSubtle),
      textPrimary: mix(textPrimary, other.textPrimary),
      textSecondary: mix(textSecondary, other.textSecondary),
      textMuted: mix(textMuted, other.textMuted),
      accent: mix(accent, other.accent),
      accentSoft: mix(accentSoft, other.accentSoft),
      onAccent: mix(onAccent, other.onAccent),
      accentContainer: mix(accentContainer, other.accentContainer),
      onAccentContainer: mix(onAccentContainer, other.onAccentContainer),
      protein: mix(protein, other.protein),
      onProtein: mix(onProtein, other.onProtein),
      proteinContainer: mix(proteinContainer, other.proteinContainer),
      onProteinContainer: mix(onProteinContainer, other.onProteinContainer),
      carbs: mix(carbs, other.carbs),
      fat: mix(fat, other.fat),
      warning: mix(warning, other.warning),
      danger: mix(danger, other.danger),
      onDanger: mix(onDanger, other.onDanger),
      dangerSoft: mix(dangerSoft, other.dangerSoft),
      dangerContainer: mix(dangerContainer, other.dangerContainer),
      onDangerContainer: mix(onDangerContainer, other.onDangerContainer),
    );
  }
}

extension AppColorsContext on BuildContext {
  /// The current theme's [AppColors].
  AppColors get colors => AppColors.of(this);
}

class AppTheme {
  AppTheme._();

  static ThemeData dark({bool useGoogleFonts = true}) =>
      _build(AppColors.dark, Brightness.dark, useGoogleFonts);

  static ThemeData light({bool useGoogleFonts = true}) =>
      _build(AppColors.light, Brightness.light, useGoogleFonts);

  static ThemeData _build(
    AppColors c,
    Brightness brightness,
    bool useGoogleFonts,
  ) {
    final base = ThemeData(brightness: brightness, useMaterial3: true);
    final TextTheme textTheme = useGoogleFonts
        ? GoogleFonts.plusJakartaSansTextTheme(base.textTheme)
        : base.textTheme;

    return base.copyWith(
      brightness: brightness,
      extensions: <ThemeExtension<dynamic>>[c],
      scaffoldBackgroundColor: c.background,
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: c.accent,
        onPrimary: c.onAccent,
        primaryContainer: c.accentContainer,
        onPrimaryContainer: c.onAccentContainer,
        secondary: c.protein,
        onSecondary: c.onProtein,
        secondaryContainer: c.proteinContainer,
        onSecondaryContainer: c.onProteinContainer,
        surface: c.surface,
        onSurface: c.textPrimary,
        onSurfaceVariant: c.textSecondary,
        surfaceContainerLowest: c.background,
        surfaceContainerLow: c.surfaceLow,
        surfaceContainer: c.surface,
        surfaceContainerHigh: c.surfaceElevated,
        surfaceContainerHighest: c.surfaceHigh,
        error: c.danger,
        onError: c.onDanger,
        errorContainer: c.dangerContainer,
        onErrorContainer: c.onDangerContainer,
        outline: c.border,
        outlineVariant: c.borderSubtle,
      ),
      textTheme: textTheme.apply(
        bodyColor: c.textPrimary,
        displayColor: c.textPrimary,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: c.background,
        foregroundColor: c.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: c.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: c.border, width: 1),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.surface,
        selectedColor: c.accentSoft,
        checkmarkColor: c.accent,
        surfaceTintColor: Colors.transparent,
        side: BorderSide(color: c.border),
        labelStyle: textTheme.labelLarge?.copyWith(color: c.textPrimary),
      ),
      dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface,
        dragHandleColor: c.textMuted,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surfaceElevated,
        hintStyle: TextStyle(color: c.textSecondary, fontSize: 14),
        labelStyle: TextStyle(color: c.textSecondary, fontSize: 13),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.accent, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.accent,
          foregroundColor: c.onAccent,
          minimumSize: const Size(48, 48),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.textPrimary,
          minimumSize: const Size(48, 48),
          side: BorderSide(color: c.border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.surfaceHigh,
        contentTextStyle: TextStyle(color: c.textPrimary),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: c.border),
        ),
        behavior: SnackBarBehavior.floating,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected)
              ? c.onAccent
              : c.textSecondary;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected) ? c.accent : c.border;
        }),
      ),
    );
  }
}
