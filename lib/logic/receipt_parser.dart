import '../core/currencies.dart';
import '../core/money.dart';
import '../data/models.dart';

part 'screenshot_parser.dart';

/// What could be read from a receipt. Every field is a best guess that the
/// user reviews before saving.
class ParsedReceipt {
  ParsedReceipt({
    this.type = TxType.expense,
    this.merchant,
    this.date,
    this.total,
    this.subtotal,
    this.tax,
    this.tip,
    this.discount,
    required this.currency,
    this.currencyDetected = false,
    this.items = const [],
    this.categoryHint,
    required this.rawText,
  });

  /// Money out or money in. Never a transfer.
  final TxType type;
  final String? merchant;
  final DateTime? date;

  /// Amounts are in minor units of [currency].
  final int? total;
  final int? subtotal;
  final int? tax;
  final int? tip;
  final int? discount;
  final String currency;

  /// False when the receipt did not name a currency and the default was used.
  final bool currencyDetected;
  final List<LineItem> items;

  /// Name of a likely category such as "Groceries", when the merchant or the
  /// text gives a clue.
  final String? categoryHint;
  final String rawText;

  /// Money moved into the user's own wallet, which is not income.
  bool get isTopUp =>
      type == TxType.income &&
      RegExp(r'\b(?:reload|top[ -]?up|cash in|tambah nilai)\b').hasMatch(rawText.toLowerCase());

  bool get isEmpty => total == null && merchant == null && items.isEmpty;
}

/// A piece of recognized text with its position on the photo.
class OcrLine {
  const OcrLine(this.text, this.left, this.top, this.right, this.bottom);

  final String text;
  final double left, top, right, bottom;

  double get centerY => (top + bottom) / 2;
  double get height => bottom - top;
}

/// Rebuilds the rows of a receipt from text fragments. Text recognition
/// often returns item names and prices as separate fragments; grouping the
/// fragments that sit on the same line puts each price back next to its item.
String rowsFromLines(List<OcrLine> lines) {
  if (lines.isEmpty) return '';
  final sorted = [...lines]..sort((a, b) => a.centerY.compareTo(b.centerY));
  final heights = [for (final l in sorted) l.height]..sort();
  final median = heights[heights.length ~/ 2];
  final tolerance = median * 0.6;

  final rows = <List<OcrLine>>[];
  for (final line in sorted) {
    if (rows.isNotEmpty) {
      final row = rows.last;
      final rowY = row.map((l) => l.centerY).reduce((a, b) => a + b) / row.length;
      if ((line.centerY - rowY).abs() <= tolerance) {
        row.add(line);
        continue;
      }
    }
    rows.add([line]);
  }
  return rows
      .map((row) {
        row.sort((a, b) => a.left.compareTo(b.left));
        return row.map((l) => l.text.trim()).join('   ');
      })
      .join('\n');
}

// A number that looks like money: 12.50, 1,234.50, 1.234,50, 12,50 or 1250.
final _money = RegExp(
  r'(?<![\d.,])-?\d{1,3}(?:[.,\s]\d{3})*(?:[.,]\d{1,3})?(?![\d])|(?<![\d.,])-?\d+(?:[.,]\d{1,3})?(?![\d])',
);

const _totalWords = [
  // Strongest first.
  [
    'grand total',
    'total due',
    'amount due',
    'balance due',
    'total payable',
    'amount payable',
    'total to pay',
    'net payable',
  ],
  ['total amount', 'net total', 'total incl', 'total (incl', 'invoice total', 'bill total', 'jumlah besar'],
  ['total', 'jumlah', 'montant', 'summe', 'gesamt', 'totale', 'importe', '合計', '合计', '总计', 'ยอดรวม'],
];

const _notTotal = [
  'subtotal',
  'sub total',
  'sub-total',
  'total tax',
  'tax total',
  'total savings',
  'total discount',
  'total items',
  'total qty',
  'total quantity',
  'item total',
  'total rounding',
  'total saved',
  'points',
];

const _subtotalWords = ['subtotal', 'sub total', 'sub-total', 'net amount', 'item total'];
const _taxWords = ['tax', 'vat', 'gst', 'sst', 'iva', 'mwst', 'tva', 'hst', 'pst'];
const _notTax = [
  'invoice',
  'reg',
  'tax id',
  'tax no',
  'gst no',
  'vat no',
  'tin',
  'incl',
  'summary',
  'taxable',
  'before tax',
  'excl',
];
const _tipWords = ['tip', 'gratuity', 'service charge', 'svc chg', 'service chg', 'svc charge', 'serv. charge'];
const _discountWords = ['discount', 'promo', 'coupon', 'voucher', 'savings', 'less'];

