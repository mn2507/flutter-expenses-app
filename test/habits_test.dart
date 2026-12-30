import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/logic/habits.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 30, 12);
  var id = 0;
  Txn txn(
    String payee, {
    String? category = 'food',
    int daysAgo = 1,
    int amount = 1000,
    TxType type = TxType.expense,
    List<String> items = const [],
    int price = 0,
  }) => Txn(
    id: '${id++}',
    type: type,
    amount: amount,
    currency: 'MYR',
    accountId: 'a',
    accountAmount: amount,
    categoryId: category,
    date: now.subtract(Duration(days: daysAgo)),
    payee: payee,
    items: [for (final i in items) LineItem(name: i, amount: price)],
    createdAt: now,
  );

  test('shops used at least twice are offered in their category, most used first', () {
    final txns = [
      txn('Shop B', daysAgo: 1),
      txn('Shop B', daysAgo: 2),
      txn('Shop A', daysAgo: 3, amount: 700),
      txn('SHOP A SDN BHD', daysAgo: 4),
      txn('shop a', daysAgo: 5),
      txn('Once'),
      txn('Pump', category: 'fuel'),
      txn('Pump', category: 'fuel'),
      txn('Long ago', daysAgo: 200),
      txn('Long ago', daysAgo: 201),
    ];
    final shops = usualShops(txns, {'food'}, now);
    expect(shops.map((s) => s.payee), ['Shop A', 'Shop B']);
    expect(shops.first.last.amount, 700);
  });

  test('items picked by hand are offered at once, those on receipts when they come up again', () {
    final txns = [
      txn('', items: ['Durian']),
      txn('', items: ['EGGS A', 'MLK 1L'], price: 500),
      txn('', items: ['Eggs a', 'Eggs a'], price: 500, daysAgo: 3),
      txn('', items: ['Bread', 'Bread'], price: 500, daysAgo: 3),
      txn('', items: ['Petrol'], category: 'fuel'),
    ];
    expect(usualItems(txns, {'food'}), ['EGGS A', 'Durian']);
  });

  test('a shop is recognised in other spellings, with its usual category', () {
    final txns = [
      txn('Jaya Grocer', category: 'groceries', daysAgo: 5),
      txn('Jaya Grocer', category: 'groceries', daysAgo: 4),
      txn('Jaya Grocer', category: 'other', daysAgo: 1),
      txn('Grab', category: 'transport'),
    ];
    for (final name in ['JAYA GROCER SDN BHD (KLCC)', 'Jaya Grocer The Gardens', 'Jaya Qrocer', 'jaya grocer 012']) {
      final shop = knownShop(txns, name, TxType.expense);
      expect(shop?.payee, 'Jaya Grocer', reason: name);
      expect(shop?.categoryId, 'groceries', reason: name);
    }
    // Rides and food from one company are two different things.
    expect(knownShop(txns, 'Grab Food', TxType.expense), isNull);
    expect(knownShop(txns, 'Jaya Grocer', TxType.income), isNull);
    expect(knownShop(txns, null, TxType.expense), isNull);
  });

  test('the same payment in a second screenshot is noticed', () {
    final txns = [txn('Shop A', amount: 1250)];
    expect(alreadyAdded(txns, txn('SHOP A', amount: 1250)), isTrue);
    expect(alreadyAdded(txns, txn('Shop B', amount: 1250)), isFalse);
    expect(alreadyAdded(txns, txn('Shop A', amount: 1250, daysAgo: 2)), isFalse);
  });
}
