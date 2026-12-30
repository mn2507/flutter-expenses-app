import 'dart:ui' show PointerDeviceKind;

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
    // Only what is used here: a new theme rebuilds every screen, for as long as
    // it takes to fade in.
    final s = ref.watch(
      settingsProvider.select(
        (s) => (
          seedColor: s.seedColor,
          useDynamicColor: s.useDynamicColor,
          amoled: s.amoled,
          themeMode: s.themeMode,
          onboarded: s.onboarded,
        ),
      ),
    );
    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) {
        final chosen = Color(s.seedColor);
        final lightAccent = s.useDynamicColor ? lightDynamic?.primary ?? chosen : chosen;
        final darkAccent = s.useDynamicColor ? darkDynamic?.primary ?? chosen : chosen;
        return MaterialApp(
          title: 'Whalespend',
          debugShowCheckedModeBanner: false,
          // Rows of buttons can be dragged with a mouse, as with a finger.
          scrollBehavior: const MaterialScrollBehavior().copyWith(dragDevices: PointerDeviceKind.values.toSet()),
          navigatorKey: rootNavigatorKey,
          scaffoldMessengerKey: messengerKey,
          theme: buildTheme(lightAccent, Brightness.light),
          darkTheme: buildTheme(darkAccent, Brightness.dark, amoled: s.amoled),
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
