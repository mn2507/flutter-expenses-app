import 'dart:io';

import 'package:expense_tracker/app.dart';
import 'package:expense_tracker/data/boot.dart';
import 'package:expense_tracker/data/db.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/logic/ledger.dart';
import 'package:expense_tracker/services/demo_data.dart';
import 'package:expense_tracker/state/providers.dart';
import 'package:expense_tracker/ui/app_keys.dart';
import 'package:expense_tracker/ui/home/home_screen.dart';
import 'package:expense_tracker/ui/more/calendar.dart';
import 'package:expense_tracker/ui/more/recurring.dart';
import 'package:expense_tracker/ui/nav.dart';
import 'package:expense_tracker/ui/reports/charts.dart';
import 'package:expense_tracker/ui/reports/reports_screen.dart';
import 'package:expense_tracker/ui/transactions/transactions_screen.dart';
import 'package:expense_tracker/ui/transactions/txn_detail.dart';
import 'package:expense_tracker/ui/transactions/txn_form.dart';
import 'package:expense_tracker/ui/widgets/common.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// What Android was last told. Nothing is blocked to begin with.
bool blocked = false;

/// The sea never stops moving, so this can't wait for everything to settle.
Future<void> _rest(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

/// The whole app with its sample data.
Future<ProviderContainer> _open(WidgetTester tester, [Set<PrivateScreen>? private]) async {
  tester.view
    ..physicalSize = const Size(411, 923)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final strategy = tester.binding.schedulingStrategy;
  tester.binding.schedulingStrategy = ({required int priority, required SchedulerBinding scheduler}) => true;
  addTearDown(() => tester.binding.schedulingStrategy = strategy);
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('expense_tracker/quick'), (
    call,
  ) async {
    if (call.method == 'setPrivate') blocked = (call.arguments as Map)['on'] as bool;
    return null;
  });
  final app = (await tester.runAsync(() async {
    final db = await AppDb.memory();
    final app = ProviderContainer(
      overrides: [dbProvider.overrideWithValue(db), bootProvider.overrideWithValue(await loadBoot(db))],
    );
    await app.read(demoDataProvider).load();
    await app
        .read(settingsProvider.notifier)
        .change((s) => s.copyWith(onboarded: true, haptics: false, privateScreens: private));
    return app;
  }))!;
  addTearDown(app.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(container: app, child: const ExpenseApp()));
  await _rest(tester);
  return app;
}

Future<void> _page(WidgetTester tester, Widget page) async {
  rootNavigatorKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => page));
  await _rest(tester);
}

Future<void> _back(WidgetTester tester) async {
  rootNavigatorKey.currentState!.pop();
  await _rest(tester);
}

/// Takes the app down while the timers it still has can run out.
Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 20));
  expect(blocked, isFalse);
}

/// Every income amount on the screen is dots, and there is at least one.
void _expectDots(WidgetTester tester) {
  final income = find.byWidgetPredicate((w) => w is MoneyText && w.income);
  expect(income, findsWidgets);
  for (final e in income.evaluate()) {
    expect(
      find.descendant(of: find.byWidget(e.widget), matching: find.text(hiddenAmount)),
      findsOneWidget,
      reason: '${e.widget}',
    );
  }
}

