import '../core/money.dart';
import '../data/models.dart';
import 'ledger.dart';

/// [from] owes [to] [amount] minor units of [currency].
class Debt {
  const Debt(this.from, this.to, this.amount, this.currency);

  final String from;
  final String to;
  final int amount;
  final String currency;

  @override
  String toString() => '$from -> $to $amount $currency';
}

// ---------------------------------------------------------------------------
// Working out who owes what on one bill
// ---------------------------------------------------------------------------

class SplitResult {
  const SplitResult(this.owed, [this.error]);

  /// What each person owes, in the order of the people passed in.
  final List<int> owed;

  /// A message for the user when the split does not add up yet.
  final String? error;

  bool get ok => error == null;
}

/// Works out each person's share of [total].
///
/// [weights] holds what the user typed per person: exact amounts and
/// adjustments in minor units, percentages or share counts.
/// [money] formats minor units for error messages.
SplitResult computeOwed({
  required SplitMethod method,
  required int total,
  required List<String> people,
  Set<String>? included,
  Map<String, double> weights = const {},
  List<SplitItem> items = const [],
  String Function(int minor)? money,
}) {
  String fmt(int v) => money?.call(v) ?? '$v';
  final zero = List.filled(people.length, 0);
  if (people.isEmpty) return SplitResult(zero, 'Add at least one person.');
  final inSplit = included ?? people.toSet();

  switch (method) {
    case SplitMethod.equal:
      final idx = [for (var i = 0; i < people.length; i++) if (inSplit.contains(people[i])) i];
      if (idx.isEmpty) return SplitResult(zero, 'Choose who takes part.');
      final parts = splitEvenly(total, idx.length);
      final owed = [...zero];
      for (var k = 0; k < idx.length; k++) {
        owed[idx[k]] = parts[k];
      }
      return SplitResult(owed);

    case SplitMethod.exact:
      final owed = [for (final p in people) (weights[p] ?? 0).round()];
      final sum = owed.fold(0, (a, b) => a + b);
      if (sum != total) {
        final diff = total - sum;
        return SplitResult(
          owed,
          diff > 0 ? '${fmt(diff)} left to assign.' : '${fmt(-diff)} over the total.',
        );
      }
      return SplitResult(owed);

    case SplitMethod.percent:
      final pcts = [for (final p in people) weights[p] ?? 0];
      final sum = pcts.fold<double>(0, (a, b) => a + b);
      if ((sum - 100).abs() > 0.005) {
        final left = 100 - sum;
        return SplitResult(
          splitByWeights(total, pcts),
          left > 0
              ? '${_trim(left)}% left to assign.'
              : '${_trim(-left)}% over 100%.',
        );
      }
      return SplitResult(splitByWeights(total, pcts));

    case SplitMethod.shares:
      final shares = [for (final p in people) weights[p] ?? 0];
      if (shares.every((s) => s <= 0)) {
        return SplitResult(zero, 'Give at least one person a share.');
      }
      return SplitResult(splitByWeights(total, shares));

    case SplitMethod.adjustment:
      final adj = [for (final p in people) inSplit.contains(p) ? (weights[p] ?? 0).round() : 0];
      final idx = [for (var i = 0; i < people.length; i++) if (inSplit.contains(people[i])) i];
      if (idx.isEmpty) return SplitResult(zero, 'Choose who takes part.');
      final rest = total - adj.fold<int>(0, (a, b) => a + b);
      if (rest < 0) {
        return SplitResult(adj, 'Adjustments are ${fmt(-rest)} more than the total.');
      }
      final parts = splitEvenly(rest, idx.length);
      final owed = [...adj];
      for (var k = 0; k < idx.length; k++) {
        owed[idx[k]] += parts[k];
      }
      return SplitResult(owed);

    case SplitMethod.itemized:
      if (items.isEmpty) return SplitResult(zero, 'Add the items on the bill.');
      final subtotals = [...zero];
      for (final item in items) {
        final idx = [
          for (var i = 0; i < people.length; i++)
            if (item.personIds.contains(people[i])) i,
        ];
        if (idx.isEmpty) {
          return SplitResult(subtotals, 'Choose who had "${item.name}".');
        }
        final parts = splitEvenly(item.amount, idx.length);
        for (var k = 0; k < idx.length; k++) {
          subtotals[idx[k]] += parts[k];
        }
      }
      final itemsTotal = subtotals.fold(0, (a, b) => a + b);
      if (itemsTotal <= 0) return SplitResult(zero, 'Items need amounts.');
      // Tax, tip and discounts are shared in proportion to what each person had.
      final extra = total - itemsTotal;
      final extras = splitByWeights(extra, subtotals);
      return SplitResult([
        for (var i = 0; i < people.length; i++) subtotals[i] + extras[i],
      ]);
  }
}

