import '../core/currencies.dart';
import '../core/money.dart';
import '../data/models.dart';
import 'details.dart';
import 'habits.dart';
import 'quick.dart';

const _small = {
  'zero': 0, 'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, 'seven': 7, 'eight': 8, 'nine': 9, //
  'ten': 10, 'eleven': 11, 'twelve': 12, 'thirteen': 13, 'fourteen': 14, 'fifteen': 15, 'sixteen': 16,
  'seventeen': 17, 'eighteen': 18, 'nineteen': 19, 'twenty': 20, 'thirty': 30, 'forty': 40, 'fifty': 50,
  'sixty': 60, 'seventy': 70, 'eighty': 80, 'ninety': 90,
};

/// Words for money, and the currencies they can mean.
const _units = {
  'ringgit': ['MYR'],
  'dollar': ['USD', 'SGD', 'AUD', 'CAD', 'NZD', 'HKD', 'TWD', 'BND'],
  'buck': ['USD', 'SGD', 'AUD', 'CAD', 'NZD', 'MYR'],
  'euro': ['EUR'],
  'pound': ['GBP'],
  'quid': ['GBP'],
  'yen': ['JPY'],
  'yuan': ['CNY'],
  'won': ['KRW'],
  'baht': ['THB'],
  'rupiah': ['IDR'],
  'rupee': ['INR', 'PKR', 'LKR', 'NPR'],
  'peso': ['PHP', 'MXN'],
  'dong': ['VND'],
  'dirham': ['AED', 'MAD'],
  'franc': ['CHF'],
};
const _cents = {'sen', 'cent', 'cents', 'pence'};

final _income = RegExp(r'\b(?:received|got paid|income|earned|came in|was paid|paid me|gave me|sent me)\b');
final _filler = RegExp(
  r'^(?:i|spent|spend|paid|pay|bought|buy|add|for|on|a|an|the|my|of|and|got|received|income|expense|today|yesterday'
  r'|just|me|was|about|earned)$',
);

/// Makes an entry out of something said, such as "twelve fifty lunch" or
/// "received 200 from Ali". Nothing is guessed: what is not clear is left out,
/// and [Found.sure] is false.
Found parseSpoken(
  String said, {
  required String currency,
  required Iterable<Category> categories,
  required Iterable<Txn> txns,
  required DateTime now,
}) {
  final text = _digits(said.toLowerCase());
  final decimals = currencyOf(currency).decimals;

  // The amount: a number next to a word or sign for money, else the only one.
  final mark = [
    ..._units.keys.map((u) => '${u}s?'),
    ...{
      for (final c in allCurrencies) ...{c.symbol.toLowerCase(), c.code.toLowerCase()},
    }.map(RegExp.escape),
  ].join('|');
  final numbers = RegExp(
    '(?:(?<![a-z\$])($mark) ?|(?<![\\w.]))(\\d[\\d,]*(?:\\.\\d+)?)(?![\\w.]*\\w)'
    '(?: ?($mark)(?![a-z]))?(?: (?:and )?(\\d{1,2})(?! ?(?:$mark)(?![a-z]))(?: (${_cents.join('|')}))?(?![\\w.]))?',
  ).allMatches(text).toList();
  final marked = [
    for (final m in numbers)
      if (m[1] != null || m[3] != null) m,
  ];
  final candidates = marked.isNotEmpty ? marked : numbers;
  final m = candidates.length == 1 ? candidates.single : null;

  var code = currency;
  int? amount;
  if (m != null) {
    final unit = m[1] ?? m[3];
    if (unit != null) code = _currencyFor(unit, currency);
    var value = double.tryParse(m[2]!.replaceAll(',', ''));
    // "Twelve fifty" and "12 ringgit 50 sen".
    if (value != null && m[4] != null && !m[2]!.contains('.') && (m[4]!.length == 2 || m[5] != null)) {
      value += int.parse(m[4]!) / 100;
    }
    if (value != null && value > 0 && value < 1e9) amount = fromMajor(value, code);
    if (amount == 0) amount = null;
  }

  final rest = (m == null ? text : text.replaceRange(m.start, m.end, ' ')).replaceAll(RegExp(r'\s+'), ' ').trim();
  final hears = _income.hasMatch(rest);
  final shop = _shop(rest, txns, hears ? TxType.income : null);
  final match = _match(rest, categories, txns, hears ? CategoryKind.income : null);
  final byId = {for (final c in categories) c.id: c};
  final category = match?.category ?? byId[shop?.categoryId];
  final income = hears || category?.kind == CategoryKind.income;
  final date = RegExp(r'\byesterday\b').hasMatch(rest)
      ? DateTime(now.year, now.month, now.day - 1, now.hour, now.minute)
      : null;

  return Found(
    type: income ? TxType.income : TxType.expense,
    amount: amount,
    currency: code == currency ? null : code,
    payee: shop?.payee ?? _name(said, income),
    categoryId: category?.id,
    items: [if (match?.item != null) LineItem(name: match!.item!, amount: 0)],
    date: date,
    sure: amount != null && category != null && code == currency && decimals == currencyOf(code).decimals,
  );
}

