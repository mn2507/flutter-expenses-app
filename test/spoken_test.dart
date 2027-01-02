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

Txn lunch(int amount, [String category = 'cat_food']) => visit('', category).copyWith(amount: amount);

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
    expect(say('got 50 ringgit from Ali').type, TxType.income);
    expect(say('got lunch from KFC 12').type, TxType.expense);
    expect(say('got 2 burgers from KFC 12 ringgit').type, TxType.expense);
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

  test('the ways numbers are said and written down', () {
    for (final (text, amount) in const [
      ('12:50 lunch', 1250),
      ('RM 12 50 lunch', 1250),
      ('twelve oh five lunch', 1205),
      ('twelve and a half ringgit lunch', 1250),
      ('12 point 50 lunch', 1250),
      ('80 sen parking', 80),
      ('fifty cents parking', 50),
      ('hundred twenty ringgit groceries', 12000),
      ('1.5k rent', 150000),
      ('two thousand rent', 200000),
      ('12 ring it lunch', 1200),
      ('r m 12 lunch', 1200),
      ('2 coffees 9.50', 950),
      ('two coffees nine fifty', 950),
      ('bought 3 shirts for 90', 9000),
      ('lunch at 1 pm 12.50', 1250),
      ('lunch at 1:30 pm 12', 1200),
      ('big mac lunch 12', 1200),
      ('lunch for 2 people 45', 4500),
      ('ron 95 petrol 50 ringgit', 5000),
      ('60 ron 95', 6000),
      ('12 cup noodles lunch', 1200),
      ('dua belas ringgit makan', 1200),
      ('lima puluh ringgit minyak', 5000),
      ('seratus dua puluh ringgit groceries', 12000),
      ('10 groceries', 1000),
    ]) {
      final found = say(text);
      expect((text, found.amount, found.sure, found.currency), (text, amount, true, null));
    }
  });

  test('a number that may not be the price is not saved by itself', () {
    for (final text in ['lunch for two 45', '3 shirts', '2 burgers', '2 kg rice', '12 no 15 lunch', '1250 lunch']) {
      expect((text, say(text).sure), (text, false));
    }
    expect(say('1,250 rent').amount, 125000);
    final lunches = [
      for (final a in [900, 1200, 1400]) lunch(a),
    ];
    final written = say('1250 lunch', txns: lunches);
    expect((written.amount, written.sure), (1250, false));
    expect(say('1250 rent', txns: [lunch(180000, 'cat_home_rent')]).amount, 125000);
    expect(say('1250 rent', txns: [lunch(180000, 'cat_home_rent')]).sure, isTrue);
  });

  test('everyday words, one or several, and words heard wrong', () {
    for (final (text, category) in const [
      ('50 grocery', 'cat_groceries'),
      ('4 toll', 'cat_transport_parking'),
      ('20 movie', 'cat_entertainment_movies'),
      ('60 petrol', 'cat_transport_fuel'),
      ('60 patrol', 'cat_transport_fuel'),
      ('12 launch', 'cat_food'),
      ('8 nasi lemak', 'cat_food_restaurants'),
      ('15 grab', 'cat_transport_taxi'),
      ('25 grab food', 'cat_food_delivery'),
      ('120 electric bill', 'cat_home_utilities'),
      ('30 haircut', 'cat_personal_hair'),
      ('40 cat food', 'cat_pets_food'),
      ("18 at McDonald's", 'cat_food_restaurants'),
      ('9 starbucks', 'cat_food_coffee'),
      ('50 at shell', 'cat_transport_fuel'),
      ('35 at watsons', 'cat_health_pharmacy'),
    ]) {
      final found = say(text);
      expect((text, found.categoryId, found.sure), (text, category, true));
    }
  });

  test('shops with numbers in their names, and names heard a little differently', () {
    for (final text in ['12 at 7-Eleven', '12 at seven eleven', 'twelve 7-11', '12 ringgit 7 eleven']) {
      final found = say(text);
      expect((text, found.amount, found.payee, found.categoryId), (text, 1200, '7-Eleven', 'cat_groceries'));
    }
    expect(say('711 rent').amount, 71100);
    expect(say('ninety nine speed mart 30').payee, '99 Speedmart');
    final mine = [visit('FamilyMart', 'cat_food_coffee'), visit("Ah Seng's Kopitiam", 'cat_food')];
    expect(say('9 at family mart', txns: mine).payee, 'FamilyMart');
    final near = say('9 at ah sang kopitiam', txns: mine);
    expect((near.payee, near.categoryId, near.sure), ("Ah Seng's Kopitiam", 'cat_food', true));
    expect(say('9 coffee at Blue Door with cash').payee, 'Blue Door');
    expect(say('12', txns: mine).sure, isFalse);
    expect(say('big mac 12').date, isNull);
  });

  test('the day it was', () {
    // Today is a Wednesday.
    for (final (text, day) in [
      ('9 coffee last night', DateTime(2026, 12, 29, 13)),
      ('9 coffee two days ago', DateTime(2026, 12, 28, 13)),
      ('9 coffee day before yesterday', DateTime(2026, 12, 28, 13)),
      ('9 coffee on Monday', DateTime(2026, 12, 28, 13)),
      ('9 coffee last Wednesday', DateTime(2026, 12, 23, 13)),
      ('9 coffee on 5 December', DateTime(2026, 12, 5, 13)),
      ('9 coffee december 31st', DateTime(2025, 12, 31, 13)),
      ('9 coffee on the 20th', DateTime(2026, 12, 20, 13)),
      ('9 kopi semalam', DateTime(2026, 12, 29, 13)),
      ('9 coffee this morning', null),
    ]) {
      final found = say(text);
      expect((text, found.date, found.amount, found.sure), (text, day, 900, true));
    }
  });

  test('another way of hearing it fills in what the first leaves open', () {
    Found hear(List<String> heard) =>
        parseHeard(heard, currency: 'MYR', categories: categories, txns: const [], now: now);
    expect(hear(['15 lunch', '50 lunch']).amount, 1500);
    final word = hear(['12 lynch', '12 lunch']);
    expect((word.amount, word.categoryId, word.sure), (1200, 'cat_food', true));
    expect(hear(['12 lynch', '20 lunch']).sure, isFalse);
    final cents = hear(['1250 lunch', '12.50 lunch']);
    expect((cents.amount, cents.sure), (1250, true));
    final number = hear(['to lunch', '2 lunch']);
    expect((number.amount, number.sure), (200, false));
    expect(hear([]).sure, isFalse);
  });

  test('an answer completes what was said first', () {
    final found = withAnswer(say('12.50'), say('lunch yesterday'), categories);
    expect((found.amount, found.categoryId, found.sure), (1250, 'cat_food', true));
    expect(found.date, DateTime(2026, 12, 29, 13));
    expect(withAnswer(say('salary'), say('4500'), categories).type, TxType.income);
    expect(withAnswer(say('lunch'), say('20 dollars'), categories).sure, isFalse);
  });

  test('the recognizer is told the shops and words to expect', () {
    final words = expectedWords(
      currency: 'MYR',
      categories: categories,
      txns: [visit('Zus Coffee', 'cat_food_coffee')],
    );
    expect(words, containsAll(['ringgit', 'sen', 'Zus Coffee', 'Lunch', 'Groceries']));
    expect(words.length, lessThanOrEqualTo(200));
  });
}
