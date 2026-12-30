import 'package:expense_tracker/data/boot.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/logic/quick.dart';
import 'package:expense_tracker/logic/spoken.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime(2026, 12, 30, 13);
final categories = defaultCategories();

Txn visit(String payee, String category, {TxType type = TxType.expense}) => Txn(
  id: payee,
  type: type,
  amount: 100,
  currency: 'MYR',
  accountId: 'a',
  accountAmount: 100,
  categoryId: category,
  payee: payee,
  date: now.subtract(const Duration(days: 1)),
  createdAt: now,
);

Found say(String text, {List<Txn> txns = const [], String currency = 'MYR'}) =>
    parseSpoken(text, currency: currency, categories: categories, txns: txns, now: now);

void main() {
  test('amounts, in digits and in words', () {
    for (final (text, amount) in const [
      ('12 lunch', 1200),
      ('12.50 lunch', 1250),
      ('twelve fifty lunch', 1250),
      ('12 50 lunch', 1250),
      ('RM12.50 for lunch', 1250),
      ('RM 1,234.50 lunch', 123450),
      ('12 ringgit 50 sen lunch', 1250),
      ('twelve ringgit and fifty sen for lunch', 1250),
      ('twenty-five ringgit lunch', 2500),
      ('one hundred and five lunch', 10500),
      ('four thousand five hundred lunch', 450000),
      ('a hundred lunch', 10000),
      ('twelve point five lunch', 1250),
      ('lunch 8 ringgit', 800),
      ('2 coffees 9 ringgit', 900),
    ]) {
      final found = say(text);
      expect((text, found.amount, found.sure), (text, amount, true));
      expect(found.type, TxType.expense);
    }
  });

  test('what it was for, by category, item or usual shop', () {
    expect(say('15 lunch').categoryId, 'cat_food');
    expect(say('15 lunch').items.single.name, 'Lunch');
    expect(say('40 groceries').categoryId, 'cat_groceries');
    expect(say('9 coffee').categoryId, 'cat_food_coffee');
    final found = say('9 at corner cafe', txns: [visit('Corner Cafe', 'cat_food_coffee')]);
    expect((found.categoryId, found.payee, found.sure), ('cat_food_coffee', 'Corner Cafe', true));
    expect(say('9 coffee at Blue Door').payee, 'Blue Door');
    expect(say('9 coffee yesterday').date, DateTime(2026, 12, 29, 13));
  });

  test('income', () {
    final salary = say('salary 4500');
    expect((salary.type, salary.categoryId, salary.amount, salary.sure), (TxType.income, 'cat_salary', 450000, true));
    final gift = say('received 200 from Ali');
    expect((gift.type, gift.amount, gift.payee, gift.sure), (TxType.income, 20000, 'Ali', false));
  });

  test('what is unclear is left for the add screen, never guessed', () {
    expect(say('lunch').sure, isFalse);
    expect(say('12').sure, isFalse);
    expect(say('12 or 15 lunch').amount, isNull);
    expect(say('12 something odd').sure, isFalse);
    expect(say('').sure, isFalse);
    final foreign = say('20 dollars lunch');
    expect((foreign.currency, foreign.amount, foreign.sure), ('USD', 2000, false));
    expect(say('20 dollars lunch', currency: 'SGD').currency, isNull);
    expect(say('99999999999 lunch').amount, isNull);
  });
}
