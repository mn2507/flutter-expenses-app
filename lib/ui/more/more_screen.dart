import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/providers.dart';
import '../scan/scan_receipt.dart';
import '../settings/settings_screen.dart';
import '../split/person_form.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';
import 'accounts.dart';
import 'budgets.dart';
import 'calendar.dart';
import 'categories.dart';
import 'goals.dart';
import 'recurring.dart';

/// The More tab: everything that is not on the other four tabs.
class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final counts = (
      accounts: ref.watch(activeAccountsProvider).length,
      budgets: ref.watch(budgetsProvider).where((b) => !b.archived).length,
      recurring: ref.watch(recurringProvider).where((r) => r.active).length,
      goals: ref.watch(goalsProvider).where((g) => !g.archived).length,
    );

    final tiles = [
      _Tile(
        Icons.account_balance_wallet_rounded,
        'Accounts',
        counts.accounts == 0 ? 'Cash, banks, cards' : '${counts.accounts} in use',
        const Color(0xFF3B82F6),
        () => openPage<void>(context, const AccountsScreen()),
      ),
      _Tile(
        Icons.pie_chart_rounded,
        'Budgets',
        counts.budgets == 0 ? 'Set spending limits' : '${counts.budgets} active',
        const Color(0xFFF97316),
        () => openPage<void>(context, const BudgetsScreen()),
      ),
      _Tile(
        Icons.autorenew_rounded,
        'Repeating and bills',
        counts.recurring == 0 ? 'Rent, subscriptions, salary' : '${counts.recurring} active',
        const Color(0xFF06B6D4),
        () => openPage<void>(context, const RecurringScreen()),
      ),
      _Tile(
        Icons.savings_rounded,
        'Savings goals',
        counts.goals == 0 ? 'Save for something' : '${counts.goals} in progress',
        const Color(0xFF10B981),
        () => openPage<void>(context, const GoalsScreen()),
      ),
      _Tile(
        Icons.calendar_month_rounded,
        'Calendar',
        'Spending day by day',
        const Color(0xFF8B5CF6),
        () => openPage<void>(context, const CalendarScreen()),
      ),
      _Tile(
        Icons.document_scanner_rounded,
        'Scan a receipt',
        'Fill in a transaction from a photo',
        const Color(0xFFEC4899),
        () => startScanFlow(context, ref),
      ),
      _Tile(
        Icons.category_rounded,
        'Categories',
        'Rename, recolor, add your own',
        const Color(0xFFF59E0B),
        () => openPage<void>(context, const CategoriesScreen()),
      ),
      _Tile(
        Icons.settings_rounded,
        'Settings',
        'Theme, currency, backup, lock',
        const Color(0xFF64748B),
        () => openPage<void>(context, const SettingsScreen()),
      ),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 4, 16, bottomInset(context)),
        children: [
          Panel(
            onTap: () => openPersonForm(context, existing: me),
            child: Row(
              children: [
                PersonAvatar(me, size: 52),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(me.name == 'You' ? 'Add your name' : me.name, style: context.text.titleMedium),
                      Text(
                        'Your profile on shared bills',
                        style: context.text.bodySmall?.copyWith(color: context.scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: context.scheme.onSurfaceVariant),
              ],
            ),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = (constraints.maxWidth / 300).floor().clamp(1, 4);
              const gap = 12.0;
              final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final (i, t) in tiles.indexed) SizedBox(width: width, child: t.entrance(i)),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.icon, this.title, this.subtitle, this.color, this.onTap);

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Panel(
    onTap: onTap,
    padding: const EdgeInsets.all(14),
    radius: 22,
    child: Row(
      children: [
        IconBadge(icon: icon, color: color, size: 46),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: context.text.titleSmall),
              Text(
                subtitle,
                style: context.text.bodySmall?.copyWith(color: context.scheme.onSurfaceVariant),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        Icon(Icons.chevron_right_rounded, color: context.scheme.onSurfaceVariant),
      ],
    ),
  );
}
