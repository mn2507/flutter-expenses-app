import 'package:expense_tracker/data/boot.dart';
import 'package:expense_tracker/data/db.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/logic/receipt_parser.dart';
import 'package:expense_tracker/state/providers.dart';
import 'package:expense_tracker/ui/app_keys.dart';
import 'package:expense_tracker/ui/scan/saved_scan.dart';
import 'package:expense_tracker/ui/scan/scan_receipt.dart';
import 'package:expense_tracker/ui/scan/viewfinder.dart';
import 'package:expense_tracker/ui/theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the scanner over [before].
Future<ProviderContainer> openScanner(WidgetTester tester, {List<Txn> before = const []}) async {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = (await tester.runAsync(() async {
    final db = await AppDb.memory();
    final container = ProviderContainer(
      overrides: [dbProvider.overrideWithValue(db), bootProvider.overrideWithValue(await loadBoot(db))],
    );
    await container
        .read(accountsProvider.notifier)
        .upsert(
          const Account(id: 'acc', name: 'Bank', type: AccountType.bank, currency: 'MYR', color: 0, icon: 'bank'),
        );
    await container.read(transactionsProvider.notifier).upsertAll(before);
    await container
        .read(settingsProvider.notifier)
        .change((s) => s.copyWith(haptics: false, baseCurrency: 'MYR', defaultAccountId: 'acc'));
    return container;
  }))!;
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: rootNavigatorKey,
        scaffoldMessengerKey: messengerKey,
        theme: buildTheme(const Color(0xFFFFC533), Brightness.light),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => Column(
              children: [
                TextButton(onPressed: () => startScanFlow(context, ref), child: const Text('Scan')),
                TextButton(
                  onPressed: () => showSavedScan(context, ref, ref.read(transactionsProvider).single, 'Added'),
                  child: const Text('Saved'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Scan'));
  await tester.pumpAndSettle();
  return container;
}

/// Pastes [text] into the scanner, which goes the same way as text read from a
/// picture.
Future<ProviderContainer> scan(WidgetTester tester, String text, {List<Txn> before = const []}) async {
  final container = await openScanner(tester, before: before);
  await tester.tap(find.text('Paste text'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField), text);
  await tester.tap(find.text('Read it'));
  await tester.pumpAndSettle();
  return container;
}

Future<void> press(WidgetTester tester, String label) async {
  await tester.runAsync(() async {
    await tester.tap(find.text(label));
    await tester.pump();
    await Future<void>.delayed(const Duration(milliseconds: 100));
  });
  await tester.pumpAndSettle();
}

Txn earlier(String payee, String category, {int amount = 500, DateTime? date}) => Txn(
  id: '$payee$amount${date?.day}',
  type: TxType.expense,
  amount: amount,
  currency: 'MYR',
  accountId: 'acc',
  accountAmount: amount,
  categoryId: category,
  date: date ?? DateTime(2026, 1, 5),
  payee: payee,
  createdAt: DateTime(2026, 1, 5),
);

void main() {
  testWidgets('one tap saves a payment, under the name and category used before', (tester) async {
    final container = await scan(
      tester,
      'Payment successful\n-RM12.50\nMerchant: WARUNG PAK ALI SDN BHD\n5 Mar 2026, 1:05 PM',
      before: [earlier('Pak Ali', 'cat_other'), earlier('Warung Pak Ali', 'cat_food_restaurants')],
    );
    expect(find.text('Warung Pak Ali'), findsOneWidget);
    expect(find.text('Restaurants'), findsOneWidget);
    await press(tester, 'Save');
    final t = container.read(sortedTxnsProvider).first;
    expect((t.payee, t.categoryId, t.amount, t.type), ('Warung Pak Ali', 'cat_food_restaurants', 1250, TxType.expense));
    expect(t.date, DateTime(2026, 3, 5, 13, 5));
    // The message goes away by itself, or it would cover the buttons below.
    expect(find.text('Edit'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsNothing);
  });

  testWidgets('a history is ticked and saved together, without repeats and top-ups', (tester) async {
    final container = await scan(
      tester,
      '5 Mar 2026\nStarbucks   -RM18.90\nShell   -RM60.00\nReload eWallet   +RM100.00\n1 Mar 2026\nSalary ACME   +RM5,000.00',
      before: [earlier('Shell', 'cat_transport_fuel', amount: 6000, date: DateTime(2026, 3, 5, 9))],
    );
    expect(find.text('Add 2'), findsOneWidget);
    expect(find.textContaining('Already added'), findsOneWidget);
    expect(find.textContaining('Top-up, not income'), findsOneWidget);
    await press(tester, 'Add 2');
    final added = container.read(transactionsProvider).where((t) => t.payee != 'Shell');
    expect(
      {for (final t in added) (t.payee, t.type, t.categoryId)},
      {('Starbucks', TxType.expense, 'cat_food_coffee'), ('Salary ACME', TxType.income, 'cat_salary')},
    );
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    expect(container.read(transactionsProvider).length, 1);
  });

  testWidgets('Edit opens the add screen with everything filled in', (tester) async {
    await scan(tester, "You've received\nRM 80.00\nFrom: Ahmad\n5 Mar 2026");
    await press(tester, 'Edit');
    expect(find.text('Save changes'), findsNothing);
    expect(find.text('Save'), findsOneWidget);
    expect(find.text('Income'), findsOneWidget);
    expect(find.byIcon(Icons.document_scanner_rounded), findsOneWidget);
  });

  testWidgets('another total can be picked when it is not clear', (tester) async {
    final container = await scan(tester, 'KEDAI KITA\nTotal   18.00\nTotal   16.20\n');
    final chip = find.descendant(of: find.byType(ActionChip), matching: find.byType(Text));
    final other = tester.widget<Text>(chip.first).data!;
    await tester.tap(chip.first);
    await tester.pumpAndSettle();
    await press(tester, 'Save');
    final saved = container.read(sortedTxnsProvider).first.amount;
    expect(other, contains((saved / 100).toStringAsFixed(2)));
  });

  testWidgets('the scanner is one screen, and Back leaves it', (tester) async {
    await openScanner(tester);
    expect(find.byType(Viewfinder), findsOneWidget);
    expect(find.text('Pictures'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(Viewfinder), findsNothing);
    expect(find.text('Scan'), findsOneWidget);
  });

  testWidgets('petrol lands under Fuel, with the note typed beside it', (tester) async {
    final container = await scan(tester, 'PETRONAS\nKEDAI MESRA\nPUMP 4\nPRIMAX 95\n29.27 LITRE\nTotal RM 60.00');
    await tester.enterText(find.byType(TextField), 'Trip to Ipoh');
    await press(tester, 'Save');
    final t = container.read(transactionsProvider).single;
    expect((t.categoryId, t.amount, t.note), ('cat_transport_fuel', 6000, 'Trip to Ipoh'));
  });

  testWidgets('a clear receipt corrects a category used once, not a habit', (tester) async {
    const text = 'PETRONAS\nPUMP 4\nPRIMAX 95\n29.27 LITRE\nTotal RM 60.00';
    Txn visit(int day) => earlier('Petronas', 'cat_groceries', date: DateTime.now().subtract(Duration(days: day)));
    await scan(tester, text, before: [visit(3)]);
    expect(find.text('Fuel'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await scan(tester, text, before: [visit(3), visit(6), visit(9)]);
    expect(find.text('Groceries'), findsOneWidget);
  });

  test('only what is beyond doubt is saved without asking', () {
    Scanned read(String text) {
      final r = parseReceipt(text, defaultCurrency: 'MYR');
      final category = r.categoryHint == null
          ? null
          : Category(id: r.categoryHint!, name: '', kind: CategoryKind.expense, color: 0, icon: '');
      return Scanned(r, category: category);
    }

    final now = DateTime.now();
    final today = '${now.year}-${'${now.month}'.padLeft(2, '0')}-${'${now.day}'.padLeft(2, '0')}';
    const petrol = 'PETRONAS\nPUMP 4\nPRIMAX 95\n29.27 LITRE\n';
    expect(read('$petrol$today\nTotal RM 60.00').isSure, isTrue);
    expect((read('$petrol$today\nTotal RM 60.00')..added = true).isSure, isFalse);
    expect(read('${petrol}Total RM 60.00').isSure, isFalse, reason: 'no date');
    expect(read('${petrol}2020-01-05\nTotal RM 60.00').isSure, isFalse, reason: 'an old receipt or a misread date');
    expect(read('$petrol$today').isSure, isFalse, reason: 'no total');
    expect(read('ALPHA\n$today\nThing 5.00\nTotal 5.00').isSure, isFalse, reason: 'no category');
  });

  group('after a scan was saved by itself', () {
    Future<ProviderContainer> saved(WidgetTester tester) async {
      final container = await openScanner(tester, before: [earlier('Petronas', 'cat_transport_fuel')]);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Saved'));
      await tester.pumpAndSettle();
      return container;
    }

    Future<void> settle(WidgetTester tester) async {
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
    }

    testWidgets('a note is kept, also when the sheet is swiped away', (tester) async {
      final container = await saved(tester);
      await tester.enterText(find.byType(TextField), 'Trip to Ipoh');
      await tester.tapAt(const Offset(200, 20));
      await settle(tester);
      expect(find.text('Done'), findsNothing);
      expect(container.read(transactionsProvider).single.note, 'Trip to Ipoh');
    });

    testWidgets('Undo removes it, whatever was typed', (tester) async {
      final container = await saved(tester);
      await tester.enterText(find.byType(TextField), 'Trip to Ipoh');
      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(container.read(transactionsProvider), isEmpty);
    });
  });
}
