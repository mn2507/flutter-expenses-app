import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../logic/ledger.dart';
import '../../logic/planning.dart';
import '../../state/providers.dart';
import '../theme.dart';
import '../transactions/txn_detail.dart';
import '../transactions/txn_form.dart';
import '../transactions/txn_tile.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';
import '../widgets/private.dart';
import '../widgets/swipe.dart';

/// A month at a glance: what was spent and earned each day, and what
/// repeating transactions are coming up.
class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime _day = today();

  void _shift(int delta) => setState(() {
    _month = DateTime(_month.year, _month.month + delta);
    final now = today();
    _day = now.year == _month.year && now.month == _month.month ? now : _month;
  });

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final fx = ref.watch(fxProvider);
    final accounts = ref.watch(accountMapProvider);
    final txns = ref.watch(sortedTxnsProvider);
    final muted = context.scheme.onSurfaceVariant;

    final monthEnd = DateTime(_month.year, _month.month + 1);
    final spent = <int, int>{};
    final earned = <int, int>{};
    for (final t in txns) {
      if (t.date.isBefore(_month) || !t.date.isBefore(monthEnd) || !countsInReports(t)) continue;
      final v = fx.txnBase(t, accounts);
      (t.type == TxType.income ? earned : spent).update(t.date.day, (x) => x + v, ifAbsent: () => v);
    }
    final upcoming = <int, List<Recurring>>{};
    for (final r in ref.watch(recurringProvider)) {
      for (final d in upcomingDates(r, monthEnd)) {
        if (!d.isBefore(_month) && d.isBefore(monthEnd)) upcoming.putIfAbsent(d.day, () => []).add(r);
      }
    }
    final maxSpent = spent.values.fold<int>(0, (a, b) => a > b ? a : b);

    final first = startOfWeek(_month, settings.firstDayOfWeek);
    final weeks = (monthEnd.difference(first).inHours / 24 / 7).ceil();
    final dayTxns = [
      for (final t in txns)
        if (isSameDay(t.date, _day)) t,
    ];
    final dayRules = isSameDay(DateTime(_day.year, _day.month), _month)
        ? (upcoming[_day.day] ?? const [])
        : const <Recurring>[];

    final grid = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            IconButton(onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left_rounded)),
            Expanded(
              child: Text(
                DateFormat.yMMMM().format(_month),
                style: context.text.titleMedium,
                textAlign: TextAlign.center,
              ),
            ),
            IconButton(onPressed: () => _shift(1), icon: const Icon(Icons.chevron_right_rounded)),
          ],
        ),
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Center(
                  child: Text(
                    DateFormat.E().format(first.add(Duration(days: i))).substring(0, 2),
                    style: context.text.labelSmall?.copyWith(color: muted),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRect(
          child: FollowSwipe(
            child: Column(
              children: [
                for (var w = 0; w < weeks; w++)
                  Row(
                    children: [
                      for (var i = 0; i < 7; i++)
                        Expanded(
                          child: () {
                            final d = DateTime(first.year, first.month, first.day + w * 7 + i);
                            if (d.month != _month.month) return const SizedBox(height: 58);
                            final selected = isSameDay(d, _day);
                            final isToday = isSameDay(d, today());
                            final s = spent[d.day] ?? 0;
                            final e = earned[d.day] ?? 0;
                            return Padding(
                              padding: const EdgeInsets.all(2),
                              child: Material(
                                color: selected
                                    ? context.scheme.primaryContainer
                                    : s > 0
                                    ? context.colors.expense.withValues(alpha: 0.06 + 0.22 * (s / maxSpent))
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(14),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () => setState(() => _day = d),
                                  child: SizedBox(
                                    height: 54,
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          '${d.day}',
                                          style: context.text.labelLarge?.copyWith(
                                            fontWeight: isToday ? FontWeight.w800 : FontWeight.w500,
                                            color: isToday ? context.scheme.primary : null,
                                          ),
                                        ),
                                        if (s > 0)
                                          MoneyText(
                                            s,
                                            fx.base,
                                            compact: true,
                                            style: context.text.labelSmall?.copyWith(fontSize: 9, color: muted),
                                          ),
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            if (e > 0) _Dot(context.colors.income),
                                            if (upcoming.containsKey(d.day)) _Dot(context.scheme.tertiary),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }(),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );

    final dayList = ClipRect(
      child: FollowSwipe(
        child: ListView(
          padding: EdgeInsets.fromLTRB(8, 8, 8, bottomInset(context)),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
              child: Text(friendlyDay(_day), style: context.text.titleMedium),
            ),
            for (final r in dayRules)
              ListTile(
                leading: IconBadge(icon: Icons.autorenew_rounded, color: context.scheme.tertiary, size: 40),
                title: Text(r.template.title('Repeating')),
                subtitle: Text('Repeats ${r.frequency.describe(r.interval).toLowerCase()}'),
                trailing: MoneyText(
                  r.template.amount,
                  r.template.currency,
                  income: r.template.type == TxType.income,
                  style: context.text.labelLarge,
                ),
              ),
            if (dayTxns.isEmpty && dayRules.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Nothing on this day.',
                  style: TextStyle(color: muted),
                  textAlign: TextAlign.center,
                ),
              ),
            for (final t in dayTxns) TxnTile(t, onTap: () => openTxn(context, t)),
          ],
        ),
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Calendar')),
      floatingActionButton: FloatingActionButton(
        heroTag: 'calendar-add',
        tooltip: 'Add on this day',
        onPressed: () => openTxnForm(context, date: DateTime(_day.year, _day.month, _day.day, 12)),
        child: const Icon(Icons.add_rounded),
      ),
      body: SwipeSteps(
        onPrevious: () => _shift(-1),
        onNext: () => _shift(1),
        child: hasTwoPanes(context)
            ? TwoPane(
                listWidth: 460,
                list: SingleChildScrollView(padding: const EdgeInsets.all(12), child: grid),
                detail: dayList,
              )
            : Column(
                children: [
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: grid),
                  const Divider(height: 1),
                  Expanded(child: dayList),
                ],
              ),
      ),
    ).private(PrivateScreen.insights);
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color);

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 5,
    height: 5,
    margin: const EdgeInsets.symmetric(horizontal: 1.5, vertical: 2),
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}
