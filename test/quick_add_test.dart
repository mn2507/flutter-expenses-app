import 'package:expense_tracker/data/boot.dart';
import 'package:expense_tracker/data/db.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/state/providers.dart';
import 'package:expense_tracker/ui/app_keys.dart';
import 'package:expense_tracker/ui/theme.dart';
import 'package:expense_tracker/ui/transactions/txn_form.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The add screen on a phone, over an empty in-memory database with one account.
Future<ProviderContainer> openAddScreen(WidgetTester tester, {bool quickSave = true}) async {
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
          const Account(
            id: 'acc',
            name: 'Bank',
            type: AccountType.bank,
            currency: 'USD',
            openingBalance: 0,
            color: 0xFF000000,
            icon: 'bank',
          ),
        );
    await container.read(settingsProvider.notifier).change((s) => s.copyWith(quickSave: quickSave, haptics: false));
    return container;
  }))!;
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: rootNavigatorKey,
        scaffoldMessengerKey: messengerKey,
        theme: buildTheme(buildScheme(const Color(0xFF5B5BD6), Brightness.light)),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(onPressed: () => openTxnForm(context), child: const Text('Add')),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Add'));
  await tester.pumpAndSettle();
  return container;
}

/// Lets the database write finish, then the screen catch up.
Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a new expense is saved by typing the amount and tapping a category', (tester) async {
    final app = await openAddScreen(tester);

    await tester.tap(find.text('1'));
    await tester.tap(find.text('2'));
    await tester.pump();
    expect(find.text('Now tap a category to save'), findsOneWidget);

    await tester.tap(find.text('Groceries'));
    await settle(tester);

    final saved = app.read(transactionsProvider).single;
    expect(saved.amount, 1200);
    expect(saved.type, TxType.expense);
    expect(app.read(categoryMapProvider)[saved.categoryId]?.name, 'Groceries');
    expect(find.byType(TxnForm), findsNothing, reason: 'the add screen closes itself');
    expect(find.text('\$12.00 added to Groceries'), findsOneWidget);
  });

  testWidgets('picking the category before the amount saves nothing yet', (tester) async {
    final app = await openAddScreen(tester);

    await tester.tap(find.text('Groceries'));
    await settle(tester);

    expect(app.read(transactionsProvider), isEmpty);
    expect(find.byType(TxnForm), findsOneWidget);
  });

  testWidgets('the number pad is plain until calculator keys are asked for', (tester) async {
    final app = await openAddScreen(tester);
    expect(find.text('÷'), findsNothing);

    await tester.tap(find.byTooltip('Show calculator keys'));
    await settle(tester);

    expect(find.text('÷'), findsOneWidget);
    expect(app.read(settingsProvider).calculatorKeys, isTrue, reason: 'the choice is remembered');
  });

  testWidgets('the note, tags and other details stay out of the way until opened', (tester) async {
    await openAddScreen(tester);
    expect(find.text('Note'), findsNothing);

    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();

    expect(find.text('Note'), findsOneWidget);
    expect(find.text('Paid to'), findsOneWidget);
  });

  testWidgets('with quick save turned off, a category tap waits for the Save button', (tester) async {
    final app = await openAddScreen(tester, quickSave: false);

    await tester.tap(find.text('7'));
    await tester.tap(find.text('Groceries'));
    await settle(tester);
    expect(app.read(transactionsProvider), isEmpty);
    expect(find.text('Now tap a category to save'), findsNothing);

    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(app.read(transactionsProvider).single.amount, 700);
  });
}
