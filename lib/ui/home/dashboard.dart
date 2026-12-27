import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../logic/ledger.dart';
import '../../logic/split.dart';
import '../../state/providers.dart';
import '../more/accounts.dart';
import '../more/budgets.dart';
import '../more/goals.dart';
import '../more/recurring.dart';
import '../nav.dart';
import '../reports/charts.dart';
import '../scan/scan_receipt.dart';
import '../split/shared_expense_form.dart';
import '../theme.dart';
import '../transactions/txn_detail.dart';
import '../transactions/txn_form.dart';
import '../transactions/txn_tile.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';

/// The Home tab: the whole picture on one screen.
class Dashboard extends ConsumerWidget {
  const Dashboard({super.key});

  static String _greeting() {
    final h = DateTime.now().hour;
    if (h < 5) return 'Good night';
    if (h < 12) return 'Good morning';
    if (h < 18) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final fx = ref.watch(fxProvider);
    final accountMap = ref.watch(accountMapProvider);
    final categories = ref.watch(categoryMapProvider);
    final txns = ref.watch(sortedTxnsProvider);
    final accounts = ref.watch(activeAccountsProvider);
    final balances = ref.watch(balancesProvider);
    final me = ref.watch(meProvider);
    final muted = context.scheme.onSurfaceVariant;
    final colors = context.colors;

    final month = rangeFor(
      Period.month,
      DateTime.now(),
      firstDayOfWeek: settings.firstDayOfWeek,
      monthStartDay: settings.monthStartDay,
    );
    final totals = totalsFor(txns, month, fx, accountMap);
    final byCategory =
        totalsByCategory(txns, month, TxType.expense, fx, accountMap, categories).entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
    final budgets = [...ref.watch(budgetStatusesProvider)]..sort((a, b) => b.ratio.compareTo(a.ratio));
    final goals = [for (final g in ref.watch(goalsProvider)) if (!g.archived && g.saved < g.target) g];
    final soon = today().add(const Duration(days: 7));
    final upcoming = [
      for (final r in ref.watch(recurringProvider))
        if (r.active && !dayOf(r.nextDate).isAfter(soon)) r,
    ]..sort((a, b) => a.nextDate.compareTo(b.nextDate));
    final owed = overallBalance(ref.watch(friendBalancesProvider));
    final notes = insights(
      txns: txns,
      range: month,
      fx: fx,
      accounts: accountMap,
      categories: categories,
      money: (v) => formatMoney(v, fx.base),
    );

    final hero = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(32),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.heroStart, colors.heroEnd],
        ),
        boxShadow: [
          BoxShadow(
            color: colors.heroStart.withValues(alpha: 0.35),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      padding: const EdgeInsets.all(24),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: colors.onHero),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Net worth',
                    style: context.text.labelLarge?.copyWith(color: colors.onHero.withValues(alpha: 0.8)),
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => ref
                      .read(settingsProvider.notifier)
                      .change((s) => s.copyWith(hideAmounts: !s.hideAmounts)),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Icon(
                      settings.hideAmounts ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                      size: 20,
                      color: colors.onHero.withValues(alpha: 0.8),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: MoneyText(
                ref.watch(netWorthProvider),
                fx.base,
                animate: true,
                style: context.text.displaySmall?.copyWith(color: colors.onHero),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                _HeroStat(
                  icon: Icons.south_west_rounded,
                  label: 'Income this month',
                  amount: totals.income,
                  currency: fx.base,
                ),
                const SizedBox(width: 12),
                _HeroStat(
                  icon: Icons.north_east_rounded,
                  label: 'Spent this month',
                  amount: totals.expense,
                  currency: fx.base,
                ),
              ],
            ),
          ],
        ),
      ),
    );

    final quick = Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _QuickAction(
          icon: Icons.remove_rounded,
          label: 'Expense',
          color: colors.expense,
          onTap: () => openTxnForm(context),
        ),
        _QuickAction(
          icon: Icons.add_rounded,
          label: 'Income',
          color: colors.income,
          onTap: () => openTxnForm(context, type: TxType.income),
        ),
        _QuickAction(
          icon: Icons.swap_horiz_rounded,
          label: 'Transfer',
          color: colors.transfer,
          onTap: () => openTxnForm(context, type: TxType.transfer),
        ),
        _QuickAction(
          icon: Icons.document_scanner_rounded,
          label: 'Scan',
          color: context.scheme.tertiary,
          onTap: () => startScanFlow(context, ref),
        ),
        _QuickAction(
          icon: Icons.call_split_rounded,
          label: 'Split',
          color: const Color(0xFF14B8A6),
          onTap: () => openSharedExpenseForm(context),
        ),
      ],
    );

    final sections = <Widget>[
      if (accounts.isEmpty)
        Panel(
          color: context.scheme.primaryContainer,
          onTap: () => openAccountForm(context),
          child: Row(
            children: [
              Icon(Icons.account_balance_wallet_rounded, color: context.scheme.onPrimaryContainer, size: 32),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Add your first account',
                      style: context.text.titleMedium?.copyWith(color: context.scheme.onPrimaryContainer),
                    ),
                    Text(
                      'Cash, a bank account or a card. Then start tracking.',
                      style: context.text.bodySmall?.copyWith(color: context.scheme.onPrimaryContainer),
                    ),
                  ],
                ),
              ),
            ],
          ),
        )
      else
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionTitle(
              'Accounts',
              action: 'See all',
              onAction: () => openPage<void>(context, const AccountsScreen()),
            ),
            SizedBox(
              height: 104,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                itemCount: accounts.length + 1,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, i) {
                  if (i == accounts.length) {
                    return SizedBox(
                      width: 104,
                      child: Panel(
                        radius: 22,
                        onTap: () => openAccountForm(context),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.add_rounded, color: muted),
                            const SizedBox(height: 4),
                            Text('Add', style: context.text.labelMedium?.copyWith(color: muted)),
                          ],
                        ),
                      ),
                    );
                  }
                  final a = accounts[i];
                  return SizedBox(
                    width: 164,
                    child: Panel(
                      radius: 22,
                      padding: const EdgeInsets.all(14),
                      onTap: () => openAccount(context, a),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              IconBadge(icon: iconFor(a.icon), color: Color(a.color), size: 32),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  a.name,
                                  style: context.text.labelLarge,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          MoneyText(
                            balances[a.id] ?? 0,
                            a.currency,
                            style: context.text.titleMedium,
                            color: (balances[a.id] ?? 0) < 0 ? colors.expense : null,
                          ),
                        ],
                      ),
                    ),
                  ).entrance(i);
                },
              ),
            ),
          ],
        ),

      if (upcoming.isNotEmpty)
        Panel(
          padding: const EdgeInsets.fromLTRB(18, 18, 10, 8),
          child: Column(
            children: [
              SectionTitle(
                'Coming up',
                action: 'See all',
                onAction: () => openPage<void>(context, const RecurringScreen()),
                padding: const EdgeInsets.only(right: 8, bottom: 2),
              ),
              for (final r in upcoming.take(3)) RecurringTile(r),
            ],
          ),
        ),

      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionTitle(
              'Spending this month',
              action: 'Reports',
              onAction: () => ref.read(tabProvider.notifier).go(AppTab.reports),
            ),
            if (byCategory.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text('Nothing spent yet this month.', style: TextStyle(color: muted)),
              )
            else
              Row(
                children: [
                  Donut(
                    size: 148,
                    currency: fx.base,
                    centerLabel: 'Spent',
                    slices: [
                      for (final e in byCategory)
                        DonutSlice(
                          label: categories[e.key]?.name ?? 'Uncategorized',
                          value: e.value,
                          color: Color(categories[e.key]?.color ?? 0xFF94A3B8),
                        ),
                    ],
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      children: [
                        for (final e in byCategory.take(5))
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: Color(categories[e.key]?.color ?? 0xFF94A3B8),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    categories[e.key]?.name ?? 'Uncategorized',
                                    style: context.text.bodySmall,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                MoneyText(e.value, fx.base, compact: true, style: context.text.labelMedium),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),

      if (budgets.isNotEmpty)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionTitle(
              'Budgets',
              action: 'See all',
              onAction: () => openPage<void>(context, const BudgetsScreen()),
            ),
            for (final (i, s) in budgets.take(3).indexed) ...[
              if (i > 0) const SizedBox(height: 10),
              BudgetCard(s, dense: true),
            ],
          ],
        ),

      if (owed.isNotEmpty)
        Panel(
          onTap: () => ref.read(tabProvider.notifier).go(AppTab.split),
          child: Row(
            children: [
              const IconBadge(icon: Icons.call_split_rounded, color: Color(0xFF14B8A6)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Shared bills', style: context.text.titleSmall),
                    for (final e in owed.entries)
                      Row(
                        children: [
                          Text(
                            e.value > 0 ? 'You are owed ' : 'You owe ',
                            style: context.text.bodySmall?.copyWith(color: muted),
                          ),
                          MoneyText(
                            e.value.abs(),
                            e.key,
                            style: context.text.labelLarge,
                            color: e.value > 0 ? colors.income : colors.expense,
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: muted),
            ],
          ),
        ),

      if (goals.isNotEmpty)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionTitle(
              'Goals',
              action: 'See all',
              onAction: () => openPage<void>(context, const GoalsScreen()),
            ),
            for (final (i, g) in goals.take(2).indexed) ...[
              if (i > 0) const SizedBox(height: 10),
              GoalCard(g),
            ],
          ],
        ),

      Panel(
        padding: const EdgeInsets.fromLTRB(8, 18, 8, 8),
        child: Column(
          children: [
            SectionTitle(
              'Recent',
              action: 'See all',
              onAction: () => ref.read(tabProvider.notifier).go(AppTab.transactions),
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
            ),
            if (txns.isEmpty)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  'Your latest transactions show here. Tap + to add the first one.',
                  style: TextStyle(color: muted),
                  textAlign: TextAlign.center,
                ),
              )
            else
              for (final t in txns.take(6)) TxnTile(t, showDate: true, onTap: () => openTxn(context, t)),
          ],
        ),
      ),

      if (notes.isNotEmpty)
        Panel(
          color: context.scheme.tertiaryContainer.withValues(alpha: 0.5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.lightbulb_rounded, color: context.scheme.tertiary, size: 20),
                  const SizedBox(width: 8),
                  Text('Worth knowing', style: context.text.titleSmall),
                ],
              ),
              const SizedBox(height: 8),
              for (final n in notes.take(3))
                Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text(n)),
            ],
          ),
        ),
    ];

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      me.name == 'You' ? _greeting() : '${_greeting()}, ${me.firstName}',
                      style: context.text.headlineSmall,
                    ),
                    Text(
                      'Here is where your money stands today.',
                      style: context.text.bodyMedium?.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, bottomInset(context)),
              sliver: SliverToBoxAdapter(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 760;
                    final top = wide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(flex: 5, child: hero),
                              const SizedBox(width: 24),
                              Expanded(flex: 4, child: quick),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [hero, const SizedBox(height: 20), quick],
                          );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        top.entrance(0),
                        const SizedBox(height: 24),
                        ColumnsLayout(
                          gap: 20,
                          children: [for (final (i, s) in sections.indexed) s.entrance(i + 1)],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({required this.icon, required this.label, required this.amount, required this.currency});

  final IconData icon;
  final String label;
  final int amount;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final on = context.colors.onHero;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: on.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(color: on.withValues(alpha: 0.16), shape: BoxShape.circle),
              child: Icon(icon, size: 16, color: on),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: context.text.labelSmall?.copyWith(color: on.withValues(alpha: 0.8)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  MoneyText(
                    amount,
                    currency,
                    compact: true,
                    animate: true,
                    style: context.text.titleSmall?.copyWith(color: on),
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

class _QuickAction extends StatelessWidget {
  const _QuickAction({required this.icon, required this.label, required this.color, required this.onTap});

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(20),
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconBadge(icon: icon, color: color, size: 54),
          const SizedBox(height: 6),
          Text(label, style: context.text.labelMedium),
        ],
      ),
    ),
  );
}
