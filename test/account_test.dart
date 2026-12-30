import 'package:expense_tracker/app.dart';
import 'package:expense_tracker/services/sync/sync.dart';
import 'package:expense_tracker/state/actions.dart';
import 'package:expense_tracker/state/providers.dart';
import 'package:expense_tracker/ui/onboarding.dart';
import 'package:expense_tracker/ui/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth_platform_interface/local_auth_platform_interface.dart';
import 'package:material_ui/material_ui.dart';

import 'lock_test.dart' show FakePhoneLock;
import 'sync_test.dart' show FakeGoogle, device, expense;

void main() {
  late FakeGoogle google;

  late FakePhoneLock phoneLock;

  // The font tests otherwise use is taller than the real one.
  setUpAll(() => (FontLoader('Figtree')..addFont(rootBundle.load('assets/fonts/Figtree-Regular.ttf'))).load());
  setUp(() {
    google = FakeGoogle();
    LocalAuthPlatform.instance = phoneLock = FakePhoneLock()..hasScreenLock = false;
    Sync.available = true;
  });
  tearDown(() => Sync.available = false);

  /// Lets the database, which needs real time, and the animations go on.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 15; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pump();
    await tester.tap(find.text(text).last);
    await settle(tester);
  }

  /// Someone who already uses the app on another device.
  Future<void> usedElsewhere(WidgetTester tester) => tester.runAsync(() async {
    final phone = await device(google);
    await phone.read(settingsProvider.notifier).change((s) => s.copyWith(baseCurrency: 'MYR', onboarded: true));
    await phone.read(actionsProvider).createFirstAccount();
    await phone.read(transactionsProvider.notifier).upsert(expense('a', 1250));
    await phone.read(syncProvider.notifier).signIn();
    await phone.read(syncProvider.notifier).logOut();
  });

  Future<ProviderContainer> open(WidgetTester tester, {bool started = false}) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Waiting for a quiet moment never ends while the test's clock stands still.
    tester.binding.schedulingStrategy = ({required priority, required scheduler}) => true;
    final app = (await tester.runAsync(() async {
      final app = await device(google);
      if (started) {
        await app.read(actionsProvider).createFirstAccount();
        await app.read(settingsProvider.notifier).change((s) => s.copyWith(onboarded: true));
      }
      return app;
    }))!;
    await tester.pumpWidget(UncontrolledProviderScope(container: app, child: const ExpenseApp()));
    await settle(tester);
    return app;
  }

  /// Stops the timers of the sync and the shell before the test ends.
  Future<void> close(WidgetTester tester, ProviderContainer app) async {
    app.read(syncProvider.notifier).setActive(false);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 15));
  }

  testWidgets('one tap logs in to the entries already in the account, and logging out removes them', (tester) async {
    await usedElsewhere(tester);
    final app = await open(tester);
    expect(find.byType(HomeShell), findsNothing);
    await tap(tester, 'Continue with Google');
    expect(find.byType(HomeShell), findsOneWidget);
    expect(app.read(transactionsProvider).single.amount, 1250);

    await tester.tap(find.byTooltip('Settings'));
    await settle(tester);
    expect(find.text('john@example.com'), findsOneWidget);
    await tap(tester, 'Log out');
    await tap(tester, 'Log out');
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.byType(Onboarding), findsOneWidget);
    expect(app.read(transactionsProvider), isEmpty);
    expect(google.files, isNotEmpty);

    await tap(tester, 'Continue with Google');
    expect(app.read(transactionsProvider).single.amount, 1250);
    await close(tester, app);
  });

  testWidgets('someone new is asked for the currency once, after logging in', (tester) async {
    final app = await open(tester);
    await tap(tester, 'Continue with Google');
    expect(find.text('Your currency'), findsOneWidget);
    expect(find.textContaining('john@example.com'), findsOneWidget);
    await tap(tester, 'Start');
    expect(find.byType(HomeShell), findsOneWidget);
    expect(app.read(accountsProvider), hasLength(1));
    await close(tester, app);
  });

  testWidgets('without a connection it says so, and does not take the user for someone new', (tester) async {
    await usedElsewhere(tester);
    final app = await open(tester);
    // The account is found, and then the connection drops.
    google.dropAfterAbout = true;
    await tap(tester, 'Continue with Google');
    expect(find.text('Your currency'), findsNothing);
    google
      ..dropAfterAbout = false
      ..online = true;
    await tap(tester, find.text('Try again').evaluate().isEmpty ? 'Continue with Google' : 'Try again');
    expect(app.read(transactionsProvider), hasLength(1));
    expect(find.byType(HomeShell), findsOneWidget);
    await close(tester, app);
  });

  testWidgets('logging out warns before losing what is not saved yet', (tester) async {
    await usedElsewhere(tester);
    final app = await open(tester);
    await tap(tester, 'Continue with Google');
    google.online = false;
    await tester.runAsync(() => app.read(transactionsProvider.notifier).upsert(expense('b', 5)));
    await tester.tap(find.byTooltip('Settings'));
    await settle(tester);
    await tap(tester, 'Log out');
    await tap(tester, 'Log out');
    expect(find.text('Not everything is saved yet'), findsOneWidget);
    await tap(tester, 'Cancel');
    expect(app.read(transactionsProvider), hasLength(2));

    google.online = true;
    await tap(tester, 'Log out');
    await tap(tester, 'Log out');
    expect(find.byType(Onboarding), findsOneWidget);
    await tap(tester, 'Continue with Google');
    expect(app.read(transactionsProvider), hasLength(2));
    await close(tester, app);
  });

  testWidgets('entries made without an account are only added to one after asking', (tester) async {
    await usedElsewhere(tester);
    final app = await open(tester, started: true);
    await tester.runAsync(() => app.read(transactionsProvider.notifier).upsert(expense('mine', 5)));
    await settle(tester);
    expect(find.text('Log in to your account'), findsOneWidget);
    await tap(tester, 'Continue with Google');
    await tap(tester, 'Cancel');
    expect(app.read(syncProvider).isOn, isFalse);
    await tap(tester, 'Continue with Google');
    await tap(tester, 'Continue');
    expect({for (final t in app.read(transactionsProvider)) t.id}, {'a', 'mine'});
    expect(find.text('Log in to your account'), findsNothing);
    await close(tester, app);
  });

  testWidgets('after logging in, Home offers the app lock, and logging out clears it', (tester) async {
    await usedElsewhere(tester);
    phoneLock
      ..hasScreenLock = true
      ..accepts = true;
    final app = await open(tester);
    await tap(tester, 'Continue with Google');
    await tap(tester, 'Turn on');
    expect(app.read(settingsProvider).lockEnabled, isTrue);
    expect(find.text('Keep it private'), findsNothing);
    await tester.tap(find.byTooltip('Settings'));
    await settle(tester);
    await tap(tester, 'Log out');
    await tap(tester, 'Log out');
    expect(app.read(settingsProvider).lockEnabled, isFalse);
    await close(tester, app);
  });

  testWidgets('the suggestion to log in can be closed for good', (tester) async {
    final app = await open(tester, started: true);
    await tap(tester, 'Not now');
    expect(find.text('Log in to your account'), findsNothing);
    expect(app.read(settingsProvider).dismissed, ['logIn']);
    await close(tester, app);
  });
}
