import 'package:expense_tracker/app.dart';
import 'package:expense_tracker/data/boot.dart';
import 'package:expense_tracker/data/db.dart';
import 'package:expense_tracker/services/quick_entry.dart';
import 'package:expense_tracker/state/providers.dart';
import 'package:expense_tracker/ui/lock_gate.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth_platform_interface/local_auth_platform_interface.dart';
import 'package:material_ui/material_ui.dart';

import 'lock_test.dart' show FakePhoneLock;
import 'sync_test.dart' show expense;

void main() {
  // The font tests otherwise use is taller than the real one.
  setUpAll(() => (FontLoader('Figtree')..addFont(rootBundle.load('assets/fonts/Figtree-Regular.ttf'))).load());

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('a link from a widget or another app waits until the app is unlocked', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    tester.view.physicalSize = const Size(412, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.schedulingStrategy = ({required priority, required scheduler}) => true;
    final phone = FakePhoneLock();
    LocalAuthPlatform.instance = phone;
    final app = (await tester.runAsync(() async {
      final db = await AppDb.memory();
      final app = ProviderContainer(
        overrides: [dbProvider.overrideWithValue(db), bootProvider.overrideWithValue(await loadBoot(db))],
      );
      await app.read(transactionsProvider.notifier).upsertAll([expense('lunch', 1250), expense('tea', 300)]);
      await app.read(settingsProvider.notifier).change((s) => s.copyWith(onboarded: true, lockEnabled: true));
      return app;
    }))!;
    addTearDown(app.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: app, child: const ExpenseApp()));
    await settle(tester);
    int count() => app.read(transactionsProvider).length;
    void open(String id) => QuickEntry.pending.value = QuickEntry.parse(Uri.parse('expensetracker://repeat?id=$id'));

    expect(appLocked, isTrue);
    open('lunch');
    await settle(tester);
    expect(count(), 2);

    phone.accepts = true;
    await tester.tap(find.text('Unlock'));
    await settle(tester);
    expect(count(), 3);

    // Out of view it may be about to lock, which is only known on coming back.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    open('tea');
    await settle(tester);
    expect(count(), 3);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
    expect(count(), 4);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 15));
    debugDefaultTargetPlatformOverride = null;
  });
}
