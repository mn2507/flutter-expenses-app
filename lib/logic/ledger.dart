import '../core/currencies.dart';
import '../core/dates.dart';
import '../data/models.dart';

/// Currency conversion with the rates the app currently has.
class Fx {
  const Fx(this.rates, this.base);

  final Rates rates;

  /// The user's base currency.
  final String base;

  bool canConvert(String from, String to) => from == to || (rates.rate(from) != null && rates.rate(to) != null);

  /// Converts minor units of [from] into minor units of [to]. When a rate is
  /// unknown the amount is returned unconverted so totals stay visible; the
  /// currency screen tells the user which rates are missing.
  int convert(int amount, String from, String to) {
    if (from == to) return amount;
    return rates.convert(amount, from, to, currencyOf(from).scale, currencyOf(to).scale) ?? amount;
  }

  int toBase(int amount, String from) => convert(amount, from, base);

  /// How many units of [to] one unit of [from] buys.
  double? pairRate(String from, String to) {
    final rf = rates.rate(from);
    final rt = rates.rate(to);
    if (rf == null || rt == null || rf == 0) return null;
    return rt / rf;
  }

  /// The value of a transaction in the base currency. When the account is
  /// already in the base currency the charged amount is exact.
  int txnBase(Txn t, Map<String, Account> accounts) {
    final account = accounts[t.accountId];
    if (account != null && account.currency == base) return t.accountAmount;
    return toBase(t.amount, t.currency);
  }
}

/// Current balance of every account in its own currency.
Map<String, int> accountBalances(Iterable<Account> accounts, Iterable<Txn> txns) {
  final balances = {for (final a in accounts) a.id: a.openingBalance};
  for (final t in txns) {
    switch (t.type) {
      case TxType.expense:
        balances.update(t.accountId, (v) => v - t.accountAmount, ifAbsent: () => -t.accountAmount);
      case TxType.income:
        balances.update(t.accountId, (v) => v + t.accountAmount, ifAbsent: () => t.accountAmount);
      case TxType.transfer:
        balances.update(t.accountId, (v) => v - t.accountAmount, ifAbsent: () => -t.accountAmount);
        final to = t.toAccountId;
        if (to != null) {
          final received = t.toAmount ?? t.accountAmount;
          balances.update(to, (v) => v + received, ifAbsent: () => received);
        }
    }
  }
  return balances;
}

/// Total of all accounts that count towards net worth, in the base currency.
int netWorth(Iterable<Account> accounts, Map<String, int> balances, Fx fx) {
  var total = 0;
  for (final a in accounts) {
    if (a.archived || !a.includeInTotal) continue;
    total += fx.toBase(balances[a.id] ?? 0, a.currency);
  }
  return total;
}

/// The effect of [t] on [accountId]'s balance, in that account's currency.
int signedForAccount(Txn t, String accountId) {
  if (t.type == TxType.transfer) {
    if (t.toAccountId == accountId) return t.toAmount ?? t.accountAmount;
    return -t.accountAmount;
  }
  return t.type == TxType.income ? t.accountAmount : -t.accountAmount;
}

// ---------------------------------------------------------------------------
// Filtering
// ---------------------------------------------------------------------------

class TxFilter {
  const TxFilter({
    this.query = '',
    this.types = const {},
    this.accountIds = const {},
    this.categoryIds = const {},
    this.tags = const {},
    this.range,
    this.minAmount,
    this.maxAmount,
  });

  final String query;
  final Set<TxType> types;
  final Set<String> accountIds;
  final Set<String> categoryIds;
  final Set<String> tags;
  final DateRange? range;

  /// Bounds on the amount as written (12.50), whatever its currency.
  final double? minAmount;
  final double? maxAmount;

  bool get isEmpty =>
      query.isEmpty &&
      types.isEmpty &&
      accountIds.isEmpty &&
      categoryIds.isEmpty &&
      tags.isEmpty &&
      range == null &&
      minAmount == null &&
      maxAmount == null;

  /// Number of active filters, not counting the search text.
  int get count =>
      (types.isEmpty ? 0 : 1) +
      (accountIds.isEmpty ? 0 : 1) +
      (categoryIds.isEmpty ? 0 : 1) +
      (tags.isEmpty ? 0 : 1) +
      (range == null ? 0 : 1) +
      (minAmount == null && maxAmount == null ? 0 : 1);

