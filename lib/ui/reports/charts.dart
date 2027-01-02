import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/currencies.dart';
import '../../core/money.dart';
import '../../logic/ledger.dart';
import '../../state/providers.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// A short axis label such as 1.2K for an amount in minor units.
String _axisMoney(double minor, String currency) => NumberFormat.compact().format(minor / currencyOf(currency).scale);

/// A rounded step that gives about four grid lines up to [max].
double _niceStep(double max) {
  if (max <= 0) return 1;
  final rough = max / 4;
  final magnitude = math.pow(10, (math.log(rough) / math.ln10).floor()).toDouble();
  final fraction = rough / magnitude;
  final nice = fraction <= 1
      ? 1
      : fraction <= 2
      ? 2
      : fraction <= 5
      ? 5
      : 10;
  return nice * magnitude;
}

class DonutSlice {
  const DonutSlice({required this.label, required this.value, required this.color, this.id});

  final String label;
  final int value;
  final Color color;
  final String? id;
}

/// A ring chart that draws itself. Tapping a slice, or pointing at it, shows
/// its name and amount in the middle.
class Donut extends ConsumerStatefulWidget {
  const Donut({super.key, required this.slices, required this.currency, this.size = 220, this.centerLabel = 'Total'});

  final List<DonutSlice> slices;
  final String currency;
  final double size;
  final String centerLabel;

  @override
  ConsumerState<Donut> createState() => _DonutState();
}

class _DonutState extends ConsumerState<Donut> with TickerProviderStateMixin {
  late final _sweep = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  late final _lift = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
  int? _chosen;

  /// Keeps the last slice while it sinks back.
  int? _lifted;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _sweep.value = 1;
    } else if (_sweep.isDismissed) {
      _sweep.forward();
    }
  }

  @override
  void didUpdateWidget(Donut old) {
    super.didUpdateWidget(old);
    final same = listEquals(
      [for (final s in old.slices) (s.id, s.value)],
      [for (final s in widget.slices) (s.id, s.value)],
    );
    if (same) return;
    _chosen = _lifted = null;
    if (!MediaQuery.disableAnimationsOf(context)) _sweep.forward(from: 0);
  }

  @override
  void dispose() {
    _sweep.dispose();
    _lift.dispose();
    super.dispose();
  }

  int? _sliceAt(Offset at) {
    final total = widget.slices.fold<int>(0, (a, s) => a + s.value);
    final from = at - Offset(widget.size / 2, widget.size / 2);
    if (total == 0 || from.distance > widget.size / 2 || from.distance < widget.size * 0.26) return null;
    var turn = (from.direction + math.pi / 2) % (2 * math.pi) / (2 * math.pi) * total;
    for (final (i, s) in widget.slices.indexed) {
      turn -= s.value;
      if (turn < 0) return i;
    }
    return null;
  }

  void _choose(int? i) {
    if (i == _chosen) return;
    setState(() {
      _chosen = i;
      if (i != null) _lifted = i;
    });
    i == null ? _lift.reverse() : _lift.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final slices = widget.slices;
    final total = slices.fold<int>(0, (a, s) => a + s.value);
    final chosen = _chosen == null ? null : slices[_chosen!];
    return MouseRegion(
      onHover: (e) => _choose(_sliceAt(e.localPosition)),
      onExit: (_) => _choose(null),
      child: GestureDetector(
        // A screen reader's tap has no place on the ring. The list below the
        // ring says the same.
        excludeFromSemantics: true,
        onTapUp: (d) {
          final i = _sliceAt(d.localPosition);
          // A mouse or a pen already chose it by pointing.
          _choose(d.kind == PointerDeviceKind.touch && i == _chosen ? null : i);
        },
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.square(widget.size),
            painter: _DonutPainter(_sweep, _lift, slices, _lifted, context.scheme.surfaceContainerHighest),
            child: SizedBox.square(
              dimension: widget.size,
              child: Center(
                child: SizedBox(
                  width: widget.size * 0.54,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: Column(
                      key: ValueKey(_chosen),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          chosen?.label ?? widget.centerLabel,
                          style: context.text.labelMedium?.copyWith(color: context.scheme.onSurfaceVariant),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        FittedBox(
                          child: MoneyText(
                            chosen?.value ?? total,
                            widget.currency,
                            style: context.text.titleLarge,
                            compact: true,
                          ),
                        ),
                        if (chosen != null && total > 0)
                          Text(
                            '${(chosen.value * 100 / total).round()}%',
                            style: context.text.labelMedium?.copyWith(color: chosen.color),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.sweep, this.lift, this.slices, this.lifted, this.empty)
    : super(repaint: Listenable.merge([sweep, lift]));

  final Animation<double> sweep;
  final Animation<double> lift;
  final List<DonutSlice> slices;
  final int? lifted;
  final Color empty;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero);
    // The chosen slice grows into the margin.
    const margin = 8.0;
    final outer = size.width / 2 - margin;
    final inner = outer - size.width * 0.155;
    final total = slices.fold<int>(0, (a, s) => a + s.value);
    if (total == 0) {
      canvas.drawCircle(
        middle,
        (outer + inner) / 2,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = outer - inner
          ..color = empty,
      );
      return;
    }
    final open = Curves.easeInOutCubic.transform(sweep.value) * 2 * math.pi;
    final raised = Curves.easeOutBack.transform(lift.value);
    final gap = slices.length > 1 ? 3 / (outer + inner) : 0.0;
    var start = 0.0;
    for (final (i, s) in slices.indexed) {
      final angle = s.value / total * open;
      final from = start + math.min(gap, angle * 0.2) - math.pi / 2;
      final to = start + angle - math.min(gap, angle * 0.2) - math.pi / 2;
      start += angle;
      final grow = i == lifted ? raised : 0.0;
      canvas.drawPath(
        _slice(middle, inner - 2 * grow, outer + margin * 0.8 * grow, from, to),
        Paint()..color = lifted == null || i == lifted ? s.color : s.color.withValues(alpha: 1 - 0.6 * lift.value),
      );
    }
  }

  /// A piece of the ring with rounded corners.
  Path _slice(Offset middle, double inner, double outer, double from, double to) {
    Offset at(double radius, double angle) => middle + Offset.fromDirection(angle, radius);
    final corner = math.min(7.0, (to - from) * inner * 0.45);
    final a = corner / outer;
    final b = corner / inner;
    void curve(Path path, Offset control, Offset end) => path.quadraticBezierTo(control.dx, control.dy, end.dx, end.dy);
    final path = Path()
      ..arcTo(Rect.fromCircle(center: middle, radius: outer), from + a, math.max(0.0001, to - from - 2 * a), true);
    curve(path, at(outer, to), at(outer - corner, to));
    path.lineTo(at(inner + corner, to).dx, at(inner + corner, to).dy);
    curve(path, at(inner, to), at(inner, to - b));
    path.arcTo(Rect.fromCircle(center: middle, radius: inner), to - b, -math.max(0.0001, to - from - 2 * b), false);
    curve(path, at(inner, from), at(inner + corner, from));
    path.lineTo(at(outer - corner, from).dx, at(outer - corner, from).dy);
    curve(path, at(outer, from), at(outer, from + a));
    return path..close();
  }

  @override
  bool shouldRepaint(_DonutPainter old) => old.slices != slices || old.lifted != lifted || old.empty != empty;
}

/// Builds a chart flat first and then with its values, so that it rises.
class _Rising extends StatefulWidget {
  const _Rising({required this.builder});

  final Widget Function(BuildContext context, bool risen, Duration duration) builder;

  @override
  State<_Rising> createState() => _RisingState();
}

class _RisingState extends State<_Rising> {
  bool _risen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _risen = true);
    });
  }

  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? widget.builder(context, true, Duration.zero)
      : widget.builder(context, _risen, const Duration(milliseconds: 650));
}

