part of 'receipt_parser.dart';

/// A piece of recognized text with its position on the photo.
class OcrLine {
  const OcrLine(this.text, this.left, this.top, this.right, this.bottom, {this.slope = 0});

  final String text;
  final double left, top, right, bottom;

  /// How much the line still falls for each step to the right, once the photo
  /// as a whole is straight: paper curls, and is seen at an angle.
  final double slope;

  double get centerY => (top + bottom) / 2;
  double get height => bottom - top;
  double get width => right - left;
}

/// Recognized text with its four corners, from where the text starts and around
/// clockwise.
class OcrPiece {
  const OcrPiece(this.text, this.corners, {this.confidence = 1});

  final String text;
  final List<math.Point<double>> corners;
  final double confidence;
}

/// Turns what was read on a photo taken at an angle, or even sideways, so that
/// its lines run from left to right.
List<OcrLine> straighten(List<OcrPiece> pieces) {
  math.Point<double> along(OcrPiece p) => p.corners[1] - p.corners[0];
  // Long lines tell the angle best.
  final byLength = [
    for (final p in pieces)
      if (p.corners.length == 4) p,
  ]..sort((a, b) => along(b).magnitude.compareTo(along(a).magnitude));
  if (byLength.isEmpty) return const [];
  final angles = [for (final p in byLength.take((byLength.length / 2).ceil())) math.atan2(along(p).y, along(p).x)]
    ..sort();
  final angle = angles[angles.length ~/ 2];
  final cos = math.cos(-angle), sin = math.sin(-angle);
  return [
    for (final p in byLength)
      () {
        final c = [for (final q in p.corners) math.Point(q.x * cos - q.y * sin, q.x * sin + q.y * cos)];
        final width = (c[1].x - c[0].x + c[2].x - c[3].x) / 2;
        final height = ((c[3].y - c[0].y) + (c[2].y - c[1].y)) / 2;
        final y = c.map((q) => q.y).reduce((a, b) => a + b) / 4;
        final x = c.map((q) => q.x).reduce((a, b) => a + b) / 4;
        final fall = (c[1].y - c[0].y + c[2].y - c[3].y) / 2;
        return OcrLine(
          p.text,
          x - width.abs() / 2,
          y - height.abs() / 2,
          x + width.abs() / 2,
          y + height.abs() / 2,
          slope: width.abs() < height.abs() * 2 ? 0 : (fall / width).clamp(-0.2, 0.2),
        );
      }(),
  ];
}

/// Rebuilds the rows of a receipt from text fragments. Text recognition
/// often returns item names and prices as separate fragments; grouping the
/// fragments that sit on the same line puts each price back next to its item.
String rowsFromLines(List<OcrLine> lines) {
  if (lines.isEmpty) return '';
  final heights = [for (final l in lines) l.height]..sort();
  final tolerance = heights[heights.length ~/ 2] * 0.6;
  final level = _levels(lines);

  // From left to right, each piece goes behind the one it is level with.
  final rows = <List<OcrLine>>[];
  for (final line in [...lines]..sort((a, b) => a.left.compareTo(b.left))) {
    List<OcrLine>? best;
    var least = tolerance;
    for (final row in rows) {
      final last = row.last;
      if (line.left < last.right - math.min(line.width, last.width) * 0.5) continue;
      final off = (level(line) - level(last)).abs();
      if (off <= least) (best, least) = (row, off);
    }
    best == null ? rows.add([line]) : best.add(line);
  }
  rows.sort((a, b) => level(a.first).compareTo(level(b.first)));
  return rows.map((row) => row.map((l) => l.text.trim()).join('   ')).join('\n');
}

/// Where the row of a piece is at the left edge of the photo. On a photo taken
/// at an angle, rows further down fall more or less than the ones above, so how
/// much they fall is a straight line through what all pieces say. One piece
/// alone is too short to tell, and the longest know best.
double Function(OcrLine) _levels(List<OcrLine> lines) {
  final left = lines.map((l) => l.left).reduce(math.min);
  double weight(OcrLine l) => l.slope == 0 ? l.width * l.width / 4 : l.width * l.width;
  final all = lines.fold(0.0, (sum, l) => sum + weight(l));
  if (all == 0 || lines.every((l) => l.slope == 0)) return (l) => l.centerY;
  double mean(double Function(OcrLine) of) => lines.fold(0.0, (sum, l) => sum + weight(l) * of(l)) / all;
  final slope = mean((l) => l.slope), y = mean((l) => l.centerY);
  final height = lines.map((l) => l.bottom).reduce(math.max) - lines.map((l) => l.top).reduce(math.min);
  // The last part keeps it at no change where there are only a few pieces.
  final change =
      mean((l) => (l.centerY - y) * (l.slope - slope)) /
      (mean((l) => (l.centerY - y) * (l.centerY - y)) + height * height / 50);
  return (l) {
    final x = (l.left + l.right) / 2 - left;
    return (l.centerY - (slope - change * y) * x) / (1 + change * x);
  };
}
