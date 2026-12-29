import 'package:intl/intl.dart';

/// A half-open date range: [start, end).
class DateRange {
  const DateRange(this.start, this.end);

  final DateTime start;
  final DateTime end;

  bool contains(DateTime d) => !d.isBefore(start) && d.isBefore(end);

  /// Whole days in the range (rounded, so daylight-saving shifts don't matter).
  int get days => (end.difference(start).inHours / 24).round();

  /// The range of the same length immediately before this one.
  DateRange get previous => DateRange(start.subtract(end.difference(start)), start);

  @override
  bool operator ==(Object other) => other is DateRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);
}

enum Period { day, week, month, quarter, year, all }

extension PeriodLabel on Period {
  String get label => switch (this) {
    Period.day => 'Day',
    Period.week => 'Week',
    Period.month => 'Month',
    Period.quarter => 'Quarter',
    Period.year => 'Year',
    Period.all => 'All time',
  };
}

DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime today() => dayOf(DateTime.now());

bool isSameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

int daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

/// Adds [months] keeping the day of month where possible (Jan 31 + 1 month
/// gives the last day of February).
DateTime addMonths(DateTime d, int months, {int? day}) {
  final total = d.year * 12 + (d.month - 1) + months;
  final y = total ~/ 12;
  final m = total % 12 + 1;
  final wanted = day ?? d.day;
  final last = daysInMonth(y, m);
  return DateTime(y, m, wanted > last ? last : wanted, d.hour, d.minute);
}

/// Start of the week containing [d]. [firstDay] is 1 (Monday) to 7 (Sunday).
DateTime startOfWeek(DateTime d, int firstDay) {
  final day = dayOf(d);
  final diff = (day.weekday - firstDay) % 7;
  return DateTime(day.year, day.month, day.day - diff);
}

/// Start of the budgeting month containing [d], where months begin on
/// [startDay] (1 to 28).
DateTime startOfMonth(DateTime d, [int startDay = 1]) {
  if (d.day >= startDay) return DateTime(d.year, d.month, startDay);
  return DateTime(d.year, d.month - 1, startDay);
}

/// The range of [period] that contains [anchor].
DateRange rangeFor(Period period, DateTime anchor, {int firstDayOfWeek = 1, int monthStartDay = 1}) {
  final a = dayOf(anchor);
  switch (period) {
    case Period.day:
      return DateRange(a, DateTime(a.year, a.month, a.day + 1));
    case Period.week:
      final s = startOfWeek(a, firstDayOfWeek);
      return DateRange(s, DateTime(s.year, s.month, s.day + 7));
    case Period.month:
      final s = startOfMonth(a, monthStartDay);
      return DateRange(s, DateTime(s.year, s.month + 1, s.day));
    case Period.quarter:
      final q = (a.month - 1) ~/ 3;
      final s = DateTime(a.year, q * 3 + 1, 1);
      return DateRange(s, DateTime(s.year, s.month + 3, 1));
    case Period.year:
      return DateRange(DateTime(a.year, 1, 1), DateTime(a.year + 1, 1, 1));
    case Period.all:
      return DateRange(DateTime(1970), DateTime(9999));
  }
}

/// The day as `2026-06-30`, which widgets compare with their own clock.
String dayKey(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

/// Moves [anchor] by [delta] periods.
DateTime shiftAnchor(Period period, DateTime anchor, int delta) {
  switch (period) {
    case Period.day:
      return DateTime(anchor.year, anchor.month, anchor.day + delta);
    case Period.week:
      return DateTime(anchor.year, anchor.month, anchor.day + 7 * delta);
    case Period.month:
      return addMonths(anchor, delta);
    case Period.quarter:
      return addMonths(anchor, 3 * delta);
    case Period.year:
      return addMonths(anchor, 12 * delta);
    case Period.all:
      return anchor;
  }
}

String periodLabel(Period period, DateRange range) {
  final now = DateTime.now();
  switch (period) {
    case Period.day:
      return friendlyDay(range.start);
    case Period.week:
      final last = range.end.subtract(const Duration(days: 1));
      if (range.contains(now)) return 'This week';
      return '${DateFormat.MMMd().format(range.start)} – ${DateFormat.MMMd().format(last)}';
    case Period.month:
      if (range.start.day != 1) {
        final last = range.end.subtract(const Duration(days: 1));
        return '${DateFormat.MMMd().format(range.start)} – ${DateFormat.MMMd().format(last)}';
      }
      return range.start.year == now.year
          ? DateFormat.MMMM().format(range.start)
          : DateFormat.yMMMM().format(range.start);
    case Period.quarter:
      return 'Q${(range.start.month - 1) ~/ 3 + 1} ${range.start.year}';
    case Period.year:
      return '${range.start.year}';
    case Period.all:
      return 'All time';
  }
}

/// "Today", "Yesterday", "Tomorrow" or a short date.
String friendlyDay(DateTime d) {
  final t = today();
  final diff = dayOf(d).difference(t).inHours / 24;
  final days = diff.round();
  if (days == 0) return 'Today';
  if (days == -1) return 'Yesterday';
  if (days == 1) return 'Tomorrow';
  if (d.year == t.year) return DateFormat('EEE, d MMM').format(d);
  return DateFormat('EEE, d MMM y').format(d);
}

String shortDate(DateTime d) =>
    d.year == DateTime.now().year ? DateFormat.MMMd().format(d) : DateFormat.yMMMd().format(d);

String timeOfDay(DateTime d) => DateFormat.jm().format(d);

/// "in 3 days", "2 days ago", "today".
String relativeDays(DateTime d) {
  final days = (dayOf(d).difference(today()).inHours / 24).round();
  if (days == 0) return 'today';
  if (days == 1) return 'tomorrow';
  if (days == -1) return 'yesterday';
  if (days > 0) return 'in $days days';
  return '${-days} days ago';
}

DateTime? parseDate(Object? v) => v is String ? DateTime.tryParse(v) : null;
