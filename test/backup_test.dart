import 'dart:convert';
import 'dart:typed_data';

import 'package:expense_tracker/data/boot.dart';
import 'package:expense_tracker/data/db.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/services/backup.dart';
import 'package:expense_tracker/services/demo_data.dart';
import 'package:expense_tracker/state/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// The app's state on top of an empty in-memory database, as on first launch.
Future<ProviderContainer> freshApp() async {
  final db = await AppDb.memory();
  final container = ProviderContainer(
    overrides: [dbProvider.overrideWithValue(db), bootProvider.overrideWithValue(await loadBoot(db))],
  );
  addTearDown(container.dispose);
  return container;
}

Future<Account> addAccount(ProviderContainer app, {String currency = 'USD'}) async {
  final account = Account(
    id: 'acc',
    name: 'Bank',
    type: AccountType.bank,
    currency: currency,
    openingBalance: 0,
    color: 0xFF000000,
    icon: 'bank',
  );
  await app.read(accountsProvider.notifier).upsert(account);
  return account;
}

void main() {
  group('backup', () {
    test('a backup restores everything on a fresh install', () async {
      final source = await freshApp();
      await source.read(demoDataProvider).load();
      final photo = Uint8List.fromList([1, 2, 3, 4]);
      await source.read(dbProvider).writeFile('photo-1', photo);
      final first = source.read(transactionsProvider).first;
      await source.read(transactionsProvider.notifier).upsert(first.copyWith(attachmentIds: ['photo-1']));

      final bytes = await source.read(backupProvider).exportJson();

      final target = await freshApp();
      await target.read(backupProvider).restoreJson(bytes);

      for (final provider in [
        accountsProvider,
        categoriesProvider,
        transactionsProvider,
        budgetsProvider,
        recurringProvider,
        goalsProvider,
        peopleProvider,
        groupsProvider,
        sharedExpensesProvider,
      ]) {
        expect(target.read(provider).length, source.read(provider).length, reason: '$provider');
      }
      expect(target.read(netWorthProvider), source.read(netWorthProvider));
      expect(target.read(balancesProvider), source.read(balancesProvider));
      expect(target.read(settingsProvider).onboarded, isTrue);
      expect(await target.read(dbProvider).readFile('photo-1'), photo);
    });

    test('a file that is not a backup is refused and nothing changes', () async {
      final app = await freshApp();
      await addAccount(app);
      final backup = app.read(backupProvider);

      await expectLater(backup.restoreJson(utf8.encode('not json')), throwsFormatException);
      await expectLater(backup.restoreJson(utf8.encode('{"app":"something else"}')), throwsFormatException);
      expect(app.read(accountsProvider), hasLength(1));
    });

    test('erasing leaves the default categories and the owner profile', () async {
      final app = await freshApp();
      await app.read(demoDataProvider).load();

      await app.read(backupProvider).eraseAll();

      expect(app.read(transactionsProvider), isEmpty);
      expect(app.read(accountsProvider), isEmpty);
      expect(app.read(sharedExpensesProvider), isEmpty);
      expect(app.read(categoriesProvider).length, defaultCategories().length);
      expect(app.read(peopleProvider).single.isMe, isTrue);
    });
  });

  group('CSV import', () {
    test('unsigned amounts are expenses and unknown categories are created', () async {
      final app = await freshApp();
      final account = await addAccount(app);
      const file =
          'Date,Amount,Category,Description,Tags\n'
          '2026-03-01,12.50,Groceries,Fresh Market,#food weekly\n'
          '03/02/2026,"1,200.00",Rocket fuel,Launch pad,\n'
          'not a date,5,Groceries,Skipped,\n';

      final result = await app.read(backupProvider).importTransactionsCsv(file, accountId: account.id);

      expect(result.imported, 2);
      expect(result.skipped, 1);
      expect(result.createdCategories, 1);
      final txns = app.read(transactionsProvider);
      expect(txns.map((t) => t.type).toSet(), {TxType.expense});
      expect(txns.map((t) => t.amount), containsAll([1250, 120000]));
      final groceries = txns.firstWhere((t) => t.payee == 'Fresh Market');
      expect(app.read(categoryMapProvider)[groceries.categoryId]?.name, 'Groceries');
      expect(groceries.tags, ['food', 'weekly']);
      expect(groceries.date, DateTime(2026, 3, 1, 12));
      expect(app.read(categoriesProvider).any((c) => c.name == 'Rocket fuel'), isTrue);
    });

    test('signed amounts split into income and expenses, and transfers are skipped', () async {
      final app = await freshApp();
      final account = await addAccount(app);
      const file =
          'Date,Type,Amount,Payee\n'
          '2026-03-01,,-40.00,Shoes\n'
          '2026-03-02,,2500,Employer\n'
          '2026-03-03,Transfer,100,Savings\n'
          '2026-03-04,Expense,15,Cafe\n';

      final result = await app.read(backupProvider).importTransactionsCsv(file, accountId: account.id);

      expect(result.imported, 3);
      expect(result.skipped, 1);
      final byPayee = {for (final t in app.read(transactionsProvider)) t.payee: t};
      expect(byPayee['Shoes']!.type, TxType.expense);
      expect(byPayee['Shoes']!.amount, 4000);
      expect(byPayee['Employer']!.type, TxType.income);
      expect(byPayee['Cafe']!.type, TxType.expense);
      expect(app.read(balancesProvider)[account.id], -4000 + 250000 - 1500);
    });

    test('a file without date and amount columns is refused', () async {
      final app = await freshApp();
      final account = await addAccount(app);

      await expectLater(
        app.read(backupProvider).importTransactionsCsv('Name,Price\nShoes,40\n', accountId: account.id),
        throwsFormatException,
      );
    });

    test('an export can be imported again', () async {
      final source = await freshApp();
      await source.read(demoDataProvider).load();
      final ledger = source
          .read(transactionsProvider)
          .where((t) => t.type != TxType.transfer && !t.excludeFromReports)
          .toList();
      final file = utf8.decode(source.read(backupProvider).transactionsCsv(ledger));

      final target = await freshApp();
      final account = await addAccount(target);
      final result = await target.read(backupProvider).importTransactionsCsv(file, accountId: account.id);

      expect(result.imported, ledger.length);
      expect(result.skipped, 0);
      int total(Iterable<Txn> txns, TxType type) =>
          txns.where((t) => t.type == type).fold<int>(0, (sum, t) => sum + t.amount);
      final imported = target.read(transactionsProvider);
      expect(total(imported, TxType.expense), total(ledger, TxType.expense));
      expect(total(imported, TxType.income), total(ledger, TxType.income));
    });
  });
}
