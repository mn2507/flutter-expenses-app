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

/// The [kind]'s categories in the order to offer them: the ones used most in
/// [recent] first, then unused ones, top-level before subcategories.
List<Category> categoriesByUse(Iterable<Category> categories, CategoryKind kind, Iterable<Txn> recent) {
  final usage = <String, int>{};
  for (final t in recent) {
    final id = t.categoryId;
    if (id != null) usage.update(id, (v) => v + 1, ifAbsent: () => 1);
  }
  return [
    for (final c in categories)
      if (c.kind == kind && !c.archived) c,
  ]..sort((a, b) {
    final c = (usage[b.id] ?? 0).compareTo(usage[a.id] ?? 0);
    if (c != 0) return c;
    if ((a.parentId == null) != (b.parentId == null)) return a.parentId == null ? -1 : 1;
    return a.order.compareTo(b.order);
  });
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
