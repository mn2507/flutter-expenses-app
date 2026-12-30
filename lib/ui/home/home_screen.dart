import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../logic/ledger.dart';
import '../../services/sync/sync.dart';
import '../../state/providers.dart';
import '../account.dart';
import '../more/budgets.dart';
import '../more/recurring.dart';
import '../reports/reports_screen.dart';
import '../settings/settings_screen.dart';
import '../theme.dart';
import '../transactions/again_row.dart';
import '../transactions/transactions_screen.dart';
import '../transactions/txn_detail.dart';
import '../transactions/txn_tile.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';
import 'month_pace.dart';

/// The Home tab: one month, from the total at the top to every entry below.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  /// Any day in the month being shown.
  DateTime _anchor = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final fx = ref.watch(fxProvider);
    final accounts = ref.watch(accountMapProvider);
    final all = ref.watch(sortedTxnsProvider);
    final month = rangeFor(Period.month, _anchor, monthStartDay: settings.monthStartDay);
    final txns = [
      for (final t in all)
        if (month.contains(t.date)) t,
    ];

    // One card per day, newest first. A shared bill shows once, as my share:
    // what I lent or was covered for is in the Friends tab.
    final shares = {
      for (final t in txns)
        if (!t.excludeFromReports) ?t.sharedExpenseId,
    };
    final days = <DateTime, List<Txn>>{};
    for (final t in txns) {
      if (t.excludeFromReports && shares.contains(t.sharedExpenseId)) continue;
      days.putIfAbsent(dayOf(t.date), () => []).add(t);
    }
    final dayCards = days.entries.toList();

    final header = _Header(
      label: periodLabel(Period.month, month),
      onPrevious: () => setState(() => _anchor = shiftAnchor(Period.month, month.start, -1)),
      onNext: month.contains(DateTime.now())
          ? null
          : () => setState(() => _anchor = shiftAnchor(Period.month, month.start, 1)),
    );
    final summary = [
      const AccountHint(),
      _Spent(month: month, txns: all),
      if (month.contains(DateTime.now())) const AgainRow(),
      if (month.contains(DateTime.now())) const _HeadsUp(),
      _WhereItWent(month: month, txns: txns),
    ];

    Widget timeline(BuildContext context, int i) {
      final day = dayCards[i];
      var spent = 0;
      for (final t in day.value) {
        if (t.type == TxType.expense && countsInReports(t)) spent += fx.txnBase(t, accounts);
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: Row(
                children: [
                  Expanded(child: Text(friendlyDay(day.key), style: context.text.titleSmall)),
                  if (spent > 0)
                    MoneyText(
                      spent,
                      fx.base,
                      style: context.text.labelLarge?.copyWith(color: context.scheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
            Panel(
              padding: const EdgeInsets.all(6),
              child: Column(children: [for (final t in day.value) TxnTile(t, onTap: () => openTxn(context, t))]),
            ),
          ],
        ),
      );
    }

    final empty = all.isEmpty
        ? const EmptyState(
            icon: Icons.add_rounded,
            title: 'Add your first expense',
            message: 'Tap Add, type the amount, then tap what it was for. That is all it takes.',
          )
        : Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              'Nothing was recorded in ${periodLabel(Period.month, month)}.',
              textAlign: TextAlign.center,
              style: context.text.bodyMedium?.copyWith(color: context.scheme.onSurfaceVariant),
            ),
          );

    if (hasTwoPanes(context)) {
      return Scaffold(
        body: SafeArea(
          child: TwoPane(
            listWidth: 460,
            list: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
              children: [header, for (final w in summary) w],
            ),
            detail: dayCards.isEmpty
                ? Center(child: empty)
                : ContentWidth(
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
                      itemCount: dayCards.length,
                      itemBuilder: timeline,
                    ),
                  ),
          ),
        ),
      );
    }
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ContentWidth(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                sliver: SliverList.list(children: [header, for (final w in summary) w]),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                sliver: dayCards.isEmpty
                    ? SliverToBoxAdapter(child: empty)
                    : SliverList.builder(itemCount: dayCards.length, itemBuilder: timeline),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The month with arrows to move through time, then search and settings.
class _Header extends ConsumerWidget {
  const _Header({required this.label, required this.onPrevious, required this.onNext});

  final String label;
  final VoidCallback onPrevious;

  /// Null in the current month.
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final muted = context.scheme.onSurfaceVariant;
    return Row(
      children: [
        IconButton(
          tooltip: 'Previous month',
          visualDensity: VisualDensity.compact,
          icon: Icon(Icons.chevron_left_rounded, color: muted),
          onPressed: onPrevious,
        ),
        Flexible(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: FittedBox(
              key: ValueKey(label),
              fit: BoxFit.scaleDown,
              child: Text(label, style: context.text.titleLarge),
            ),
          ),
        ),
        IconButton(
          tooltip: 'Next month',
          visualDensity: VisualDensity.compact,
          icon: Icon(Icons.chevron_right_rounded, color: onNext == null ? Colors.transparent : muted),
          onPressed: onNext,
        ),
        const Spacer(),
        IconButton(
          tooltip: 'Search everything',
          icon: const Icon(Icons.search_rounded),
          onPressed: () => openPage<void>(context, const TransactionsScreen(search: true)),
        ),
        IconButton(
          tooltip: 'Settings',
          icon: Badge(
            isLabelVisible: switch (ref.watch(syncProvider).status) {
              SyncStatus.signIn || SyncStatus.updateNeeded || SyncStatus.failed => true,
              _ => false,
            },
            child: const Icon(Icons.settings_rounded),
          ),
          onPressed: () => openPage<void>(context, const SettingsScreen()),
        ),
      ],
    );
  }
}