FlTitlesData _titles(
  BuildContext context, {
  required String currency,
  required double step,
  required List<String> labels,
  required bool hidden,
}) {
  final style = context.text.labelSmall?.copyWith(color: context.scheme.onSurfaceVariant);
  // Show about six labels however many points there are.
  final every = math.max(1, (labels.length / 6).ceil());
  return FlTitlesData(
    topTitles: const AxisTitles(),
    rightTitles: const AxisTitles(),
    leftTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: !hidden,
        reservedSize: 42,
        interval: step,
        getTitlesWidget: (value, meta) => value == meta.max && value % step != 0
            ? const SizedBox.shrink()
            : SideTitleWidget(
                meta: meta,
                child: Text(_axisMoney(value, currency), style: style),
              ),
      ),
    ),
    bottomTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 26,
        interval: 1,
        getTitlesWidget: (value, meta) {
          final i = value.round();
          if (value != i.toDouble() || i < 0 || i >= labels.length || i % every != 0) {
            return const SizedBox.shrink();
          }
          return SideTitleWidget(
            meta: meta,
            child: Text(labels[i], style: style),
          );
        },
      ),
    ),
  );
}

FlGridData _grid(BuildContext context, double step) => FlGridData(
  drawVerticalLine: false,
  horizontalInterval: step,
  getDrawingHorizontalLine: (_) => FlLine(color: context.scheme.outlineVariant.withValues(alpha: 0.5), strokeWidth: 1),
);

/// Labels for the buckets of a chart: day numbers, week starts or months.
List<String> bucketLabels(List<Bucket> buckets, Grain grain) => [
  for (final b in buckets)
    switch (grain) {
      Grain.day => '${b.start.day}',
      Grain.week => DateFormat.MMMd().format(b.start),
      Grain.month => DateFormat.MMM().format(b.start),
    },
];

/// Income and spending side by side for each bucket.
class CashFlowBars extends ConsumerWidget {
  const CashFlowBars({
    super.key,
    required this.buckets,
    required this.grain,
    required this.currency,
    this.withIncome = true,
  });

