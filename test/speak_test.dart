import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/state/providers.dart';
import 'package:expense_tracker/ui/app_keys.dart';
import 'package:expense_tracker/ui/theme.dart';
import 'package:expense_tracker/ui/transactions/speak.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'backup_test.dart' show addAccount, freshApp;

const _channel = MethodChannel('expense_tracker/speech');

void main() {
  /// Opens the sheet that listens. [hear] is what the phone reports.
  Future<(ProviderContainer, List<MethodCall>, Future<void> Function(String, Object))> listen(
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final app = (await tester.runAsync(() async {
      final app = await freshApp();
      await addAccount(app);
      await app.read(settingsProvider.notifier).change((s) => s.copyWith(haptics: false));
      return app;
    }))!;
    final calls = <MethodCall>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: app,
        child: MaterialApp(
          navigatorKey: rootNavigatorKey,
          scaffoldMessengerKey: messengerKey,
          theme: buildTheme(const Color(0xFFFFC533), Brightness.light),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) =>
                  TextButton(onPressed: () => addBySpeaking(context, ref), child: const Text('Speak')),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Speak'));
    await tester.pumpAndSettle();
    return (
      app,
      calls,
      (String method, Object what) async {
        await messenger.handlePlatformMessage(
          _channel.name,
          _channel.codec.encodeMethodCall(MethodCall(method, what)),
          (_) {},
        );
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pumpAndSettle();
      },
    );
  }

  testWidgets('a clear sentence is saved, from the likeliest way of hearing it', (tester) async {
    final (app, calls, report) = await listen(tester);
    expect(calls.last.method, 'start');
    expect((calls.last.arguments as Map)['expected'], contains('Lunch'));
    await report('partial', ['twelve']);
    expect(find.text('twelve'), findsOneWidget);
    await report('done', ['12 lynch', '12 lunch', '20 lunch']);
    final txn = app.read(transactionsProvider).single;
    expect((txn.amount, txn.categoryId, txn.type), (1200, 'cat_food', TxType.expense));
  });

  testWidgets('what is missing is asked for once', (tester) async {
    final (app, calls, report) = await listen(tester);
    await report('done', ['12.50']);
    expect(find.text('What was it for?'), findsOneWidget);
    expect(calls.where((c) => c.method == 'start').length, 2);
    await report('done', ['coffee']);
    final txn = app.read(transactionsProvider).single;
    expect((txn.amount, txn.categoryId), (1250, 'cat_food_coffee'));
  });

  testWidgets('words on screen count when the phone then gives up on them', (tester) async {
    final (app, _, report) = await listen(tester);
    await report('partial', ['9 coffee']);
    await report('error', 'nothing');
    expect(app.read(transactionsProvider).single.amount, 900);
  });

  testWidgets('silence says so, and nothing is saved', (tester) async {
    final (app, _, report) = await listen(tester);
    await report('error', 'nothing');
    expect(find.text('Nothing was heard'), findsOneWidget);
    expect(app.read(transactionsProvider), isEmpty);
  });
}
