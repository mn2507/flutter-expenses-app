import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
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
import '../sea/sea.dart';
import '../sea/sea_look.dart';
import '../settings/settings_screen.dart';
import '../theme.dart';
import '../transactions/again_row.dart';
import '../transactions/transactions_screen.dart';
import '../transactions/txn_detail.dart';
import '../transactions/txn_tile.dart';
import '../widgets/adaptive.dart';
import '../widgets/arrival.dart';
import '../widgets/common.dart';
import '../widgets/private.dart';
import '../widgets/swipe.dart';

/// The Home tab: one month, from the total at the top to every entry below.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  /// Any day in the month being shown.
  DateTime _anchor = DateTime.now();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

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

    void go(int delta) => setState(() => _anchor = shiftAnchor(Period.month, month.start, delta));
    // Swiped from further down, the other month starts at its top, where its
    // name is.
    void swipe(int delta) {
      go(delta);
      _scroll.jumpTo(0);
    }

    final current = month.contains(DateTime.now());

    final header = _Header(
      label: periodLabel(Period.month, month),
      onPrevious: () => go(-1),
      onNext: current ? null : () => go(1),
    );
    final summary = [
      const AccountHint(),
      if (current) const AgainRow(),
      if (current) const _HeadsUp(),
      _WhereItWent(month: month, txns: txns),
    ];

    Widget moving(Widget child) => Arrive(child: FollowSwipe(child: child));

    Widget timeline(BuildContext context, int i) {
      final day = dayCards[i];
      var spent = 0;
      for (final t in day.value) {
        if (t.type == TxType.expense && countsInReports(t)) spent += fx.txnBase(t, accounts);
      }
      return moving(
        Padding(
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
        ),
      );
    }

    final empty = all.isEmpty
        ? const EmptyState(
            title: 'Add your first expense',
            message: 'Tap +, type the amount, then tap what it was for. Or tap Scan and take a photo of the receipt.',
          )
        : Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              'Nothing was recorded in ${periodLabel(Period.month, month)}.',
              textAlign: TextAlign.center,
              style: context.text.bodyMedium?.copyWith(color: context.scheme.onSurfaceVariant),
            ),
          );

    final wide = hasTwoPanes(context);
    final hinge = verticalHingeOf(context);
    final width = MediaQuery.sizeOf(context).width;
    final side = wide ? 24.0 : 16.0;
    final list = dayCards.isEmpty
        ? SliverToBoxAdapter(child: FollowSwipe(child: empty))
        : SliverList.builder(itemCount: dayCards.length, itemBuilder: timeline);
    // Given to the Scaffold too, for a tap on the iPhone's status bar.
    return PrimaryScrollController(
      controller: _scroll,
      child: Scaffold(
        body: SwipeSteps(
          onPrevious: () => swipe(-1),
          onNext: current ? null : () => swipe(1),
          child: CustomScrollView(
            controller: _scroll,
            slivers: [
              SliverToBoxAdapter(
                child: _Hero(month: month, txns: all, header: header),
              ),
              if (wide)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(side, 6, side, 32),
                  sliver: SliverLayoutBuilder(
                    builder: (context, constraints) => SliverCrossAxisGroup(
                      slivers: [
                        SliverConstrainedCrossAxis(
                          // The columns part where a foldable held like a book does.
                          maxExtent: hinge == null
                              ? math.min(420, width * 0.4)
                              : hinge.left - (width - side - constraints.crossAxisExtent) - 12,
                          sliver: SliverList.list(children: [for (final w in summary) moving(w)]),
                        ),
                        SliverConstrainedCrossAxis(
                          maxExtent: 24 + (hinge?.width ?? 0),
                          sliver: const SliverToBoxAdapter(),
                        ),
                        SliverCrossAxisExpanded(flex: 1, sliver: list),
                      ],
                    ),
                  ),
                )
              else ...[
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(side, 6, side, 0),
                  sliver: SliverList.list(children: [for (final w in summary) moving(w)]),
                ),
                SliverPadding(padding: EdgeInsets.fromLTRB(side, 0, side, 16), sliver: list),
              ],
            ],
          ),
        ),
      ),
    ).private(PrivateScreen.home);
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
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              IconButton(
                tooltip: 'Previous month',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.chevron_left_rounded),
                onPressed: onPrevious,
              ),
              Flexible(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: FittedBox(
                    key: ValueKey(label),
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      style: context.text.titleLarge?.copyWith(color: DefaultTextStyle.of(context).style.color),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Next month',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.chevron_right_rounded, color: onNext == null ? Colors.transparent : null),
                onPressed: onNext,
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Search everything',
          icon: const Icon(Icons.search_rounded),
          onPressed: () => openPage<void>(context, const TransactionsScreen(search: true)),
        ),
        IconButton(
          tooltip: 'Settings',
          icon: Badge(
            isLabelVisible: ref.watch(
              syncProvider.select(
                (s) => switch (s.status) {
                  SyncStatus.signIn || SyncStatus.updateNeeded || SyncStatus.failed => true,
                  _ => false,
                },
              ),
            ),
            child: const Icon(Icons.settings_rounded),
          ),
          onPressed: () => openPage<void>(context, const SettingsScreen()),
        ),
      ],
    );
  }
}

