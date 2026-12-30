import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/logic/quick.dart';
import 'package:expense_tracker/services/quick_entry.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime(2026, 6, 30, 18);

Txn tx(
  String id,
  int amount,
  int daysAgo, {
  String payee = '',
  String? category = 'food',
  String account = 'a',
  TxType type = TxType.expense,
  String? shared,
  String? recurring,
  bool excluded = false,
}) => Txn(
  id: id,
  type: type,
  amount: amount,
  currency: 'USD',
  accountId: account,
  accountAmount: amount,
  categoryId: category,
  date: now.subtract(Duration(days: daysAgo)),
  payee: payee,
  sharedExpenseId: shared,
  recurringId: recurring,
  excludeFromReports: excluded,
  createdAt: now,
);

void main() {
  test('what is usually bought around this time of day comes first, when asked for', () {
    Txn at(String id, String payee, int daysAgo, int hour) =>
        tx(id, 500, daysAgo, payee: payee).copyWith(date: DateTime(2026, 6, 30 - daysAgo, hour));
    final txns = [
      for (var i = 1; i <= 5; i++) at('breakfast$i', 'Breakfast', i, 8),
      for (var i = 1; i <= 2; i++) at('dinner$i', 'Dinner', i, 19),
    ];
    expect(repeatSuggestions(txns, now, byHour: true).map((t) => t.payee), ['Dinner', 'Breakfast']);
    expect(repeatSuggestions(txns, now).map((t) => t.payee), ['Breakfast', 'Dinner']);
  });

  test('regular income is offered when it is about due, not right after it came in', () {
    List<Txn> due(List<int> daysAgo) => repeatSuggestions(
      [for (final d in daysAgo) tx('$d', 450000, d, category: 'salary', type: TxType.income)],
      now,
      type: TxType.income,
      dueOnly: true,
    );
    expect(due([29, 60]).single.id, '29');
    expect(due([1, 31]), isEmpty);
    expect(due([29]), isEmpty, reason: 'once is not regular');
    expect(due([40, 41]), isEmpty, reason: 'nor is twice in a row');
  });

  test('usual amounts are those typed in that category, most frequent first', () {
    final txns = [
      tx('a', 800, 1),
      tx('b', 1200, 2),
      tx('c', 1200, 9),
      tx('d', 700, 3, category: 'fuel'),
      tx('e', 333, 3, shared: 'bill'),
    ];
    expect(usualAmounts(txns, 'food', 'USD', now), [1200, 800]);
    expect(usualAmounts(txns, 'food', 'EUR', now), isEmpty);
  });

  group('repeat suggestions', () {
    test('offers what was bought at least twice, most frequent first', () {
      final found = repeatSuggestions([
        tx('c1', 450, 1, payee: 'Coffee'),
        tx('c2', 450, 3, payee: 'Coffee'),
        tx('c3', 450, 8, payee: 'coffee '),
        tx('b1', 250, 0, payee: 'Bus', category: 'transport'),
        tx('b2', 250, 2, payee: 'Bus', category: 'transport'),
        tx('once', 9900, 1, payee: 'Shoes'),
      ], now);

      expect(found.map((t) => t.id), ['c1', 'b1']);
    });

    test('ties go to the most recent, and the latest entry stands for its kind', () {
      final found = repeatSuggestions([
        tx('old1', 500, 20, payee: 'Lunch'),
        tx('old2', 500, 10, payee: 'Lunch'),
        tx('new1', 300, 6, payee: 'Snack'),
        tx('new2', 300, 2, payee: 'Snack'),
      ], now);

      expect(found.map((t) => t.id), ['new2', 'old2']);
    });

    test('a different amount or category is a different purchase', () {
      final found = repeatSuggestions([
        tx('a', 450, 1, payee: 'Coffee'),
        tx('b', 500, 2, payee: 'Coffee'),
        tx('d', 450, 4, payee: 'Coffee', category: 'treats'),
      ], now);

      expect(found, isEmpty);
    });

    test('the same purchase from two accounts is offered once, on the account used last', () {
      final found = repeatSuggestions([
        tx('cash', 450, 3, payee: 'Coffee'),
        tx('card', 450, 1, payee: 'Coffee', account: 'card'),
      ], now);

      expect(found.single.accountId, 'card');
    });

    test('leaves out income, shared bills, repeating bills, old and future entries', () {
      final found = repeatSuggestions([
        tx('i1', 100, 1, payee: 'Tip', type: TxType.income),
        tx('i2', 100, 2, payee: 'Tip', type: TxType.income),
        tx('s1', 200, 1, payee: 'Dinner', shared: 'bill'),
        tx('s2', 200, 2, payee: 'Dinner', shared: 'bill'),
        tx('r1', 300, 1, payee: 'Rent', recurring: 'rule'),
        tx('r2', 300, 31, payee: 'Rent', recurring: 'rule'),
        tx('x1', 400, 1, payee: 'Loan', excluded: true),
        tx('x2', 400, 2, payee: 'Loan', excluded: true),
        tx('o1', 500, 95, payee: 'Old'),
        tx('o2', 500, 100, payee: 'Old'),
        tx('f1', 600, -1, payee: 'Planned'),
        tx('f2', 600, -2, payee: 'Planned'),
        tx('n1', 700, 1, category: null),
        tx('n2', 700, 2, category: null),
      ], now);

      expect(found, isEmpty);
    });

    test('keeps to the limit', () {
      final txns = [
        for (var i = 0; i < 6; i++) ...[tx('a$i', 100 + i, 1, payee: 'P$i'), tx('b$i', 100 + i, 2, payee: 'P$i')],
      ];

      expect(repeatSuggestions(txns, now, limit: 3), hasLength(3));
    });
  });

  group('quick links', () {
    test('reads the links widgets and shortcuts use', () {
      QuickLink? parse(String uri) => QuickEntry.parse(Uri.parse(uri));

      expect(parse('expensetracker://add?type=expense')?.kind, QuickKind.expense);
      expect(parse('expensetracker://add')?.kind, QuickKind.expense);
      expect(parse('expensetracker://add?type=income&homeWidget')?.kind, QuickKind.income);
      expect(parse('expensetracker://add?type=transfer')?.kind, QuickKind.transfer);
      expect(parse('expensetracker://add?type=income&amount=12.5')?.amount, '12.5');
      expect(parse('expensetracker://scan?homeWidget')?.kind, QuickKind.scan);
      expect(parse('expensetracker://split')?.kind, QuickKind.split);
      expect(parse('expensetracker://repeat?id=abc')?.kind, QuickKind.repeat);
      expect(parse('expensetracker://repeat?id=abc')?.id, 'abc');
      expect(parse('expensetracker://repeat'), isNull);
      expect(parse('expensetracker://elsewhere'), isNull);
      expect(QuickEntry.parse(null), isNull);
    });

    test('reads the quick entry a web address asks for', () {
      QuickLink? parse(String uri) => QuickEntry.fromWebAddress(Uri.parse(uri));

      expect(parse('https://example.com/?quick=income')?.kind, QuickKind.income);
      expect(parse('https://example.com/?quick=repeat&id=t1')?.id, 't1');
      expect(parse('https://example.com/'), isNull);
      expect(parse('https://example.com/?quick=nonsense'), isNull);
    });
  });

  test('a widget link says which category was held and what was picked there', () {
    final link = QuickEntry.parse(
      Uri.parse('expensetracker://add?type=expense&amount=8&category=cat_groceries&item=Milk%20Powder&item=Eggs'),
    )!;
    expect((link.kind, link.amount, link.category), (QuickKind.expense, '8', 'cat_groceries'));
    expect(link.items, ['Milk Powder', 'Eggs']);
    expect(QuickEntry.parse(Uri.parse('expensetracker://edit?id=a1'))?.id, 'a1');
  });
}
