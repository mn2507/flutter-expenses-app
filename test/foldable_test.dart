import 'dart:io';
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:expense_tracker/app.dart';
import 'package:expense_tracker/data/boot.dart';
import 'package:expense_tracker/data/db.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/services/demo_data.dart';
import 'package:expense_tracker/state/providers.dart';
import 'package:expense_tracker/ui/app_keys.dart';
import 'package:expense_tracker/ui/home/home_screen.dart';
import 'package:expense_tracker/ui/more/accounts.dart';
import 'package:expense_tracker/ui/more/budgets.dart';
import 'package:expense_tracker/ui/more/calendar.dart';
import 'package:expense_tracker/ui/more/goals.dart';
import 'package:expense_tracker/ui/nav.dart';
import 'package:expense_tracker/ui/reports/reports_screen.dart';
import 'package:expense_tracker/ui/scan/scan_receipt.dart';
import 'package:expense_tracker/ui/settings/rates_screen.dart';
import 'package:expense_tracker/ui/split/friend_detail.dart';
import 'package:expense_tracker/ui/split/group_detail.dart';
import 'package:expense_tracker/ui/split/shared_expense_form.dart';
import 'package:expense_tracker/ui/split/split_screen.dart';
import 'package:expense_tracker/ui/transactions/transactions_screen.dart';
import 'package:expense_tracker/ui/transactions/txn_form.dart';
import 'package:expense_tracker/ui/transactions/txn_tile.dart';
import 'package:expense_tracker/ui/widgets/adaptive.dart';
import 'package:expense_tracker/ui/widgets/common.dart';
import 'package:expense_tracker/ui/widgets/keypad.dart';
import 'package:expense_tracker/ui/widgets/pickers.dart';
import 'package:expense_tracker/ui/widgets/routes.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _sizes = [
  // Folded, upright and sideways.
  Size(344, 882),
  Size(411, 923),
  Size(882, 344),
  // Unfolded.
  Size(673, 841),
  Size(841, 701),
  Size(884, 1104),
  Size(1104, 884),
  // Beside another app.
  Size(336, 841),
  Size(420, 701),
];

DisplayFeature _fold(Rect bounds) => DisplayFeature(
  bounds: bounds,
  type: bounds.shortestSide > 0 ? DisplayFeatureType.hinge : DisplayFeatureType.fold,
  state: DisplayFeatureState.postureHalfOpened,
);

/// Held like a book, parted at the same place with and without a wide hinge.
final _books = [
  (const Size(841, 701), const Rect.fromLTWH(420, 0, 0, 701)),
  (const Size(841, 701), const Rect.fromLTWH(403, 0, 34, 701)),
  (const Size(673, 841), const Rect.fromLTWH(336, 0, 0, 841)),
];

/// Half open on a table.
final _tables = [
  (const Size(411, 923), const Rect.fromLTWH(0, 461, 411, 0)),
  (const Size(701, 841), const Rect.fromLTWH(0, 420, 701, 0)),
];

void _resize(WidgetTester tester, Size size, [Rect? fold]) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1
    ..displayFeatures = [if (fold != null) _fold(fold)];
  addTearDown(tester.view.reset);
}

/// The sea never stops moving, so this can't wait for everything to settle.
Future<void> _rest(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

/// The whole app with its sample data.
Future<ProviderContainer> _open(WidgetTester tester, Size size, [Rect? fold, bool onboarded = true]) async {
  _resize(tester, size, fold);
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
    await app.read(settingsProvider.notifier).change((s) => s.copyWith(onboarded: onboarded, haptics: false));
    return app;
  }))!;
  addTearDown(app.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(container: app, child: const ExpenseApp()));
  await _rest(tester);
  return app;
}

/// Takes the app down while the timers it still has can run out.
Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 15));
}

BuildContext get _root => rootNavigatorKey.currentContext!;

