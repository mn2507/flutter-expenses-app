import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../../state/providers.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';

/// Which screens can't be in screenshots.
class PrivateScreensPage extends ConsumerWidget {
  const PrivateScreensPage({super.key});

  static const _rows = {
    PrivateScreen.income: (
      Icons.savings_rounded,
      'Income',
      'Income entries, and income in Insights. Other screens show dots for it: tap them to see the amount.',
    ),
    PrivateScreen.home: (Icons.home_rounded, 'Home', null),
    PrivateScreen.entries: (Icons.receipt_long_rounded, 'Entries', 'Adding, lists and details.'),
    PrivateScreen.insights: (Icons.insights_rounded, 'Insights', 'Charts and the calendar.'),
    PrivateScreen.friends: (Icons.people_rounded, 'Friends', 'Shared bills and who owes what.'),
    PrivateScreen.wallet: (
      Icons.account_balance_wallet_rounded,
      'Wallet',
      'Accounts, budgets, repeating bills and goals.',
    ),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final private = ref.watch(settingsProvider.select((s) => s.privateScreens));
    return Scaffold(
      appBar: AppBar(title: const Text('Private screens')),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 14),
              child: Text(
                'What you turn on here can\'t be in screenshots or screen recordings.',
                style: context.text.bodyMedium?.copyWith(color: context.scheme.onSurfaceVariant),
              ),
            ),
            Panel(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: [
                  for (final MapEntry(key: screen, value: (icon, title, about)) in _rows.entries)
                    SwitchListTile(
                      secondary: Icon(icon),
                      title: Text(title),
                      subtitle: about == null ? null : Text(about),
                      value: private.contains(screen),
                      onChanged: (on) => ref
                          .read(settingsProvider.notifier)
                          .change(
                            (s) => s.copyWith(
                              privateScreens: on
                                  ? {...s.privateScreens, screen}
                                  : s.privateScreens.difference({screen}),
                            ),
                          ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
