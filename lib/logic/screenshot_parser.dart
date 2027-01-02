part of 'receipt_parser.dart';

// Screenshots of payments differ from receipts: the shop stands next to a label
// such as "Paid to", money can also come in, and a history lists several.

/// Labels for the other side of a payment. Those marked `true` are common words
/// and only count when something separates them from the name.
const _paidToLabels = {
  'paid to': false,
  'payment to': false,
  'pay to': false,
  'transfer to': false,
  'transferred to': false,
  'sent to': false,
  'recipient name': false,
  "recipient's name": false,
  'recipient': true,
  'beneficiary name': false,
  'beneficiary': true,
  'merchant name': false,
  'merchant': true,
  'payee': true,
  'biller': true,
  'store': true,
  'shop': true,
  'kepada': true,
  'penerima': true,
  'to': true,
};
const _paidByLabels = {
  'received from': false,
  'transfer from': false,
  'transferred from': false,
  'payment from': false,
  'sender name': false,
  'sender': true,
  'payer': true,
  'daripada': true,
  'pengirim': true,
  'from': true,
};

final _moneyIn = RegExp(
  r"you(?:'ve| have)? received|money received|amount received|received from|transfer(?:red)? from|payment from"
  r'|(?:has been |is |was |amount )credited|credited to|refund(?:ed)? (?:to|from|successful|completed|received|amount)'
  r'|sent you|paid you|duit masuk|wang diterima',
);

/// Figures on a payment screen that are not what was paid.
const _notPaid = [
  'balance',
  'baki',
  'available',
  'limit',
  'points',
  'coins',
  'fee',
  'rate',
  'reference',
  'ref',
  'saved',
  'cashback',
  'earn',
];

/// Sums that head or close a history instead of being an entry of it.
const _notEntry = ['balance', 'baki', 'available', 'limit', 'total', 'spent', 'points', 'jumlah'];

/// Lines of a payment screen that never name who was paid.
final _screenWords = RegExp(
  r'^(?:transactions?|transfers?|payments?|details?|history|successful(?:ly)?|success|completed?|approved|receipt'
  r'|e-?receipt|status|amount|done|share|back|home|date|time|today|yesterday|download|save|help|qr|duitnow|money'
  r'|you|have|has|been|is|was|paid|sent|received|your|berjaya|butiran|transaksi|pembayaran|bayaran|[^a-z]+|\s)+$',
);

final _sign = RegExp(r'(?<![\w.,/])([+\-−–])\s?(?:[A-Z]{1,3}\$?|[$€£¥₹₩฿₫₱])?\s?\d|\d\s?(CR|DR)\b');

/// `true` for money in, `false` for money out, null without a sign.
bool? _incoming(String line) {
  final m = _sign.allMatches(line).lastOrNull;
  if (m == null) return null;
  return m[1] == '+' || m[2] == 'CR';
}

/// Reads every payment out of the text of a photo or screenshot: one for a
/// receipt or a single payment, several for a list of past transactions.
List<ParsedReceipt> parseEntries(
  String text, {
  required String defaultCurrency,
  bool monthFirst = false,
  DateTime? now,
}) {
  final receipt = parseReceipt(text, defaultCurrency: defaultCurrency, monthFirst: monthFirst, now: now);
  // Wide gaps separate a label from its value, so they are kept here.
  final lines = [
    for (final l in text.split('\n'))
      if (l.trim().isNotEmpty) l.trim(),
  ];
  final list = _history(lines, receipt.currency, receipt.currencyDetected, monthFirst, now ?? DateTime.now());
  if (list.length > 1) return list;
  return [_payment(lines, receipt, monthFirst, now ?? DateTime.now()) ?? receipt];
}

/// What only receipts say.
final _receiptLine = RegExp(
  r'\b(?:cashier|change|(?:tax )?invoice|receipt|(?:gst|sst|tax) (?:id|no|reg|summary)|qty|tender(?:ed)?|rounding'
  r'|(?:grand|nett?|sub) ?-?total|total (?:incl|amount|sales?|payable|rounded)|entry time|paid time)\b',
);

