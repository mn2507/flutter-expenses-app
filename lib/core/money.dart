import 'package:intl/intl.dart';

import 'currencies.dart';

/// All amounts in the app are stored as integers in the currency's minor unit
/// (cents for USD, whole yen for JPY) so sums and splits never drift.

final Map<String, NumberFormat> _formatters = {};

NumberFormat _formatter(Currency c, {required bool compact, required bool symbol}) {
  final locale = Intl.defaultLocale ?? 'en_US';
  final key = '${c.code}|$compact|$symbol|$locale';
  return _formatters[key] ??= compact
      ? NumberFormat.compactCurrency(
          locale: locale,
          symbol: symbol ? c.symbol : '',
          decimalDigits: 0,
        )
      : NumberFormat.currency(
          locale: locale,
          symbol: symbol ? c.symbol : '',
          decimalDigits: c.decimals,
        );
}

double toMajor(int minor, String code) => minor / currencyOf(code).scale;

int fromMajor(num major, String code) =>
    (major * currencyOf(code).scale).round();

/// Formats [minor] units of [code], for example `$1,234.50`.
///
/// [sign] prefixes positive amounts with `+`. [compact] gives `$1.2K` for
/// tight spaces such as chart axes.
String formatMoney(
  int minor,
  String code, {
  bool sign = false,
  bool compact = false,
  bool symbol = true,
}) {
  final c = currencyOf(code);
  final value = minor / c.scale;
  final useCompact = compact && value.abs() >= 10000;
  var text = _formatter(c, compact: useCompact, symbol: symbol).format(value).trim();
  if (sign && minor > 0) text = '+$text';
  return text;
}

/// Formats a plain number the way the user types it, without grouping.
String plainAmount(int minor, String code) {
  final c = currencyOf(code);
  final negative = minor < 0;
  final abs = minor.abs();
  final whole = abs ~/ c.scale;
  final frac = abs % c.scale;
  final sign = negative ? '-' : '';
  if (c.decimals == 0) return '$sign$whole';
  final fracText = frac.toString().padLeft(c.decimals, '0');
  return '$sign$whole.$fracText';
}

/// Parses user input such as `12.5`, `1,234.50` or `12,50` into minor units.
/// Returns null when the text is not a number.
int? parseMoney(String input, String code) {
  final value = parseDecimal(input);
  if (value == null) return null;
  return fromMajor(value, code);
}

/// Parses a decimal number that may use either `.` or `,` as the decimal
/// separator and the other one for grouping.
double? parseDecimal(String input) {
  var s = input.trim().replaceAll(RegExp(r'[^\d.,\-]'), '');
  if (s.isEmpty || s == '-') return null;
  final lastDot = s.lastIndexOf('.');
  final lastComma = s.lastIndexOf(',');
  if (lastDot >= 0 && lastComma >= 0) {
    // The later separator is the decimal one.
    if (lastDot > lastComma) {
      s = s.replaceAll(',', '');
    } else {
      s = s.replaceAll('.', '').replaceAll(',', '.');
    }
  } else if (lastComma >= 0) {
    final digitsAfter = s.length - lastComma - 1;
    final commaCount = ','.allMatches(s).length;
    // "1,234" is grouping; "12,5" and "12,50" are decimals.
    if (commaCount > 1 || digitsAfter == 3) {
      s = s.replaceAll(',', '');
    } else {
      s = s.replaceAll(',', '.');
    }
  } else if (lastDot >= 0) {
    final dotCount = '.'.allMatches(s).length;
    if (dotCount > 1) s = s.replaceAll('.', '');
  }
  return double.tryParse(s);
}

/// Splits [total] into [n] parts that add up exactly, giving the leftover
/// minor units to the first parts.
List<int> splitEvenly(int total, int n) {
  if (n <= 0) return const [];
  final sign = total < 0 ? -1 : 1;
  final abs = total.abs();
  final base = abs ~/ n;
  final extra = abs % n;
  return [for (var i = 0; i < n; i++) sign * (base + (i < extra ? 1 : 0))];
}

/// Splits [total] in proportion to [weights] using the largest-remainder
/// method, so the parts always add up exactly to [total].
List<int> splitByWeights(int total, List<num> weights) {
  final sum = weights.fold<double>(0, (a, b) => a + b);
  if (weights.isEmpty) return const [];
  if (sum <= 0) return List.filled(weights.length, 0);
  final sign = total < 0 ? -1 : 1;
  final abs = total.abs();
  final exact = [for (final w in weights) abs * w / sum];
  final parts = [for (final e in exact) e.floor()];
  var left = abs - parts.fold<int>(0, (a, b) => a + b);
  final order = List<int>.generate(weights.length, (i) => i)
    ..sort((a, b) {
      final c = (exact[b] - parts[b]).compareTo(exact[a] - parts[a]);
      return c != 0 ? c : a.compareTo(b);
    });
  for (var i = 0; left > 0 && i < order.length; i++, left--) {
    parts[order[i]]++;
  }
  return [for (final p in parts) sign * p];
}