String _trim(double v) {
  final s = v.toStringAsFixed(2);
  return s.replaceFirst(RegExp(r'\.?0+$'), '');
}

// ---------------------------------------------------------------------------
// Balances
// ---------------------------------------------------------------------------

int _byAmountThenId(MapEntry<String, int> a, MapEntry<String, int> b) {
  final c = b.value.compareTo(a.value);
  return c != 0 ? c : a.key.compareTo(b.key);
}

/// Pairs people who are owed with people who owe until everyone is square.
/// With [net] balances (positive means "is owed") this gives at most
/// `people - 1` payments, which is how debts are simplified.
List<Debt> settle(Map<String, int> net, String currency) {
  final creditors = [
    for (final e in net.entries)
      if (e.value > 0) MapEntry(e.key, e.value),
  ]..sort(_byAmountThenId);
  final debtors = [
    for (final e in net.entries)
      if (e.value < 0) MapEntry(e.key, -e.value),
  ]..sort(_byAmountThenId);

  final out = <Debt>[];
  var i = 0, j = 0;
  var credit = creditors.isEmpty ? 0 : creditors[0].value;
  var debit = debtors.isEmpty ? 0 : debtors[0].value;
  while (i < creditors.length && j < debtors.length) {
    final x = credit < debit ? credit : debit;
    if (x > 0) out.add(Debt(debtors[j].key, creditors[i].key, x, currency));
    credit -= x;
    debit -= x;
    if (credit == 0 && ++i < creditors.length) credit = creditors[i].value;
    if (debit == 0 && ++j < debtors.length) debit = debtors[j].value;
  }
  return out;
}

/// Who owes whom on a single bill.
List<Debt> expenseDebts(SharedExpense e) =>
    settle({for (final s in e.shares) s.personId: s.net}, e.currency);

/// Net balance per person (positive means "is owed") for each currency.
Map<String, Map<String, int>> netByCurrency(Iterable<SharedExpense> expenses) {
  final out = <String, Map<String, int>>{};
  for (final e in expenses) {
    final net = out.putIfAbsent(e.currency, () => {});
    for (final s in e.shares) {
      net.update(s.personId, (v) => v + s.net, ifAbsent: () => s.net);
    }
  }
  return out;
}

/// Debts between each pair of people, bill by bill, with opposite debts
/// between the same two people cancelled out.
List<Debt> pairwiseDebts(Iterable<SharedExpense> expenses) {
  // key: "currency|a|b" with a < b; a positive value means a owes b.
  final pairs = <String, int>{};
  for (final e in expenses) {
    for (final d in expenseDebts(e)) {
      final flip = d.from.compareTo(d.to) > 0;
      final a = flip ? d.to : d.from;
      final b = flip ? d.from : d.to;
      final key = '${d.currency}|$a|$b';
      final signed = flip ? -d.amount : d.amount;
      pairs.update(key, (v) => v + signed, ifAbsent: () => signed);
    }
  }
  final out = <Debt>[];
  for (final e in pairs.entries) {
    if (e.value == 0) continue;
    final parts = e.key.split('|');
    out.add(
      e.value > 0
          ? Debt(parts[1], parts[2], e.value, parts[0])
          : Debt(parts[2], parts[1], -e.value, parts[0]),
    );
  }
  return out;
}

/// The payments that would settle [expenses] of one group.
List<Debt> groupDebts(Iterable<SharedExpense> expenses, {required bool simplify}) {
  if (!simplify) return pairwiseDebts(expenses);
  final out = <Debt>[];
  final nets = netByCurrency(expenses);
  for (final currency in nets.keys.toList()..sort()) {
    out.addAll(settle(nets[currency]!, currency));
  }
  return out;
}

/// One balance between me and a friend: positive means they owe me.
class BalanceLine {
  const BalanceLine({this.groupId, required this.currency, required this.amount});

  final String? groupId;
  final String currency;
  final int amount;
}

/// For every friend, what stands between us in each group and currency.
Map<String, List<BalanceLine>> balancesWithMe(
  String me,
  Iterable<Group> groups,
  Iterable<SharedExpense> expenses,
) {
  final groupsById = {for (final g in groups) g.id: g};
  final byGroup = <String?, List<SharedExpense>>{};
  for (final e in expenses) {
    // Bills whose group was deleted fall back to plain friend-to-friend debts.
    final key = groupsById.containsKey(e.groupId) ? e.groupId : null;
    byGroup.putIfAbsent(key, () => []).add(e);
  }
  final out = <String, List<BalanceLine>>{};
  for (final entry in byGroup.entries) {
    final simplify = entry.key != null && groupsById[entry.key]!.simplifyDebts;
    for (final d in groupDebts(entry.value, simplify: simplify)) {
      if (d.to == me) {
        out.putIfAbsent(d.from, () => []).add(
          BalanceLine(groupId: entry.key, currency: d.currency, amount: d.amount),
        );
      } else if (d.from == me) {
        out.putIfAbsent(d.to, () => []).add(
          BalanceLine(groupId: entry.key, currency: d.currency, amount: -d.amount),
        );
      }
    }
  }
  return out;
}