/// The payments in a list such as a bank's history, or nothing when [lines]
/// are something else.
List<ParsedReceipt> _history(List<String> lines, String currency, bool detected, bool monthFirst, DateTime now) {
  final decimals = _shownDecimals(currency);
  final lower = [for (final l in lines) l.toLowerCase()];
  bool has(int i, List<String> words) => words.any((w) => _hasWord(lower[i], w));

  // A shop's receipt can have signs and currencies on every line as well.
  if (lower.where(_receiptLine.hasMatch).length > 1) return const [];

  final rows = <int>[];
  final dates = <int, DateTime>{};
  var signed = 0;
  for (final (i, line) in lines.indexed) {
    final date = _screenDate(line, monthFirst, now);
    if (date != null) dates[i] = date;
    final m = _lastAmountMatch(line, decimals);
    if (m == null || has(i, _notEntry)) continue;
    // Only what is written as money, at the end of its line.
    if (decimals > 0 && !RegExp(r'[.,]\d{2}$').hasMatch(m[0]!)) continue;
    if (line.substring(m.end).trim().length > 4) continue;
    final sign = _incoming(line);
    if (sign == null && _detectCurrency(line, currency) == null) continue;
    if (sign != null) signed++;
    rows.add(i);
  }
  if (rows.length < 2) return const [];
  // A bill adds its lines up at the end and has one date. A history does neither.
  if (lower.any((l) => _subtotalWords.any(l.contains))) return const [];
  for (var i = rows.last + 1; i < lines.length; i++) {
    if (has(i, const ['total', 'jumlah']) && _lastAmount(lines[i], decimals) != null) return const [];
  }
  if (signed < 2 && dates.length < 2) return const [];

  // Dates stand either above the payments of a day or with each payment.
  final headers = dates.isNotEmpty && dates.keys.first < rows.first;
  final entries = <ParsedReceipt>[];
  for (final (n, i) in rows.indexed) {
    final line = lines[i];
    final amount = _lastAmount(line, decimals)!.abs();
    if (amount == 0) continue;
    var name = _nameOf(line, decimals);
    final above = n == 0 ? -1 : rows[n - 1];
    for (final j in [i - 1, i - 2, i + 1]) {
      if (name != null || j <= above || j >= lines.length || rows.contains(j)) continue;
      if (!_screenWords.hasMatch(lower[j])) name = _nameOf(lines[j], decimals);
    }

    DateTime? date = dates[i];
    if (date == null && headers) {
      date = [
        for (final d in dates.keys)
          if (d < i) dates[d]!,
      ].lastOrNull;
    } else if (date == null) {
      final next = n + 1 < rows.length ? rows[n + 1] : lines.length;
      date = [
        for (final d in dates.keys)
          if (d > i && d < next) dates[d]!,
      ].firstOrNull;
    }
    entries.add(
      ParsedReceipt(
        type: _incoming(line) == true ? TxType.income : TxType.expense,
        merchant: name,
        date: date,
        total: fromMajor(amount, currency),
        currency: currency,
        currencyDetected: detected,
        categoryHint: paymentHint(name, _incoming(line) == true),
        rawText: line,
      ),
    );
  }
  return entries;
}

/// "Money received from" and the like, in front of a name.
final _leadIn = RegExp(
  r'^(?:(?:you )?(?:money|payment|transfer(?:red)?|paid|sent|received|duitnow)\s+)+(?:from|to)\s+',
  caseSensitive: false,
);

/// [name] without the sign and currency left over once the amount is gone.
String _withoutCurrency(String name) => name.replaceFirstMapped(
  RegExp(r'(?:\s|^|[+\-−–])[+\-−–]?\s*(?:RM|Rp|Rs|([A-Z]{3})|[A-Z]{0,2}\$|[€£¥₹₩฿₫₱])?\s*$'),
  (m) => m[1] == null || isKnownCurrency(m[1]!) ? '' : m[0]!,
);

