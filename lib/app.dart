import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'data/models.dart';
import 'state/providers.dart';
import 'ui/app_keys.dart';
import 'ui/lock_gate.dart';
import 'ui/onboarding.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

class ExpenseApp extends ConsumerWidget {
  const ExpenseApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final seed = Color(s.seedColor);
    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) {
        final light = s.useDynamicColor && lightDynamic != null
            ? lightDynamic.harmonized()
            : buildScheme(seed, Brightness.light);
        final dark = s.useDynamicColor && darkDynamic != null
            ? blackenIfNeeded(darkDynamic.harmonized(), s.amoled)
            : buildScheme(seed, Brightness.dark, amoled: s.amoled);
        return MaterialApp(
          title: 'Expense Tracker',
          debugShowCheckedModeBanner: false,
          navigatorKey: rootNavigatorKey,
          scaffoldMessengerKey: messengerKey,
          theme: buildTheme(light),
          darkTheme: buildTheme(dark),
          themeMode: switch (s.themeMode) {
            AppThemeMode.system => ThemeMode.system,
            AppThemeMode.light => ThemeMode.light,
            AppThemeMode.dark => ThemeMode.dark,
          },
          // The lock sits above the navigator so it also covers open pages
          // and dialogs.
          builder: (context, child) => LockGate(child: child!),
          home: AnimatedSwitcher(
            duration: const Duration(milliseconds: 450),
            child: s.onboarded
                ? const HomeShell(key: ValueKey('shell'))
                : const Onboarding(key: ValueKey('onboarding')),
          ),
        );
      },
    );
  }
}
