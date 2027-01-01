import 'dart:convert';

import 'package:expense_tracker/core/dates.dart';
import 'package:expense_tracker/data/boot.dart';
import 'package:expense_tracker/data/db.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/services/quick_entry.dart';
import 'package:expense_tracker/state/actions.dart';
import 'package:expense_tracker/state/providers.dart';
import 'package:expense_tracker/ui/account.dart';
import 'package:expense_tracker/ui/more/budgets.dart';
import 'package:expense_tracker/ui/settings/widgets_screen.dart';
import 'package:expense_tracker/ui/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'backup_test.dart' show addAccount, freshApp;

final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

void main() {
  Txn spent(String id, int amount, DateTime on, {String category = 'cat_food', String payee = ''}) => Txn(
    id: id,
    type: TxType.expense,
    amount: amount,
    currency: 'USD',
    accountId: 'acc',
    accountAmount: amount,
    categoryId: category,
    payee: payee,
    date: on,
    createdAt: on,
  );

  test('the widgets get the last week by day, the fullest budgets and what is due, and nothing while hidden', () async {
    final app = await freshApp();
    await addAccount(app);
    final now = DateTime.now();
    final noon = DateTime(now.year, now.month, now.day, 12);
    DateTime day(int ahead) => DateTime(now.year, now.month, now.day + ahead, 12);
    await app.read(actionsProvider).addTxns([
      spent('a', 1000, noon),
      spent('b', 500, noon, category: 'cat_food_coffee'),
      spent('c', 700, day(-6)),
      spent('d', 900, day(-7)),
    ]);
    Budget budget(String id, int amount, List<String> categories) => Budget(
      id: id,
      name: id,
      amount: amount,
      currency: 'USD',
      period: BudgetPeriod.monthly,
      categoryIds: categories,
      startDate: DateTime(now.year, now.month),
    );
    await app.read(budgetsProvider.notifier).upsertAll([
      budget('Roomy', 10000000, const []),
      budget('Tight', 1000, const ['cat_food']),
    ]);
    Recurring due(String id, DateTime next, {bool active = true}) => Recurring(
      id: id,
      template: spent('', 1599, noon, payee: id),
      frequency: Frequency.monthly,
      startDate: noon,
      nextDate: next,
      active: active,
    );
    await app.read(recurringProvider.notifier).upsertAll([
      due('Rent', day(5)),
      due('Netflix', day(1)),
      due('Paused', day(1), active: false),
      due('Far away', day(60)),
    ]);

    Json figures() => app.read(actionsProvider).widgetFigures(now: now, budgets: app.read(budgetStatusesProvider));
    final days = figures()['days']! as Map;
    expect(days.length, 7);
    expect((days[dayKey(now)], days[dayKey(day(-6))], days[dayKey(day(-1))]), (1500, 700, 0));
    final budgets = (figures()['budgets']! as List).cast<Json>();
    expect(budgets.map((b) => b['name']), ['Tight', 'Roomy']);
    expect(budgets.first['covers'], containsAll(['cat_food', 'cat_food_coffee']));
    expect(budgets.last['covers'], isEmpty);
    final coming = (figures()['coming']! as List).cast<Json>();
    expect(coming.map((c) => (c['name'], c['show'], c['day'])), [
      ('Netflix', r'$15.99', dayKey(day(1))),
      ('Rent', r'$15.99', dayKey(day(5))),
    ]);

    await app.read(settingsProvider.notifier).change((s) => s.copyWith(hideAmounts: true));
    expect(figures(), isEmpty);
  });

  test('the new widget links are understood', () {
    QuickKind? kind(String link) => QuickEntry.parse(Uri.parse(link))?.kind;
    expect(kind('expensetracker://speak?homeWidget'), QuickKind.speak);
    expect(kind('expensetracker://home'), QuickKind.home);
    expect(kind('expensetracker://wallet'), QuickKind.wallet);
  });

  test('every brand is told what its lock screen can do', () {
    for (final maker in ['samsung', 'Google', 'Xiaomi', 'OPPO', 'OnePlus', 'realme', 'vivo', 'iQOO', 'Nothing']) {
      expect(lockGuide(maker).steps, isNotEmpty);
    }
    expect(lockGuide('Xiaomi').asks, isTrue);
    expect(lockGuide('samsung').steps.first, contains('LockStar'));
  });

  for (final size in const [Size(360, 640), Size(1000, 700)]) {
    testWidgets('the lock screen button and icon are turned on from the app at $size', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final asked = <String>[];
      var button = false;
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(const MethodChannel('expense_tracker/quick'), (call) async {
        asked.add(call.method);
        if (call.method == 'setLockButton') button = (call.arguments as Map)['on'] as bool;
        return switch (call.method) {
          'lockScreen' => {'button': button, 'icon': false, 'brand': 'vivo'},
          'widgetPicture' => _pixel,
          _ => null,
        };
      });
      messenger.setMockMethodCallHandler(
        const MethodChannel('dexterous.com/flutter/local_notifications'),
        (call) async => true,
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel('home_widget'),
        (call) async => call.method == 'getInstalledWidgets'
            ? [
                {'widgetId': 1, 'androidClassName': '.BarWidgetProvider', 'label': 'Quick bar'},
              ]
            : null,
      );
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(theme: buildTheme(Colors.amber, Brightness.light), home: const WidgetsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('On vivo and iQOO'), findsOneWidget);
      await tester.tap(find.text('Lock screen button'));
      await tester.pumpAndSettle();
      expect(button, isTrue);
      await tester.tap(find.text('Add expense icon'));
      await tester.pumpAndSettle();
      expect(asked, contains('setLockIcon'));
      await tester.scrollUntilVisible(find.text('On your home screen'), 300);
      await tester.scrollUntilVisible(find.text('A small button that opens the camera.'), 300);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      imageCache
        ..clear()
        ..clearLiveImages();
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('Home suggests a widget once, when there is none yet', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    var placed = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('home_widget'),
      (call) async => [
        if (placed) {'widgetId': 1, 'androidClassName': '.BarWidgetProvider', 'label': 'Quick bar'},
      ],
    );
    final db = (await tester.runAsync(AppDb.memory))!;
    final boot = (await tester.runAsync(() => loadBoot(db)))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db), bootProvider.overrideWithValue(boot)],
        child: MaterialApp(
          theme: buildTheme(Colors.amber, Brightness.light),
          home: const Scaffold(body: AccountHint()),
        ),
      ),
    );
    final app = ProviderScope.containerOf(tester.element(find.byType(AccountHint)));
    Future<void> comeBack() async {
      for (final state in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
    }

    final hint = find.text('Add from your home screen');
    await tester.pumpAndSettle();
    expect(hint, findsNothing, reason: 'nothing was recorded yet');
    await tester.runAsync(() async {
      await addAccount(app);
      await app.read(actionsProvider).addTxns([for (final id in 'abc'.split('')) spent(id, 100, DateTime.now())]);
    });
    await tester.pumpAndSettle();
    expect(hint, findsOneWidget);
    placed = true;
    await comeBack();
    expect(hint, findsNothing, reason: 'one was added while the app was away');
    placed = false;
    await comeBack();
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    await comeBack();
    expect(hint, findsNothing);
    await tester.pumpWidget(const SizedBox());
    debugDefaultTargetPlatformOverride = null;
  });
}
