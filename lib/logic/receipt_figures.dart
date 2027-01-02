part of 'receipt_parser.dart';

// Which figure on a receipt is the total, and what was bought. Receipts print
// many totals: before tax, of the tax, of the items. So every figure that could
// be it is weighed by its label and by whether the others add up to it.

/// What a label says about the figure beside it. All that match count.
final _totalLabels = <RegExp, double>{
  RegExp(r'total|\btot\b'): 4,
  RegExp(r'\b(?:amount|amt|balance) (?:due|payable|to pay)|to (?:be )?pa(?:y|id)\b|^(?:balance )?due\b'): 5,
  RegExp(
    r'grand total|(?:total|nett?) (?:due|payable|amount|amt|sales?)|nett? total|total (?:to pay|ttc)|(?:invoice|bill) total',
  ): 1.5,
  RegExp(r'total.*(?:\bround(?:ed|ing)?\b)|round(?:ed|ing)? total|after round'): 1.5,
  RegExp(r'total.*\binc(?:l|\b)'): 0.5,
  RegExp(r'sub[ -]?total|item total|net amount'): -3,
  RegExp(r'\bexc(?:l|\b)|before|without'): -2.5,
  RegExp(r'\b(?:qty|quantity|items?|pcs)\b'): -3,
  RegExp(
    r'total (?:\w+ )?(?:gst|tax|sst|vat|disc|saving|saved|rounding|point)|(?:gst|tax|sst|vat|discount|savings) total'
    r'|total includ|points',
  ): -4,
  RegExp(r'total (?:\w+ )?(?:due|payable|to pay)'): 1.5,
  RegExp(r'cash|tender|change|suppl|%[^a-z]*$|taxable'): -3,
};

final _taxSummary = RegExp(r'(?:gst|tax|sst|vat).{0,12}(?:summary|analysis|code|rate)|summary');
final _paidLine = RegExp(
  r'\b(?:cash|tender(?:ed)?|paid|payment|received|visa|master(?:card)?|amex|debit|credit|card|e-?wallet|tng|qr)\b',
);
final _roundLine = RegExp(r'\bround');
final _changeLine = RegExp(r'\b(?:change)\b');

/// The prices on [line] with where they stand. Where money has decimals, only
/// numbers that show them, so that quantities and codes stay out.
List<(RegExpMatch, int)> _prices(String line, String currency) {
  final decimals = _shownDecimals(currency);
  final strict = decimals == 0
      ? RegExp(r'^-?\d{1,3}(?:[.,]\d{3})+(?:[.,]\d{2})?$|^-?\d{3,7}$|^0$')
      : RegExp('[.,]\\d{$decimals}\$');
  // Small sums without decimals look like any other number.
  final marked = RegExp(decimals == 0 ? r'(?:[¥₩₫]|Rp\.?)\s?$' : r'(?:[€£₹$]|\b(?:RM|Rs)\.?)\s?$');
  return [
    for (final m in _money.allMatches(line))
      if ((strict.hasMatch(m[0]!) || marked.hasMatch(line.substring(0, m.start))) &&
          m[0]!.replaceAll(RegExp(r'\D'), '').length <= 10 &&
          // No percentage, and no size such as 1.25L. Tax codes do follow.
          !RegExp(r'^\s?%|^(?!(?:SR|ZR|[SZTEN])(?![a-zA-Z]))[a-zA-Z]').hasMatch(line.substring(m.end)) &&
          !(m.end < line.length && '/:-'.contains(line[m.end]) && RegExp(r'^.\d').hasMatch(line.substring(m.end))))
        if (_number(m[0]!, decimals) case final v?) (m, fromMajor(v, currency)),
  ];
}

/// The prices on every line. Written by hand, sums often have no cents, as in
/// "Teh ais 5" or "25/-", so where no line has any, whole numbers count.
List<List<(RegExpMatch, int)>> _allPrices(List<String> lines, String currency) {
  final prices = [for (final l in lines) _prices(l, currency)];
  if (_shownDecimals(currency) == 0 ||
      prices.any((p) => p.isNotEmpty && p.last.$1[0]!.contains(RegExp(r'[.,]\d\d$')))) {
    return prices;
  }
  final whole = RegExp(r'(?<![\d.,/:-])(?:[1-9]\d{0,3}|[1-9]\d{0,2}(?:,\d{3})+)(?=\s*(?:/[-=]|[.=]?-+|=)?\s*$)');
  return [
    for (final (i, l) in lines.indexed)
      prices[i].isNotEmpty
          ? prices[i]
          : [for (final m in whole.allMatches(l)) (m, fromMajor(double.parse(m[0]!.replaceAll(',', '')), currency))],
  ];
}

