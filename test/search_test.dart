import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/logic/ledger.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const food = Category(id: 'food', name: 'Food & Drink', kind: CategoryKind.expense, icon: 'cafe', color: 0, order: 0);
  final day = DateTime(2026, 12, 20);
  Txn txn(String id, String payee, {String note = '', TxType type = TxType.expense}) => Txn(
    id: id,
    type: type,
    amount: 450,
    currency: 'USD',
    accountId: 'acc',
    accountAmount: 450,
    categoryId: 'food',
    payee: payee,
    note: note,
    date: day,
    createdAt: day,
  );
  final all = [txn('1', 'Corner Cafe'), txn('2', 'Bakery', note: 'with Maya'), txn('3', 'Cafe', type: TxType.income)];
  List<String> find(TxFilter filter) => [
    for (final t in filter.pick(all, {'food': food}, (t) => searchText(t, {'food': food}, {}))) t.id,
  ];

  test('a search finds every word, whatever the case and wherever it is', () {
    expect(find(const TxFilter(query: 'CAFE')), ['1', '3']);
    expect(find(const TxFilter(query: 'maya  drink')), ['2']);
    expect(find(const TxFilter(query: '4.5 corner')), ['1']);
    expect(find(const TxFilter(query: 'maya cafe')), isEmpty);
  });

  test('a search and a filter work together', () {
    expect(find(const TxFilter(query: 'cafe', types: {TxType.expense})), ['1']);
    expect(find(const TxFilter()), ['1', '2', '3']);
  });
}