void main() {
  setUpAll(() async {
    for (final family in ['Figtree', 'Gabarito']) {
      final font = FontLoader(family);
      for (final file in Directory('assets/fonts').listSync().whereType<File>()) {
        if (!file.path.contains('$family-') || !file.path.endsWith('.ttf')) continue;
        font.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
      }
      await font.load();
    }
  });

  Txn first(ProviderContainer app, TxType type) =>
      app.read(sortedTxnsProvider).firstWhere((t) => t.type == type && t.sharedExpenseId == null);

  testWidgets('income is blocked, and dots on the screens that are not', (tester) async {
    final app = await _open(tester);
    expect(blocked, isFalse);

    for (final page in [const TransactionsScreen(), ReportsScreen(anchor: DateTime.now()), const RecurringScreen()]) {
      await _page(tester, page);
      expect(blocked, isFalse, reason: '$page');
      _expectDots(tester);
      if (page is ReportsScreen) {
        expect(tester.widget<CashFlowBars>(find.byType(CashFlowBars, skipOffstage: false)).withIncome, isFalse);
        expect(find.text('Kept'), findsNothing);
      }
      await _back(tester);
    }

    await _page(tester, TxnDetail(txnId: first(app, TxType.expense).id));
    expect(blocked, isFalse);
    await _back(tester);

    await _page(tester, TxnDetail(txnId: first(app, TxType.income).id));
    expect(blocked, isTrue);
    expect(find.text(hiddenAmount), findsNothing);
    // Another page in front of it can be in a screenshot again.
    await _page(tester, const CalendarScreen());
    expect(blocked, isFalse);
    await _back(tester);
    expect(blocked, isTrue);
    await _back(tester);
    expect(blocked, isFalse);

    await _page(tester, const TransactionsScreen(initialFilter: TxFilter(types: {TxType.income})));
    expect(blocked, isTrue);
    await _back(tester);
    await _close(tester);
  });

  testWidgets('choosing Income while adding, or in Insights, blocks', (tester) async {
    await _open(tester);
    await _page(tester, const TxnForm());
    expect(blocked, isFalse);
    await tester.tap(find.text('Income').last);
    await _rest(tester);
    expect(blocked, isTrue);
    await tester.tap(find.text('Expense').last);
    await _rest(tester);
    expect(blocked, isFalse);
    await _back(tester);

    await _page(tester, ReportsScreen(anchor: DateTime.now()));
    await tester.tap(find.text('Income').first);
    await _rest(tester);
    expect(blocked, isTrue);
    expect(find.text(hiddenAmount), findsNothing);
    await _back(tester);
    await _close(tester);
  });

  testWidgets('a tap on the dots shows income and blocks, until the app is left', (tester) async {
    await _open(tester);
    // Sample data has income in every month, though maybe not yet in this one.
    await tester.fling(find.byType(HomeScreen), const Offset(200, 0), 1200);
    await _rest(tester);
    final income = find.byWidgetPredicate((w) => w is MoneyText && w.income && w.taps);
    final dots = find.descendant(of: income, matching: find.text(hiddenAmount));
    expect(dots, findsOneWidget);
    await tester.tap(dots);
    await _rest(tester);
    expect(dots, findsNothing);
    expect(blocked, isTrue);
    await tester.tap(income);
    await _rest(tester);
    expect(dots, findsOneWidget);
    expect(blocked, isFalse);

    await tester.tap(dots);
    await _rest(tester);
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await _rest(tester);
    expect(dots, findsOneWidget);
    expect(blocked, isFalse);
    await _close(tester);
  });

  testWidgets('each tab follows its own choice, and income shows where the screen is blocked', (tester) async {
    final app = await _open(tester, {PrivateScreen.income, PrivateScreen.home});
    expect(blocked, isTrue);
    expect(find.text(hiddenAmount), findsNothing);
    app.read(tabProvider.notifier).go(AppTab.wallet);
    await _rest(tester);
    expect(blocked, isFalse);
    app.read(tabProvider.notifier).go(AppTab.home);
    await _rest(tester);
    expect(blocked, isTrue);
    await _close(tester);
  });

  testWidgets('with nothing private, all shows and nothing is blocked', (tester) async {
    final app = await _open(tester, {});
    await _page(tester, TxnDetail(txnId: first(app, TxType.income).id));
    expect(blocked, isFalse);
    await _back(tester);
    await _page(tester, const TransactionsScreen());
    expect(find.text(hiddenAmount), findsNothing);
    await _back(tester);
    await _close(tester);
  });

  testWidgets('where screenshots can\'t be blocked, income is not dots either', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await _open(tester);
    await _page(tester, const TransactionsScreen());
    expect(find.text(hiddenAmount), findsNothing);
    await _back(tester);
    await _close(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  test('income is private unless the user chose otherwise, also after an update', () {
    final old = const AppSettings().toJson()..remove('privateScreens');
    expect(AppSettings.fromJson(old).privateScreens, {PrivateScreen.income});
    expect(AppSettings.fromJson(const AppSettings(privateScreens: {}).toJson()).privateScreens, isEmpty);
    const some = {PrivateScreen.home, PrivateScreen.wallet};
    expect(AppSettings.fromJson(const AppSettings(privateScreens: some).toJson()).privateScreens, some);
  });
}
