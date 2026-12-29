import 'package:material_ui/material_ui.dart';

/// Colors the Material scheme has no place for.
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.income,
    required this.expense,
    required this.transfer,
    required this.accent,
    required this.onAccent,
  });

  /// These three have a fixed meaning across the app.
  final Color income;
  final Color expense;
  final Color transfer;

  /// The one bright color, chosen by the user. It marks the Add button and
  /// whatever is happening now; everything else stays neutral so that the
  /// category colors carry the screen.
  final Color accent;
  final Color onAccent;

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    return AppColors(
      income: Color.lerp(income, other.income, t)!,
      expense: Color.lerp(expense, other.expense, t)!,
      transfer: Color.lerp(transfer, other.transfer, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
    );
  }
}

extension ThemeShortcuts on BuildContext {
  ThemeData get theme => Theme.of(this);
  ColorScheme get scheme => Theme.of(this).colorScheme;
  TextTheme get text => Theme.of(this).textTheme;
  AppColors get colors => Theme.of(this).extension<AppColors>()!;
}

const _font = 'Figtree';

/// For amounts and headings.
const displayFont = 'Gabarito';

const _ink = Color(0xFF15171C);
const _paper = Color(0xFFF6F7F9);

/// Black or white, whichever reads better on [c].
Color inkOn(Color c) => c.computeLuminance() > 0.5 ? _ink : Colors.white;

/// Neutral surfaces and ink-colored controls. Selections are tinted with
/// [accent], which `context.colors.accent` gives at full strength.
ColorScheme _buildScheme(Color accent, Brightness brightness, {required bool amoled}) {
  final dark = brightness == Brightness.dark;
  final base = ColorScheme.fromSeed(seedColor: accent, brightness: brightness);
  final surface = !dark ? _paper : (amoled ? Colors.black : const Color(0xFF0F1115));
  final card = !dark ? Colors.white : (amoled ? const Color(0xFF111318) : const Color(0xFF1A1D23));
  final on = dark ? const Color(0xFFF2F3F6) : _ink;
  final tint = Color.alphaBlend(accent.withValues(alpha: dark ? 0.26 : 0.24), card);
  return base.copyWith(
    primary: on,
    onPrimary: dark ? _ink : Colors.white,
    primaryContainer: tint,
    onPrimaryContainer: on,
    secondary: on,
    onSecondary: dark ? _ink : Colors.white,
    secondaryContainer: tint,
    onSecondaryContainer: on,
    tertiaryContainer: tint,
    onTertiaryContainer: on,
    surface: surface,
    onSurface: on,
    onSurfaceVariant: dark ? const Color(0xFFA0A6B2) : const Color(0xFF646A76),
    surfaceDim: surface,
    surfaceBright: card,
    surfaceContainerLowest: card,
    surfaceContainerLow: card,
    surfaceContainer: card,
    surfaceContainerHigh: dark ? const Color(0xFF242831) : const Color(0xFFECEEF2),
    surfaceContainerHighest: dark ? const Color(0xFF2D323C) : const Color(0xFFE3E6EB),
    outline: dark ? const Color(0xFF6E7582) : const Color(0xFF8D93A0),
    outlineVariant: dark ? const Color(0xFF333844) : const Color(0xFFD9DDE4),
    inverseSurface: dark ? const Color(0xFFF2F3F6) : _ink,
    onInverseSurface: dark ? _ink : Colors.white,
    inversePrimary: dark ? _ink : accent,
    error: dark ? const Color(0xFFFF8589) : const Color(0xFFD93A40),
    onError: dark ? _ink : Colors.white,
    surfaceTint: Colors.transparent,
  );
}

