import 'dart:math';
import 'dart:typed_data';

import 'package:expense_tracker/logic/text_finder.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// How likely each pixel is text, where a bar at [angle] is drawn.
  List<double> bar(int width, int height, double length, double thick, double angle) => [
    for (var y = 0; y < height; y++)
      for (var x = 0; x < width; x++)
        () {
          final dx = x - width / 2, dy = y - height / 2;
          final u = dx * cos(angle) + dy * sin(angle), v = dy * cos(angle) - dx * sin(angle);
          return u.abs() <= length / 2 && v.abs() <= thick / 2 ? 0.9 : 0.0;
        }(),
  ];

  test('finds where text is and how it is tilted', () {
    for (final angle in [0.0, 0.2, -0.3]) {
      final [start, end, _, below] = findText(bar(200, 160, 120, 12, angle), 200, 160, 2, 2).single;
      expect(atan2(end.y - start.y, end.x - start.x), closeTo(angle, 0.05));
      // Twice as large in the picture it is read from, and a little wider.
      expect(start.distanceTo(end), closeTo(270, 6));
      expect(start.distanceTo(below), closeTo(54, 6));
    }
  });

  test('follows text that runs down, and leaves out specks', () {
    final [start, end, _, _] = findText(bar(160, 200, 120, 12, pi / 2), 160, 200, 1, 1).single;
    expect(end.y - start.y, greaterThan(100));
    expect(findText(bar(100, 100, 2, 2, 0), 100, 100, 1, 1), isEmpty);
    expect(findText([for (final v in bar(200, 160, 120, 12, 0)) v / 3], 200, 160, 1, 1), isEmpty);
  });

  test('cuts a line out upright', () {
    // Left half red, right half blue.
    final picture = Pixels(
      Uint8List.fromList([
        for (var y = 0; y < 96; y++)
          for (var x = 0; x < 960; x++) ...(x < 480 ? [255, 0, 0, 255] : [0, 0, 255, 255]),
      ]),
      960,
      96,
    );
    final corners = [const Point(0.0, 0.0), const Point(960.0, 0.0), const Point(960.0, 96.0), const Point(0.0, 96.0)];
    final (input, width) = lineInput(picture, corners);
    expect(width, 480);
    double at(int channel, int x) => input[(channel * lineHeight + 24) * width + x];
    expect([at(0, 100), at(2, 100), at(0, 400), at(2, 400)], [-1, 1, 1, -1]);
    final (turned, _) = lineInput(picture, [corners[2], corners[3], corners[0], corners[1]]);
    expect(turned[24 * width + 100], 1);
    expect(lineInput(picture, corners, stretch: 1.5).$2, 720);
  });

  test('puts letters together', () {
    final (text, sure) = lineText([0, 1, 1, 0, 1, 3, 2, 0], [1, 0.8, 1, 1, 0.6, 1, 1, 1], ['a', 'b']);
    expect(text, 'aa b');
    expect(sure, closeTo(0.85, 0.001));
  });
}
