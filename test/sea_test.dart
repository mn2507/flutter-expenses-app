import 'package:expense_tracker/ui/sea/sea.dart';
import 'package:expense_tracker/ui/sea/sea_look.dart';
import 'package:expense_tracker/ui/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final spent = ValueNotifier(100);

  Widget app({bool still = false}) => MaterialApp(
    theme: buildTheme(Colors.amber, Brightness.light),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: still),
      child: child!,
    ),
    home: Scaffold(
      body: ValueListenableBuilder(
        valueListenable: spent,
        builder: (context, value, _) => Sea(
          view: SeaView.flat(0.3, whaleX: 0.8),
          look: SeaLook.at(DateTime(2026, 12, 30, 10), Brightness.light),
          cheer: value,
          child: const Text('Spent'),
        ),
      ),
    ),
  );

  testWidgets('the water comes to rest, so a screen that is only read costs nothing', (tester) async {
    await tester.pumpWidget(app());
    await tester.pump(const Duration(seconds: 1));
    expect(tester.hasRunningAnimations, isTrue);
    for (var i = 0; i < 300; i++) {
      await tester.pump(const Duration(milliseconds: 33));
    }
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('it stays still for people who turned animations off', (tester) async {
    await tester.pumpWidget(app(still: true));
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('it waits under another page, and moves again once that closes', (tester) async {
    await tester.pumpWidget(app());
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 33));
    }
    expect(tester.hasRunningAnimations, isFalse);

    spent.value = 200;
    await tester.pump();
    navigator.pop();
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 33));
    }
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpAndSettle(const Duration(milliseconds: 33));
  });

  testWidgets('it stays at rest when the screen is built again with the same figures', (tester) async {
    await tester.pumpWidget(app());
    for (var i = 0; i < 300; i++) {
      await tester.pump(const Duration(milliseconds: 33));
    }
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpWidget(app());
    // The new theme takes a moment to fade in.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
  });
}
