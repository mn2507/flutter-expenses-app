import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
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

/// A ring chart. Touching a slice shows its name and amount in the middle.
class Donut extends ConsumerStatefulWidget {
  const Donut({super.key, required this.slices, required this.currency, this.size = 200, this.centerLabel = 'Total'});

  final List<DonutSlice> slices;
  final String currency;
  final double size;
  final String centerLabel;

  @override
  ConsumerState<Donut> createState() => _DonutState();
}

class _DonutState extends ConsumerState<Donut> {
  int? _touched;

  @override
  Widget build(BuildContext context) {
    final slices = widget.slices;
    final total = slices.fold<int>(0, (a, s) => a + s.value);
    final touched = _touched != null && _touched! < slices.length ? slices[_touched!] : null;
    final ring = widget.size * 0.15;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          PieChart(
            PieChartData(
              startDegreeOffset: -90,
              sectionsSpace: slices.length > 1 ? 2 : 0,
              centerSpaceRadius: widget.size * 0.5 - ring * 1.35,
              pieTouchData: PieTouchData(
                touchCallback: (event, response) {
                  final index = response?.touchedSection?.touchedSectionIndex ?? -1;
                  final next = event.isInterestedForInteractions && index >= 0 ? index : null;
                  if (next != _touched) setState(() => _touched = next);
                },
              ),
              sections: total == 0
                  ? [
                      PieChartSectionData(
                        value: 1,
                        color: context.scheme.surfaceContainerHighest,
                        radius: ring,
                        showTitle: false,
                      ),
                    ]
                  : [
                      for (final (i, s) in slices.indexed)
                        PieChartSectionData(
                          value: s.value.toDouble(),
                          color: s.color,
                          radius: i == _touched ? ring * 1.3 : ring,
                          showTitle: false,
                        ),
                    ],
            ),
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic,
          ),
          IgnorePointer(
            child: SizedBox(
              width: widget.size * 0.56,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    touched?.label ?? widget.centerLabel,
                    style: context.text.labelMedium?.copyWith(color: context.scheme.onSurfaceVariant),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  FittedBox(
                    child: MoneyText(
                      touched?.value ?? total,
                      widget.currency,
                      style: context.text.titleLarge,
                      compact: true,
                    ),
                  ),
                  if (touched != null && total > 0)
                    Text(
                      '${(touched.value * 100 / total).round()}%',
                      style: context.text.labelMedium?.copyWith(color: touched.color),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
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
  const CashFlowBars({super.key, required this.buckets, required this.grain, required this.currency});

  final List<Bucket> buckets;
  final Grain grain;
  final String currency;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(settingsProvider.select((s) => s.hideAmounts));
    var top = 0.0;
    for (final b in buckets) {
      top = math.max(top, math.max(b.income, b.expense).toDouble());
    }
    final step = _niceStep(top);
    final labels = bucketLabels(buckets, grain);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = ((constraints.maxWidth - 50) / (buckets.length * 2.8)).clamp(2.0, 12.0);
        BarChartRodData rod(int value, Color color) => BarChartRodData(
          toY: value.toDouble(),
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
                  '${labels[group.x]}\n${rodIndex == 0 ? 'In' : 'Out'} ${formatMoney(rod.toY.round(), currency)}',
                  TextStyle(color: context.scheme.onInverseSurface, fontWeight: FontWeight.w600, fontSize: 12),
                ),
              ),
            ),
            barGroups: [
              for (final (i, b) in buckets.indexed)
                BarChartGroupData(
                  x: i,
                  barsSpace: 2,
                  barRods: [rod(b.income, context.colors.income), rod(b.expense, context.colors.expense)],
                ),
            ],
          ),
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
        );
      },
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

    LineChartBarData line(List<int> data, {required bool main}) => LineChartBarData(
      spots: [for (final (i, v) in data.indexed) FlSpot(i.toDouble(), v.toDouble())],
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

    return LineChart(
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
        lineBarsData: [line(values, main: true), if (compare != null) line(compare!, main: false)],
      ),
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
    );
  }
}
