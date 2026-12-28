import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Spending as it adds up through the month, over a dashed line for the month
/// before. The line draws itself when it appears.
class MonthPace extends StatelessWidget {
  const MonthPace({super.key, required this.values, required this.before, this.onTap});

  /// Running totals, one for each day so far.
  final List<int> values;

  /// Running totals for the whole month before. Empty when there are none.
  final List<int> before;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Spending through the month. Opens insights.',
    button: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        height: 96,
        width: double.infinity,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: MediaQuery.disableAnimationsOf(context) ? 1 : 0, end: 1),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeInOutCubic,
          builder: (context, t, _) => CustomPaint(
            painter: _PacePainter(
              values: values,
              before: before,
              progress: t,
              line: context.scheme.onSurface,
              fill: context.colors.accent,
              muted: context.scheme.outline,
              ground: context.scheme.surface,
            ),
          ),
        ),
      ),
    ),
  );
}

class _PacePainter extends CustomPainter {
  _PacePainter({
    required this.values,
    required this.before,
    required this.progress,
    required this.line,
    required this.fill,
    required this.muted,
    required this.ground,
  });

  final List<int> values;
  final List<int> before;
  final double progress;
  final Color line;
  final Color fill;
  final Color muted;
  final Color ground;

  @override
  void paint(Canvas canvas, Size size) {
    final slots = math.max(31, math.max(values.length, before.length)) - 1;
    final top = [...values, ...before, 1].reduce(math.max);
    // Room for the round end of the line.
    const edge = 8.0;
    Offset at(int day, int value) =>
        Offset(edge + (size.width - edge * 2) * day / slots, size.height - 3 - (size.height - edge * 2) * value / top);
    // Totals only ever step up, so the line does too, with softened corners.
    Path trace(List<int> list) {
      final path = Path()..moveTo(at(0, list.first).dx, at(0, list.first).dy);
      for (var i = 1; i < list.length; i++) {
        final a = at(i - 1, list[i - 1]);
        final b = at(i, list[i]);
        final mid = (a.dx + b.dx) / 2;
        path.cubicTo(mid, a.dy, mid, b.dy, b.dx, b.dy);
      }
      return path;
    }

    if (before.isNotEmpty) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = muted.withValues(alpha: 0.6);
      for (final metric in trace(before).computeMetrics()) {
        for (var d = 0.0; d < metric.length; d += 9) {
          canvas.drawPath(metric.extractPath(d, math.min(d + 4, metric.length)), paint);
        }
      }
    }

    final full = trace(values);
    final end = at(values.length - 1, values.last);
    final area = Path.from(full)
      ..lineTo(end.dx, size.height)
      ..lineTo(edge, size.height)
      ..close();
    canvas
      ..save()
      ..clipRect(Rect.fromLTWH(0, 0, edge + (end.dx - edge) * progress + 1, size.height))
      ..drawPath(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [fill.withValues(alpha: 0.55), fill.withValues(alpha: 0.05)],
          ).createShader(Offset.zero & size),
      )
      ..restore();

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = line;
    var tip = at(0, values.first);
    for (final metric in full.computeMetrics()) {
      canvas.drawPath(metric.extractPath(0, metric.length * progress), stroke);
      tip = metric.getTangentForOffset(metric.length * progress)?.position ?? tip;
    }
    canvas
      ..drawCircle(tip, 8, Paint()..color = ground)
      ..drawCircle(tip, 6, Paint()..color = line)
      ..drawCircle(tip, 3, Paint()..color = fill);
  }

  @override
  bool shouldRepaint(_PacePainter old) =>
      old.progress != progress || old.values != values || old.before != before || old.line != line || old.fill != fill;
}