// Lines that end in a number but are not something that was bought.
const _notItem = [
  'cash',
  'change',
  'card',
  'visa',
  'master',
  'amex',
  'debit',
  'credit',
  'tender',
  'paid',
  'payment',
  'balance',
  'rounding',
  'round',
  'auth',
  'approval',
  'ref',
  'invoice',
  'receipt',
  'tel',
  'phone',
  'fax',
  'www',
  'http',
  '@',
  'thank',
  'table',
  'guest',
  'server',
  'cashier',
  'order',
  'terminal',
  'trans',
  'member',
  'points',
  'date',
  'time',
  'no.',
  'pax',
  'covers',
  'qty',
  'price',
  'amount',
  'description',
  'items',
];

const _notMerchant = [
  'tel',
  'fax',
  'www',
  'http',
  'invoice',
  'receipt',
  'tax',
  'gst',
  'vat',
  'reg',
  'no.',
  'street',
  'road',
  'jalan',
  'avenue',
  'ave',
  'blvd',
  'floor',
  'welcome',
  'thank',
  'cashier',
  'date',
  'time',
  'table',
  'order',
  'customer copy',
];

const _categoryHints = <String, List<String>>{
  'Groceries': [
    'supermarket',
    'grocer',
    'market',
    'mart',
    'hypermarket',
    'tesco',
    'walmart',
    'aeon',
    'giant',
    'lotus',
    'costco',
    'aldi',
    'lidl',
    'carrefour',
    'kroger',
    'whole foods',
    'trader joe',
    'safeway',
    'sainsbury',
    'coles',
    'woolworths',
    '7-eleven',
    '7 eleven',
    'familymart',
    'fairprice',
    'jaya grocer',
    'mydin',
    'pasar',
  ],
  'Food & Drink': [
    'restaurant',
    'restoran',
    'cafe',
    'café',
    'coffee',
    'kopi',
    'pizza',
    'burger',
    'kitchen',
    'bistro',
    'bar ',
    'grill',
    'sushi',
    'bakery',
    'kopitiam',
    'mamak',
    'mcdonald',
    'kfc',
    'starbucks',
    'subway',
    'domino',
    'diner',
    'eatery',
    'noodle',
    'ramen',
    'steak',
    'pub',
    'tea',
    'dessert',
    'food',
    'nasi ',
    'roti ',
    'satay',
    'warung',
  ],
  'Vehicle Maintenance': ['tyre', 'tayar', 'windscreen', 'car wash', 'carwash', 'workshop', 'bengkel'],
  'Transport': [
    'petrol',
    'fuel',
    'gasoline',
    'diesel',
    'shell',
    'petronas',
    'esso',
    'caltex',
    'chevron',
    'parking',
    'toll',
    'uber',
    'grab',
    'taxi',
    'lyft',
    'metro',
    'railway',
    'airline',
    'airways',
  ],
  'Health': [
    'pharmacy',
    'farmasi',
    'clinic',
    'klinik',
    'hospital',
    'dental',
    'guardian',
    'watsons',
    'cvs',
    'walgreens',
    'boots',
    'medical',
    'optical',
  ],
  'Shopping': [
    'uniqlo',
    'h&m',
    'zara',
    'ikea',
    'amazon',
    'fashion',
    'apparel',
    'boutique',
    'department store',
    'electronics',
    'hardware',
    'bookstore',
    'decathlon',
  ],
  'Entertainment': ['cinema', 'movie', 'theatre', 'theater', 'karaoke', 'bowling', 'museum', 'arcade'],
  'Bills & Subscriptions': [
    'netflix',
    'spotify',
    'youtube',
    'icloud',
    'openai',
    'chatgpt',
    'anthropic',
    'claude.ai',
    'maxis',
    'celcom',
    'unifi',
    'tenaga nasional',
    'air selangor',
  ],
};

/// Symbols and words that name a currency on a receipt, most specific first.
const _currencyMarks = <String, String>{
  r'HK$': 'HKD',
  r'NT$': 'TWD',
  r'S$': 'SGD',
  r'A$': 'AUD',
  r'C$': 'CAD',
  r'NZ$': 'NZD',
  r'R$': 'BRL',
  r'MX$': 'MXN',
  'RM': 'MYR',
  '€': 'EUR',
  '£': 'GBP',
  '₹': 'INR',
  '₩': 'KRW',
  '฿': 'THB',
  '₫': 'VND',
  '₱': 'PHP',
  '₺': 'TRY',
  '₽': 'RUB',
  '₦': 'NGN',
  '₪': 'ILS',
  'zł': 'PLN',
  'Rp': 'IDR',
  'Rs': 'INR',
  'Dhs': 'AED',
  'CHF': 'CHF',
};