/// Adds balance lines up per currency, dropping currencies that cancel out.
Map<String, int> sumByCurrency(Iterable<BalanceLine> lines) {
  final out = <String, int>{};
  for (final l in lines) {
    out.update(l.currency, (v) => v + l.amount, ifAbsent: () => l.amount);
  }
  out.removeWhere((_, v) => v == 0);
  return out;
}

/// Overall position across all friends, per currency.
Map<String, int> overallBalance(Map<String, List<BalanceLine>> balances) =>
    sumByCurrency(balances.values.expand((l) => l));

/// A person's net position inside one set of bills, per currency.
Map<String, int> netFor(String personId, Iterable<SharedExpense> expenses) {
  final out = <String, int>{};
  for (final e in expenses) {
    final s = e.shareOf(personId);
    if (s == null || s.net == 0) continue;
    out.update(e.currency, (v) => v + s.net, ifAbsent: () => s.net);
  }
  out.removeWhere((_, v) => v == 0);
  return out;
}

class GroupTotals {
  const GroupTotals({this.spent = 0, this.myPaid = 0, this.myShare = 0});

  /// Total cost of all bills (payments between members are not spending).
  final int spent;
  final int myPaid;
  final int myShare;
}

/// Spending totals in the base currency for a set of bills.
GroupTotals groupTotals(Iterable<SharedExpense> expenses, String me, Fx fx) {
  var spent = 0, myPaid = 0, myShare = 0;
  for (final e in expenses) {
    if (e.isPayment) continue;
    spent += fx.toBase(e.amount, e.currency);
    final s = e.shareOf(me);
    if (s != null) {
      myPaid += fx.toBase(s.paid, e.currency);
      myShare += fx.toBase(s.owed, e.currency);
    }
  }
  return GroupTotals(spent: spent, myPaid: myPaid, myShare: myShare);
}

// ---------------------------------------------------------------------------
// Mirroring a shared bill in my own accounts
// ---------------------------------------------------------------------------

/// The transactions that reflect [e] in my own ledger when it was paid from
/// (or into) [account]:
///
///  * my share of the bill, as normal spending in the bill's category;
///  * anything I paid on top of my share for others (or that others covered
///    for me), marked so it does not count as spending or income;
///  * settle-up payments, also kept out of reports.
///
/// Together they change the account by exactly what I really paid. The ids
/// are derived from the bill's id so saving again replaces them.
List<Txn> mirrorTxns(
  SharedExpense e,
  String me,
  Account account,
  Fx fx, {
  required String Function(String personId) nameOf,
}) {
  final share = e.shareOf(me);
  if (share == null) return const [];

  Txn make(String suffix, TxType type, int amount, {required bool excluded, required String note}) =>
      Txn(
        id: '${e.id}:$suffix',
        type: type,
        amount: amount,
        currency: e.currency,
        accountId: account.id,
        accountAmount: fx.convert(amount, e.currency, account.currency),
        categoryId: excluded ? null : e.categoryId,
        date: e.date,
        payee: e.description,
        note: note,
        sharedExpenseId: e.id,
        excludeFromReports: excluded,
        attachmentIds: excluded ? const [] : e.attachmentIds,
        createdAt: e.createdAt,
      );

  String others(bool Function(Share) test) {
    final names = [
      for (final s in e.shares)
        if (s.personId != me && test(s)) nameOf(s.personId),
    ];
    return names.isEmpty ? 'friends' : names.join(', ');
  }

  if (e.isPayment) {
    return [
      if (share.paid > 0)
        make(
          'pay',
          TxType.expense,
          share.paid,
          excluded: true,
          note: 'Paid back ${others((s) => s.owed > 0)}',
        ),
      if (share.owed > 0)
        make(
          'recv',
          TxType.income,
          share.owed,
          excluded: true,
          note: 'Paid back by ${others((s) => s.paid > 0)}',
        ),
    ];
  }

  final diff = share.paid - share.owed;
  return [
    if (share.owed > 0)
      make('share', TxType.expense, share.owed, excluded: false, note: 'My share of a split bill'),
    if (diff > 0)
      make(
        'lent',
        TxType.expense,
        diff,
        excluded: true,
        note: 'Paid for ${others((s) => s.net < 0)}',
      ),
    if (diff < 0)
      make(
        'owed',
        TxType.income,
        -diff,
        excluded: true,
        note: 'Covered by ${others((s) => s.net > 0)}',
      ),
  ];
}
