import '../core/dates.dart';
import '../data/models.dart';
import 'ledger.dart';

// ---------------------------------------------------------------------------
// Budgets
// ---------------------------------------------------------------------------

/// The budget period that contains [now].
DateRange budgetRange(
  Budget b,
  DateTime now, {
  int firstDayOfWeek = 1,
  int monthStartDay = 1,
}) {
  switch (b.period) {
    case BudgetPeriod.weekly:
      return rangeFor(Period.week, now, firstDayOfWeek: firstDayOfWeek);
    case BudgetPeriod.monthly:
      return rangeFor(Period.month, now, monthStartDay: monthStartDay);
    case BudgetPeriod.quarterly:
      return rangeFor(Period.quarter, now);
    case BudgetPeriod.yearly:
      return rangeFor(Period.year, now);
    case BudgetPeriod.once:
      final start = dayOf(b.startDate);
      final end = b.endDate ?? addMonths(start, 1);
      return DateRange(start, DateTime(end.year, end.month, end.day + 1));
  }
}

class BudgetStatus {
  const BudgetStatus({
    required this.budget,
    required this.range,
    required this.spent,
    required this.limit,
    required this.carried,
  });

  final Budget budget;
  final DateRange range;

  /// Spent in this period, in the budget's currency.
  final int spent;

  /// The budget amount plus anything carried over.
  final int limit;

  /// Carried over from earlier periods (negative after overspending).
  final int carried;

  int get remaining => limit - spent;

  double get ratio => limit <= 0 ? (spent > 0 ? 1.5 : 0) : spent / limit;

  bool get isOver => spent > limit;

  bool get isNearLimit => !isOver && ratio * 100 >= budget.alertPercent;

  int get daysLeft {
    final t = today();
    if (!t.isBefore(range.end)) return 0;
    final from = t.isBefore(range.start) ? range.start : t;
    return (range.end.difference(from).inHours / 24).round();
  }

  /// What can still be spent per day to stay within the budget.
  int get dailyAllowance => daysLeft <= 0 || remaining <= 0 ? 0 : remaining ~/ daysLeft;
}

bool _inBudget(Budget b, Txn t, Map<String, Category> categories) {
  if (t.type != TxType.expense || !countsInReports(t)) return false;
  if (b.categoryIds.isEmpty) return true;
  if (b.categoryIds.contains(t.categoryId)) return true;
  final parent = categories[t.categoryId]?.parentId;
  return parent != null && b.categoryIds.contains(parent);
}

int _spent(
  Budget b,
  DateRange range,
  Iterable<Txn> txns,
  Map<String, Category> categories,
  Map<String, Account> accounts,
  Fx fx,
) {
  var total = 0;
  for (final t in txns) {
    if (!range.contains(t.date) || !_inBudget(b, t, categories)) continue;
    final account = accounts[t.accountId];
    total += account != null && account.currency == b.currency
        ? t.accountAmount
        : fx.convert(t.amount, t.currency, b.currency);
  }
  return total;
}

BudgetStatus budgetStatus(
  Budget b,
  Iterable<Txn> txns,
  Map<String, Category> categories,
  Map<String, Account> accounts,
  Fx fx, {
  DateTime? now,
  int firstDayOfWeek = 1,
  int monthStartDay = 1,
}) {
  final at = now ?? DateTime.now();
  final range = budgetRange(b, at, firstDayOfWeek: firstDayOfWeek, monthStartDay: monthStartDay);
  final spent = _spent(b, range, txns, categories, accounts, fx);

  var carried = 0;
  if (b.rollover && b.period != BudgetPeriod.once) {
    // Walk back through earlier periods to the budget's start, at most three
    // years, adding up what was left over (or overspent) in each.
    var cursor = range;
    for (var i = 0; i < 160; i++) {
      final prevAnchor = cursor.start.subtract(const Duration(days: 1));
      if (prevAnchor.isBefore(dayOf(b.startDate))) break;
      cursor = budgetRange(
        b,
        prevAnchor,
        firstDayOfWeek: firstDayOfWeek,
        monthStartDay: monthStartDay,
      );
      carried += b.amount - _spent(b, cursor, txns, categories, accounts, fx);
    }
  }
  return BudgetStatus(
    budget: b,
    range: range,
    spent: spent,
    limit: b.amount + carried,
    carried: carried,
  );
}

// ---------------------------------------------------------------------------
// Recurring transactions
// ---------------------------------------------------------------------------

/// The occurrence after [d]. [anchorDay] keeps monthly rules on the same day
/// of the month (a rule that starts on the 31st falls on the last day of
/// shorter months, then returns to the 31st).
DateTime advance(DateTime d, Frequency f, int interval, int anchorDay) {
  switch (f) {
    case Frequency.daily:
      return DateTime(d.year, d.month, d.day + interval, d.hour, d.minute);
    case Frequency.weekly:
      return DateTime(d.year, d.month, d.day + 7 * interval, d.hour, d.minute);
    case Frequency.monthly:
      return addMonths(d, interval, day: anchorDay);
    case Frequency.yearly:
      return addMonths(d, 12 * interval, day: anchorDay);
  }
}

/// The occurrence that follows [r.nextDate], or null when the rule has ended.
DateTime? occurrenceAfter(Recurring r, DateTime d) {
  final next = advance(d, r.frequency, r.interval, r.startDate.day);
  if (r.endDate != null && dayOf(next).isAfter(dayOf(r.endDate!))) return null;
  return next;
}

/// Every occurrence of [r] that is due on or before [now].
List<DateTime> dueDates(Recurring r, DateTime now, {int limit = 400}) {
  final out = <DateTime>[];
  if (!r.active) return out;
  final end = dayOf(now);
  DateTime? cursor = r.nextDate;
  while (cursor != null && !dayOf(cursor).isAfter(end) && out.length < limit) {
    if (r.endDate != null && dayOf(cursor).isAfter(dayOf(r.endDate!))) break;
    out.add(cursor);
    cursor = occurrenceAfter(r, cursor);
  }
  return out;
}

/// Upcoming occurrences of [r] between now and [until].
List<DateTime> upcomingDates(Recurring r, DateTime until, {int limit = 60}) {
  final out = <DateTime>[];
  if (!r.active) return out;
  DateTime? cursor = r.nextDate;
  while (cursor != null && !cursor.isAfter(until) && out.length < limit) {
    out.add(cursor);
    cursor = occurrenceAfter(r, cursor);
  }
  return out;
}

/// What a recurring rule costs per month on average, in its own currency.
int monthlyCost(Recurring r) {
  final amount = r.template.amount;
  return switch (r.frequency) {
    Frequency.daily => (amount * 30.4375 / r.interval).round(),
    Frequency.weekly => (amount * 4.348 / r.interval).round(),
    Frequency.monthly => (amount / r.interval).round(),
    Frequency.yearly => (amount / (12 * r.interval)).round(),
  };
}