  TxFilter copyWith({
    String? query,
    Set<TxType>? types,
    Set<String>? accountIds,
    Set<String>? categoryIds,
    Set<String>? tags,
    DateRange? range,
    bool clearRange = false,
    double? minAmount,
    double? maxAmount,
    bool clearAmounts = false,
  }) => TxFilter(
    query: query ?? this.query,
    types: types ?? this.types,
    accountIds: accountIds ?? this.accountIds,
    categoryIds: categoryIds ?? this.categoryIds,
    tags: tags ?? this.tags,
    range: clearRange ? null : (range ?? this.range),
    minAmount: clearAmounts ? null : (minAmount ?? this.minAmount),
    maxAmount: clearAmounts ? null : (maxAmount ?? this.maxAmount),
  );

  /// The entries of [txns] that pass. [text] gives an entry's [searchText] and
  /// is asked for only during a search.
  List<Txn> pick(Iterable<Txn> txns, Map<String, Category> categories, String Function(Txn) text) {
    final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    return [
      for (final t in txns)
        if (_matches(t, categories) && (words.isEmpty || words.every(text(t).contains))) t,
    ];
  }

  bool _matches(Txn t, Map<String, Category> categories) {
    if (types.isNotEmpty && !types.contains(t.type)) return false;
    if (accountIds.isNotEmpty &&
        !accountIds.contains(t.accountId) &&
        !(t.toAccountId != null && accountIds.contains(t.toAccountId))) {
      return false;
    }
    if (categoryIds.isNotEmpty) {
      final c = categories[t.categoryId];
      final hit = categoryIds.contains(t.categoryId) || (c?.parentId != null && categoryIds.contains(c!.parentId));
      if (!hit) return false;
    }
    if (tags.isNotEmpty && !t.tags.any(tags.contains)) return false;
    if (range != null && !range!.contains(t.date)) return false;
    if (minAmount != null || maxAmount != null) {
      final written = t.amount / currencyOf(t.currency).scale;
      if (minAmount != null && written < minAmount!) return false;
      if (maxAmount != null && written > maxAmount!) return false;
    }
    return true;
  }
}

/// Everything a search looks for in an entry, in lower case.
String searchText(Txn t, Map<String, Category> categories, Map<String, Account> accounts) => [
  t.payee,
  t.note,
  categories[t.categoryId]?.name ?? '',
  accounts[t.accountId]?.name ?? '',
  accounts[t.toAccountId]?.name ?? '',
  ...t.tags,
  ...t.items.map((i) => i.name),
  (t.amount / currencyOf(t.currency).scale).toString(),
].join(' ').toLowerCase();

// ---------------------------------------------------------------------------
// Reports
// ---------------------------------------------------------------------------

class Totals {
  const Totals({this.income = 0, this.expense = 0, this.count = 0});

  final int income;
  final int expense;
  final int count;

  int get net => income - expense;

  /// Share of income that was kept, from 0 to 1 (0 when nothing was earned).
  double get savingsRate => income <= 0 ? 0 : (net / income).clamp(-1, 1).toDouble();
}

/// Whether [t] counts as real spending or earning.
bool countsInReports(Txn t) => t.type != TxType.transfer && !t.excludeFromReports;

Totals totalsFor(Iterable<Txn> txns, DateRange range, Fx fx, Map<String, Account> accounts) {
  var income = 0, expense = 0, count = 0;
  for (final t in txns) {
    if (!countsInReports(t) || !range.contains(t.date)) continue;
    final v = fx.txnBase(t, accounts);
    if (t.type == TxType.income) {
      income += v;
    } else {
      expense += v;
    }
    count++;
  }
  return Totals(income: income, expense: expense, count: count);
}

/// Base-currency totals per category for one transaction type. Subcategories
/// are added to their parent when [rollUp] is true. Uncategorized money is
/// reported under the null key.
Map<String?, int> totalsByCategory(
  Iterable<Txn> txns,
  DateRange range,
  TxType type,
  Fx fx,
  Map<String, Account> accounts,
  Map<String, Category> categories, {
  bool rollUp = true,
}) {
  final out = <String?, int>{};
  for (final t in txns) {
    if (t.type != type || !countsInReports(t) || !range.contains(t.date)) continue;
    var key = t.categoryId;
    final c = categories[key];
    if (c == null) {
      key = null;
    } else if (rollUp && c.parentId != null && categories.containsKey(c.parentId)) {
      key = c.parentId;
    }
    out.update(key, (v) => v + fx.txnBase(t, accounts), ifAbsent: () => fx.txnBase(t, accounts));
  }
  return out;
}

Map<String, int> totalsBy(
  Iterable<Txn> txns,
  DateRange range,
  TxType type,
  Fx fx,
  Map<String, Account> accounts,
  Iterable<String> Function(Txn) keys,
) {
  final out = <String, int>{};
  for (final t in txns) {
    if (t.type != type || !countsInReports(t) || !range.contains(t.date)) continue;
    final v = fx.txnBase(t, accounts);
    for (final k in keys(t)) {
      if (k.isEmpty) continue;
      out.update(k, (x) => x + v, ifAbsent: () => v);
    }
  }
  return out;
}

