import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/dates.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../more/accounts.dart';
import '../more/budgets.dart';
import '../more/goals.dart';
import '../more/recurring.dart';
import '../sea/sea.dart';
import '../sea/sea_look.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/arrival.dart';
import '../widgets/common.dart';
import '../widgets/private.dart';

/// The Wallet tab: what there is, and the plans for it. A plan that is not in
/// use yet is one line at the bottom instead of an empty section.
class WalletScreen extends ConsumerWidget {
  const WalletScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fx = ref.watch(fxProvider);
    final accounts = ref.watch(activeAccountsProvider);
    final balances = ref.watch(balancesProvider);
    final budgets = [...ref.watch(budgetStatusesProvider)]..sort((a, b) => b.ratio.compareTo(a.ratio));
    final soon = today().add(const Duration(days: 31));
    final active = [
      for (final r in ref.watch(recurringProvider))
        if (r.active) r,
    ]..sort((a, b) => a.nextDate.compareTo(b.nextDate));
    final upcoming = [
      for (final r in active)
        if (!dayOf(r.nextDate).isAfter(soon)) r,
    ];
    final goals = [
      for (final g in ref.watch(goalsProvider))
        if (!g.archived) g,
    ];
    final muted = context.scheme.onSurfaceVariant;

    Widget section(String title, {VoidCallback? onAll, String action = 'See all', required Widget child}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          title,
          action: onAll == null ? null : action,
          onAction: onAll,
          padding: const EdgeInsets.fromLTRB(8, 0, 2, 8),
        ),
        child,
      ],
    );
    Widget list(List<Widget> rows) => Panel(
      padding: const EdgeInsets.all(6),
      child: Column(children: rows),
    );

    final sections = [
      section(
        'Accounts',
        action: 'Manage',
        onAll: () => openPage<void>(context, const AccountsScreen()),
        child: list([
          for (final a in accounts)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
              leading: IconBadge(icon: iconFor(a.icon), color: Color(a.color)),
              title: Text(a.name),
              trailing: MoneyText(
                balances[a.id] ?? 0,
                a.currency,
                style: context.text.titleSmall?.copyWith(fontSize: 15),
                color: (balances[a.id] ?? 0) < 0 ? context.colors.expense : null,
              ),
              onTap: () => openAccount(context, a),
            ),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            leading: IconBadge(icon: Icons.add_rounded, color: context.scheme.outline),
            title: Text('Add account', style: TextStyle(color: muted)),
            onTap: () => openAccountForm(context),
          ),
        ]),
      ),
      if (budgets.isNotEmpty)
        section(
          'Budgets',
          onAll: () => openPage<void>(context, const BudgetsScreen()),
          child: list([for (final s in budgets.take(4)) BudgetRow(s)]),
        ),
      if (active.isNotEmpty)
        section(
          'Coming up',
          onAll: () => openPage<void>(context, const RecurringScreen()),
          child: list([
            for (final r in upcoming.take(4)) RecurringTile(r),
            if (upcoming.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Nothing in the next month.', style: TextStyle(color: muted)),
              ),
          ]),
        ),
      if (goals.isNotEmpty)
        section(
          'Saving for',
          onAll: () => openPage<void>(context, const GoalsScreen()),
          child: Column(
            children: [
              for (final (i, g) in goals.take(2).indexed) ...[if (i > 0) const SizedBox(height: 10), GoalCard(g)],
            ],
          ),
        ),
      if (budgets.isEmpty || active.isEmpty || goals.isEmpty)
        section(
          'When you want more',
          child: list([
            if (budgets.isEmpty)
              _Start(
                icon: Icons.pie_chart_rounded,
                color: const Color(0xFFF97316),
                title: 'Set a budget',
                subtitle: 'See what is left to spend this month',
                onTap: () => openBudgetForm(context),
              ),
            if (active.isEmpty)
              _Start(
                icon: Icons.autorenew_rounded,
                color: const Color(0xFF0EA5E9),
                title: 'Add a repeating bill',
                subtitle: 'Rent and subscriptions record themselves',
                onTap: () => openPage<void>(context, const RecurringScreen()),
              ),
            if (goals.isEmpty)
              _Start(
                icon: Icons.savings_rounded,
                color: const Color(0xFF10B981),
                title: 'Save for something',
                subtitle: 'Set a target and watch it fill up',
                onTap: () => openPage<void>(context, const GoalsScreen()),
              ),
          ]),
        ),
    ];

    // The fullest accounts float by as bubbles, larger the more is in them.
    final full = [
      for (final a in accounts)
        if ((balances[a.id] ?? 0) > 0) (a, fx.convert(balances[a.id]!, a.currency, fx.base)),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    const places = [Offset(0.8, 0.57), Offset(0.56, 0.68), Offset(0.92, 0.79), Offset(0.7, 0.83), Offset(0.42, 0.82)];

    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          Sea(
            look: SeaLook.now(context),
            view: SeaView.flat(1.12, whaleX: 0.2, whaleY: 0.72, dive: 1),
            floaters: [
              for (final (i, (a, value)) in full.take(places.length).indexed)
                SeaFloater(
                  x: places[i].dx,
                  y: places[i].dy,
                  size: 34 + 38 * math.sqrt(value / full.first.$2),
                  child: _Bubble(icon: iconFor(a.icon), color: Color(a.color)),
                ),
            ],
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 6, 24, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 48,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text('Wallet', style: context.text.titleLarge?.copyWith(color: Colors.white)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'You have',
                    style: context.text.titleSmall?.copyWith(color: Colors.white.withValues(alpha: 0.8)),
                  ),
                  const SizedBox(height: 4),
                  BigMoney(ref.watch(netWorthProvider), fx.base, size: 52, color: Colors.white),
                  // The first account is made without asking what is in it.
                  if (accounts.length == 1 && accounts.first.openingBalance == 0)
                    TextButton(
                      style: TextButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: Colors.white),
                      onPressed: () => openAccountForm(context, existing: accounts.first),
                      child: const Text('Not right? Set what you have now'),
                    ),
                ],
              ),
            ),
          ),
          Arrive(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: ColumnsLayout(gap: 24, maxColumns: 2, children: sections),
            ),
          ),
        ],
      ),
    ).private(PrivateScreen.wallet);
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.maxWidth;
      return DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            center: const Alignment(-0.35, -0.45),
            radius: 0.95,
            colors: [Color.lerp(color, Colors.white, 0.45)!, color],
          ),
          border: Border.all(color: Colors.white.withValues(alpha: 0.55), width: 1.5),
        ),
        child: Icon(icon, size: size * 0.44, color: Colors.white),
      );
    },
  );
}

/// An invitation to start using a plan.
class _Start extends StatelessWidget {
  const _Start({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
    leading: IconBadge(icon: icon, color: color),
    title: Text(title),
    subtitle: Text(subtitle),
    trailing: const Icon(Icons.chevron_right_rounded),
    onTap: onTap,
  );
}