/// The app's theme. [amoled] makes a dark theme's background pure black.
ThemeData buildTheme(Color accent, Brightness brightness, {bool amoled = false}) {
  final dark = brightness == Brightness.dark;
  final scheme = _buildScheme(accent, brightness, amoled: amoled);
  final base = ThemeData(colorScheme: scheme, fontFamily: _font, useMaterial3: true);

  TextStyle? w(TextStyle? s, FontWeight weight, [double spacing = 0]) =>
      s?.copyWith(fontWeight: weight, letterSpacing: spacing);

  final t = base.textTheme;
  TextStyle? d(TextStyle? s, FontWeight weight, [double spacing = 0]) =>
      s?.copyWith(fontFamily: displayFont, fontWeight: weight, letterSpacing: spacing);
  final textTheme = t.copyWith(
    displayLarge: d(t.displayLarge, FontWeight.w600, -1),
    displayMedium: d(t.displayMedium, FontWeight.w600, -0.8),
    displaySmall: d(t.displaySmall, FontWeight.w600, -0.6),
    headlineLarge: d(t.headlineLarge, FontWeight.w600, -0.4),
    headlineMedium: d(t.headlineMedium, FontWeight.w600, -0.3),
    headlineSmall: d(t.headlineSmall, FontWeight.w600, -0.2),
    titleLarge: d(t.titleLarge, FontWeight.w600, -0.1),
    titleMedium: w(t.titleMedium, FontWeight.w700),
    titleSmall: w(t.titleSmall, FontWeight.w700),
    labelLarge: w(t.labelLarge, FontWeight.w600),
    labelMedium: w(t.labelMedium, FontWeight.w600),
    labelSmall: w(t.labelSmall, FontWeight.w600, 0.1),
    bodyLarge: w(t.bodyLarge, FontWeight.w500),
    bodyMedium: w(t.bodyMedium, FontWeight.w500),
    bodySmall: w(t.bodySmall, FontWeight.w500),
  );

  final rounded16 = RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
  const buttonPadding = EdgeInsets.symmetric(horizontal: 22, vertical: 14);

  return base.copyWith(
    textTheme: textTheme,
    scaffoldBackgroundColor: scheme.surface,
    // The same calm fade between pages in every browser and desktop.
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        ...const PageTransitionsTheme().builders,
        for (final desktop in [TargetPlatform.macOS, TargetPlatform.windows, TargetPlatform.linux])
          desktop: const FadeForwardsPageTransitionsBuilder(),
      },
    ),
    extensions: [
      AppColors(
        income: dark ? const Color(0xFF4ADE80) : const Color(0xFF0E9F6E),
        expense: dark ? const Color(0xFFFF8589) : const Color(0xFFE5484D),
        transfer: dark ? const Color(0xFF7CB7FF) : const Color(0xFF2F6FEB),
        accent: accent,
        onAccent: inkOn(accent),
      ),
    ],
    appBarTheme: AppBarTheme(
      centerTitle: false,
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: textTheme.titleLarge?.copyWith(color: scheme.onSurface, fontSize: 22),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(padding: buttonPadding, textStyle: textTheme.labelLarge?.copyWith(fontSize: 15)),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(padding: buttonPadding)),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(textStyle: textTheme.labelLarge)),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: accent,
      foregroundColor: inkOn(accent),
      elevation: 0,
      highlightElevation: 0,
      extendedTextStyle: textTheme.labelLarge?.copyWith(fontSize: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHigh,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: scheme.primary, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: scheme.error, width: 1.5),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: scheme.error, width: 2),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surfaceContainer,
      indicatorColor: scheme.primaryContainer,
      selectedIconTheme: IconThemeData(color: scheme.onPrimaryContainer),
      unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
      selectedLabelTextStyle: textTheme.labelLarge?.copyWith(color: scheme.onSurface),
      unselectedLabelTextStyle: textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: BorderSide.none,
      backgroundColor: scheme.surfaceContainerHigh,
      selectedColor: scheme.primary,
      labelStyle: textTheme.labelLarge?.copyWith(
        color: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected) ? scheme.onPrimary : scheme.onSurface,
        ),
      ),
      showCheckmark: false,
    ),
    listTileTheme: ListTileThemeData(
      shape: rounded16,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      titleTextStyle: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600, color: scheme.onSurface),
      subtitleTextStyle: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant.withValues(alpha: 0.5), space: 1),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        textStyle: textTheme.labelLarge,
        backgroundColor: scheme.surfaceContainerHigh,
        selectedBackgroundColor: scheme.primary,
        selectedForegroundColor: scheme.onPrimary,
        side: BorderSide.none,
      ),
    ),
    switchTheme: SwitchThemeData(
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? scheme.primary : scheme.surfaceContainerHighest,
      ),
    ),
    tabBarTheme: TabBarThemeData(
      labelStyle: textTheme.titleSmall,
      unselectedLabelStyle: textTheme.titleSmall,
      dividerColor: Colors.transparent,
      splashBorderRadius: BorderRadius.circular(14),
      indicatorSize: TabBarIndicatorSize.label,
    ),
    popupMenuTheme: PopupMenuThemeData(
      shape: rounded16,
      color: scheme.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(linearTrackColor: scheme.surfaceContainerHighest),
  );
}
