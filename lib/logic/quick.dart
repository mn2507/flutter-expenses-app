import '../data/models.dart';
import 'ledger.dart';

/// Purchases worth offering again with one tap: expenses recorded at least
/// twice in the last [days] days with the same amount, category and payee.
/// The most frequent come first, then the most recent. Each entry is the
/// latest transaction of its kind, so a repeat goes on the account that was
/// used last.
List<Txn> repeatSuggestions(Iterable<Txn> txns, DateTime now, {int limit = 4, int days = 90}) {
  final since = now.subtract(Duration(days: days));
  final latest = <String, Txn>{};
  final counts = <String, int>{};
  for (final t in txns) {
    if (t.type != TxType.expense || t.amount <= 0) continue;
    // Shared bills, repeating bills and unconfirmed entries have their own flows.
    if (t.excludeFromReports || t.pending || t.sharedExpenseId != null || t.recurringId != null) continue;
    if (t.date.isBefore(since) || t.date.isAfter(now)) continue;
    final payee = t.payee.trim().toLowerCase();
    if (t.categoryId == null && payee.isEmpty) continue;
    final key = '${t.categoryId}|${t.currency}|${t.amount}|$payee';
    counts.update(key, (c) => c + 1, ifAbsent: () => 1);
    final seen = latest[key];
    if (seen == null || t.date.isAfter(seen.date)) latest[key] = t;
  }
  final keys = [
    for (final e in counts.entries)
      if (e.value >= 2) e.key,
  ];
  keys.sort((a, b) {
    final byCount = counts[b]!.compareTo(counts[a]!);
    return byCount != 0 ? byCount : latest[b]!.date.compareTo(latest[a]!.date);
  });
  return [for (final k in keys.take(limit)) latest[k]!];
}

/// What to call a repeat suggestion: where the money went, else its category.
String repeatName(Txn t, Map<String, Category> categories) =>
    t.payee.trim().isNotEmpty ? t.payee.trim() : (categories[t.categoryId]?.name ?? 'Expense');

/// How many of the latest transactions decide which categories come first.
const recentForCategories = 300;

/// How many categories the number pad on a widget has room for, next to "More".
const padCategories = 9;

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
