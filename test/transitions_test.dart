import 'package:expense_tracker/ui/widgets/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pumpButton(WidgetTester tester) => tester.pumpWidget(
    const MaterialApp(
      home: Align(
        alignment: Alignment.bottomRight,
        child: GrowButton(
          color: Colors.amber,
          page: Scaffold(body: BackButton()),
          child: SizedBox(width: 120, height: 56, child: Text('Add')),
        ),
      ),
    ),
  );

  Rect shown(WidgetTester tester) {
    final clip = find.byType(ClipRRect);
    return tester.widget<ClipRRect>(clip).clipper!.getClip(tester.getSize(clip)).outerRect;
  }

  testWidgets('the page starts to grow only once its slow first frame is over', (tester) async {
    await pumpButton(tester);
    final button = tester.getRect(find.byType(GrowButton));
    await tester.tap(find.text('Add'));
    await tester.pump();

    // The first frame took 200 ms. None of the animation is skipped.
    await tester.pump(const Duration(milliseconds: 200));
    expect(shown(tester), button);
    await tester.pump(const Duration(milliseconds: 16));
    expect(shown(tester).width, inExclusiveRange(button.width, button.width + 20));

    await tester.pumpAndSettle();
    expect(shown(tester), Offset.zero & const Size(800, 600));
  });

  testWidgets('the page shrinks back into the button and is gone', (tester) async {
    await pumpButton(tester);
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsNothing);
    expect(find.text('Add'), findsOneWidget);
  });
}