/// What was spent, how that compares with the month before at the same point,
/// and the line that shows it.
class _Spent extends ConsumerWidget {
  const _Spent({required this.month, required this.txns});

  final DateRange month;
  final List<Txn> txns;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final fx = ref.watch(fxProvider);
    final accounts = ref.watch(accountMapProvider);
    final muted = context.scheme.onSurfaceVariant;
    final now = DateTime.now();
    final current = month.contains(now);
    final before = rangeFor(
      Period.month,
      shiftAnchor(Period.month, month.start, -1),
      monthStartDay: settings.monthStartDay,
    );

    /// Spending added up day by day.
    List<int> running(DateRange r) {
      final perDay = List.filled(r.days, 0);
      for (final t in txns) {
        if (t.type != TxType.expense || !countsInReports(t) || !r.contains(t.date)) continue;
        perDay[DateRange(r.start, dayOf(t.date)).days] += fx.txnBase(t, accounts);
      }
      var sum = 0;
      return [for (final v in perDay) sum += v];
    }

    final all = running(month);
    final previous = running(before);
    final soFar = current ? all.sublist(0, DateRange(month.start, dayOf(now)).days + 1) : all;
    final spent = soFar.last;
    final income = totalsFor(txns, month, fx, accounts).income;
    final sameDay = current ? previous[(soFar.length - 1).clamp(0, previous.length - 1)] : previous.last;
    final diff = spent - sameDay;
    final beforeName = periodLabel(Period.month, before);
    final hidden = settings.hideAmounts;

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Spent', style: context.text.titleSmall?.copyWith(color: muted)),
              IconButton(
                tooltip: hidden ? 'Show amounts' : 'Hide amounts',
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                color: muted,
                icon: Icon(hidden ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                onPressed: () =>
                    ref.read(settingsProvider.notifier).change((s) => s.copyWith(hideAmounts: !s.hideAmounts)),
              ),
              const Spacer(),
              if (income > 0) ...[
                Text('Came in ', style: context.text.bodyMedium?.copyWith(color: muted)),
                MoneyText(income, fx.base, style: context.text.labelLarge, color: context.colors.income),
              ],
            ],
          ),
          BigMoney(spent, fx.base, size: 56),
          if (previous.last > 0 && !hidden)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                diff == 0
                    ? 'The same as $beforeName'
                    : '${formatMoney(diff.abs(), fx.base)} ${diff < 0 ? 'less' : 'more'} than '
                          '${current ? 'this time in ' : ''}$beforeName',
                style: context.text.bodyMedium?.copyWith(color: muted),
              ),
            ),
          if (spent > 0 || previous.last > 0) ...[
            const SizedBox(height: 14),
            MonthPace(
              key: ValueKey(month.start),
              values: soFar,
              before: previous.last > 0 ? previous : const [],
              onTap: () => openPage<void>(context, ReportsScreen(anchor: month.start)),
            ),
          ],
        ],
      ),
    );
  }
}

/// Only what needs a look right now: budgets close to or over their limit and
/// bills that are due. Takes no space when all is well.
class _HeadsUp extends ConsumerWidget {
  const _HeadsUp();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final budgets = [
      for (final s in ref.watch(budgetStatusesProvider))
        if (s.isOver || s.isNearLimit) s,
    ]..sort((a, b) => b.ratio.compareTo(a.ratio));
    final soon = today().add(const Duration(days: 3));
    final bills = [
      for (final r in ref.watch(recurringProvider))
        if (r.active && r.template.type == TxType.expense && !dayOf(r.nextDate).isAfter(soon)) r,
    ]..sort((a, b) => a.nextDate.compareTo(b.nextDate));
    if (budgets.isEmpty && bills.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Panel(
        padding: const EdgeInsets.all(6),
        child: Column(
          children: [for (final s in budgets.take(2)) BudgetRow(s), for (final r in bills.take(2)) RecurringTile(r)],
        ),
      ),
    );
  }
}

/// One bar divided by category, with the three biggest named. Opens Insights.
class _WhereItWent extends ConsumerWidget {
  const _WhereItWent({required this.month, required this.txns});

  final DateRange month;
  final List<Txn> txns;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = ref.watch(categoryMapProvider);
    final fx = ref.watch(fxProvider);
    final rows = totalsByCategory(
      txns,
      month,
      TxType.expense,
      fx,
      ref.watch(accountMapProvider),
      categories,
    ).entries.where((e) => e.value > 0).toList()..sort((a, b) => b.value.compareTo(a.value));
    if (rows.isEmpty) return const SizedBox.shrink();
    final muted = context.scheme.onSurfaceVariant;
    Color colorOf(String? id) => Color(categories[id]?.color ?? 0xFF94A3B8);

    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Panel(
        onTap: () => openPage<void>(context, ReportsScreen(anchor: month.start)),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(child: Text('Where it went', style: context.text.titleMedium)),
                Icon(Icons.chevron_right_rounded, color: muted),
              ],
            ),
            const SizedBox(height: 14),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              builder: (context, t, child) => Align(
                alignment: Alignment.centerLeft,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Align(alignment: Alignment.centerLeft, widthFactor: t, child: child),
                ),
              ),
              child: SizedBox(
                height: 16,
                child: Row(
                  children: [
                    for (final (i, e) in rows.indexed) ...[
                      if (i > 0) const SizedBox(width: 2),
                      Expanded(
                        flex: e.value,
                        child: ColoredBox(color: colorOf(e.key), child: const SizedBox.expand()),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            for (final e in rows.take(3))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(color: colorOf(e.key), borderRadius: BorderRadius.circular(3)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(categories[e.key]?.name ?? 'No category', style: context.text.bodyMedium)),
                    MoneyText(e.value, fx.base, style: context.text.labelLarge),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
