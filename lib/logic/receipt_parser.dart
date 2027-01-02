import 'dart:math' as math;

import '../core/currencies.dart';
import '../core/money.dart';
import '../data/models.dart';

part 'receipt_figures.dart';
part 'receipt_rows.dart';
part 'receipt_words.dart';
part 'screenshot_parser.dart';

/// What could be read from a receipt. Every field is a best guess that the
/// user reviews before saving.
class ParsedReceipt {
  ParsedReceipt({
    this.type = TxType.expense,
    this.merchant,
    this.date,
    this.total,
    this.otherTotals = const [],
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

  /// What else the total could be, likeliest first. Empty when the figures on
  /// the receipt prove [total], for example because cash less change gives it.
  final List<int> otherTotals;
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

  /// The same with [total] and what was taken for it swapped.
  ParsedReceipt withTotal(int total) => ParsedReceipt(
    type: type,
    merchant: merchant,
    date: date,
    total: total,
    otherTotals: [for (final v in otherTotals) v == total ? this.total! : v],
    subtotal: subtotal,
    tax: tax,
    tip: tip,
    discount: discount,
    currency: currency,
    currencyDetected: currencyDetected,
    items: items,
    categoryHint: categoryHint,
    rawText: rawText,
  );

  bool get isEmpty => total == null && merchant == null && items.isEmpty;
}

// A number that looks like money: 12.50, 1,234.50, 1.234,50, 12,50 or 1250.
final _money = RegExp(
  r'(?<![\d.,])-?\d{1,3}(?:[.,]\d{3})*(?:[.,]\d{1,3})?(?![\d])|(?<![\d.,])-?\d+(?:[.,]\d{1,3})?(?![\d])',
);

/// Repairs what text recognition does to prices: "12 .50", "1O.5O", "l2.50".
String _mend(String line) => line
    // The digits of other scripts, as in ٤٥ and ४५.
    .replaceAllMapped(RegExp('[\u0660-\u0669\u06F0-\u06F9\u0966-\u096F\u0BE6-\u0BEF\u0E50-\u0E59]'), (m) {
      final c = m[0]!.codeUnitAt(0);
      return '${c - const [0xE50, 0xBE6, 0x966, 0x6F0, 0x660].firstWhere((nought) => c >= nought)}';
    })
    // Full-width signs, as in １２０ and ￥.
    .replaceAllMapped(RegExp('[\uFF01-\uFF5E\uFFE5]'), (m) {
      final c = m[0]!.codeUnitAt(0);
      return c == 0xFFE5 ? '¥' : String.fromCharCode(c - 0xFEE0);
    })
    .replaceAllMapped(
      RegExp(r'(\d) ?\. (\d{2})(?![\d.,])|(\d) \.(\d{2})(?![\d.,])'),
      (m) => '${m[1] ?? m[3]}.${m[2] ?? m[4]}',
    )
    // A faint point leaves a gap: "S8 20" is $8.20.
    .replaceAllMapped(
      RegExp(r'(?<![A-Za-z])(RM ?|[$S])(\d{1,4}) (\d{2})\s*$'),
      (m) => '${m[1]!.startsWith('RM') ? 'RM ' : r'$'}${m[2]}.${m[3]}',
    )
    // Some countries write 1 234,50.
    .replaceAllMapped(RegExp(r'(?<![\d.,])(\d{1,3}) (\d{3},\d{2})(?!\d)'), (m) => '${m[1]}${m[2]}')
    .replaceAllMapped(
      RegExp(r'(?<![A-Za-z\d.,])(RM|\$)?([\dOoIl|B][\dOoIl|SB]{0,5}[.,][\dOoIl|SB]{2})(?![A-Za-z\d.,])'),
      (m) {
        final digits = m[2]!;
        if (!digits.contains(RegExp(r'\d'))) return m[0]!;
        return (m[1] ?? '') +
            digits
                .replaceAll(RegExp('[Oo]'), '0')
                .replaceAll(RegExp('[Il|]'), '1')
                .replaceAll('S', '5')
                .replaceAll('B', '8');
      },
    );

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
  'cash sale',
  'cash bill',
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
    // Other languages.
    '超市',
    '便利店',
    'スーパー',
    'コンビニ',
    'セブン-イレブン',
    'ファミリーマート',
    'ローソン',
    '마트',
    '편의점',
    'indomaret',
    'alfamart',
    'hypermart',
    'swalayan',
    'toserba',
    'kedai runcit',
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
    // Other languages.
    '餐厅',
    '餐廳',
    '饭店',
    '火锅',
    '火鍋',
    '奶茶',
    '食堂',
    'レストラン',
    'ラーメン',
    '寿司',
    'カフェ',
    '居酒屋',
    '식당',
    '카페',
    '커피',
    '스타벅스',
    '치킨',
    'rumah makan',
    'bakso',
    'ayam ',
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
    // Other languages.
    '加油站', 'ガソリン', 'タクシー', '주유소', '택시', 'pertamina', 'spbu', 'parkir', 'gojek',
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
    // Other languages.
    '药房', '药店', '藥房', '薬局', 'ドラッグストア', '약국', '병원', 'apotek', 'apotik',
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
      if (l.trim().isNotEmpty) _mend(l.trim().replaceAll(RegExp(r'[ \t]+'), ' ')),
  ];
  final lower = [for (final l in lines) _inEnglish(l)];

  final detected = _detectCurrency(text, defaultCurrency) ?? _currencyOfLanguage(text);
  final currency = detected ?? (_rupiahLikely(text, defaultCurrency) ? 'IDR' : defaultCurrency);
  final decimals = _shownDecimals(currency);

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