class Bucket {
  Bucket(this.start, this.end);

  final DateTime start;
  final DateTime end;
  int income = 0;
  int expense = 0;

  int get net => income - expense;
}

enum Grain { day, week, month }

/// Picks a sensible bar size for a range.
Grain grainFor(DateRange range) {
  final days = range.days;
  if (days <= 45) return Grain.day;
  if (days <= 190) return Grain.week;
  return Grain.month;
}

/// Splits [range] into buckets and adds up income and expenses in each.
List<Bucket> series(
  Iterable<Txn> txns,
  DateRange range,
  Grain grain,
  Fx fx,
  Map<String, Account> accounts, {
  int firstDayOfWeek = 1,
}) {
  final buckets = <Bucket>[];
  var cursor = switch (grain) {
    Grain.day => dayOf(range.start),
    Grain.week => startOfWeek(range.start, firstDayOfWeek),
    Grain.month => DateTime(range.start.year, range.start.month, 1),
  };
  while (cursor.isBefore(range.end) && buckets.length < 400) {
    final next = switch (grain) {
      Grain.day => DateTime(cursor.year, cursor.month, cursor.day + 1),
      Grain.week => DateTime(cursor.year, cursor.month, cursor.day + 7),
      Grain.month => DateTime(cursor.year, cursor.month + 1, 1),
    };
    buckets.add(Bucket(cursor, next));
    cursor = next;
  }
  if (buckets.isEmpty) return buckets;
  for (final t in txns) {
    if (!countsInReports(t) || !range.contains(t.date)) continue;
    // Buckets are contiguous, so a binary search finds the right one.
    var lo = 0, hi = buckets.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (buckets[mid].start.isAfter(t.date)) {
        hi = mid - 1;
      } else {
        lo = mid;
      }
    }
    final v = fx.txnBase(t, accounts);
    if (t.type == TxType.income) {
      buckets[lo].income += v;
    } else {
      buckets[lo].expense += v;
    }
  }
  return buckets;
}

/// Net worth at the end of each bucket, working backwards from today's
/// balances.
List<int> netWorthSeries(List<Bucket> buckets, Iterable<Account> accounts, Iterable<Txn> txns, Fx fx) {
  final included = {
    for (final a in accounts)
      if (!a.archived && a.includeInTotal) a.id: a,
  };
  final out = <int>[];
  for (final b in buckets) {
    final upTo = txns.where((t) => t.date.isBefore(b.end));
    final balances = accountBalances(included.values, upTo);
    var total = 0;
    for (final a in included.values) {
      total += fx.toBase(balances[a.id] ?? 0, a.currency);
    }
    out.add(total);
  }
  return out;
}

/// Short observations about this period compared with the one before.
List<String> insights({
  required Iterable<Txn> txns,
  required DateRange range,
  required Fx fx,
  required Map<String, Account> accounts,
  required Map<String, Category> categories,
  required String Function(int minor) money,
  bool withIncome = true,
}) {
  final out = <String>[];
  final now = DateTime.now();
  final current = totalsFor(txns, range, fx, accounts);
  final previous = totalsFor(txns, range.previous, fx, accounts);
  if (current.expense == 0) return out;

  final elapsedEnd = now.isBefore(range.end) ? now : range.end;
  final elapsedDays = (elapsedEnd.difference(range.start).inHours / 24).ceil().clamp(1, 100000);
  out.add('You spend about ${money(current.expense ~/ elapsedDays)} a day.');

  if (range.contains(now) && range.days > elapsedDays) {
    final projected = current.expense * range.days ~/ elapsedDays;
    out.add('At this pace you will spend ${money(projected)} by the end of the period.');
  }

  if (previous.expense > 0) {
    final change = (current.expense - previous.expense) * 100 ~/ previous.expense;
    if (change.abs() >= 5 && !range.contains(now)) {
      out.add(
        change > 0
            ? 'Spending was $change% higher than the period before.'
            : 'Spending was ${-change}% lower than the period before.',
      );
    }
  }

  final nowCats = totalsByCategory(txns, range, TxType.expense, fx, accounts, categories);
  if (nowCats.isNotEmpty) {
    final top = nowCats.entries.reduce((a, b) => a.value >= b.value ? a : b);
    final name = categories[top.key]?.name ?? 'Uncategorized';
    final pct = top.value * 100 ~/ current.expense;
    out.add('$name is your biggest category at $pct% of spending.');
  }

  if (withIncome && current.income > 0) {
    final rate = (current.savingsRate * 100).round();
    if (rate > 0) out.add('You kept $rate% of what you earned.');
    if (rate < 0) out.add('You spent more than you earned this period.');
  }
  return out;
}