/// What was spent, over a sea that rose with it through the month. The whale
/// swims at today; the wave behind is the month before. A finger held on the water
/// goes back to any day.
class _Hero extends ConsumerStatefulWidget {
  const _Hero({required this.month, required this.txns, required this.header});

  final DateRange month;
  final List<Txn> txns;
  final Widget header;

  @override
  ConsumerState<_Hero> createState() => _HeroState();
}

class _HeroState extends ConsumerState<_Hero> {
  /// The day under the finger, counted from the start of the month.
  int? _day;

  @override
  Widget build(BuildContext context) {
    final month = widget.month;
    final txns = widget.txns;
    final settings = ref.watch(settingsProvider);
    final fx = ref.watch(fxProvider);
    final accounts = ref.watch(accountMapProvider);
    final look = SeaLook.now(context);
    final quiet = look.ink.withValues(alpha: 0.74);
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
    final today = current ? DateRange(month.start, dayOf(now)).days : month.days - 1;
    final day = (_day ?? today).clamp(0, today);
    final spent = all[day];
    final income = totalsFor(txns, month, fx, accounts).income;
    final sameDay = current || day < today ? previous[day.clamp(0, previous.length - 1)] : previous.last;
    final diff = spent - sameDay;
    // No year: it is always the month just before.
    final beforeName = before.start.day == 1
        ? DateFormat.MMMM().format(before.start)
        : periodLabel(Period.month, before);
    final hidden = settings.hideAmounts;
    final scrubbing = _day != null;
    final date = DateTime(month.start.year, month.start.month, month.start.day + day);
    final label = context.text.titleSmall?.copyWith(color: quiet);
    final hinge = verticalHingeOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final top = [all[today], previous.last, 1].reduce(math.max);
        final size = isShort(context) ? 40.0 : 56.0;
        // Early in the month the whale swims below what is written, so the
        // water stays lower. Later there is room beside it to rise higher.
        final room = Curves.easeInOut.transform(((today / (month.days - 1) - 0.55) / 0.3).clamp(0.0, 1.0));
        final high = lerpDouble(seaLevelUnder(context, size + 62), 0.44, room)!;
        double xOf(int day) => (seaEdge + (width - seaEdge * 2) * day / (month.days - 1)) / width;
        List<double> water(List<int> totals, int last) =>
            tide([for (final v in totals.take(last + 1)) 0.13 + (high - 0.13) * v / top], (x) {
              return (x * width - seaEdge) / (width - seaEdge * 2) * (month.days - 1);
            });
        return Sea(
          look: look,
          view: SeaView(
            front: water(all, today),
            back: previous.last > 0 ? water(previous, previous.length - 1) : List.filled(SeaView.samples, 0.16),
            whaleX: xOf(day),
          ),
          cheer: current ? all[today] : 0,
          label: 'Spending through the month. Opens insights.',
          onTap: () => openPage<void>(context, ReportsScreen(anchor: month.start)),
          onScrub: (x) => setState(() => _day = x == null ? null : (x * (month.days - 1)).round().clamp(0, today)),
          child: Padding(
            padding: EdgeInsets.fromLTRB(width < 600 ? 8 : 16, 6, 8, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                widget.header,
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(scrubbing ? 'Spent by ${friendlyDay(date)}' : 'Spent', style: label),
                          IconButton(
                            tooltip: hidden ? 'Show amounts' : 'Hide amounts',
                            visualDensity: VisualDensity.compact,
                            iconSize: 18,
                            color: quiet,
                            icon: Icon(hidden ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                            onPressed: () => ref
                                .read(settingsProvider.notifier)
                                .change((s) => s.copyWith(hideAmounts: !s.hideAmounts)),
                          ),
                          const Spacer(),
                          if (income > 0) ...[
                            Text('Came in ', style: context.text.bodyMedium?.copyWith(color: quiet)),
                            MoneyText(
                              income,
                              fx.base,
                              income: true,
                              taps: true,
                              style: context.text.labelLarge,
                              color: look.ink,
                            ),
                          ],
                        ],
                      ),
                      BigMoney(spent, fx.base, size: size, color: look.ink),
                      if (previous.last > 0 && !hidden)
                        Container(
                          padding: const EdgeInsets.only(top: 2),
                          // Leaves room for the whale, and ends before a hinge.
                          constraints: BoxConstraints(
                            maxWidth: hinge != null
                                ? hinge.left - (MediaQuery.sizeOf(context).width - width) - 40
                                : width < 600
                                ? width * 0.68
                                : width,
                          ),
                          child: Text(
                            diff == 0
                                ? 'The same as $beforeName'
                                : '${formatMoney(diff.abs(), fx.base)} ${diff < 0 ? 'less' : 'more'} than '
                                      '${current || day < today ? 'this time in ' : ''}$beforeName',
                            style: context.text.bodyMedium?.copyWith(color: quiet),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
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
            _Band([for (final e in rows) (categories[e.key], e.value)]),
            const SizedBox(height: 8),
            for (final e in rows.take(3))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    CategoryBadge(categories[e.key], size: 30),
                    const SizedBox(width: 12),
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

/// A band divided by category. The parts grow in one after the other, and
/// those with room for it carry their icon.
class _Band extends StatelessWidget {
  const _Band(this.parts);

  final List<(Category?, int)> parts;

  @override
  Widget build(BuildContext context) {
    const gap = 3.0;
    final total = parts.fold(0, (sum, p) => sum + p.$2);
    return SizedBox(
      height: 46,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final room = constraints.maxWidth - gap * (parts.length - 1);
          return TweenAnimationBuilder<double>(
            tween: Tween(begin: MediaQuery.disableAnimationsOf(context) ? 1 : 0, end: 1),
            duration: const Duration(milliseconds: 900),
            builder: (context, t, _) => Row(
              children: [
                for (final (i, (category, value)) in parts.indexed) ...[
                  if (i > 0) const SizedBox(width: gap),
                  () {
                    final width = room * value / total;
                    final color = Color(category?.color ?? 0xFF94A3B8);
                    final start = 0.5 * i / parts.length;
                    final grown = Curves.easeOutBack.transform(((t - start) / 0.5).clamp(0.0, 1.0));
                    return SizedBox(
                      width: width,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        heightFactor: 1,
                        child: Container(
                          height: 42 * grown,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(math.min(12, width / 2)),
                          ),
                          child: width > 34 && grown > 0.7
                              ? Icon(iconFor(category?.icon), size: 20, color: inkOn(color))
                              : null,
                        ),
                      ),
                    );
                  }(),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
