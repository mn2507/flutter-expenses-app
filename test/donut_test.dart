import 'dart:ui';

import 'package:expense_tracker/data/boot.dart';
import 'package:expense_tracker/data/db.dart';
import 'package:expense_tracker/state/providers.dart';
import 'package:expense_tracker/ui/theme.dart';
import 'package:expense_tracker/ui/reports/charts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<Offset> pump(WidgetTester tester) async {
    final container = (await tester.runAsync(() async {
      final db = await AppDb.memory();
      return ProviderContainer(
        overrides: [dbProvider.overrideWithValue(db), bootProvider.overrideWithValue(await loadBoot(db))],
      );
    }))!;
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildTheme(const Color(0xFFFFC533), Brightness.light),
          home: const Center(
            child: Donut(
              currency: 'USD',
              centerLabel: 'Spent',
              slices: [
                DonutSlice(id: 'a', label: 'Home', value: 7000, color: Color(0xFF8B5CF6)),
                DonutSlice(id: 'b', label: 'Food', value: 3000, color: Color(0xFF22C55E)),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return tester.getCenter(find.byType(Donut));
  }

  testWidgets('a tap on a slice shows it, and a second tap puts it back', (tester) async {
    final center = await pump(tester);
    await tester.tapAt(center + const Offset(85, 0));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    await tester.tapAt(center + const Offset(85, 0));
    await tester.pumpAndSettle();
    expect(find.text('Spent'), findsOneWidget);
  });

  testWidgets('pointing at a slice with the mouse shows it', (tester) async {
    final center = await pump(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(center + const Offset(-85, -20));
    await tester.pumpAndSettle();
    expect(find.text('Food'), findsOneWidget);
  });

  testWidgets('a pen that points at a slice and then taps it keeps it', (tester) async {
    final center = await pump(tester);
    final pen = await tester.createGesture(kind: PointerDeviceKind.stylus);
    await pen.addPointer(location: Offset.zero);
    await pen.moveTo(center + const Offset(85, 0));
    await tester.pump();
    await pen.down(center + const Offset(85, 0));
    await pen.up();
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
  });
}
