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

  math.Point<double> get center => corners.reduce((a, b) => a + b) * (1 / corners.length);

  /// Whether [p] is inside the box around it.
  bool covers(math.Point<double> p) =>
      p.x >= corners.map((c) => c.x).reduce(math.min) &&
      p.x <= corners.map((c) => c.x).reduce(math.max) &&
      p.y >= corners.map((c) => c.y).reduce(math.min) &&
      p.y <= corners.map((c) => c.y).reduce(math.max);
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

/// Scripts that a reader for Latin letters can't read.
enum OcrScript {
  chinese(r'[\u4E00-\u9FFF\u3400-\u4DBF]'),
  japanese(r'[\u3040-\u30FF]'),
  korean(r'[\uAC00-\uD7AF]'),
  devanagari(r'[\u0900-\u097F]'),
  tamil(r'[\u0B80-\u0BFF]');

  const OcrScript(this.letters);

  final String letters;
}

/// Puts together what the readers for several scripts saw on the same photo.
/// Every reader knows Latin letters, and sees something in all others, so the
/// text in another script only counts where its own reader found enough of it.
List<OcrPiece> mergeScripts(List<OcrPiece> latin, Map<OcrScript, List<OcrPiece>> others) {
  OcrScript? script;
  var most = 0;
  for (final e in others.entries) {
    final own = RegExp(e.key.letters);
    final pieces = [
      for (final p in e.value)
        if (p.confidence >= 0.4 && own.hasMatch(p.text)) p,
    ];
    var count = 0;
    for (final p in pieces) {
      count += own.allMatches(p.text).length;
      // Japanese is written with Chinese characters as well, but never only.
      if (e.key == OcrScript.japanese) count += RegExp(OcrScript.chinese.letters).allMatches(p.text).length * 2;
    }
    if (pieces.length < 2 || count < 5 || count <= most) continue;
    (script, most) = (e.key, count);
  }
  if (script == null) return latin;
  final own = RegExp(script == OcrScript.japanese ? '${script.letters}|${OcrScript.chinese.letters}' : script.letters);
  final read = [
    for (final p in others[script]!)
      if (own.hasMatch(p.text)) p,
  ];
  return [
    ...read,
    for (final p in latin)
      if (!read.any((r) => r.covers(p.center) || p.covers(r.center))) p,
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
