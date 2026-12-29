import '../data/models.dart';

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