/// Who [line] is about: what is left without the amount, date and time.
String? _nameOf(String line, int decimals) {
  final m = _lastAmountMatch(line, decimals);
  var s = m == null || !RegExp(r'[.,]\d').hasMatch(m[0]!) ? line : line.substring(0, m.start);
  s =
      _withoutCurrency(
            s
                .replaceAll(_dateLike, ' ')
                .replaceAll(RegExp(r'\d{1,2}[:.]\d{2}(?::\d{2})?\s*(?:[ap]m)?\b', caseSensitive: false), ' ')
                .replaceAll(RegExp(r'\b(?:today|yesterday|hari ini|semalam)\b', caseSensitive: false), ' '),
          )
          .replaceAll(RegExp(r'^[^a-zA-Z\u00C0-\uFFFF\d]+|[^a-zA-Z\u00C0-\uFFFF\d)]+$'), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .replaceFirst(_leadIn, '');
  if (RegExp(r'[a-zA-Z\u00C0-\uFFFF]').allMatches(s).length < 3) return null;
  return _tidy(s);
}

final _dateLike = RegExp(
  r'\b\d{1,4}[-/.]\d{1,2}[-/.]\d{1,4}\b'
  r'|\b\d{1,2}\s?(?:jan|feb|mar|mac|apr|may|mei|jun|jul|aug|ogos|sep|oct|okt|nov|dec|dis)[a-z]*\.?,?(?:\s\d{4}\b)?'
  r'|\b(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?\s\d{1,2}\b(?:,?\s\d{4}\b)?',
  caseSensitive: false,
);

/// A date as screens write it: also "Today", and days without a year, which
/// are the latest such day.
DateTime? _screenDate(String line, bool monthFirst, DateTime now) {
  final lower = line.toLowerCase();
  DateTime? day;
  if (RegExp(r'\b(?:today|hari ini)\b').hasMatch(lower)) {
    day = DateTime(now.year, now.month, now.day);
  } else if (RegExp(r'\b(?:yesterday|semalam)\b').hasMatch(lower)) {
    day = DateTime(now.year, now.month, now.day - 1);
  } else {
    // With the time cut off, or "30 Dec 13:05" would be in the year 2013.
    day = _findDate(line.replaceAll(RegExp(r'\d{1,2}:\d{2}.*$'), ''), monthFirst, now);
  }
  if (day == null) {
    final m = _dateLike.firstMatch(lower)?[0];
    final month = _months[RegExp('[a-z]{3}').firstMatch(m ?? '')?[0]];
    final number = int.tryParse(RegExp(r'\d{1,2}').firstMatch(m ?? '')?[0] ?? '');
    if (month != null && number != null) {
      day = _valid(now.year, month, number, now) ?? _valid(now.year - 1, month, number, now);
    }
  }
  return day == null ? null : _withTime(day, line);
}

/// One payment on a screen, or null when it looks like a shop's receipt.
ParsedReceipt? _payment(List<String> lines, ParsedReceipt r, bool monthFirst, DateTime now) {
  final lower = [for (final l in lines) l.toLowerCase()];
  final decimals = _shownDecimals(r.currency);
  // Several priced lines are a bill. Without decimals they can be account
  // numbers that were taken for prices.
  final priced = lines.where((l) => RegExp(r'\d[.,]\d{2}$').hasMatch(l)).length;
  if (r.subtotal != null || (r.items.length > 1 && (decimals == 0 || priced > 2))) return null;

  String? labelled(Map<String, bool> labels) {
    for (final e in labels.entries) {
      final gap = e.value ? r'(?:\s*:\s*|\s{2,})' : r'\s*:?\s+';
      final beside = RegExp('^${e.key}$gap(.+)\$', caseSensitive: false);
      final alone = RegExp('^${e.key}\\s*:?\$', caseSensitive: false);
      for (final (i, line) in lines.indexed) {
        final value = beside.firstMatch(line)?[1] ?? (alone.hasMatch(line) ? lines.elementAtOrNull(i + 1) : null);
        final name = value == null ? null : _nameOf(value, decimals);
        // Account numbers often stand behind the name.
        if (name != null) return name.replaceFirst(RegExp(r'[\s(]*[\d*•xX]{4}[\d*•xX\s-]*\)?$'), '');
      }
    }
    return null;
  }

  final amounts = <(int line, int value, bool? incoming)>[];
  for (final (i, line) in lines.indexed) {
    if (_notPaid.any((w) => _hasWord(lower[i], w))) continue;
    final m = _lastAmountMatch(line, decimals);
    if (m == null || (decimals > 0 && !RegExp(r'[.,]\d{2}$').hasMatch(m[0]!))) continue;
    if (_detectCurrency(line, r.currency) == null && !_hasWord(lower[i], 'amount')) continue;
    final v = _lastAmount(line, decimals)!.abs();
    if (v > 0) amounts.add((i, fromMajor(v, r.currency), _incoming(line)));
  }
  final to = labelled(_paidToLabels);
  final from = labelled(_paidByLabels);
  final main = amounts.where((a) => a.$3 != null).firstOrNull ?? amounts.firstOrNull;
  final words = _moneyIn.hasMatch(lower.join('\n'));
  if (main == null || (main.$3 == null && to == null && from == null && !words)) return null;

  // "From" alone is no sign of income: payments also say which account they left.
  final incoming = main.$3 ?? (words && to == null);
  final name =
      (incoming ? from : to) ??
      [
        for (final (i, line) in lines.indexed)
          if (i != main.$1 && !_screenWords.hasMatch(lower[i]) && !_isStatusBar(line)) ?_nameOf(line, decimals),
      ].firstOrNull;
  final dates = [for (final l in lines) ?_screenDate(l, monthFirst, now)];
  // The day and the time can be on two lines.
  var date = dates.where((d) => d.hour + d.minute > 0).firstOrNull ?? dates.firstOrNull;
  if (date != null && date.hour + date.minute == 0) {
    final time = lines.where((l) => RegExp('^time', caseSensitive: false).hasMatch(l)).firstOrNull;
    if (time != null) date = _withTime(date, time);
  }
  final (category, clear) = _paymentCategory(name, incoming);
  return ParsedReceipt(
    type: incoming ? TxType.income : TxType.expense,
    merchant: name,
    date: date,
    total: main.$2,
    currency: r.currency,
    currencyDetected: r.currencyDetected,
    categoryHint: category,
    categoryClear: clear,
    rawText: r.rawText,
  );
}

/// The top of the screen: the clock, the signal and the battery.
bool _isStatusBar(String line) =>
    RegExp(r'^\d{1,2}[:.]\d{2}\b(?!.*\d{4})').hasMatch(line) || RegExp(r'\b\d{1,3}\s?%$').hasMatch(line);

/// Here only the name is a clue. The rest of a screen is full of words such as
/// "bank" and "card" that say nothing about what was bought.
String? paymentHint(String? name, bool incoming) => _paymentCategory(name, incoming).$1;

(String?, bool) _paymentCategory(String? name, bool incoming) {
  if (name == null || !incoming) return _categoryOf(name);
  final lower = name.toLowerCase();
  for (final e in _incomeHints.entries) {
    if (e.value.any(lower.contains)) return (e.key, true);
  }
  return (null, false);
}

const _incomeHints = <String, List<String>>{
  'cat_salary': ['salary', 'payroll', 'gaji', 'wages'],
  'cat_refunds': ['refund', 'reversal', 'bayaran balik'],
  'cat_investments': ['dividend', 'dividen'],
  'cat_interest': ['interest', 'faedah', 'hibah', 'profit'],
};