/// Reads merchant, date, total, tax and line items out of receipt text.
///
/// [defaultCurrency] is used when the receipt does not name one.
/// [monthFirst] reads 03/04/2026 as March 4th (US style) instead of 3 April.
ParsedReceipt parseReceipt(String text, {required String defaultCurrency, bool monthFirst = false, DateTime? now}) {
  final lines = [
    for (final l in text.split('\n'))
      if (l.trim().isNotEmpty) l.trim().replaceAll(RegExp(r'[ \t]+'), ' '),
  ];
  final lower = [for (final l in lines) l.toLowerCase()];

  final detected = _detectCurrency(text, defaultCurrency);
  final currency = detected ?? defaultCurrency;
  final decimals = currencyOf(currency).decimals;

  int? amountIn(String line) {
    final v = _lastAmount(line, decimals);
    return v == null ? null : fromMajor(v, currency);
  }

  /// The amount on line [i], or on the next line when the label and its
  /// value were recognized as separate lines.
  int? amountAt(int i) {
    final here = amountIn(lines[i]);
    if (here != null) return here;
    if (i + 1 < lines.length && !RegExp(r'[a-zA-Z]{3,}').hasMatch(lines[i + 1])) {
      return amountIn(lines[i + 1]);
    }
    return null;
  }

  bool has(int i, List<String> words) => words.any((w) => _hasWord(lower[i], w));

  // Total: the strongest keyword wins; among equals the lowest line on the
  // receipt wins, because totals come after subtotals.
  int? total;
  int? totalLine;
  for (final tier in _totalWords) {
    for (var i = lines.length - 1; i >= 0; i--) {
      if (!has(i, tier) || _notTotal.any(lower[i].contains)) continue;
      final v = amountAt(i);
      if (v != null && v > 0) {
        total = v;
        totalLine = i;
        break;
      }
    }
    if (total != null) break;
  }

  int? find(List<String> words, {List<String> not = const []}) {
    for (var i = lines.length - 1; i >= 0; i--) {
      if (!has(i, words) || not.any(lower[i].contains)) continue;
      final v = amountAt(i);
      if (v != null && v != 0) return v.abs();
    }
    return null;
  }

  final subtotal = find(_subtotalWords);
  final tax = find(_taxWords, not: [..._notTax, 'total']);
  final tip = find(_tipWords, not: ['total']);
  final discount = find(_discountWords, not: ['total']);

  // The first line that names a summary figure ends the list of items.
  var summaryStart = lines.length;
  for (var i = 0; i < lines.length; i++) {
    if (has(i, _subtotalWords) || (has(i, const ['total']) && !lower[i].contains('item')) || i == totalLine) {
      summaryStart = i;
      break;
    }
  }

  final items = <LineItem>[];
  for (var i = 0; i < summaryStart && items.length < 80; i++) {
    final line = lines[i];
    final l = lower[i];
    final match = _lastAmountMatch(line, decimals);
    if (match == null) continue;
    // The price must be at the end of the line.
    if (line.substring(match.end).trim().length > 3) continue;
    var name = line.substring(0, match.start).trim();
    if (!RegExp(r'[a-zA-Z\u00C0-\uFFFF]{2,}').hasMatch(name)) continue;
    if (l.contains('total') || _notItem.any((w) => _hasWord(l, w))) continue;
    if (has(i, _taxWords) || has(i, _tipWords) || has(i, _discountWords)) continue;
    if (_findDate(line, monthFirst, now) != null) continue;
    final value = parseDecimal(match.group(0)!);
    if (value == null || value <= 0) continue;

    var quantity = 1.0;
    final lead = RegExp(r'^(\d{1,3})\s*[xX×@]?\s+(?=\D)').firstMatch(name);
    if (lead != null) {
      quantity = double.parse(lead.group(1)!);
      name = name.substring(lead.end).trim();
    } else {
      final trail = RegExp(r'\s+[xX×]\s*(\d{1,3})$').firstMatch(name);
      if (trail != null) {
        quantity = double.parse(trail.group(1)!);
        name = name.substring(0, trail.start).trim();
      }
    }
    name = _withoutCurrency(name);
    // Drop a unit price left between the name and the line total.
    name = name.replaceFirst(RegExp(r'\s+@?\s*[\d.,]+$'), '').trim();
    name = name.replaceAll(RegExp(r'^[^a-zA-Z\u00C0-\uFFFF\d]+|[^a-zA-Z\u00C0-\uFFFF\d)%]+$'), '');
    if (name.length < 2) continue;
    items.add(LineItem(name: _tidy(name), amount: fromMajor(value, currency), quantity: quantity <= 0 ? 1 : quantity));
  }

  final itemsTotal = items.fold(0, (a, b) => a + b.amount);
  if (total == null) {
    if (items.isNotEmpty) {
      total = (subtotal ?? itemsTotal) + (tax ?? 0) + (tip ?? 0);
    } else {
      total = _largestAmount(lines, lower, currency, decimals);
    }
  }
  // Items that add up to far more than the bill were misread; better to show
  // none than nonsense.
  final keepItems = total == null || itemsTotal <= total * 1.5;

  return ParsedReceipt(
    merchant: _merchant(lines, lower, monthFirst, now),
    date: _receiptDate(lines, monthFirst, now),
    total: total,
    subtotal: subtotal,
    tax: tax,
    tip: tip,
    discount: discount,
    currency: currency,
    currencyDetected: detected != null,
    items: keepItems ? items : const [],
    categoryHint: _categoryHint(lower.join('\n')),
    rawText: text,
  );
}

