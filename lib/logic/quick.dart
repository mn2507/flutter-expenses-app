import '../data/models.dart';
import 'ledger.dart';

/// Entries worth offering again with one tap: those of one [type] recorded at
/// least [times] times in the last [days] days with the same amount, category
/// and payee. The most frequent come first, then the most recent. Each entry is
/// the latest transaction of its kind, so a repeat goes on the account that was
/// used last.
///
/// With [byHour], what is usually recorded around this time of day comes before
/// everything else. With [dueOnly], only what comes in regularly and is about
/// to come in again, such as last month's salary.
List<Txn> repeatSuggestions(
  Iterable<Txn> txns,
  DateTime now, {
  TxType type = TxType.expense,
  int times = 2,
  bool byHour = false,
  bool dueOnly = false,
  int limit = 4,
  int days = 90,
}) {
  final since = now.subtract(Duration(days: days));
  final groups = <String, List<Txn>>{};
  for (final t in txns) {
    if (t.type != type || t.amount <= 0) continue;
    // Shared bills, repeating bills and unconfirmed entries have their own flows.
    if (t.excludeFromReports || t.pending || t.sharedExpenseId != null || t.recurringId != null) continue;
    if (t.date.isBefore(since) || t.date.isAfter(now)) continue;
    final payee = t.payee.trim().toLowerCase();
    if (t.categoryId == null && payee.isEmpty) continue;
    (groups['${t.categoryId}|${t.currency}|${t.amount}|$payee'] ??= []).add(t);
  }
  final found = [
    for (final g in groups.values)
      if (g.length >= times) g..sort((a, b) => b.date.compareTo(a.date)),
  ];
  if (dueOnly) found.removeWhere((g) => !_due(g, now));
  final near = {for (final g in found) g: byHour ? g.where((t) => _sameHours(t.date, now)).length : 0};
  found.sort((a, b) {
    for (final c in [near[b]!.compareTo(near[a]!), b.length.compareTo(a.length)]) {
      if (c != 0) return c;
    }
    return b.first.date.compareTo(a.first.date);
  });
  return [for (final g in found.take(limit)) g.first];
}

/// Whether most of the time between the last two of [latestFirst] has passed
/// again. What comes in more than once a week has no such rhythm.
bool _due(List<Txn> latestFirst, DateTime now) {
  if (latestFirst.length < 2) return false;
  final gap = latestFirst[0].date.difference(latestFirst[1].date);
  return gap.inDays >= 6 && now.difference(latestFirst[0].date) >= gap * 0.8;
}

/// Whether two times of day are at most two and a half hours apart.
bool _sameHours(DateTime a, DateTime b) {
  final apart = (a.hour * 60 + a.minute - b.hour * 60 - b.minute).abs();
  return apart <= 150 || apart >= 24 * 60 - 150;
}

/// The amounts recorded most in a category, most frequent first, then the most
/// recent. One use is enough: last month's salary is this month's best guess.
List<int> usualAmounts(
  Iterable<Txn> txns,
  String categoryId,
  String currency,
  DateTime now, {
  int limit = 6,
  int days = 120,
}) {
  final since = now.subtract(Duration(days: days));
  final latest = <int, DateTime>{};
  final counts = <int, int>{};
  for (final t in txns) {
    if (t.categoryId != categoryId || t.currency != currency || t.amount <= 0) continue;
    // My share of a bill is not an amount I would type.
    if (t.sharedExpenseId != null || t.date.isBefore(since) || t.date.isAfter(now)) continue;
    counts.update(t.amount, (c) => c + 1, ifAbsent: () => 1);
    if (latest[t.amount]?.isAfter(t.date) != true) latest[t.amount] = t.date;
  }
  final amounts = [...counts.keys]
    ..sort((a, b) {
      final c = counts[b]!.compareTo(counts[a]!);
      return c != 0 ? c : latest[b]!.compareTo(latest[a]!);
    });
  return amounts.take(limit).toList();
}