String _currencyFor(String unit, String own) {
  final word = unit.endsWith('s') && _units.containsKey(unit.substring(0, unit.length - 1))
      ? unit.substring(0, unit.length - 1)
      : unit;
  final named = _units[word];
  if (named != null) return named.contains(own) ? own : named.first;
  final symbol = unit.toUpperCase();
  final mine = currencyOf(own).symbol.toUpperCase();
  if (mine == symbol || (symbol == r'$' && mine.endsWith(r'$'))) return own;
  return allCurrencies.firstWhere((c) => c.symbol.toUpperCase() == symbol || c.code == symbol).code;
}

/// [text] with its numbers written in digits: "twelve fifty" becomes "12 50".
String _digits(String text) {
  final out = <String>[];
  // The number being put together, and whether there is one.
  var total = 0, part = 0, open = false;
  void close() {
    if (open) out.add('${total + part}');
    total = part = 0;
    open = false;
  }

  final words = text.replaceAll(RegExp(r'(?<=[a-z])-(?=[a-z])'), ' ').replaceAll(RegExp(r'[!?;:"]|[.,](?=\s|$)'), ' ');
  final tokens = words.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  for (var i = 0; i < tokens.length; i++) {
    final w = tokens[i];
    final next = i + 1 < tokens.length ? tokens[i + 1] : null;
    final digit = open ? null : int.tryParse(w);
    final v = _small[w];
    if (v != null) {
      // "Twenty five" is one number, "twelve fifty" two.
      final fits = part % 100 == 0 || (v < 10 && v > 0 && part % 100 >= 20 && part % 10 == 0);
      if (open && !fits) close();
      part += v;
      open = true;
    } else if (digit != null && (next == 'hundred' || next == 'thousand')) {
      part = digit;
      open = true;
    } else if (open && w == 'hundred') {
      part *= 100;
    } else if (open && w == 'thousand') {
      total += part * 1000;
      part = 0;
    } else if (w == 'a' && (next == 'hundred' || next == 'thousand')) {
      part = 1;
      open = true;
    } else if (open && w == 'and' && _small.containsKey(next) && (part % 100 == 0)) {
      // "One hundred and five".
    } else if (open && w == 'point' && _small.containsKey(next)) {
      final whole = total + part;
      total = part = 0;
      open = false;
      final after = StringBuffer();
      while (i + 1 < tokens.length && (_small[tokens[i + 1]] ?? 100) < 100) {
        after.write(_small[tokens[++i]]);
      }
      out.add('$whole.$after');
    } else {
      close();
      out.add(w);
    }
  }
  close();
  return out.join(' ');
}

bool _says(String text, String words) => RegExp('(?<![\\w])${RegExp.escape(words)}(?:s|es)?(?![\\w])').hasMatch(text);

/// A shop or person recorded before that is named in [text].
Habit? _shop(String text, Iterable<Txn> txns, TxType? type) {
  String? best;
  Txn? last;
  for (final t in txns) {
    if (t.sharedExpenseId != null || t.type == TxType.transfer || (type != null && t.type != type)) continue;
    final name = t.payee.trim().toLowerCase();
    if (name.length < 3 || name.length <= (best?.length ?? 0) || !_says(text, name)) continue;
    best = name;
    last = t;
  }
  return last == null ? null : knownShop(txns, last.payee, last.type);
}

/// The category [text] names, or that has an item it names. The longest name wins.
({Category category, String? item})? _match(
  String text,
  Iterable<Category> categories,
  Iterable<Txn> txns,
  CategoryKind? kind,
) {
  ({Category category, String? item})? best;
  var length = 0;
  void consider(Category c, String name, String? item) {
    final n = name.toLowerCase().trim();
    if (n.length < 3 || n.length <= length || !_says(text, n)) return;
    length = n.length;
    best = (category: c, item: item);
  }

  for (final c in categories) {
    if (c.archived || (kind != null && c.kind != kind)) continue;
    consider(c, c.name, null);
    for (final part in c.name.split(RegExp(' & | and '))) {
      consider(c, part, null);
    }
  }
  for (final c in categories) {
    if (c.archived || (kind != null && c.kind != kind)) continue;
    for (final item in {
      ...?defaultItems[c.id],
      ...usualItems(txns, {c.id}),
    }) {
      consider(c, item, item);
    }
  }
  return best;
}

/// The name after "at" or "from", as it was heard.
String _name(String said, bool income) {
  final m = RegExp(
    income ? r'\b(?:from|by)\s+(.+)' : r'\b(?:at|from|to)\s+(.+)',
    caseSensitive: false,
  ).firstMatch(said);
  final words = <String>[];
  for (final w in (m?[1] ?? '').split(RegExp(r'\s+'))) {
    final plain = w.toLowerCase().replaceAll(RegExp(r'[.,!?]+$'), '');
    if (plain.isEmpty || words.length == 4) break;
    if (_filler.hasMatch(plain) || RegExp(r'\d').hasMatch(plain) || _small.containsKey(plain)) {
      if (words.isEmpty) continue;
      break;
    }
    final clean = w.replaceAll(RegExp(r'[.,!?]+$'), '');
    words.add(clean[0].toUpperCase() + clean.substring(1));
  }
  return words.join(' ');
}
