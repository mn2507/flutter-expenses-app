import '../data/models.dart';

/// Somewhere the user goes often, or someone who pays them often.
class Habit {
  const Habit({required this.payee, required this.categoryId, required this.uses, required this.last});

  final String payee;

  /// The category it is usually put in.
  final String? categoryId;

  /// How many times it was put there.
  final int uses;

  /// The latest transaction there.
  final Txn last;
}

/// How often something has to come up before it is a habit.
const _often = 2;

/// The shops used most in [categoryIds], most frequent first.
List<Habit> usualShops(Iterable<Txn> txns, Set<String> categoryIds, DateTime now, {int limit = 6, int days = 90}) {
  final since = now.subtract(Duration(days: days));
  final groups = <String, List<Txn>>{};
  for (final t in txns) {
    final key = shopKey(t.payee);
    if (key.isEmpty || !categoryIds.contains(t.categoryId)) continue;
    // Shared bills and repeating transactions are recorded in their own ways.
    if (t.sharedExpenseId != null || t.recurringId != null) continue;
    if (t.date.isBefore(since) || t.date.isAfter(now)) continue;
    (groups[key] ??= []).add(t);
  }
  final often = groups.values.where((g) => g.length >= _often);
  return [for (final g in _ranked(often, (t) => t.date).take(limit)) _habit(g)];
}

/// The items recorded in [categoryIds], such as Eggs, most frequent first. One
/// that was picked or typed counts right away. One that was only read from a
/// receipt has to come up again, because names there can be cryptic.
List<String> usualItems(Iterable<Txn> txns, Set<String> categoryIds) {
  final groups = <String, List<(LineItem, DateTime)>>{};
  for (final t in txns) {
    if (!categoryIds.contains(t.categoryId)) continue;
    // Two of the same on one receipt are one purchase.
    final items = {for (final i in t.items) i.name.trim().toLowerCase(): i}..remove('');
    for (final e in items.entries) {
      (groups[e.key] ??= []).add((e.value, t.date));
    }
  }
  final known = groups.values.where((g) => g.length >= _often || g.any((i) => i.$1.amount == 0));
  return [for (final g in _ranked(known, (i) => i.$2)) g.first.$1.name.trim()];
}

/// The shop [name] read from a picture stands for, when the user has been
/// there before. Pictures spell the same shop in different ways: with
/// "Sdn Bhd", a branch, or a letter that was misread.
Habit? knownShop(Iterable<Txn> txns, String? name, TxType type) {
  final wanted = shopKey(name ?? '');
  if (wanted.isEmpty) return null;
  final groups = <String, List<Txn>>{};
  for (final t in txns) {
    if (t.type != type || t.sharedExpenseId != null) continue;
    final key = shopKey(t.payee);
    if (key.isNotEmpty) (groups[key] ??= []).add(t);
  }
  final match =
      groups[wanted] ??
      groups.entries.where((e) => e.key.length >= 5 && wanted.startsWith('${e.key} ')).firstOrNull?.value ??
      groups.entries.where((e) => _misread(e.key, wanted)).firstOrNull?.value;
  if (match == null) return null;
  return _habit(match..sort((a, b) => b.date.compareTo(a.date)));
}

/// Whether [t] is already among [txns], such as from an earlier screenshot
/// that showed the same payment.
bool alreadyAdded(Iterable<Txn> txns, Txn t) => txns.any(
  (o) =>
      o.type == t.type &&
      o.amount == t.amount &&
      o.currency == t.currency &&
      o.date.year == t.date.year &&
      o.date.month == t.date.month &&
      o.date.day == t.date.day &&
      (o.payee.isEmpty || t.payee.isEmpty || shopKey(o.payee) == shopKey(t.payee)),
);

/// What is the same in every spelling of a shop's name.
String shopKey(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r'\(.*?\)|\b(?:sdn|bhd|berhad|plt|pte|ltd|llc|inc)\b'), ' ')
    .replaceAll(RegExp(r"[^a-z0-9\u00C0-\uFFFF]+"), ' ')
    .replaceAll(RegExp(r'(?: \d+)+ *$'), '')
    .trim();

Habit _habit(List<Txn> latestFirst) {
  final uses = <String, int>{};
  for (final t in latestFirst) {
    if (t.categoryId != null) uses.update(t.categoryId!, (n) => n + 1, ifAbsent: () => 1);
  }
  String? category;
  for (final e in uses.entries) {
    if (category == null || e.value > uses[category]!) category = e.key;
  }
  return Habit(
    payee: latestFirst.first.payee.trim(),
    categoryId: category,
    uses: uses[category] ?? 0,
    last: latestFirst.first,
  );
}

/// Each group latest first, the biggest group first, then the most recent.
List<List<T>> _ranked<T>(Iterable<List<T>> groups, DateTime Function(T) date) =>
    [for (final g in groups) g..sort((a, b) => date(b).compareTo(date(a)))]..sort((a, b) {
      final c = b.length.compareTo(a.length);
      return c != 0 ? c : date(b.first).compareTo(date(a.first));
    });

/// Whether two long names differ by a single letter.
bool _misread(String a, String b) {
  if (a.length < 6 || b.length < 6 || (a.length - b.length).abs() > 1) return false;
  var start = 0;
  while (start < a.length && start < b.length && a[start] == b[start]) {
    start++;
  }
  var ends = 0;
  while (ends < a.length - start && ends < b.length - start && a[a.length - 1 - ends] == b[b.length - 1 - ends]) {
    ends++;
  }
  return a.length - start - ends <= 1 && b.length - start - ends <= 1;
}
