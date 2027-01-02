import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../theme.dart';

/// The stretch of time a screen is showing: a calendar period around an
/// anchor date, or a custom range.
class PeriodSelection {
  const PeriodSelection(this.period, this.anchor, [this.custom]);

  PeriodSelection.thisMonth() : this(Period.month, DateTime.now());

  final Period period;
  final DateTime anchor;
  final DateRange? custom;

  DateRange range(AppSettings s) =>
      custom ?? rangeFor(period, anchor, firstDayOfWeek: s.firstDayOfWeek, monthStartDay: s.monthStartDay);

  String label(AppSettings s) {
    final c = custom;
    if (c == null) return periodLabel(period, range(s));
    return '${shortDate(c.start)} – ${shortDate(c.end.subtract(const Duration(days: 1)))}';
  }

  /// Whether there is a period before and after this one.
  bool get canStep => custom == null && period != Period.all;

  PeriodSelection shifted(int delta) => PeriodSelection(period, shiftAnchor(period, anchor, delta));
}

/// Previous and next arrows around the period's name. Tapping the name
/// chooses another kind of period or a custom range.
class PeriodBar extends ConsumerWidget {
  const PeriodBar({super.key, required this.value, required this.onChanged});

  final PeriodSelection value;
  final ValueChanged<PeriodSelection> onChanged;

  Future<void> _pickCustom(BuildContext context, AppSettings s) async {
    final current = value.range(s);
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      useRootNavigator: true,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 10, 12, 31),
      initialDateRange: value.period == Period.all
          ? null
          : DateTimeRange(start: current.start, end: current.end.subtract(const Duration(days: 1))),
    );
    if (picked == null) return;
    onChanged(
      PeriodSelection(
        value.period,
        picked.start,
        DateRange(picked.start, DateTime(picked.end.year, picked.end.month, picked.end.day + 1)),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    return Row(
      children: [
        IconButton(
          tooltip: 'Previous',
          onPressed: value.canStep ? () => onChanged(value.shifted(-1)) : null,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Expanded(
          child: PopupMenuButton<Object>(
            tooltip: 'Change period',
            position: PopupMenuPosition.under,
            onSelected: (v) {
              if (v is Period) {
                onChanged(PeriodSelection(v, DateTime.now()));
              } else {
                _pickCustom(context, s);
              }
            },
            itemBuilder: (context) => [
              for (final p in Period.values)
                CheckedPopupMenuItem<Object>(
                  value: p,
                  checked: value.custom == null && value.period == p,
                  child: Text(p.label),
                ),
              CheckedPopupMenuItem<Object>(
                value: 'custom',
                checked: value.custom != null,
                child: const Text('Custom range'),
              ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: Text(
                        value.label(s),
                        key: ValueKey(value.label(s)),
                        style: context.text.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  Icon(Icons.arrow_drop_down_rounded, color: context.scheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: 'Next',
          onPressed: value.canStep ? () => onChanged(value.shifted(1)) : null,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }
}
