import 'dart:io';

import 'package:expense_tracker/app.dart';
import 'package:expense_tracker/core/dates.dart';
import 'package:expense_tracker/data/boot.dart';
import 'package:expense_tracker/data/db.dart';
import 'package:expense_tracker/services/demo_data.dart';
import 'package:expense_tracker/state/providers.dart';
import 'package:expense_tracker/ui/app_keys.dart';
import 'package:expense_tracker/ui/home/home_screen.dart';
import 'package:expense_tracker/ui/more/calendar.dart';
import 'package:expense_tracker/ui/reports/reports_screen.dart';
import 'package:expense_tracker/ui/sea/sea.dart';
import 'package:expense_tracker/ui/transactions/again_row.dart';
import 'package:expense_tracker/ui/transactions/transactions_screen.dart';
import 'package:expense_tracker/ui/transactions/txn_tile.dart';
import 'package:expense_tracker/ui/widgets/swipe.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// The sea never stops moving, so this can't wait for everything to settle.
Future<void> _rest(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

/// The whole app with its sample data.
Future<void> _open(WidgetTester tester, [Size size = const Size(411, 923)]) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // Idle work would wait for the sea to stand still.
  final strategy = tester.binding.schedulingStrategy;
  tester.binding.schedulingStrategy = ({required int priority, required SchedulerBinding scheduler}) => true;
  addTearDown(() => tester.binding.schedulingStrategy = strategy);
  final app = (await tester.runAsync(() async {
    final db = await AppDb.memory();
    final app = ProviderContainer(
      overrides: [dbProvider.overrideWithValue(db), bootProvider.overrideWithValue(await loadBoot(db))],
    );
    await app.read(demoDataProvider).load();
    await app.read(settingsProvider.notifier).change((s) => s.copyWith(onboarded: true, haptics: false));
    return app;
  }))!;
  addTearDown(app.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(container: app, child: const ExpenseApp()));
  await _rest(tester);
}

/// Takes the app down while the timers it still has can run out.
Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 20));
}

/// Opens [page] and returns where it is.
Future<Finder> _page(WidgetTester tester, Widget page) async {
  rootNavigatorKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => page));
  await _rest(tester);
  return find.byType(page.runtimeType);
}

Future<void> _swipe(WidgetTester tester, Finder on, double dx) async {
  await tester.fling(on, Offset(dx, 0), 1200);
  await _rest(tester);
}

String _month(int delta) => periodLabel(Period.month, rangeFor(Period.month, addMonths(DateTime.now(), delta, day: 1)));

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

  final home = find.byType(HomeScreen);
  Finder onHome(int delta) => find.descendant(of: home, matching: find.text(_month(delta)));

  for (final size in const [Size(411, 923), Size(1104, 884)]) {
    testWidgets('a swipe on Home changes the month, $size', (tester) async {
      await _open(tester, size);
      await _swipe(tester, home, 200);
      expect(onHome(-1), findsOneWidget);
      // Over the water too.
      await _swipe(tester, find.descendant(of: home, matching: find.byType(Sea)), 200);
      expect(onHome(-2), findsOneWidget);
      await _swipe(tester, home, -200);
      await _swipe(tester, home, -200);
      expect(onHome(0), findsOneWidget);
      // Nothing comes after this month.
      await _swipe(tester, home, -200);
      expect(onHome(0), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _close(tester);
    });
  }

  testWidgets('swiped from further down, the other month starts at its top', (tester) async {
    await _open(tester);
    // A full month, however early in this one the test runs.
    await _swipe(tester, home, 200);
    await tester.drag(home, const Offset(0, -900));
    await _rest(tester);
    expect(onHome(-1), findsNothing);
    await _swipe(tester, home, 200);
    expect(onHome(-2), findsOneWidget);
    expect(tester.getTopLeft(find.descendant(of: home, matching: find.byType(Sea))).dy, 0);
    await _close(tester);
  });

  testWidgets('a small or taken back move changes nothing, and content returns to its place', (tester) async {
    await _open(tester);
    final card = find.descendant(of: home, matching: find.byType(FollowSwipe)).last;
    final place = tester.getTopLeft(find.descendant(of: card, matching: find.byType(TxnTile)).first);
    final finger = await tester.startGesture(tester.getCenter(home));
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(12, 0), timeStamp: Duration(milliseconds: 100 * i));
    }
    await tester.pump();
    final moved = tester.getTopLeft(find.descendant(of: card, matching: find.byType(TxnTile)).first);
    expect(moved.dx, greaterThan(place.dx + 30));
    await finger.up(timeStamp: const Duration(seconds: 2));
    await _rest(tester);
    expect(onHome(0), findsOneWidget);
    expect(tester.getTopLeft(find.descendant(of: card, matching: find.byType(TxnTile)).first), place);
    await _close(tester);
  });

  testWidgets('swipes in quick succession all count', (tester) async {
    await _open(tester);
    for (var i = 0; i < 3; i++) {
      await tester.fling(home, const Offset(200, 0), 1200);
      await tester.pump(const Duration(milliseconds: 30));
    }
    await _rest(tester);
    expect(onHome(-3), findsOneWidget);
    await _close(tester);
  });

  testWidgets('holding the water still goes back to a day', (tester) async {
    await _open(tester);
    final sea = find.descendant(of: home, matching: find.byType(Sea));
    final finger = await tester.startGesture(tester.getCenter(sea));
    await tester.pump(const Duration(milliseconds: 600));
    await finger.moveTo(tester.getTopLeft(sea) + const Offset(30, 200));
    await tester.pump();
    expect(find.textContaining('Spent by'), findsOneWidget);
    await finger.up();
    await _rest(tester);
    expect(find.textContaining('Spent by'), findsNothing);
    expect(onHome(0), findsOneWidget);
    await _close(tester);
  });

  testWidgets('a row of chips that scrolls keeps the finger', (tester) async {
    await _open(tester, const Size(344, 882));
    await _swipe(tester, find.descendant(of: home, matching: find.byType(AgainRow)), -150);
    await _swipe(tester, find.descendant(of: home, matching: find.byType(AgainRow)), 150);
    expect(onHome(0), findsOneWidget);
    await _close(tester);
  });

  testWidgets('Insights, lists and the calendar change month too', (tester) async {
    await _open(tester);
    for (final page in [ReportsScreen(anchor: DateTime.now()), const TransactionsScreen(title: 'All')]) {
      final at = await _page(tester, page);
      await _swipe(tester, at, 200);
      expect(find.descendant(of: at, matching: find.text(_month(-1))), findsOneWidget);
      await _swipe(tester, at, -200);
      expect(find.descendant(of: at, matching: find.text(_month(0))), findsOneWidget);
    }
    final calendar = await _page(tester, const CalendarScreen());
    await _swipe(tester, calendar, -200);
    final next = DateTime(DateTime.now().year, DateTime.now().month + 1);
    expect(find.text(DateFormat.yMMMM().format(next)), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _close(tester);
  });

  testWidgets('a search looks at every date, so there a swipe does nothing', (tester) async {
    await _open(tester);
    final at = await _page(tester, const TransactionsScreen(search: true));
    await _swipe(tester, at, 200);
    expect(find.descendant(of: at, matching: find.text('All time')), findsOneWidget);
    await _close(tester);
  });
}
