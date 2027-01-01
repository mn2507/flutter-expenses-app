import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:expense_tracker/ui/widgets/attachments.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<Uint8List> picture(int width, int height) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(Colors.teal, BlendMode.src);
  final drawn = recorder.endRecording();
  final image = await drawn.toImage(width, height);
  drawn.dispose();
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return bytes!.buffer.asUint8List();
}

void main() {
  testWidgets('a preview is unpacked small, and let go of once it is gone', (tester) async {
    final bytes = (await tester.runAsync(() => picture(1800, 2400)))!;
    Future<void> show(Widget child) => tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(home: Center(child: child)));
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e);
      }
      await tester.pump();
    });
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 3;

    await show(SizedBox.square(dimension: 72, child: Photo(bytes, size: 72)));
    final shown = tester.widget<RawImage>(find.byType(RawImage)).image!;
    expect((shown.width, shown.height), (324, 432));
    expect(imageCache.currentSizeBytes, lessThan(1000000));

    await show(Photo(bytes));
    expect(tester.widget<RawImage>(find.byType(RawImage)).image!.width, 1800);

    await show(const SizedBox());
    expect(imageCache.currentSizeBytes, 0);
    expect(imageCache.liveImageCount, 0);
  });
}
