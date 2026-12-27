import 'package:expense_tracker/core/dates.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/logic/ledger.dart';
import 'package:expense_tracker/logic/planning.dart';
import 'package:flutter_test/flutter_test.dart';

Txn tx(
  String id,
  int amount,
  DateTime date, {
  TxType type = TxType.expense,
  String? category,
  String account = 'a',
  String currency = 'USD',
  int? accountAmount,
  String? to,
  int? toAmount,
  bool excluded = false,
}) => Txn(
  id: id,
  type: type,
  amount: amount,
  currency: currency,
  accountId: account,
  accountAmount: accountAmount ?? amount,
  toAccountId: to,
  toAmount: toAmount,
  categoryId: category,
  date: date,
  excludeFromReports: excluded,
  createdAt: date,
);

Account acc(String id, {String currency = 'USD', int opening = 0}) => Account(
  id: id,
  name: id,
  type: AccountType.bank,
  currency: currency,
  openingBalance: opening,
  color: 0,
  icon: 'bank',
);

void main() {
  const fx = Fx(Rates(live: {'USD': 1, 'EUR': 0.5}), 'USD');

  group('dates', () {
    test('months clamp to the last day', () {
      expect(addMonths(DateTime(2026, 1, 31), 1), DateTime(2026, 2, 28));
      expect(addMonths(DateTime(2026, 2, 28), 1, day: 31), DateTime(2026, 3, 31));
      expect(addMonths(DateTime(2026, 12, 15), 1), DateTime(2027, 1, 15));
    });

    test('weeks start on the chosen day', () {
      // 2026-12-27 is a Sunday.
      expect(startOfWeek(DateTime(2026, 12, 27), 1), DateTime(2026, 12, 21));
      expect(startOfWeek(DateTime(2026, 12, 27), 7), DateTime(2026, 12, 27));
    });

    test('months can start on payday', () {
      final r = rangeFor(Period.month, DateTime(2026, 12, 10), monthStartDay: 25);
      expect(r.start, DateTime(2026, 11, 25));
      expect(r.end, DateTime(2026, 12, 25));
    });
  });

  group('balances', () {
    test('transfers move money between accounts and currencies', () {
      final accounts = [acc('a', opening: 10000), acc('b', currency: 'EUR')];
      final txns = [
        tx('1', 2500, DateTime(2026, 1, 2)),
        tx('2', 100000, DateTime(2026, 1, 3), type: TxType.income),
        tx('3', 2000, DateTime(2026, 1, 4), type: TxType.transfer, to: 'b', toAmount: 1000),
      ];
      final b = accountBalances(accounts, txns);
      expect(b['a'], 10000 - 2500 + 100000 - 2000);
      expect(b['b'], 1000);
      // 1000 EUR cents are 2000 USD cents at the test rate.
      expect(netWorth(accounts, b, fx), b['a']! + 2000);
    });

    test('totals skip transfers and excluded money', () {
      final range = DateRange(DateTime(2026, 1, 1), DateTime(2026, 2, 1));
      final t = totalsFor(
        [
          tx('1', 2500, DateTime(2026, 1, 2)),
          tx('2', 100000, DateTime(2026, 1, 3), type: TxType.income),
          tx('3', 2000, DateTime(2026, 1, 4), type: TxType.transfer, to: 'b'),
          tx('4', 700, DateTime(2026, 1, 5), excluded: true),
          tx('5', 900, DateTime(2026, 2, 1)),
        ],
        range,
        fx,
        {'a': acc('a')},
      );
      expect(t.expense, 2500);
      expect(t.income, 100000);
    });
  });

  group('budgets', () {
    final cats = {
      'food': const Category(id: 'food', name: 'Food', kind: CategoryKind.expense, icon: 'x', color: 0),
      'coffee': const Category(
        id: 'coffee',
        name: 'Coffee',
        kind: CategoryKind.expense,
        icon: 'x',
        color: 0,
        parentId: 'food',
      ),
    };
    final accounts = {'a': acc('a')};
    final budget = Budget(
      id: 'b',
      name: 'Food',
      amount: 10000,
      currency: 'USD',
      period: BudgetPeriod.monthly,
      categoryIds: const ['food'],
      startDate: DateTime(2026, 1, 1),
      rollover: true,
    );

    test('counts subcategories and carries leftovers over', () {
      final txns = [
        tx('1', 4000, DateTime(2026, 1, 10), category: 'food'),
        tx('2', 3000, DateTime(2026, 2, 5), category: 'coffee'),
        tx('3', 9999, DateTime(2026, 2, 6), category: 'other'),
      ];
      final s = budgetStatus(budget, txns, cats, accounts, fx, now: DateTime(2026, 2, 15));
      expect(s.spent, 3000);
      expect(s.carried, 6000);
      expect(s.limit, 16000);
      expect(s.isOver, isFalse);
    });
  });

  group('recurring', () {
    Recurring rule(Frequency f, DateTime start, {int interval = 1, DateTime? end}) => Recurring(
      id: 'r',
      template: tx('t', 1000, start),
      frequency: f,
      interval: interval,
      startDate: start,
      endDate: end,
      nextDate: start,
    );

    test('monthly on the 31st falls on month ends', () {
      final r = rule(Frequency.monthly, DateTime(2026, 1, 31));
      final due = dueDates(r, DateTime(2026, 4, 30));
      expect(due, [
        DateTime(2026, 1, 31),
        DateTime(2026, 2, 28),
        DateTime(2026, 3, 31),
        DateTime(2026, 4, 30),
      ]);
    });

    test('stops at the end date', () {
      final r = rule(Frequency.weekly, DateTime(2026, 1, 1), end: DateTime(2026, 1, 15));
      expect(dueDates(r, DateTime(2026, 3, 1)).length, 3);
    });

    test('nothing is due before the next date', () {
      final r = rule(Frequency.daily, DateTime(2026, 5, 1));
      expect(dueDates(r, DateTime(2026, 4, 30)), isEmpty);
    });
  });
}