/// The total, and what else it could be unless the figures prove it.
(int?, List<int>) _total(
  List<String> lines,
  List<String> lower,
  String currency, {
  required int itemsTotal,
  required int? subtotal,
  required List<int> parts,
}) {
  final prices = _allPrices(lines, currency);
  bool bare(int i) => !RegExp(r'[a-zA-Z]{3,}').hasMatch(lines[i]);

  /// The figure belonging to the label on line [i]: beside it, else below it.
  int? figure(int i) {
    for (var j = i; j < lines.length && j <= i + 2; j++) {
      if (j > i && !bare(j)) return null;
      if (prices[j].isNotEmpty) return prices[j].last.$2;
    }
    return null;
  }

  final paid = <int>{};
  final change = <int>{};
  final rounding = <int>{};
  for (var i = 0; i < lines.length; i++) {
    final v = figure(i);
    if (v == null) continue;
    if (lower[i].contains(_roundLine) &&
        v.abs() < fromMajor(_shownDecimals(currency) == 0 ? 1000 : 1, currency) &&
        !lower[i].contains('total')) {
      rounding.addAll([v.abs(), -v.abs()]);
    }
    if (lower[i].contains('total')) continue;
    if (_changeLine.hasMatch(lower[i])) {
      change.add(v.abs());
    } else if (_paidLine.hasMatch(lower[i])) {
      paid.add(v.abs());
    }
  }
  rounding.remove(0);

  // Cash less change, where something was given back.
  final spent = {
    for (final p in paid)
      for (final c in change)
        if (c > 0 && p > c) p - c,
  };
  // What the parts of the bill come to, with and without each of them.
  var sums = {
    for (final base in [?subtotal, if (itemsTotal > 0) itemsTotal]) base: 0,
  };
  for (final part in parts) {
    sums = {...sums, for (final e in sums.entries) e.key + part: e.value + 1};
  }

  final scores = <int, double>{};
  final places = <int, int>{};
  void offer(int v, double score, int line) {
    if (v <= 0) return;
    if (line >= (places[v] ?? 0)) places[v] = line;
    if (score > (scores[v] ?? double.negativeInfinity)) scores[v] = score;
  }

  final summary = lower.indexWhere(_taxSummary.hasMatch);
  for (var i = 0; i < lines.length; i++) {
    var label = 0.0;
    for (final e in _totalLabels.entries) {
      if (e.key.hasMatch(lower[i])) label += e.value;
    }
    // "Rounding 45.35" is what the total was rounded to.
    if (label == 0 && lower[i].contains(_roundLine) && (figure(i) ?? 0) >= fromMajor(1, currency)) label = 4;
    if (label <= 0) continue;
    // Totals come after what they add up.
    label += i / lines.length;
    if (summary >= 0 && i > summary) label -= 4;
    final v = figure(i);
    if (v != null) {
      offer(v, label, i);
    } else if (i > 0 && bare(i - 1) && prices[i - 1].isNotEmpty) {
      offer(prices[i - 1].last.$2, label - 1.5, i);
    }
  }
  final printed = <int, int>{};
  for (final p in prices) {
    for (final v in {for (final (_, v) in p) v.abs()}) {
      printed[v] = (printed[v] ?? 0) + 1;
    }
  }
  for (final v in {...spent, ...paid}) {
    if (spent.contains(v) ? printed.containsKey(v) : (printed[v] ?? 0) > 1) offer(v, 0.5, 0);
  }
  for (final MapEntry(key: v, value: count) in sums.entries) {
    if (count > 0 && printed.containsKey(v)) offer(v, 0.5, 0);
  }

  // Under a list without a word beside it, as on a handwritten bill.
  if (scores.isEmpty) {
    final priced = [
      for (final (i, p) in prices.indexed)
        if (p.isNotEmpty) i,
    ];
    final last = priced.lastOrNull;
    if (last != null && priced.length > 2 && prices[last].length == 1 && bare(last)) {
      final v = prices[last].single.$2;
      var sum = 0;
      for (final i in priced.reversed.skip(1)) {
        sum += prices[i].last.$2;
        if (sum == v) sums[v] = 1;
      }
      // One of the others may have been misread.
      if (sums[v] == 1 || priced.every((i) => i == last || prices[i].last.$2 < v)) {
        offer(v, 3, last);
        offer(itemsTotal, 1, 0);
      }
    }
  }

  bool proven(int v) =>
      spent.contains(v) ||
      // Where tax comes on top, the sum before it is not it.
      (v != subtotal || parts.every((p) => p <= 0)) &&
          ((sums[v] ?? 0) > 0 ||
              (itemsTotal > 0 && (itemsTotal - v).abs() <= 5) ||
              rounding.any((r) => (sums[v - r] ?? 0) > 0));
  final ranked = [
    for (final MapEntry(key: v, value: label) in scores.entries)
      (
        v,
        label +
            (spent.contains(v) ? 4 : 0) +
            (paid.contains(v) ? 2 : 0) +
            ((sums[v] ?? 0) > 0 ? 2 : 0) +
            (itemsTotal > 0 && (itemsTotal - v).abs() <= 5 ? 1.5 : 0) +
            (rounding.any((r) => (places[v - r] ?? places[v]!) < places[v]!) ? 4 : 0) +
            0.5 * ((printed[v] ?? 1) - 1).clamp(0, 3),
      ),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
  if (ranked.isEmpty) return (null, const []);
  final best = ranked.first.$1;
  return (best, proven(best) ? const [] : [for (final (v, _) in ranked.skip(1).take(3)) v]);
}

/// The heads of the columns, such as "Qty  Description  Amount".
final _columnHead = RegExp(
  r'\b(?:qty|quantity|price|u/?p|amount|amt|desc(?:ription)?|items?|total|disc|tax|no|rm|code|rsp)\b',
);

/// Lines that end in a number but are not something that was bought. The words
/// that could also be part of a product only count before the columns' heads.
final _neverItem = RegExp(
  r'total|\bround|\b(?:tot|customer|cash|change|visa|mastercard|amex|tender\w*|payment|balance|invoice|receipt|tel|fax|www|http\w*'
  r'|gst|sst|vat|tax|tip|gratuity|member|points|cashier|pax|(?:service|serv|svc)\.? (?:charge|chg))\b|@[a-z]+\.',
);
final _maybeItem = RegExp(
  r'\b(?:card|master|debit|credit|paid|auth\w*|approval|ref|phone|thank|table|guests?|server|order|terminal|trans\w*'
  r'|date|time|no|covers|qty|price|amount|description|items)\b',
);
final _lessLine = RegExp(r'\b(?:disc(?:ount)?|promo\w*|coupon|voucher|savings?|less|minus)\b');
final _letters = RegExp(r'[a-zA-Z\u00C0-\uFFFF]');

List<LineItem> _items(List<String> lines, String currency, bool monthFirst, DateTime? now) {
  final lower = [for (final l in lines) _inEnglish(l)];
  final prices = _allPrices(lines, currency);
  // The first line with a sum ends the list.
  var end = lines.length;
  for (var i = 0; i < lines.length; i++) {
    final sum = _subtotalWords.any(lower[i].contains) || RegExp(r'\btot\b|total|amount due').hasMatch(lower[i]);
    final below = i + 1 < lines.length && prices[i + 1].isNotEmpty && !_letters.hasMatch(lines[i + 1]);
    final head = !lower[i].contains(RegExp(r'\d')) && _columnHead.allMatches(lower[i]).length >= 2;
    if ((sum && (prices[i].isNotEmpty || (below && !head))) || (i > 0 && _taxSummary.hasMatch(lower[i]) && !head)) {
      end = i;
      break;
    }
  }
  final head = [
    for (final (i, l) in lower.take(end).indexed)
      if (!l.contains(RegExp(r'\d')) && _columnHead.allMatches(l).map((m) => m[0]).toSet().length >= 2) i,
  ].firstOrNull;
  final first = head == null ? 0 : head + 1;
  final counted = head != null && RegExp(r'\b(?:qty|quantity)\b(?!.*\bprice\b)').hasMatch(lower[head]);

  /// What line [i] says apart from its figures, or null when that is no name.
  String? name(int i) {
    final p = prices[i];
    var s = p.isEmpty ? lines[i] : lines[i].substring(0, p.last.$1.start);
    s = _withoutCurrency(s.trim());
    // Columns between the name and the sum: quantity, price, discount.
    for (var before = ''; before != s;) {
      before = s;
      s = _withoutCurrency(
        s.replaceFirst(RegExp(r'(?:\s+|^)[@xX×*]?\s*-?\d[\d.,]*(?:\s*[xX×*@]\s*\d[\d.,]*)*%?\s*[xX×@*]?$'), '').trim(),
      );
    }
    // A code in front, as on "9556655864036 Badge clip".
    s = s.replaceFirst(RegExp(r'^\d{5,}\s+'), '');
    s = s.replaceFirst(RegExp(r'^(?:SR|ZRL?)\s*[:.]\s*'), '');
    s = s.replaceAll(RegExp(r'^[^a-zA-Z\u00C0-\uFFFF\d(]+|[^a-zA-Z\u00C0-\uFFFF\d)%]+$'), '');
    final letters = _letters.allMatches(s).length;
    // Tax codes.
    if (RegExp(r'^\d*\s*(?:SR|ZR|ZRL|ES|TX|OS|RM|PCS?|UNITS?|EA|NOS?)$', caseSensitive: false).hasMatch(s)) return null;
    return letters < 2 || letters < s.replaceAll(' ', '').length * 0.34 ? null : s;
  }

  bool noise(int i) =>
      _neverItem.hasMatch(lower[i]) ||
      (head == null && _maybeItem.hasMatch(lower[i])) ||
      (!lower[i].contains(RegExp(r'\d')) && _columnHead.allMatches(lower[i]).length >= 2) ||
      _findDate(lines[i], monthFirst, now) != null;

  final priced = [
    for (var i = first; i < end; i++)
      if (prices[i].isNotEmpty && !noise(i) && lines[i].substring(prices[i].last.$1.end).trim().length <= 4) i,
  ];
  // Some receipts print the name above its figures, others below.
  final numeric = [
    for (final i in priced)
      if (name(i) == null) i,
  ];
  int named(int step) => numeric.where((i) {
    final j = i + step;
    return j >= first && j < end && prices[j].isEmpty && !noise(j) && name(j) != null;
  }).length;
  final below = named(1) > named(-1);
  final used = <int>{};

  final items = <LineItem>[];
  for (final i in priced) {
    if (items.length == 80) break;
    final line = lines[i];
    final (m, value) = prices[i].last;
    final sign = line.substring(0, m.start).trimRight();
    if (value < 0 || sign.endsWith('-') || _lessLine.hasMatch(lower[i])) {
      // Money off what stands above it.
      final last = items.lastOrNull;
      final less = value.abs();
      if (last != null && less < last.amount && (value < 0 || sign.endsWith('-'))) {
        items.last = LineItem(name: last.name, amount: last.amount - less, quantity: last.quantity);
      }
      continue;
    }
    if (value == 0) continue;
    var what = name(i);
    if (what == null) {
      final near = below ? [i + 1] : [i - 1, i - 2];
      for (final j in near) {
        if (j < first || j >= end || used.contains(j) || prices[j].isNotEmpty) break;
        if (_neverItem.hasMatch(lower[j]) || _findDate(lines[j], monthFirst, now) != null) continue;
        final s = name(j);
        used.add(j);
        // Of a name and a product code, the name has the letters.
        if (s != null && _letters.allMatches(s).length > _letters.allMatches(what ?? '').length) what = s;
      }
    }
    used.add(i);
    if (what == null) continue;

    var quantity = 1.0;
    final lead = RegExp(r'^(\d{1,3})\s*[xX×@]?\s+(?=\D)').firstMatch(what);
    final trail = RegExp(r'\s+[xX×]\s*(\d{1,3})$').firstMatch(line.substring(0, m.start).trim());
    if (lead != null) {
      quantity = double.parse(lead[1]!);
      what = what.substring(lead.end);
    } else if (trail != null) {
      quantity = double.parse(trail[1]!);
    } else {
      // Two figures that multiply to the sum are a quantity and a price.
      final figures = [
        for (final n in _money.allMatches(line.substring(0, m.start))) ?_number(n[0]!, _shownDecimals(currency)),
      ];
      for (final (k, q) in figures.indexed) {
        if (q < 1 || q > 999 || q != q.truncateToDouble()) continue;
        // Under the heads "Qty  Amount" a lone number is the quantity.
        if (figures.length == 1 && counted && q < 100) quantity = q;
        if (figures.skip(k + 1).any((p) => (fromMajor(p * q, currency) - value).abs() <= 2)) quantity = q;
      }
    }
    what = what.trim();
    if (what.length < 2) continue;
    items.add(LineItem(name: _tidy(what), amount: value, quantity: quantity < 1 ? 1 : quantity));
  }
  return items;
}
