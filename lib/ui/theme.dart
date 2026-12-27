import 'package:material_ui/material_ui.dart';

/// Colors with a fixed meaning across the app.
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.income,
    required this.expense,
    required this.transfer,
    required this.heroStart,
    required this.heroEnd,
    required this.onHero,
  });

  final Color income;
  final Color expense;
  final Color transfer;

  /// Gradient of the balance card.
  final Color heroStart;
  final Color heroEnd;
  final Color onHero;

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    return AppColors(
      income: Color.lerp(income, other.income, t)!,
      expense: Color.lerp(expense, other.expense, t)!,
      transfer: Color.lerp(transfer, other.transfer, t)!,
      heroStart: Color.lerp(heroStart, other.heroStart, t)!,
      heroEnd: Color.lerp(heroEnd, other.heroEnd, t)!,
      onHero: Color.lerp(onHero, other.onHero, t)!,
    );
  }
}

extension ThemeShortcuts on BuildContext {
  ThemeData get theme => Theme.of(this);
  ColorScheme get scheme => Theme.of(this).colorScheme;
  TextTheme get text => Theme.of(this).textTheme;
  AppColors get colors => Theme.of(this).extension<AppColors>()!;
}

const _font = 'PlusJakartaSans';

ColorScheme buildScheme(Color seed, Brightness brightness, {bool amoled = false}) {
  final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
  return amoled && brightness == Brightness.dark ? _blackened(scheme) : scheme;
}

ColorScheme _blackened(ColorScheme s) => s.copyWith(
  surface: Colors.black,
  surfaceDim: Colors.black,
  surfaceContainerLowest: Colors.black,
  surfaceContainerLow: const Color(0xFF0C0C0E),
  surfaceContainer: const Color(0xFF121215),
  surfaceContainerHigh: const Color(0xFF19191D),
  surfaceContainerHighest: const Color(0xFF212126),
);

/// Applies true-black surfaces to a wallpaper-based scheme as well.
ColorScheme blackenIfNeeded(ColorScheme s, bool amoled) =>
    amoled && s.brightness == Brightness.dark ? _blackened(s) : s;

ThemeData buildTheme(ColorScheme scheme) {
  final dark = scheme.brightness == Brightness.dark;
  final base = ThemeData(colorScheme: scheme, fontFamily: _font, useMaterial3: true);

  TextStyle? w(TextStyle? s, FontWeight weight, [double spacing = 0]) =>
      s?.copyWith(fontWeight: weight, letterSpacing: spacing);

  final t = base.textTheme;
  final textTheme = t.copyWith(
    displayLarge: w(t.displayLarge, FontWeight.w800, -1.5),
    displayMedium: w(t.displayMedium, FontWeight.w800, -1),
    displaySmall: w(t.displaySmall, FontWeight.w800, -0.8),
    headlineLarge: w(t.headlineLarge, FontWeight.w800, -0.6),
    headlineMedium: w(t.headlineMedium, FontWeight.w700, -0.5),
    headlineSmall: w(t.headlineSmall, FontWeight.w700, -0.3),
    titleLarge: w(t.titleLarge, FontWeight.w700, -0.2),
    titleMedium: w(t.titleMedium, FontWeight.w700),
    titleSmall: w(t.titleSmall, FontWeight.w600),
    labelLarge: w(t.labelLarge, FontWeight.w600),
    labelMedium: w(t.labelMedium, FontWeight.w600),
    labelSmall: w(t.labelSmall, FontWeight.w600, 0.2),
    bodyLarge: w(t.bodyLarge, FontWeight.w500),
    bodyMedium: w(t.bodyMedium, FontWeight.w500),
    bodySmall: w(t.bodySmall, FontWeight.w500),
  );

  final rounded16 = RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
  const buttonPadding = EdgeInsets.symmetric(horizontal: 22, vertical: 14);

  return base.copyWith(
    textTheme: textTheme,
    scaffoldBackgroundColor: scheme.surface,
    splashFactory: InkSparkle.splashFactory,
    extensions: [
      AppColors(
        income: dark ? const Color(0xFF4ADE80) : const Color(0xFF0E9F6E),
        expense: dark ? const Color(0xFFFF8589) : const Color(0xFFE5484D),
        transfer: dark ? const Color(0xFF7CB7FF) : const Color(0xFF2F6FEB),
        heroStart: dark ? scheme.primaryContainer : scheme.primary,
        heroEnd: dark
            ? Color.lerp(scheme.primaryContainer, scheme.tertiaryContainer, 0.85)!
            : Color.lerp(scheme.primary, scheme.tertiary, 0.85)!,
        onHero: dark ? scheme.onPrimaryContainer : scheme.onPrimary,
      ),
    ],
    appBarTheme: AppBarTheme(
      centerTitle: false,
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: textTheme.titleLarge?.copyWith(color: scheme.onSurface),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        padding: buttonPadding,
        textStyle: textTheme.labelLarge?.copyWith(fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(padding: buttonPadding),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(textStyle: textTheme.labelLarge),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHigh,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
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
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 68,
      backgroundColor: scheme.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      indicatorColor: scheme.primaryContainer,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => textTheme.labelSmall?.copyWith(
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w600,
          color: states.contains(WidgetState.selected) ? scheme.onSurface : scheme.onSurfaceVariant,
        ),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surfaceContainer,
      indicatorColor: scheme.primaryContainer,
      selectedLabelTextStyle: textTheme.labelMedium?.copyWith(
        color: scheme.onSurface,
        fontWeight: FontWeight.w700,
      ),
      unselectedLabelTextStyle: textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: BorderSide(color: scheme.outlineVariant),
      labelStyle: textTheme.labelLarge,
      showCheckmark: false,
    ),
    listTileTheme: ListTileThemeData(
      shape: rounded16,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      titleTextStyle: textTheme.bodyLarge?.copyWith(
        fontWeight: FontWeight.w600,
        color: scheme.onSurface,
      ),
      subtitleTextStyle: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant.withValues(alpha: 0.5), space: 1),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(textStyle: textTheme.labelLarge),
    ),
    tabBarTheme: TabBarThemeData(
      labelStyle: textTheme.titleSmall,
      unselectedLabelStyle: textTheme.titleSmall,
      dividerColor: Colors.transparent,
      indicatorSize: TabBarIndicatorSize.label,
    ),
    popupMenuTheme: PopupMenuThemeData(
      shape: rounded16,
      color: scheme.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      linearTrackColor: scheme.surfaceContainerHighest,
    ),
  );
}
