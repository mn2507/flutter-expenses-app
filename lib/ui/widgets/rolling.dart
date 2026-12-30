import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

/// A number whose digits roll to their new values, like a counter's. Only the
/// digits that differ move, and none is ever drawn at a new size, so it stays
/// smooth however large it is.
class RollingNumber extends StatefulWidget {
  const RollingNumber(this.parts, {super.key, required this.up});

  /// The text in pieces, each with its own style.
  final List<(String, TextStyle)> parts;

  /// Whether the number just grew. Digits then come from below.
  final bool up;

  @override
  State<RollingNumber> createState() => _RollingNumberState();
}

typedef _Glyphs = List<TextPainter?>;

class _RollingNumberState extends State<RollingNumber> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this);
  final _cache = <(String, TextStyle, TextScaler), TextPainter>{};
  _Glyphs _from = const [];
  _Glyphs _to = const [];
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _aim();
  }

  @override
  void didUpdateWidget(RollingNumber old) {
    super.didUpdateWidget(old);
    _aim();
  }

  /// One painter for each character, counted from the right, so that a longer
  /// number keeps its decimals in place.
  void _aim() {
    final scaler = MediaQuery.textScalerOf(context);
    final next = [
      for (final (text, style) in widget.parts.reversed)
        for (final c in text.characters.toList().reversed)
          _cache[(c, style, scaler)] ??= TextPainter(
            text: TextSpan(text: c, style: style),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
          )..layout(),
    ];
    if (_same(next, _to)) return;
    _from = _started ? _to : const [];
    _to = next;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
      return;
    }
    // Numbers that follow a finger have less time.
    _controller.duration = Duration(milliseconds: _controller.isAnimating ? 180 : 520);
    _controller.forward(from: 0);
  }

  static bool _same(_Glyphs a, _Glyphs b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  @override
  void dispose() {
    _controller.dispose();
    for (final p in _cache.values) {
      p.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: [for (final (text, _) in widget.parts) text].join(),
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size(_to.fold(0, (sum, p) => sum + p!.width), _to.fold(0, (most, p) => math.max(most, p!.height))),
        painter: _RollPainter(_controller, _from, _to, widget.up),
      ),
    ),
  );
}

class _RollPainter extends CustomPainter {
  _RollPainter(this.animation, this.from, this.to, this.up) : super(repaint: animation);

  final Animation<double> animation;
  final _Glyphs from;
  final _Glyphs to;
  final bool up;

  @override
  void paint(Canvas canvas, Size size) {
    final baseline = [
      ...from,
      ...to,
    ].fold(0.0, (most, p) => math.max(most, p!.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
    void draw(TextPainter p, double x, double y) =>
        p.paint(canvas, Offset(x, y + baseline - p.computeDistanceToActualBaseline(TextBaseline.alphabetic)));

    final count = math.max(from.length, to.length);
    // Each place starts a little after the one to its right.
    double progress(int i) {
      final start = 0.35 * i / math.max(count, 1);
      return Curves.easeOutCubic.transform(((animation.value - start) / 0.65).clamp(0.0, 1.0));
    }

    final places = [
      for (var i = 0; i < count; i++) (i < from.length ? from[i] : null, i < to.length ? to[i] : null, progress(i)),
    ];
    final widths = [
      for (final (a, b, t) in places) lerpDouble(a?.width ?? (from.isEmpty ? b!.width : 0), b?.width ?? 0, t)!,
    ];
    var x = widths.fold(0.0, (sum, w) => sum + w);
    final clip = animation.value < 1;
    if (clip) {
      canvas
        ..save()
        ..clipRect(Rect.fromLTRB(-4, size.height * 0.06, math.max(size.width, x) + 4, size.height * 0.98));
    }
    for (final (i, (a, b, t)) in places.indexed) {
      x -= widths[i];
      if (identical(a, b)) {
        draw(b!, x, 0);
        continue;
      }
      final way = size.height * (up ? 1 : -1);
      if (a != null && t < 1) draw(a, x, -way * t);
      if (b != null) draw(b, x, way * (1 - t));
    }
    if (clip) canvas.restore();
  }

  @override
  bool shouldRepaint(_RollPainter old) => old.from != from || old.to != to;
}