Map<String, void Function()> _screens(ProviderContainer app) => {
  'home': () {},
  'friends': () => app.read(tabProvider.notifier).go(AppTab.friends),
  'wallet': () => app.read(tabProvider.notifier).go(AppTab.wallet),
  'add': () => openTxnForm(_root, amount: '12.5'),
  'transfer': () => openTxnForm(_root, type: TxType.transfer),
  'edit': () => openTxnForm(_root, existing: app.read(transactionsProvider).first),
  'scan': () => scanReceipt(_root),
  'shared bill': () => openSharedExpenseForm(_root, groupId: app.read(groupsProvider).first.id),
  'account form': () => openAccountForm(_root),
  'search': () => openPage<void>(_root, const TransactionsScreen(search: true)),
  'insights': () => openPage<void>(_root, ReportsScreen(anchor: DateTime.now())),
  'calendar': () => openPage<void>(_root, const CalendarScreen()),
  'rates': () => openPage<void>(_root, const RatesScreen()),
  'budgets': () => openPage<void>(_root, const BudgetsScreen()),
  'goals': () => openPage<void>(_root, const GoalsScreen()),
  'accounts': () => openPage<void>(_root, const AccountsScreen()),
  'friend': () => openFriend(_root, app.read(friendsProvider).first.id),
  'group': () => openGroup(_root, app.read(groupsProvider).first.id),
  'date': () => pickDate(_root, DateTime.now()),
};

/// What can be tapped or read on top, without what lies behind a dialog.
Iterable<Rect> _shown(WidgetTester tester) => [
  for (final type in [FilledButton, TextButton, IconButton, ListTile, TxnTile, Panel])
    for (final e in find.byType(type).hitTestable().evaluate())
      (e.renderObject! as RenderBox).localToGlobal(Offset.zero) & e.size!,
];

