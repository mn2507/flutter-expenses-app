import 'dart:math' as math;
import 'dart:typed_data';

// The arithmetic around the models that read text (lib/services/ocr.dart):
// turning a photo into what they take in, and what they give back into lines
// of text. It follows PaddleOCR, which the models come from.

typedef Corner = math.Point<double>;

/// A picture, with four bytes for every pixel: red, green, blue and opacity.
class Pixels {
  const Pixels(this.rgba, this.width, this.height);

  final Uint8List rgba;
  final int width, height;
}

/// A whole picture as the model that finds text takes it in.
Float32List pictureInput(Pixels picture) {
  final size = picture.width * picture.height;
  final out = Float32List(size * 3);
  const mean = [0.485, 0.456, 0.406], spread = [0.229, 0.224, 0.225];
  for (var c = 0; c < 3; c++) {
    for (var i = 0; i < size; i++) {
      // Blue comes first.
      out[c * size + i] = (picture.rgba[i * 4 + 2 - c] / 255 - mean[c]) / spread[c];
    }
  }
  return out;
}

/// The corners of every piece of text, from where it starts and around
/// clockwise, given how likely each pixel is text. They are scaled by [scaleX]
/// and [scaleY] to the picture they will be read from.
List<List<Corner>> findText(List<double> likely, int width, int height, double scaleX, double scaleY) {
  final seen = Uint8List(width * height);
  final boxes = <List<Corner>>[];
  for (var start = 0; start < seen.length; start++) {
    if (seen[start] == 1 || likely[start] <= 0.2) continue;
    // All pixels connected to this one.
    final patch = [start];
    seen[start] = 1;
    var sum = 0.0;
    final edge = <Corner>[];
    for (var i = 0; i < patch.length; i++) {
      final at = patch[i], x = at % width, y = at ~/ width;
      sum += likely[at];
      var inside = true;
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          final nx = x + dx, ny = y + dy;
          if (nx < 0 || ny < 0 || nx >= width || ny >= height || likely[ny * width + nx] <= 0.2) {
            inside = false;
          } else if (seen[ny * width + nx] == 0) {
            seen[ny * width + nx] = 1;
            patch.add(ny * width + nx);
          }
        }
      }
      if (!inside) edge.add(Corner(x.toDouble(), y.toDouble()));
    }
    if (sum / patch.length < 0.45) continue;
    final box = _tightestBox(edge);
    if (box == null) continue;
    boxes.add([for (final c in box) Corner(c.x * scaleX, c.y * scaleY)]);
  }
  return boxes;
}

/// The smallest box at any angle around [points], a little wider, as the model
/// marks only the middle of a line. Null when it is too thin for text.
List<Corner>? _tightestBox(List<Corner> points) {
  final hull = _outline(points);
  if (hull.length < 3) return null;
  var least = double.infinity;
  List<Corner>? best;
  for (var i = 0; i < hull.length; i++) {
    // One side of it always lies along the outline.
    final side = hull[(i + 1) % hull.length] - hull[i];
    final along = side * (1 / side.magnitude), across = Corner(-along.y, along.x);
    var (l, r, t, b) = (double.infinity, double.negativeInfinity, double.infinity, double.negativeInfinity);
    for (final p in hull) {
      final u = p.x * along.x + p.y * along.y, v = p.x * across.x + p.y * across.y;
      (l, r, t, b) = (math.min(l, u), math.max(r, u), math.min(t, v), math.max(b, v));
    }
    final w = r - l, h = b - t;
    if (w * h >= least) continue;
    least = w * h;
    if (math.min(w, h) < 3) {
      best = null;
      continue;
    }
    final more = w * h * 1.4 / (2 * (w + h));
    Corner at(double u, double v) => along * u + across * v;
    best = [at(l - more, t - more), at(r + more, t - more), at(r + more, b + more), at(l - more, b + more)];
  }
  if (best == null) return null;
  // From the top left.
  Corner most(double Function(Corner) of) => best!.reduce((a, b) => of(a) >= of(b) ? a : b);
  final ordered = [most((c) => -c.x - c.y), most((c) => c.x - c.y), most((c) => c.x + c.y), most((c) => c.y - c.x)];
  // Text on a photo taken sideways runs down.
  final wide = ordered[0].distanceTo(ordered[1]), high = ordered[0].distanceTo(ordered[3]);
  return high > wide * 1.5 ? [...ordered.skip(1), ordered[0]] : ordered;
}

