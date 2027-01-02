import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../logic/ledger.dart';
import '../../state/providers.dart';
import '../more/calendar.dart';
import '../theme.dart';
import '../transactions/transactions_screen.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';
import '../widgets/period_bar.dart';
import '../widgets/private.dart';
import '../widgets/swipe.dart';
import 'charts.dart';

/// Insights: where the money went and how it flowed. The first cards answer
/// what most people ask; the rest open on request.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key, required this.anchor});

  /// A day in the month to start with.
  final DateTime anchor;

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  late PeriodSelection _period = PeriodSelection(Period.month, widget.anchor);
  TxType _kind = TxType.expense;
  bool _allCategories = false;
  bool _more = false;

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final fx = ref.watch(fxProvider);
    final accounts = ref.watch(accountMapProvider);
    final categories = ref.watch(categoryMapProvider);
    final txns = ref.watch(sortedTxnsProvider);
    final muted = context.scheme.onSurfaceVariant;

    // "All time" runs from the first transaction to today so charts have a
    // sensible scale.
    final isAll = _period.custom == null && _period.period == Period.all;
    final now = DateTime.now();
    final range = isAll
        ? DateRange(
            txns.isEmpty ? DateTime(now.year, now.month) : DateTime(txns.last.date.year, txns.last.date.month),
            DateTime(now.year, now.month, now.day + 1),
          )
        : _period.range(settings);

    final totals = totalsFor(txns, range, fx, accounts);
    final previous = isAll ? null : totalsFor(txns, range.previous, fx, accounts);
    final dots = privacyOf(ref, PrivateScreen.insights, income: _kind == TxType.income).dots;
    final hasActivity = totals.income != 0 || totals.expense != 0;
    final grain = grainFor(range);
    final buckets = series(txns, range, grain, fx, accounts, firstDayOfWeek: settings.firstDayOfWeek);
    final labels = bucketLabels(buckets, grain);

    final byCategory = totalsByCategory(txns, range, _kind, fx, accounts, categories).entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final kindTotal = byCategory.fold<int>(0, (a, e) => a + e.value);

    // Running total of spending, cut off at today, against the period before.
    List<int> running(List<Bucket> list) {
      var sum = 0;
      return [for (final b in list) sum += b.expense];
    }

    final upToNow = buckets.where((b) => !b.start.isAfter(now)).toList();
    final pace = running(upToNow);
    final pacePrevious = isAll
        ? null
        : running(series(txns, range.previous, grain, fx, accounts, firstDayOfWeek: settings.firstDayOfWeek))
              .take(buckets.length)
              .toList();

    final worth = accounts.isEmpty ? const <int>[] : netWorthSeries(upToNow, accounts.values, txns, fx);

    List<MapEntry<String, int>> top(Map<String, int> m) =>
        (m.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(6).toList();
    final payees = top(totalsBy(txns, range, TxType.expense, fx, accounts, (t) => [t.payee]));
    final tags = top(totalsBy(txns, range, TxType.expense, fx, accounts, (t) => t.tags));
    final notes = insights(
      txns: txns,
      range: range,
      fx: fx,
      accounts: accounts,
      categories: categories,
      money: (v) => formatMoney(v, fx.base),
      withIncome: !dots,
    );

    Widget card(String title, Widget child, {Widget? trailing}) => Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: context.text.titleMedium)),
              ?trailing,
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );

    Widget stat(String label, int value, {Color? color, bool sign = false, int? before, bool income = false}) {
      final change = before == null || before == 0 ? null : ((value - before) * 100 / before.abs()).round();
      return Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: context.text.labelMedium?.copyWith(color: muted)),
            MoneyText(
              value,
              fx.base,
              style: context.text.titleMedium,
              color: color,
              sign: sign,
              income: income,
              taps: income,
              compact: true,
              animate: true,
            ),
            if (change != null && !(dots && income))
              Text(
                '${change > 0 ? '+' : ''}$change% vs before',
                style: context.text.labelSmall?.copyWith(color: muted),
              ),
          ],
        ),
      );
    }

    Widget bars(List<MapEntry<String, int>> rows, int total, String Function(String) name) => Column(
      children: [
        for (final e in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(child: Text(name(e.key), maxLines: 1, overflow: TextOverflow.ellipsis)),
                    MoneyText(e.value, fx.base, style: context.text.labelLarge),
                  ],
                ),
                const SizedBox(height: 5),
                MeterBar(value: total == 0 ? 0 : e.value / total, height: 6),
              ],
            ),
          ),
      ],
    );

    final cards = <Widget>[
      card(
        'By category',
        trailing: SizedBox(
          width: 180,
          child: SlideTabs<TxType>(
            values: const {TxType.expense: 'Spent', TxType.income: 'Income'},
            selected: _kind,
            onChanged: (v) => setState(() => _kind = v),
          ),
        ),
        byCategory.isEmpty
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text('Nothing recorded in this period.', style: TextStyle(color: muted)),
                ),
              )
            : Column(
                children: [
                  Donut(
                    currency: fx.base,
                    centerLabel: _kind == TxType.expense ? 'Spent' : 'Income',
                    slices: [
                      for (final e in byCategory)
                        DonutSlice(
                          id: e.key,
                          label: categories[e.key]?.name ?? 'Uncategorized',
                          value: e.value,
                          color: Color(categories[e.key]?.color ?? 0xFF94A3B8),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  for (final e in _allCategories ? byCategory : byCategory.take(6))
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: e.key == null
                          ? null
                          : () => openPage<void>(
                              context,
                              TransactionsScreen(
                                title: categories[e.key]!.name,
                                initialFilter: TxFilter(types: {_kind}, categoryIds: {e.key!}),
                                initialPeriod: PeriodSelection(_period.period, _period.anchor, range),
                              ),
                            ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
                        child: Row(
                          children: [
                            CategoryBadge(categories[e.key], size: 34),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                categories[e.key]?.name ?? 'Uncategorized',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              '${(e.value * 100 / kindTotal).round()}%',
                              style: context.text.labelMedium?.copyWith(color: muted),
                            ),
                            const SizedBox(width: 12),
                            MoneyText(e.value, fx.base, style: context.text.labelLarge),
                          ],
                        ),
                      ),
                    ),
                  if (byCategory.length > 6)
                    TextButton(
                      onPressed: () => setState(() => _allCategories = !_allCategories),
                      child: Text(_allCategories ? 'Show fewer' : 'Show all ${byCategory.length}'),
                    ),
                ],
              ),
      ),
      card(
        'In and out',
        Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                stat('Income', totals.income, color: context.colors.income, before: previous?.income, income: true),
                stat('Spent', totals.expense, color: context.colors.expense, before: previous?.expense),
                stat('Net', totals.net, sign: true, income: totals.income != 0),
              ],
            ),
            if (totals.income > 0 && !dots) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  Text('Kept', style: context.text.labelMedium?.copyWith(color: muted)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: MeterBar(value: totals.savingsRate.clamp(0, 1).toDouble(), color: context.colors.income),
                  ),
                  const SizedBox(width: 10),
                  Text('${(totals.savingsRate * 100).round()}%', style: context.text.labelLarge),
                ],
              ),
            ],
          ],
        ),
      ),
      if (hasActivity)
        card(
          'Day by day',
          SizedBox(
            height: 220,
            child: CashFlowBars(buckets: buckets, grain: grain, currency: fx.base, withIncome: !dots),
          ),
        ),
    ];
    // A wide screen has room for everything at once.
    final showMore = _more || hasTwoPanes(context);
    final more = <Widget>[
      if (hasActivity)
        card(
          'Spending pace',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 200,
                child: ValueLine(
                  values: pace,
                  compare: pacePrevious,
                  labels: labels,
                  currency: fx.base,
                  color: context.scheme.primary,
                  name: 'Now',
                  compareName: 'Before',
                ),
              ),
              if (pacePrevious != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'The dashed line is the period before.',
                    style: context.text.labelSmall?.copyWith(color: muted),
                  ),
                ),
            ],
          ),
        ),
      if (worth.length > 1)
        card(
          'Balance over time',
          SizedBox(
            height: 200,
            child: ValueLine(values: worth, labels: labels, currency: fx.base, color: context.colors.income),
          ),
        ),
      if (payees.isNotEmpty) card('Where it went', bars(payees, totals.expense, (k) => k)),
      if (tags.isNotEmpty) card('By tag', bars(tags, totals.expense, (k) => '#$k')),
      if (notes.isNotEmpty)
        card(
          'Worth knowing',
          Column(
            children: [
              for (final n in notes)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.lightbulb_rounded, size: 18, color: context.scheme.tertiary),
                      const SizedBox(width: 10),
                      Expanded(child: Text(n)),
                    ],
                  ),
                ),
            ],
          ),
        ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Insights'),
        actions: [
          IconButton(
            tooltip: 'Calendar',
            icon: const Icon(Icons.calendar_month_rounded),
            onPressed: () => openPage<void>(context, const CalendarScreen()),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SwipeSteps(
        onPrevious: _period.canStep ? () => setState(() => _period = _period.shifted(-1)) : null,
        onNext: _period.canStep ? () => setState(() => _period = _period.shifted(1)) : null,
        child: Column(
          children: [
            ContentWidth(
              maxWidth: double.infinity,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: PeriodBar(value: _period, onChanged: (p) => setState(() => _period = p)),
              ),
            ),
            Expanded(
              child: FollowSwipe(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, MediaQuery.paddingOf(context).bottom + 32),
                  child: Column(
                    children: [
                      ColumnsLayout(
                        minColumnWidth: 380,
                        children: [
                          for (final (i, c) in [...cards, if (showMore) ...more].indexed) c.entrance(i),
                        ],
                      ),
                      if (more.isNotEmpty && !showMore)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: TextButton.icon(
                            onPressed: () => setState(() => _more = true),
                            icon: const Icon(Icons.expand_more_rounded),
                            label: const Text('More charts'),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ).private(PrivateScreen.insights, income: _kind == TxType.income);
  }
}
