import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Shown instead of the app when the stored entries cannot be opened. Nothing
/// is changed or removed, so trying again is always safe.
class StartProblem extends StatelessWidget {
  const StartProblem({super.key, required this.retry});

  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildTheme(const Color(0xFFFFC533), Brightness.light),
    darkTheme: buildTheme(const Color(0xFFFFC533), Brightness.dark),
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Your entries could not be opened', style: context.text.titleLarge, textAlign: TextAlign.center),
                const SizedBox(height: 12),
                const Text(
                  'They are still on this device. Try again, and if that does not help, restart the device.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                FilledButton(onPressed: retry, child: const Text('Try again')),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