/// The corners of the smallest shape without dents around [points].
List<Corner> _outline(List<Corner> points) {
  final sorted = [...points]..sort((a, b) => a.x == b.x ? a.y.compareTo(b.y) : a.x.compareTo(b.x));
  List<Corner> half(Iterable<Corner> points) {
    final out = <Corner>[];
    for (final p in points) {
      while (out.length > 1) {
        final a = out[out.length - 2], b = out.last;
        if ((b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x) > 0) break;
        out.removeLast();
      }
      out.add(p);
    }
    return out..removeLast();
  }

  return sorted.length < 3 ? sorted : [...half(sorted), ...half(sorted.reversed)];
}

/// How high the models that read want a line.
const lineHeight = 48;

/// The text between [corners], upright, as the models that read take it in, and
/// how wide that is. Writing that is close together is read better [stretch]ed.
(Float32List, int) lineInput(Pixels picture, List<Corner> corners, {double stretch = 1}) {
  final [start, end, _, below] = corners;
  final high = math.max(start.distanceTo(below), 1.0);
  final wide = (lineHeight * start.distanceTo(end) / high * stretch).round().clamp(16, 3200);
  final width = math.max(wide, 320), size = width * lineHeight;
  final out = Float32List(size * 3);
  final right = (end - start) * (1 / wide), down = (below - start) * (1 / lineHeight);
  // In a large photo several pixels make up one.
  final n = (high / lineHeight / 1.5).ceil().clamp(1, 3);
  for (var y = 0; y < lineHeight; y++) {
    for (var x = 0; x < wide; x++) {
      var r = 0.0, g = 0.0, b = 0.0;
      for (var k = 0; k < n * n; k++) {
        final u = x + (k % n + 0.5) / n, v = y + (k ~/ n + 0.5) / n;
        final px = (start.x + right.x * u + down.x * v - 0.5).clamp(0.0, picture.width - 1.001);
        final py = (start.y + right.y * u + down.y * v - 0.5).clamp(0.0, picture.height - 1.001);
        final x0 = px.toInt(), y0 = py.toInt();
        final fx = px - x0, fy = py - y0;
        final a = (y0 * picture.width + x0) * 4, c = a + picture.width * 4;
        double mix(int i) =>
            (picture.rgba[a + i] * (1 - fx) + picture.rgba[a + 4 + i] * fx) * (1 - fy) +
            (picture.rgba[c + i] * (1 - fx) + picture.rgba[c + 4 + i] * fx) * fy;
        r += mix(0);
        g += mix(1);
        b += mix(2);
      }
      final i = y * width + x, scale = 1 / (127.5 * n * n);
      out[i] = b * scale - 1;
      out[size + i] = g * scale - 1;
      out[size * 2 + i] = r * scale - 1;
    }
  }
  return (out, width);
}

/// What a line says and how sure that is, from the [best] letter at each step
/// along it. Nought stands for no letter, and the same one twice in a row for
/// a wide one.
(String, double) lineText(List<int> best, List<double> sure, List<String> letters) {
  final text = StringBuffer();
  var sum = 0.0, count = 0;
  for (var i = 0; i < best.length; i++) {
    if (best[i] == 0 || (i > 0 && best[i] == best[i - 1])) continue;
    text.write(best[i] <= letters.length ? letters[best[i] - 1] : ' ');
    sum += sure[i];
    count++;
  }
  return (text.toString().trim(), count == 0 ? 0 : sum / count);
}