bool _hasWord(String lowerLine, String word) {
  if (word.length <= 3 || word == 'card' || word == 'cash' || word == 'date' || word == 'time') {
    // Short words must stand alone so "tip" does not match "multiple".
    return RegExp('(?<![a-z])${RegExp.escape(word)}(?![a-z])').hasMatch(lowerLine);
  }
  return lowerLine.contains(word);
}

RegExpMatch? _lastAmountMatch(String line, int decimals) {
  RegExpMatch? best;
  for (final m in _money.allMatches(line)) {
    final raw = m.group(0)!;
    // Skip things that are clearly not prices: long digit runs (phone and
    // card numbers), percentages and times.
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.length > 9) continue;
    final after = line.substring(m.end);
    if (after.startsWith('%') || after.startsWith(':') || after.trimLeft().startsWith('%')) continue;
    if (m.start > 0 && line[m.start - 1] == ':' && RegExp(r'\d:$').hasMatch(line.substring(0, m.start))) continue;
    if (decimals > 0 && !RegExp(r'[.,]\d{1,3}$').hasMatch(raw)) {
      // Whole numbers only count as prices when nothing better is on the line.
      best ??= m;
      continue;
    }
    best = m;
  }
  return best;
}

double? _lastAmount(String line, int decimals) {
  final m = _lastAmountMatch(line, decimals);
  if (m == null) return null;
  return parseDecimal(m.group(0)!.replaceAll(' ', ''));
}

int? _largestAmount(List<String> lines, List<String> lower, String currency, int decimals) {
  int? best;
  for (var i = 0; i < lines.length; i++) {
    if (const ['cash', 'change', 'tender', 'tel', 'phone'].any((w) => _hasWord(lower[i], w))) continue;
    for (final m in _money.allMatches(lines[i])) {
      final raw = m.group(0)!;
      if (decimals > 0 && !RegExp(r'[.,]\d{2}$').hasMatch(raw)) continue;
      if (raw.replaceAll(RegExp(r'\D'), '').length > 9) continue;
      final v = parseDecimal(raw.replaceAll(' ', ''));
      if (v == null || v <= 0) continue;
      final minor = fromMajor(v, currency);
      if (best == null || minor > best) best = minor;
    }
  }
  return best;
}

String? _detectCurrency(String text, String fallback) {
  for (final e in _currencyMarks.entries) {
    final mark = RegExp.escape(e.key);
    final pattern = RegExp(r'[a-zA-Z]').hasMatch(e.key) ? RegExp('(?<![a-zA-Z])$mark(?![a-zA-Z])') : RegExp(mark);
    if (pattern.hasMatch(text)) return e.value;
  }
  for (final m in RegExp(r'(?<![A-Za-z])[A-Z]{3}(?![A-Za-z])').allMatches(text)) {
    final code = m.group(0)!;
    if (isKnownCurrency(code) && !const {'TOP', 'ALL', 'MAD', 'PEN', 'BAM', 'CUP'}.contains(code)) {
      return code;
    }
  }
  if (text.contains('¥') || text.contains('￥')) return fallback == 'CNY' ? 'CNY' : 'JPY';
  if (text.contains(r'$')) {
    // A bare dollar sign means the local dollar when the user has one.
    return currencyOf(fallback).symbol.contains(r'$') ? fallback : 'USD';
  }
  return null;
}