void main() {
  // The letters tests draw with otherwise are far wider than the app's own.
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

  for (final size in _sizes) {
    testWidgets('every screen fits at ${size.width.toInt()}x${size.height.toInt()}', (tester) async {
      final app = await _open(tester, size);
      for (final open in _screens(app).values) {
        open();
        await _rest(tester);
        rootNavigatorKey.currentState!.popUntil((r) => r.isFirst);
        await _rest(tester);
      }
      await _close(tester);
    });
  }

  for (final (size, fold) in _books) {
    testWidgets('nothing lies across the hinge of a book, $size at $fold', (tester) async {
      final app = await _open(tester, size, fold);
      for (final MapEntry(key: name, value: open) in _screens(app).entries) {
        open();
        await _rest(tester);
        for (final r in _shown(tester)) {
          expect(r.right <= fold.left || r.left >= fold.right, isTrue, reason: '$name: $r');
        }
        rootNavigatorKey.currentState!.popUntil((r) => r.isFirst);
        await _rest(tester);
      }
      await _close(tester);
    });
  }

  for (final (size, fold) in _tables) {
    testWidgets('the add screen parts at the fold of a phone on a table, $size', (tester) async {
      await _open(tester, size, fold);
      openTxnForm(_root, amount: '12.5');
      await _rest(tester);

      final keys = tester.getRect(find.byType(AmountKeypad));
      final category = tester.getRect(find.text('Groceries').hitTestable().last);
      expect(category.bottom, lessThanOrEqualTo(fold.top));
      if (size.width < 600) {
        expect(keys.top, greaterThanOrEqualTo(fold.bottom), reason: 'the keypad lies on the table');
      } else {
        expect(keys.bottom, lessThanOrEqualTo(fold.top));
        expect(keys.left, greaterThan(category.right), reason: 'the keypad is beside the categories');
      }
      await _close(tester);
    });
  }

  testWidgets('the welcome screen keeps to one side of the fold', (tester) async {
    for (final (size, fold) in [..._books, ..._tables]) {
      await _open(tester, size, fold, false);
      final page = tester.getRect(find.ancestor(of: find.text('Start'), matching: find.byType(SingleChildScrollView)));
      expect(page.right <= fold.left || page.bottom <= fold.top, isTrue, reason: '$size: $page');
      await _close(tester);
    }
  });

  testWidgets('a date can be picked above the fold of a phone on a table', (tester) async {
    final (size, fold) = _tables.last;
    await _open(tester, size, fold);
    pickDate(_root, DateTime(2026, 5, 31));
    await _rest(tester);

    final last = tester.getRect(find.text('31').hitTestable());
    final above = tester.getRect(find.text('24').hitTestable());
    expect(last.bottom, lessThan(fold.top));
    expect(last.top - above.bottom, greaterThan(0), reason: 'the rows are not pressed together');
    await _close(tester);
  });

  testWidgets('all tabs can be reached on a folded phone held sideways', (tester) async {
    final app = await _open(tester, const Size(882, 344));
    await tester.tap(find.text('Wallet').hitTestable().first);
    await _rest(tester);
    expect(app.read(tabProvider), AppTab.wallet);
    await _close(tester);
  });

  testWidgets('unfolding keeps the month on Home and the place in the friends list', (tester) async {
    final app = await _open(tester, const Size(411, 923));
    await tester.tap(find.byTooltip('Previous month'));
    await _rest(tester);
    final home = tester.state(find.byType(HomeScreen));
    app.read(tabProvider.notifier).go(AppTab.friends);
    await _rest(tester);
    ScrollPosition list() => tester
        .stateList<ScrollableState>(find.descendant(of: find.byType(SplitScreen), matching: find.byType(Scrollable)))
        .firstWhere((s) => s.position.axis == Axis.vertical)
        .position;
    list().jumpTo(60);
    await _rest(tester);

    for (final (size, fold) in [(const Size(841, 701), null), _books.first, (const Size(411, 923), null)]) {
      _resize(tester, size, fold);
      await _rest(tester);
      expect(list().pixels, 60, reason: '$size');
      expect(tester.state(find.byType(HomeScreen, skipOffstage: false)), same(home), reason: '$size');
    }
    await _close(tester);
  });

  testWidgets('unfolding keeps a search and its place in the list', (tester) async {
    await _open(tester, const Size(411, 923));
    openPage<void>(_root, const TransactionsScreen(search: true));
    await _rest(tester);
    await tester.enterText(find.byType(TextField), 'a');
    await _rest(tester);
    await tester.drag(find.byType(TxnTile).first, const Offset(0, -300));
    await _rest(tester);
    final found = find.ancestor(of: find.byType(TxnTile).first, matching: find.byType(Scrollable));
    final before = tester.state<ScrollableState>(found.first).position.pixels;
    expect(before, greaterThan(0));

    _resize(tester, const Size(841, 701));
    await _rest(tester);
    expect(find.text('Choose an entry'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'a'), findsOneWidget);
    expect(tester.state<ScrollableState>(found.first).position.pixels, before);
    await _close(tester);
  });

  testWidgets('Add stands in the middle of the bar, clear of a hinge, and the page ends above the bar', (tester) async {
    await _open(tester, const Size(411, 923));
    for (final (size, fold) in [
      (const Size(336, 841), null),
      (const Size(411, 923), null),
      (const Size(673, 841), const Rect.fromLTWH(336, 0, 0, 841)),
    ]) {
      _resize(tester, size, fold);
      await _rest(tester);
      final room = fold?.left ?? size.width;
      final add = tester.getRect(find.byType(GrowButton));
      expect(add.center.dx, moreOrLessEquals(room / 2), reason: '$size');
      expect(find.text('Scan').hitTestable(), findsOneWidget, reason: '$size');
      expect(tester.getRect(find.text('Scan')).right, lessThan(room), reason: '$size');
      // Only the wave under Add rises over the page.
      final page = tester.getRect(find.byType(HomeScreen));
      expect(page.bottom, inInclusiveRange(add.top, add.center.dy), reason: '$size');
      expect(tester.getRect(find.text('Scan')).top, greaterThan(page.bottom), reason: '$size');
    }
    // The raised part of the button answers too.
    await tester.tapAt(tester.getRect(find.byType(GrowButton)).topCenter + const Offset(0, 3));
    await _rest(tester);
    expect(find.byType(TxnForm), findsOneWidget);
    await _close(tester);
  });

  testWidgets('an entry that was begun on the folded phone goes on unfolded, no wider than a dialog', (tester) async {
    await _open(tester, const Size(411, 923));
    await tester.tap(find.byTooltip('Add'));
    await _rest(tester);
    await tester.tap(find.text('4'));
    await tester.tap(find.text('2'));
    await tester.pump();

    for (final (size, fold) in [
      (const Size(841, 701), null),
      _books[1],
      _tables.last,
      _tables.first,
      (const Size(882, 344), null),
    ]) {
      _resize(tester, size, fold);
      await _rest(tester);
      final form = tester.widget<AmountKeypad>(find.byType(AmountKeypad));
      expect(form.controller.expression, '42', reason: '$size');
      if (size.height > 480) {
        final page = tester.getRect(find.byType(TxnForm));
        expect(page.width, lessThanOrEqualTo(560), reason: '$size');
        if (fold != null && fold.height > fold.width) expect(page.right, lessThanOrEqualTo(fold.left));
      }
    }
    await _close(tester);
  });
}
