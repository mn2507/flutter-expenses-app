import 'package:expense_tracker/data/boot.dart';
import 'package:expense_tracker/data/db.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/logic/details.dart';
import 'package:expense_tracker/state/providers.dart';
import 'package:expense_tracker/ui/app_keys.dart';
import 'package:expense_tracker/ui/theme.dart';
import 'package:expense_tracker/ui/transactions/again_row.dart';
import 'package:expense_tracker/ui/transactions/txn_detail.dart';
import 'package:expense_tracker/ui/transactions/txn_form.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The add screen on a phone, over an empty in-memory database with one account.
Future<ProviderContainer> openAddScreen(
  WidgetTester tester, {
  bool quickSave = true,
  String? amount,
  Size size = const Size(412, 915),
}) async {
  tester.view.physicalSize = size;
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
        theme: buildTheme(const Color(0xFFFFC533), Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => openTxnForm(context, amount: amount),
              child: const Text('Add'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Add'));
  await tester.pumpAndSettle();
  return container;
}

/// Lets the database writes finish, then the closing animation.
Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a note goes in from under the amount, and can be added to a saved entry', (tester) async {
    final app = await openAddScreen(tester, amount: '12.5');
    Future<void> write(String button, String note, String confirm) async {
      await tester.tap(find.text(button).last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, note);
      await tester.tap(find.text(confirm));
      await tester.pumpAndSettle();
    }

    await write('Add a note', 'With Mei', 'Done');
    expect(find.text('With Mei'), findsOneWidget);
    await tester.tap(find.text('Groceries'));
    await settle(tester);
    expect(app.read(transactionsProvider).single.note, 'With Mei');

    openTxn(rootNavigatorKey.currentContext!, app.read(transactionsProvider).single).ignore();
    await tester.pumpAndSettle();
    await write('With Mei', 'With Mei and Tom', 'Save');
    await settle(tester);
    expect(app.read(transactionsProvider).single.note, 'With Mei and Tom');
    // Lets the message that it was saved go away.
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('an amount typed on a widget is already there, and a category still saves it', (tester) async {
    final app = await openAddScreen(tester, amount: '12.5');

    await tester.tap(find.text('Groceries'));
    await settle(tester);

    expect(app.read(transactionsProvider).single.amount, 1250);
  });

  testWidgets('a new expense is saved by typing the amount and tapping a category', (tester) async {
    final app = await openAddScreen(tester);

    await tester.tap(find.text('1'));
    await tester.tap(find.text('2'));
    await tester.pump();
    expect(find.text('Tap to save, hold for more'), findsOneWidget);

    await tester.tap(find.text('Groceries'));
    await settle(tester);

    final saved = app.read(transactionsProvider).single;
    expect(saved.amount, 1200);
    expect(saved.type, TxType.expense);
    expect(app.read(categoryMapProvider)[saved.categoryId]?.name, 'Groceries');
    expect(find.byType(TxnForm), findsNothing, reason: 'the add screen closes itself');
    expect(find.text('\$12.00 added to Groceries'), findsOneWidget);
  });

  testWidgets('holding a category offers what is inside it, and choosing there saves', (tester) async {
    final app = await openAddScreen(tester);

    await tester.tap(find.text('5'));
    await tester.pump();
    await tester.longPress(find.text('Food'));
    await tester.pumpAndSettle();
    expect(app.read(transactionsProvider), isEmpty);
    expect(find.text('Delivery'), findsOneWidget);

    await tester.tap(find.text('Coffee'));
    await settle(tester);
    expect(app.read(transactionsProvider).single.categoryId, 'cat_food_coffee');
    expect(find.byType(TxnForm), findsNothing);
  });

  testWidgets('income categories can be held too, also before the amount', (tester) async {
    final app = await openAddScreen(tester);

    await tester.tap(find.text('Income'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Salary'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bonus'));
    await tester.pumpAndSettle();
    expect(app.read(transactionsProvider), isEmpty);

    await tester.tap(find.text('5'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await settle(tester);
    final saved = app.read(transactionsProvider).single;
    expect((saved.type, saved.categoryId), (TxType.income, 'cat_salary_bonus'));
  });

  testWidgets('what was bought is picked or typed while holding, and offered again next time', (tester) async {
    final app = await openAddScreen(tester);

    await tester.tap(find.text('5'));
    await tester.pump();
    await tester.longPress(find.text('Groceries'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Milk Powder'));
    await tester.pump();
    await tester.tap(find.text('Eggs'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add'));
    await tester.tap(find.text('Add').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'For example: butter'), 'Durian');
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save in Groceries'));
    await settle(tester);

    final saved = app.read(transactionsProvider).single;
    expect(saved.categoryId, 'cat_groceries');
    expect(saved.items.map((i) => (i.name, i.amount)), [('Milk Powder', 0), ('Eggs', 0), ('Durian', 0)]);
    final again = itemChoices(
      app.read(categoryMapProvider)['cat_groceries']!,
      app.read(categoriesProvider),
      app.read(transactionsProvider),
    );
    expect(again.take(4), ['Milk Powder', 'Eggs', 'Durian', 'Milk']);
  });

  testWidgets('a category tapped first offers its usual amounts, and one of them saves', (tester) async {
    final app = await openAddScreen(tester);
    final now = DateTime.now();
    await tester.runAsync(
      () => app
          .read(transactionsProvider.notifier)
          .upsert(
            Txn(
              id: 'last',
              type: TxType.income,
              amount: 450000,
              currency: 'USD',
              accountId: 'acc',
              accountAmount: 450000,
              categoryId: 'cat_salary',
              date: now.subtract(const Duration(days: 30)),
              createdAt: now,
            ),
          ),
    );
    await tester.tap(find.text('Income'));
    await tester.pumpAndSettle();
    expect(find.text(r'Salary +$4,500.00'), findsOneWidget, reason: 'last month\'s pay is offered whole');

    await tester.tap(find.text('Salary'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(r'$4,500.00'));
    await settle(tester);
    final saved = app.read(sortedTxnsProvider).first;
    expect((saved.type, saved.categoryId, saved.amount), (TxType.income, 'cat_salary', 450000));
    expect(app.read(transactionsProvider), hasLength(2));
  });

  testWidgets('Home records a usual purchase with one tap, once, and can undo it', (tester) async {
    final app = await openAddScreen(tester);
    final now = DateTime.now();
    await tester.runAsync(
      () => app.read(transactionsProvider.notifier).upsertAll([
        for (var i = 1; i <= 2; i++)
          Txn(
            id: '$i',
            type: TxType.expense,
            amount: 450,
            currency: 'USD',
            accountId: 'acc',
            accountAmount: 450,
            categoryId: 'cat_food_coffee',
            date: now.subtract(Duration(days: i)),
            payee: 'Corner Cafe',
            createdAt: now,
          ),
      ]),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: app,
        child: MaterialApp(
          key: UniqueKey(),
          scaffoldMessengerKey: messengerKey,
          theme: buildTheme(const Color(0xFFFFC533), Brightness.light),
          home: const Scaffold(body: AgainRow()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final chip = find.text(r'Corner Cafe $4.50');
    await tester.tap(chip);
    await tester.tap(chip);
    await settle(tester);
    expect(app.read(transactionsProvider), hasLength(3));

    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(app.read(transactionsProvider), hasLength(2));
  });

  testWidgets('a shop used often is offered in its category', (tester) async {
    final app = await openAddScreen(tester);
    final now = DateTime.now();
    await tester.runAsync(
      () => app.read(transactionsProvider.notifier).upsertAll([
        for (var i = 1; i <= 2; i++)
          Txn(
            id: '$i',
            type: TxType.expense,
            amount: 100 * i,
            currency: 'USD',
            accountId: 'acc',
            accountAmount: 100 * i,
            categoryId: 'cat_food_coffee',
            date: now.subtract(Duration(days: i)),
            payee: 'Corner Cafe',
            createdAt: now,
          ),
      ]),
    );
    await tester.pump();
    await tester.tap(find.text('5'));
    await tester.pump();
    await tester.longPress(find.text('Food'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Corner Cafe'));
    await settle(tester);
    final saved = app.read(sortedTxnsProvider).first;
    expect((saved.payee, saved.categoryId, saved.amount), ('Corner Cafe', 'cat_food_coffee', 500));
  });

  for (final hasCard in [true, false]) {
    testWidgets('paying a credit card ${hasCard ? 'kept here is a transfer' : 'not kept here is an expense'}', (
      tester,
    ) async {
      final app = await openAddScreen(tester);
      if (hasCard) {
        await tester.runAsync(
          () => app
              .read(accountsProvider.notifier)
              .upsert(
                const Account(
                  id: 'visa',
                  name: 'Visa',
                  type: AccountType.card,
                  currency: 'USD',
                  openingBalance: 0,
                  color: 0xFF000000,
                  icon: 'card',
                ),
              ),
        );
      }
      await tester.tap(find.text('5'));
      await tester.pump();
      await tester.longPress(find.text('Bills'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Credit Card Payment'));
      await tester.pumpAndSettle();
      if (hasCard) await tester.tap(find.text('Save'));
      await settle(tester);

      final saved = app.read(transactionsProvider).single;
      expect(saved.type, hasCard ? TxType.transfer : TxType.expense);
      expect((saved.accountId, saved.toAccountId), ('acc', hasCard ? 'visa' : null));
    });
  }

  testWidgets('a subcategory can be added from where it is chosen', (tester) async {
    final app = await openAddScreen(tester);

    await tester.longPress(find.text('Groceries'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Durian');
    await tester.runAsync(() async {
      await tester.tap(find.text('Save'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('Durian'));
    await tester.pumpAndSettle();
    expect(app.read(categoriesProvider).last.parentId, 'cat_groceries');
    expect(find.text('Durian'), findsOneWidget, reason: 'it is now the chosen one on the add screen');
  });

  testWidgets('picking the category before the amount saves nothing yet', (tester) async {
    final app = await openAddScreen(tester);

    await tester.tap(find.text('Groceries'));
    await settle(tester);

    expect(app.read(transactionsProvider), isEmpty);
    expect(find.byType(TxnForm), findsOneWidget);
  });

  testWidgets('an expense shared with a friend is split equally right from the add screen', (tester) async {
    final app = await openAddScreen(tester);
    await tester.runAsync(
      () => app.read(peopleProvider.notifier).upsert(const Person(id: 'maya', name: 'Maya', color: 0xFF000000)),
    );

    await tester.tap(find.text('9'));
    await tester.tap(find.text('Just me'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Maya'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Split with Maya'));
    await tester.pumpAndSettle();
    expect(find.textContaining('\$4.50 each'), findsOneWidget);

    await tester.tap(find.text('Groceries'));
    await settle(tester);

    final bill = app.read(sharedExpensesProvider).single;
    expect(bill.amount, 900);
    expect(
      {for (final s in bill.shares) s.personId: (s.paid, s.owed)},
      {app.read(meProvider).id: (900, 450), 'maya': (0, 450)},
    );
    final spending = app.read(transactionsProvider).where((t) => !t.excludeFromReports);
    expect(spending.single.amount, 450, reason: 'only my share is my spending');
    expect(find.byType(TxnForm), findsNothing);
  });

  testWidgets('with room, choices open as a dialog that leaves the add screen open when closed', (tester) async {
    await openAddScreen(tester, size: const Size(1280, 800));

    await tester.tap(find.text('Just me'));
    await tester.pumpAndSettle();
    expect(find.ancestor(of: find.text('Who is sharing?'), matching: find.byType(Dialog)), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Who is sharing?'), findsNothing);
    expect(find.byType(TxnForm), findsOneWidget);
  });

  testWidgets('the number pad is plain unless calculator keys are turned on', (tester) async {
    final app = await openAddScreen(tester);
    expect(find.text('÷'), findsNothing);

    await tester.runAsync(() => app.read(settingsProvider.notifier).change((s) => s.copyWith(calculatorKeys: true)));
    await tester.pumpAndSettle();
    expect(find.text('÷'), findsOneWidget);
  });

  testWidgets('the note, tags and other details stay out of the way until opened', (tester) async {
    await openAddScreen(tester);
    expect(find.text('Note'), findsNothing);

    await tester.tap(find.byTooltip('Note, photo, repeat and more'));
    await tester.pumpAndSettle();

    expect(find.text('Note'), findsOneWidget);
  });

  testWidgets('with quick save turned off, a category tap waits for the Save button', (tester) async {
    final app = await openAddScreen(tester, quickSave: false);

    await tester.tap(find.text('7'));
    await tester.tap(find.text('Groceries'));
    await settle(tester);
    expect(app.read(transactionsProvider), isEmpty);
    expect(find.text('Tap to save, hold for more'), findsNothing);

    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(app.read(transactionsProvider).single.amount, 700);
  });

  for (final size in const [Size(344, 640), Size(844, 390), Size(673, 841)]) {
    testWidgets('large text fits a ${size.width.round()} by ${size.height.round()} screen', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await openAddScreen(tester, size: size);

      // Any overflow fails the test. The way to finish is in sight.
      await tester.tap(find.text('5'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Groceries').hitTestable());
      await settle(tester);
      expect(app.read(transactionsProvider).single.amount, 500);
    });
  }
}