  final List<Bucket> buckets;
  final Grain grain;
  final String currency;

  /// Otherwise only spending shows.
  final bool withIncome;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(settingsProvider.select((s) => s.hideAmounts));
    var top = 0.0;
    for (final b in buckets) {
      top = math.max(top, math.max(withIncome ? b.income : 0, b.expense).toDouble());
    }
    final step = _niceStep(top);
    final labels = bucketLabels(buckets, grain);
    return _Rising(
      builder: (context, risen, duration) => LayoutBuilder(
        builder: (context, constraints) {
          final width = ((constraints.maxWidth - 50) / (buckets.length * 2.8)).clamp(2.0, 12.0);
          BarChartRodData rod(int value, Color color) => BarChartRodData(
            toY: risen ? value.toDouble() : 0,
            color: color,
            width: width,
            borderRadius: BorderRadius.vertical(top: Radius.circular(width / 2)),
          );
          return BarChart(
            BarChartData(
              maxY: top == 0 ? 1 : (top / step).ceil() * step,
              alignment: BarChartAlignment.spaceAround,
              borderData: FlBorderData(show: false),
              gridData: _grid(context, step),
              titlesData: _titles(context, currency: currency, step: step, labels: labels, hidden: hidden),
              barTouchData: BarTouchData(
                enabled: !hidden,
                touchTooltipData: BarTouchTooltipData(
                  getTooltipColor: (_) => context.scheme.inverseSurface,
                  fitInsideHorizontally: true,
                  fitInsideVertically: true,
                  getTooltipItem: (group, _, rod, rodIndex) => BarTooltipItem(
                    '${labels[group.x]}\n${withIncome && rodIndex == 0 ? 'In' : 'Out'} ${formatMoney(rod.toY.round(), currency)}',
                    TextStyle(color: context.scheme.onInverseSurface, fontWeight: FontWeight.w600, fontSize: 12),
                  ),
                ),
              ),
              barGroups: [
                for (final (i, b) in buckets.indexed)
                  BarChartGroupData(
                    x: i,
                    barsSpace: 2,
                    barRods: [
                      if (withIncome) rod(b.income, context.colors.income),
                      rod(b.expense, context.colors.expense),
                    ],
                  ),
              ],
            ),
            duration: duration,
            curve: Curves.easeOutCubic,
          );
        },
      ),
    );
  }
}

/// A smooth line over time, optionally with a dashed line to compare with.
class ValueLine extends ConsumerWidget {
  const ValueLine({
    super.key,
    required this.values,
    required this.labels,
    required this.currency,
    required this.color,
    this.compare,
    this.name = '',
    this.compareName = '',
  });

  final List<int> values;
  final List<int>? compare;
  final List<String> labels;
  final String currency;
  final Color color;
  final String name;
  final String compareName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(settingsProvider.select((s) => s.hideAmounts));
    final all = [...values, ...?compare];
    final hi = all.fold<int>(0, math.max).toDouble();
    final lo = all.fold<int>(0, math.min).toDouble();
    final step = _niceStep(hi - lo);

    LineChartBarData line(List<int> data, {required bool main, required bool risen}) => LineChartBarData(
      spots: [for (final (i, v) in data.indexed) FlSpot(i.toDouble(), risen ? v.toDouble() : 0)],
      isCurved: true,
      preventCurveOverShooting: true,
      color: main ? color : context.scheme.outline,
      barWidth: main ? 3 : 2,
      isStrokeCapRound: true,
      dashArray: main ? null : [6, 5],
      dotData: const FlDotData(show: false),
      belowBarData: BarAreaData(
        show: main,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.28), color.withValues(alpha: 0)],
        ),
      ),
    );

    return _Rising(
      builder: (context, risen, duration) => LineChart(
        LineChartData(
          minX: 0,
          maxX: math.max(1, labels.length - 1).toDouble(),
          minY: lo < 0 ? (lo / step).floor() * step : 0,
          maxY: hi <= 0 ? step : (hi / step).ceil() * step,
          borderData: FlBorderData(show: false),
          gridData: _grid(context, step),
          titlesData: _titles(context, currency: currency, step: step, labels: labels, hidden: hidden),
          lineTouchData: LineTouchData(
            enabled: !hidden,
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => context.scheme.inverseSurface,
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipItems: (spots) => [
                for (final s in spots)
                  LineTooltipItem(
                    '${s.barIndex == 0 ? name : compareName} ${formatMoney(s.y.round(), currency)}'.trim(),
                    TextStyle(
                      color: context.scheme.onInverseSurface,
                      fontWeight: s.barIndex == 0 ? FontWeight.w700 : FontWeight.w400,
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
          ),
          lineBarsData: [
            line(values, main: true, risen: risen),
            if (compare != null) line(compare!, main: false, risen: risen),
          ],
        ),
        duration: duration,
        curve: Curves.easeOutCubic,
      ),
    );
  }
}
