import 'package:expense_tracker/data/boot.dart';
import 'package:expense_tracker/data/db.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/state/providers.dart';
import 'package:expense_tracker/ui/app_keys.dart';
import 'package:expense_tracker/ui/scan/scan_receipt.dart';
import 'package:expense_tracker/ui/theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the scan screen over [before] and pastes [text] into it, which goes
/// the same way as text read from a picture.
Future<ProviderContainer> scan(WidgetTester tester, String text, {List<Txn> before = const []}) async {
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
            builder: (context, ref, _) =>
                TextButton(onPressed: () => startScanFlow(context, ref), child: const Text('Scan')),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Scan'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Paste receipt text'));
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
      {('Starbucks', TxType.expense, 'cat_food'), ('Salary ACME', TxType.income, 'cat_salary')},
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
}