const _months = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
  'mac': 3,
  'mei': 5,
  'ogos': 8,
  'okt': 10,
  'dis': 12,
};

DateTime? _valid(int y, int m, int d, DateTime? now) {
  if (y < 100) y += 2000;
  if (m < 1 || m > 12 || d < 1 || d > 31 || y < 2000) return null;
  final date = DateTime(y, m, d);
  if (date.month != m) return null;
  final limit = (now ?? DateTime.now()).add(const Duration(days: 2));
  return date.isAfter(limit) ? null : date;
}

DateTime? _findDate(String line, bool monthFirst, DateTime? now) {
  var m = RegExp(r'(?<!\d)(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})(?!\d)').firstMatch(line);
  if (m != null) {
    final d = _valid(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!), now);
    if (d != null) return d;
  }
  m = RegExp(r'(?<!\d)(\d{1,2})[-/.](\d{1,2})[-/.](\d{4}|\d{2})(?!\d)').firstMatch(line);
  if (m != null) {
    final a = int.parse(m[1]!), b = int.parse(m[2]!), y = int.parse(m[3]!);
    final useMonthFirst = a > 12 ? false : (b > 12 ? true : monthFirst);
    final d = useMonthFirst ? _valid(y, a, b, now) : _valid(y, b, a, now);
    if (d != null) return d;
  }
  m = RegExp(r'(?<!\d)(\d{1,2})[\s\-./]*([A-Za-z]{3,9})[\s\-.,/]*(\d{4}|\d{2})(?!\d)').firstMatch(line);
  if (m != null) {
    final month =
        _months[m[2]!.toLowerCase().substring(0, m[2]!.length < 4 ? m[2]!.length : 3)] ?? _months[m[2]!.toLowerCase()];
    if (month != null) {
      final d = _valid(int.parse(m[3]!), month, int.parse(m[1]!), now);
      if (d != null) return d;
    }
  }
  m = RegExp(r'([A-Za-z]{3,9})[\s.]*(\d{1,2})(?:st|nd|rd|th)?[\s,]+(\d{4})(?!\d)').firstMatch(line);
  if (m != null) {
    final month = _months[m[1]!.toLowerCase().substring(0, 3)];
    if (month != null) {
      final d = _valid(int.parse(m[3]!), month, int.parse(m[2]!), now);
      if (d != null) return d;
    }
  }
  return null;
}

DateTime? _receiptDate(List<String> lines, bool monthFirst, DateTime? now) {
  for (final line in lines) {
    final d = _findDate(line, monthFirst, now);
    if (d == null) continue;
    // Pick up the time when it is printed on the same line.
    return _withTime(d, line);
  }
  return null;
}

/// [day] at the time of day found in [line], if there is one.
DateTime _withTime(DateTime day, String line) {
  final t = RegExp(r'(?<!\d)(\d{1,2}):(\d{2})(?::\d{2})?\s*([aApP][mM])?').firstMatch(line);
  if (t == null) return day;
  var h = int.parse(t[1]!);
  final min = int.parse(t[2]!);
  final ampm = t[3]?.toLowerCase();
  if (ampm == 'pm' && h < 12) h += 12;
  if (ampm == 'am' && h == 12) h = 0;
  return h < 24 && min < 60 ? DateTime(day.year, day.month, day.day, h, min) : day;
}

String? _merchant(List<String> lines, List<String> lower, bool monthFirst, DateTime? now) {
  for (var i = 0; i < lines.length && i < 8; i++) {
    final line = lines[i];
    final letters = RegExp(r'[a-zA-Z\u00C0-\uFFFF]').allMatches(line).length;
    final digits = RegExp(r'\d').allMatches(line).length;
    if (letters < 3 || digits > letters) continue;
    if (_notMerchant.any((w) => _hasWord(lower[i], w))) continue;
    if (_findDate(line, monthFirst, now) != null) continue;
    return _tidy(line.replaceAll(RegExp(r'[*_=#|]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim());
  }
  return null;
}

String? _categoryHint(String lowerText) {
  for (final e in _categoryHints.entries) {
    if (e.value.any(lowerText.contains)) return e.key;
  }
  return null;
}

/// Turns SHOUTED TEXT into Title Case; leaves mixed-case text alone.
String _tidy(String s) {
  if (s != s.toUpperCase()) return s;
  return s.toLowerCase().split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');
}