  final items = _items(lines, currency, monthFirst, now);
  final itemsTotal = items.fold(0, (a, b) => a + b.amount);
  var (total, others) = _total(
    lines,
    lower,
    currency,
    itemsTotal: itemsTotal,
    subtotal: subtotal,
    parts: [?tax, ?tip, if (discount != null) -discount],
  );
  if (total == null) {
    final largest = _largestAmount(lines, lower, currency, decimals);
    total = items.isNotEmpty ? (subtotal ?? itemsTotal) + (tax ?? 0) + (tip ?? 0) : largest;
    // Without a label it is a guess.
    others = [if (largest != null && largest != total) largest];
  }
  // Items that add up to far more than the bill were misread; better to show
  // none than nonsense.
  final keepItems = total == null || itemsTotal <= total * 1.5;

  return ParsedReceipt(
    merchant: _merchant(lines, lower, monthFirst, now),
    date: _receiptDate(lines, monthFirst, now),
    total: total,
    otherTotals: others,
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
  return _number(m.group(0)!, decimals);
}

int? _largestAmount(List<String> lines, List<String> lower, String currency, int decimals) {
  int? best;
  for (var i = 0; i < lines.length; i++) {
    if (const ['cash', 'change', 'tender', 'tel', 'phone'].any((w) => _hasWord(lower[i], w))) continue;
    for (final m in _money.allMatches(lines[i])) {
      final raw = m.group(0)!;
      if (decimals > 0 && !RegExp(r'[.,]\d{2}$').hasMatch(raw)) continue;
      if (raw.replaceAll(RegExp(r'\D'), '').length > 9) continue;
      final v = _number(raw, decimals);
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
  // A code only counts next to an amount, in brackets or after the word
  // "currency": the BHD of "Sdn Bhd" is no Bahraini dinar.
  for (final m in RegExp(
    r'(?<![A-Za-z])([A-Z]{3})(?=\s{0,3}[-+]?\d+[.,\d]*(?![\d/:-]))|\d\s?([A-Z]{3})(?![A-Za-z])|\(([A-Z]{3})\)|[Cc](?:urrency|URRENCY)\W+([A-Z]{3})(?![A-Za-z])',
  ).allMatches(text)) {
    final code = m[1] ?? m[2] ?? m[3] ?? m[4]!;
    if (isKnownCurrency(code) && !const {'TOP', 'ALL', 'MAD', 'PEN', 'BAM', 'CUP', 'BHD'}.contains(code)) return code;
    if (code == 'BHD' && !RegExp(r'(?:SDN\.?|BERHAD|\))\s*BHD', caseSensitive: false).hasMatch(text)) return code;
  }
  if (text.contains('¥') || text.contains('￥')) {
    // China and Japan share the sign; only Japanese has kana.
    if (RegExp(r'[\u3040-\u30FF]').hasMatch(text)) return 'JPY';
    return fallback == 'CNY' || RegExp(r'[\u4E00-\u9FFF]').hasMatch(text) ? 'CNY' : 'JPY';
  }
  if (RegExp(r'\$\s?\d|\d\s?\$').hasMatch(text)) {
    // Some shops in Malaysia print it for ringgit.
    if (RegExp(r'\bSDN\.? ?BHD\b', caseSensitive: false).hasMatch(text)) return 'MYR';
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
  'agu': 8,
  'ogs': 8,
  'des': 12,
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
  var m = RegExp(r'(?<!\d)(\d{4})\s?[-/.年년]\s?(\d{1,2})\s?[-/.月월]\s?(\d{1,2})(?!\d)').firstMatch(line);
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

/// The day it was bought: receipts also print until when a voucher is valid
/// or since when the shop is registered.
DateTime? _receiptDate(List<String> lines, bool monthFirst, DateTime? now) {
  DateTime? best;
  var bestScore = -1;
  for (final line in lines) {
    final d = _findDate(line, monthFirst, now);
    if (d == null) continue;
    final lower = line.toLowerCase();
    final at = _withTime(d, line);
    var score = 4;
    if (at != d) score += 2;
    if (RegExp(r'\b(?:date|tarikh|datum|fecha)\b').hasMatch(lower)) score += 2;
    if (RegExp(r'\b(?:reg|gst|sst|tax id|valid|until|expir\w*|exp|before|since)\b').hasMatch(lower)) score -= 3;
    if (score > bestScore) (best, bestScore) = (at, score);
  }
  return best;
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
    final wide = RegExp(r'[\u3040-\uD7AF]').hasMatch(line);
    if (letters < (wide ? 2 : 3) || digits > letters) continue;
    if (_notMerchant.any((w) => _hasWord(lower[i], w))) continue;
    if (_findDate(line, monthFirst, now) != null) continue;
    return _tidy(
      line
          .replaceAll(RegExp(r'[*_=#|]+'), ' ')
          // The registration number behind the name.
          .replaceFirst(RegExp(r'\s*(?:\([^()]*\d{4,}[^()]*\)?|\d{5,}-[A-Z])\s*(?:\([A-Za-z\d]{2,4}\))?\s*$'), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim(),
    );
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
  return s
      .split(' ')
      // Initials such as D.I.Y., S/B and (M) stay as they are.
      .map(
        (w) => w.isEmpty || RegExp(r'^\(?[A-Z](?:[./&][A-Z])+[.)]*$|^\([A-Z]{1,3}\)$').hasMatch(w)
            ? w
            : w[0] + w.substring(1).toLowerCase(),
      )
      .join(' ');
}
