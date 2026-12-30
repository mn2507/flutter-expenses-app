import 'package:expense_tracker/data/boot.dart';
import 'package:expense_tracker/data/db.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/services/quick_entry.dart';
import 'package:expense_tracker/state/actions.dart';
import 'package:expense_tracker/state/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Account account(String id, String currency) => Account(
  id: id,
  name: id,
  type: AccountType.bank,
  currency: currency,
  openingBalance: 0,
  color: 0xFF000000,
  icon: 'bank',
);

final time = DateTime(2026, 6, 30, 18, 5);

/// An entry as QuickPad.kt writes it.
Json added(String id, {String account = 'cash', String? category = 'food', int amount = 1250}) => {
  'op': 'add',
  'id': id,
  'type': 'expense',
  'amount': amount,
  'currency': 'USD',
  'accountId': account,
  'categoryId': category,
  'base': amount,
  'time': time.millisecondsSinceEpoch,
};

void main() {
  late AppDb db;
  late ProviderContainer app;
  List<Txn> txns() => app.read(transactionsProvider);
  Future<void> bringIn(List<Json> entries) => app.read(actionsProvider).importWidgetEntries(entries);

  setUp(() async {
    db = await AppDb.memory();
    app = ProviderContainer(
      overrides: [dbProvider.overrideWithValue(db), bootProvider.overrideWithValue(await loadBoot(db))],
    );
    await app.read(accountsProvider.notifier).upsertAll([account('cash', 'USD'), account('card', 'USD')]);
    await app.read(settingsProvider.notifier).change((s) => s.copyWith(defaultAccountId: 'card', baseCurrency: 'USD'));
    await app
        .read(categoriesProvider.notifier)
        .upsert(
          const Category(
            id: 'food',
            name: 'Food & drink',
            kind: CategoryKind.expense,
            icon: 'food',
            color: 1,
            order: 0,
          ),
        );
  });
  tearDown(() => app.dispose());

  test('an entry made on a widget is recorded as of when it was made, and is still there after a restart', () async {
    await bringIn([added('a')]);

    final t = txns().single;
    expect((t.id, t.amount, t.accountAmount, t.accountId, t.categoryId), ('a', 1250, 1250, 'cash', 'food'));
    expect(t.date, time);
    expect((await loadBoot(db)).records[Stores.transactions], hasLength(1));
  });

  test('bringing in the same entry twice keeps one, with the changes made to it since', () async {
    await bringIn([added('a')]);
    await app.read(actionsProvider).saveTxn(txns().single.copyWith(note: 'with Maya'));
    await bringIn([added('a'), added('b')]);

    expect(txns().map((t) => (t.id, t.note)), [('a', 'with Maya'), ('b', '')]);
  });

  test('undo works both before and after the app has taken the entry', () async {
    await bringIn([
      added('a'),
      added('b'),
      {'op': 'undo', 'id': 'a'},
    ]);
    expect(txns().map((t) => t.id), ['b']);

    await bringIn([
      {'op': 'undo', 'id': 'b'},
    ]);
    expect(txns(), isEmpty);
  });

  test('an entry whose account and category were deleted meanwhile is kept', () async {
    await bringIn([added('a', account: 'gone', category: 'gone')]);

    expect((txns().single.accountId, txns().single.categoryId), ('card', null));
  });

  test('a usual purchase in another currency keeps what the account was charged', () async {
    await bringIn([
      {
        ...added('a'),
        'currency': 'EUR',
        'accountAmount': 1390,
        'payee': 'Cafe',
        'tags': ['trip'],
      },
    ]);

    final t = txns().single;
    expect((t.currency, t.amount, t.accountAmount, t.payee), ('EUR', 1250, 1390, 'Cafe'));
    expect(t.tags, ['trip']);
  });

  test('the pad gets the default account, short category names and usual purchases', () async {
    final now = DateTime.now();
    for (final id in ['a', 'b']) {
      await bringIn([
        {...added(id), 'time': now.millisecondsSinceEpoch - 1000, 'payee': 'Coffee'},
      ]);
    }
    Json pad() => app.read(actionsProvider).quickPad(now: now, today: 100, month: 200, monthEnd: DateTime(2027, 1, 5));

    expect(pad()['accountId'], 'card');
    expect(pad()['money'], {'decimals': 2, 'prefix': r'$', 'suffix': ''});
    expect(((pad()['expense'] as List).first as Json)['name'], 'Food');
    expect(pad()['monthEnd'], '2027-01-05');
    final salary = (pad()['income'] as List).cast<Json>().firstWhere((c) => c['id'] == 'cat_salary');
    expect((salary['subs'] as List).map((c) => (c as Json)['name']), [
      'Salary',
      'Monthly Pay',
      'Bonus',
      'Overtime',
      'Allowance',
    ]);
    final repeat = (pad()['repeats'] as List).single as Json;
    expect((repeat['name'], repeat['show'], repeat['amount']), ('Coffee', r'$12.50', 1250));

    await app.read(settingsProvider.notifier).change((s) => s.copyWith(hideAmounts: true));
    expect(((pad()['repeats'] as List).single as Json)['show'], '');
  });

  test('a payment added from a notification gets the usual category of its shop, or the likely one', () async {
    await bringIn([
      {...added('1', category: 'cat_food_coffee'), 'payee': 'Corner Cafe'},
    ]);
    Json payment(String id, String payee) => {...added(id, category: null)..remove('accountId'), 'payee': payee};
    await bringIn([payment('2', 'CORNER CAFE SDN BHD'), payment('3', 'Shell Station'), payment('4', 'Xyzzy')]);

    final byId = {for (final t in txns()) t.id: t};
    expect((byId['2']!.categoryId, byId['2']!.payee), ('cat_food_coffee', 'Corner Cafe'));
    expect(app.read(categoryMapProvider)[byId['3']!.categoryId]?.name, 'Transport');
    expect((byId['4']!.categoryId, byId['4']!.accountId), (null, 'card'));
  });

  test('a tapped payment opens filled in, and a broken link is ignored', () {
    final found = QuickEntry.parse(
      Uri.parse('expensetracker://add?type=income&minor=20000&currency=MYR&payee=Ali%20%26%20Co'),
    )!.found!;
    expect((found.type, found.amount, found.currency, found.payee), (TxType.income, 20000, 'MYR', 'Ali & Co'));
    expect(QuickEntry.parse(Uri.parse('expensetracker://add?minor=-5&currency=MYR'))!.found, isNull);
    expect(QuickEntry.parse(Uri.parse('expensetracker://add?minor=5&currency=NOPE'))!.found, isNull);
  });
}
