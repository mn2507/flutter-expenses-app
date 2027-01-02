import 'package:expense_tracker/data/boot.dart';
import 'package:expense_tracker/data/db.dart';
import 'package:expense_tracker/state/providers.dart';
import 'package:expense_tracker/ui/lock_gate.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth_platform_interface/local_auth_platform_interface.dart';
import 'package:material_ui/material_ui.dart';

/// Stands in for the phone's own fingerprint or screen lock prompt.
class FakePhoneLock extends LocalAuthPlatform {
  bool accepts = false;
  bool hasScreenLock = true;
  int asked = 0;

  @override
  Future<bool> authenticate({
    required String localizedReason,
    required Iterable<AuthMessages> authMessages,
    AuthenticationOptions options = const AuthenticationOptions(),
  }) async {
    asked++;
    return accepts;
  }

  @override
  Future<bool> isDeviceSupported() async => hasScreenLock;
}

void main() {
  late FakePhoneLock phone;
  final field = FocusNode();

  Future<void> open(WidgetTester tester, {bool lock = true}) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    LocalAuthPlatform.instance = phone = FakePhoneLock();
    final (db, boot) = (await tester.runAsync(() async {
      final db = await AppDb.memory();
      return (db, await loadBoot(db));
    }))!;
    final app = ProviderContainer(
      overrides: [
        dbProvider.overrideWithValue(db),
        bootProvider.overrideWithValue(
          BootData(
            records: boot.records,
            settings: boot.settings.copyWith(lockEnabled: lock),
            rates: boot.rates,
          ),
        ),
      ],
    );
    addTearDown(app.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: app,
        child: MaterialApp(
          builder: (_, child) => LockGate(child: child!),
          home: Scaffold(
            body: Column(
              children: [
                const Text('RM 100'),
                TextField(focusNode: field),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  void leave(WidgetTester tester) {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  }

  void comeBack(WidgetTester tester) {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }

  final amount = find.text('RM 100').hitTestable();

  testWidgets('stays locked until the phone accepts, and keeps the keyboard out', (tester) async {
    await open(tester);
    expect(amount, findsNothing);
    expect(appLocked, isTrue);
    field.requestFocus();
    await tester.pump();
    expect(field.hasFocus, isFalse);

    phone.accepts = true;
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(amount, findsOneWidget);
    expect(appLocked, isFalse);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('is covered as soon as it goes out of view, without asking after a short while', (tester) async {
    await open(tester);
    phone.accepts = true;
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    final asked = phone.asked;

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(amount, findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(amount, findsOneWidget);
    leave(tester);
    comeBack(tester);
    await tester.pump();
    expect(amount, findsOneWidget);
    expect(phone.asked, asked);
    debugDefaultTargetPlatformOverride = null;
  });

  test('locks again whatever was done to the clock of the phone', () {
    const short = Duration(seconds: 10), long = Duration(minutes: 5);
    expect(locksAfter(clock: short, stopwatch: short), isFalse);
    expect(locksAfter(clock: short, stopwatch: long), isTrue);
    expect(locksAfter(clock: long, stopwatch: short), isTrue);
    expect(locksAfter(clock: -long, stopwatch: short), isTrue);
  });

  testWidgets('says so when the phone no longer has a screen lock', (tester) async {
    await open(tester);
    phone.hasScreenLock = false;
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(amount, findsNothing);
    expect(find.textContaining('no longer has a screen lock'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('does nothing when the lock is off', (tester) async {
    await open(tester, lock: false);
    leave(tester);
    comeBack(tester);
    await tester.pump();
    expect(amount, findsOneWidget);
    expect(phone.asked, 0);
    debugDefaultTargetPlatformOverride = null;
  });
}