/// What to call a repeat suggestion: where the money went, else its category.
String repeatName(Txn t, Map<String, Category> categories, {bool hidden = false}) =>
    t.payee.trim().isNotEmpty && !hidden ? t.payee.trim() : (categories[t.categoryId]?.name ?? 'Expense');

/// How many of the latest transactions decide which categories come first.
const recentForCategories = 300;

/// How many categories the number pad on a widget has room for, next to "More".
const padCategories = 9;

/// How many usual purchases, and how many budgets or bills, a widget has room for.
const widgetUsuals = 6;
const widgetLines = 5;

/// And how many items inside a category, next to "New".
const padItems = 11;

/// The [kind]'s categories in the order to offer them: the ones used most in
/// [recent] first, then unused ones. A subcategory that was never used is left
/// out: holding the category it is in shows it (see [suboptions]).
List<Category> categoriesByUse(Iterable<Category> categories, CategoryKind kind, Iterable<Txn> recent) {
  final usage = <String, int>{};
  for (final t in recent) {
    final id = t.categoryId;
    if (id != null) usage.update(id, (v) => v + 1, ifAbsent: () => 1);
  }
  return [
    for (final c in categories)
      if (c.kind == kind && !c.archived && (c.parentId == null || usage.containsKey(c.id))) c,
  ]..sort((a, b) {
    final c = (usage[b.id] ?? 0).compareTo(usage[a.id] ?? 0);
    if (c != 0) return c;
    return a.order.compareTo(b.order);
  });
}

/// What pressing and holding [category] offers: the category at the top of its
/// family, then everything inside that one. The order never changes, so each
/// keeps its place.
List<Category> suboptions(Iterable<Category> categories, Category category) {
  final top = category.parentId ?? category.id;
  final inside = [
    for (final c in categories)
      if (c.parentId == top && !c.archived) c,
  ]..sort((a, b) => a.order.compareTo(b.order));
  return [...categories.where((c) => c.id == top && !c.archived), ...inside];
}

/// The transaction for an entry made on a widget (QuickPad.kt), which may have
/// been waiting for a while. If its account is gone by now it goes on
/// [fallback]; if its category is gone it has none.
Txn txnFromWidget(
  Json entry, {
  required Map<String, Account> accounts,
  required Map<String, Category> categories,
  required Account fallback,
  required Fx fx,
}) {
  final t = Txn.fromJson({
    ...entry,
    'date': iso(DateTime.fromMillisecondsSinceEpoch(entry['time'] as int)),
    'createdAt': iso(DateTime.fromMillisecondsSinceEpoch(entry['time'] as int)),
    if (!categories.containsKey(entry['categoryId'])) 'categoryId': null,
  });
  if (accounts.containsKey(t.accountId)) return t;
  return t.copyWith(accountId: fallback.id, accountAmount: fx.convert(t.amount, t.currency, fallback.currency));
}

/// The built-in category with [id], or the one it was in if it was removed.
Category? builtInCategory(Iterable<Category> categories, String? id) {
  if (id == null) return null;
  final top = id.split('_').take(2).join('_');
  return categories.where((c) => c.id == id && !c.archived).firstOrNull ??
      categories.where((c) => c.id == top && !c.archived).firstOrNull;
}

/// An entry as far as it could be made out from a notification or from
/// something said.
class Found {
  const Found({
    required this.type,
    this.amount,
    this.currency,
    this.payee = '',
    this.categoryId,
    this.items = const [],
    this.date,
    this.sure = false,
  });

  final TxType type;
  final int? amount;

  /// Null for the account's own.
  final String? currency;
  final String payee;
  final String? categoryId;
  final List<LineItem> items;

  /// Null for now.
  final DateTime? date;

  /// Whether nothing is missing or doubtful, so it can be saved as it is.
  final bool sure;

  Found doubted() => Found(
    type: type,
    amount: amount,
    currency: currency,
    payee: payee,
    categoryId: categoryId,
    items: items,
    date: date,
  );
}
