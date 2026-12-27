import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/logic/ledger.dart';
import 'package:expense_tracker/logic/split.dart';
import 'package:flutter_test/flutter_test.dart';

SharedExpense bill(
  String id,
  int amount,
  Map<String, List<int>> shares, {
  String? group,
  String currency = 'USD',
  bool payment = false,
}) => SharedExpense(
  id: id,
  groupId: group,
  description: id,
  amount: amount,
  currency: currency,
  date: DateTime(2026, 1, 1),
  shares: [
    for (final e in shares.entries) Share(personId: e.key, paid: e.value[0], owed: e.value[1]),
  ],
  isPayment: payment,
  createdAt: DateTime(2026, 1, 1),
);

void main() {
  const people = ['me', 'ann', 'bob'];

  group('computeOwed', () {
    test('equal split among chosen people', () {
      final r = computeOwed(method: SplitMethod.equal, total: 1000, people: people);
      expect(r.ok, isTrue);
      expect(r.owed, [334, 333, 333]);

      final two = computeOwed(
        method: SplitMethod.equal,
        total: 1000,
        people: people,
        included: {'me', 'bob'},
      );
      expect(two.owed, [500, 0, 500]);
    });

    test('exact amounts must add up', () {
      final bad = computeOwed(
        method: SplitMethod.exact,
        total: 1000,
        people: people,
        weights: {'me': 500, 'ann': 300},
      );
      expect(bad.ok, isFalse);
      final good = computeOwed(
        method: SplitMethod.exact,
        total: 1000,
        people: people,
        weights: {'me': 500, 'ann': 300, 'bob': 200},
      );
      expect(good.owed, [500, 300, 200]);
    });

    test('percentages must total 100', () {
      expect(
        computeOwed(
          method: SplitMethod.percent,
          total: 1000,
          people: people,
          weights: {'me': 50, 'ann': 30},
        ).ok,
        isFalse,
      );
      expect(
        computeOwed(
          method: SplitMethod.percent,
          total: 999,
          people: people,
          weights: {'me': 50, 'ann': 25, 'bob': 25},
        ).owed.reduce((a, b) => a + b),
        999,
      );
    });

    test('shares', () {
      final r = computeOwed(
        method: SplitMethod.shares,
        total: 900,
        people: people,
        weights: {'me': 2, 'ann': 1, 'bob': 0},
      );
      expect(r.owed, [600, 300, 0]);
    });

    test('adjustment splits the rest equally', () {
      final r = computeOwed(
        method: SplitMethod.adjustment,
        total: 1000,
        people: people,
        weights: {'ann': 100},
      );
      expect(r.owed, [300, 400, 300]);
      expect(
        computeOwed(
          method: SplitMethod.adjustment,
          total: 100,
          people: people,
          weights: {'ann': 500},
        ).ok,
        isFalse,
      );
    });

    test('itemized shares tax and tip in proportion', () {
      final r = computeOwed(
        method: SplitMethod.itemized,
        total: 3300, // 3000 of items plus 300 tax
        people: people,
        items: const [
          SplitItem(name: 'Pizza', amount: 2000, personIds: ['me', 'ann']),
          SplitItem(name: 'Salad', amount: 1000, personIds: ['bob']),
        ],
      );
      expect(r.ok, isTrue);
      expect(r.owed, [1100, 1100, 1100]);
      expect(
        computeOwed(
          method: SplitMethod.itemized,
          total: 1000,
          people: people,
          items: const [SplitItem(name: 'Soup', amount: 1000)],
        ).ok,
        isFalse,
      );
    });
  });

  group('debts', () {
    test('one payer is owed by the others', () {
      final e = bill('dinner', 900, {
        'me': [900, 300],
        'ann': [0, 300],
        'bob': [0, 300],
      });
      final debts = expenseDebts(e);
      expect(debts.length, 2);
      expect(debts.every((d) => d.to == 'me' && d.amount == 300), isTrue);
    });

    test('opposite debts between two people cancel', () {
      final debts = pairwiseDebts([
        bill('a', 1000, {
          'me': [1000, 500],
          'ann': [0, 500],
        }),
        bill('b', 600, {
          'ann': [600, 300],
          'me': [0, 300],
        }),
      ]);
      expect(debts.length, 1);
      expect(debts.single.from, 'ann');
      expect(debts.single.to, 'me');
      expect(debts.single.amount, 200);
    });

    test('simplifying removes the middle person', () {
      // Ann owes me 10, I owe Bob 10: simplified, Ann pays Bob directly.
      final bills = [
        bill('a', 1000, {
          'me': [1000, 0],
          'ann': [0, 1000],
        }, group: 'g'),
        bill('b', 1000, {
          'bob': [1000, 0],
          'me': [0, 1000],
        }, group: 'g'),
      ];
      expect(groupDebts(bills, simplify: false).length, 2);
      final simple = groupDebts(bills, simplify: true);
      expect(simple.length, 1);
      expect(simple.single.from, 'ann');
      expect(simple.single.to, 'bob');
    });

    test('settling up clears the balance', () {
      final bills = [
        bill('a', 1000, {
          'me': [1000, 500],
          'ann': [0, 500],
        }),
        bill('pay', 500, {
          'ann': [500, 0],
          'me': [0, 500],
        }, payment: true),
      ];
      expect(pairwiseDebts(bills), isEmpty);
      expect(balancesWithMe('me', const [], bills), isEmpty);
    });

    test('balances with me keep currencies apart', () {
      final b = balancesWithMe('me', const [], [
        bill('a', 1000, {
          'me': [1000, 500],
          'ann': [0, 500],
        }),
        bill('b', 4000, {
          'ann': [4000, 2000],
          'me': [0, 2000],
        }, currency: 'EUR'),
      ]);
      final totals = sumByCurrency(b['ann']!);
      expect(totals, {'USD': 500, 'EUR': -2000});
    });
  });

  group('mirroring into my accounts', () {
    const account = Account(
      id: 'acc',
      name: 'Bank',
      type: AccountType.bank,
      currency: 'USD',
      color: 0,
      icon: 'bank',
    );
    const fx = Fx(Rates(), 'USD');

    test('paying the whole bill records my share and what I lent', () {
      final e = bill('dinner', 900, {
        'me': [900, 300],
        'ann': [0, 300],
        'bob': [0, 300],
      });
      final txns = mirrorTxns(e, 'me', account, fx, nameOf: (id) => id);
      expect(txns.length, 2);
      final share = txns.firstWhere((t) => !t.excludeFromReports);
      final lent = txns.firstWhere((t) => t.excludeFromReports);
      expect(share.amount, 300);
      expect(lent.amount, 600);
      expect(accountBalances([account], txns)['acc'], -900);
    });

    test('when a friend pays, my share is spending but my account is untouched', () {
      final e = bill('dinner', 900, {
        'ann': [900, 300],
        'me': [0, 300],
        'bob': [0, 300],
      });
      final txns = mirrorTxns(e, 'me', account, fx, nameOf: (id) => id);
      expect(accountBalances([account], txns)['acc'], 0);
      expect(txns.where((t) => countsInReports(t)).single.amount, 300);
    });

    test('being paid back is money in but not income', () {
      final e = bill('pay', 500, {
        'ann': [500, 0],
        'me': [0, 500],
      }, payment: true);
      final txns = mirrorTxns(e, 'me', account, fx, nameOf: (id) => id);
      expect(txns.single.type, TxType.income);
      expect(countsInReports(txns.single), isFalse);
      expect(accountBalances([account], txns)['acc'], 500);
    });
  });
}
