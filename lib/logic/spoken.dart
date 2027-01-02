import '../core/currencies.dart';
import '../core/money.dart';
import '../data/models.dart';
import 'details.dart';
import 'habits.dart';
import 'quick.dart';
import 'receipt_parser.dart' show spokenCategory;

const _small = {
  'zero': 0, 'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, 'seven': 7, 'eight': 8, 'nine': 9, //
  'ten': 10, 'eleven': 11, 'twelve': 12, 'thirteen': 13, 'fourteen': 14, 'fifteen': 15, 'sixteen': 16,
  'seventeen': 17, 'eighteen': 18, 'nineteen': 19, 'twenty': 20, 'thirty': 30, 'forty': 40, 'fifty': 50,
  'sixty': 60, 'seventy': 70, 'eighty': 80, 'ninety': 90,
  'satu': 1, 'dua': 2, 'tiga': 3, 'empat': 4, 'lima': 5, 'enam': 6, 'tujuh': 7, 'lapan': 8, 'delapan': 8,
  'sembilan': 9, 'sepuluh': 10, 'sebelas': 11,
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

/// Codes of currencies that are words as well: "cup noodles", "RON 95".
const _words = {'all', 'top', 'try', 'cup', 'mad', 'bam', 'sos', 'gel', 'pen', 'bob', 'ron', 'mop', 'lak', 'cop'};

/// What speech recognition often writes for something else that was said.
final _misheard = {
  RegExp(r'\b(?:ring ?(?:it|git|gate|get)s?|ringits?|ringgits)\b'): 'ringgit',
  RegExp(r'\b(?:r m|r\.m\.?)(?= ?\d)'): 'rm',
  RegExp(r'\blaunch\b'): 'lunch',
  RegExp(r'\bbreak fast\b'): 'breakfast',
  RegExp(r'\bpatrol\b'): 'petrol',
  RegExp(r'\bseratus\b'): 'satu hundred',
  RegExp(r'\bseribu\b'): 'satu thousand',
  RegExp(r'\bratus\b'): 'hundred',
  RegExp(r'\bribu\b'): 'thousand',
};

/// What people say for a built-in category, besides its name and items.
const _alsoSaid = {
  'cat_food': ['food', 'eating out', 'meal', 'brunch', 'makan', 'sarapan', 'makan malam', 'makan tengah hari'],
  'cat_food_coffee': ['kopi', 'teh', 'minum', 'bubble tea', 'boba', 'latte'],
  'cat_groceries': ['barang dapur'],
  'cat_transport_fuel': ['petrol', 'gas', 'diesel', 'minyak', 'minyak kereta'],
  'cat_transport_public': ['bus', 'bus ticket', 'train', 'train ticket', 'bas', 'mrt', 'lrt'],
  'cat_transport_taxi': ['grab', 'uber', 'cab', 'grab ride'],
  'cat_transport_parking': ['parkir', 'car park', 'tol', 'touch and go'],
  'cat_food_delivery': ['grab food', 'food panda', 'food delivery'],
  'cat_home_rent': ['sewa', 'sewa rumah'],
  'cat_home_utilities': [
    'electricity',
    'electric bill',
    'electricity bill',
    'water bill',
    'gas bill',
    'bil air',
    'bil elektrik',
  ],
  'cat_home_internet': ['phone bill', 'internet bill', 'wifi', 'top up', 'prepaid'],
  'cat_health_doctor': ['clinic', 'klinik', 'hospital', 'dentist'],
  'cat_health_fitness': ['gym'],
  'cat_personal_hair': ['haircut', 'barber', 'salon', 'gunting rambut'],
  'cat_pets_food': ['cat food', 'dog food'],
  'cat_pets_vet': ['vet'],
  'cat_donations': ['derma', 'sedekah', 'zakat'],
  'cat_salary': ['gaji', 'paycheck', 'pay check', 'wages'],
};

/// Shops with a number for a name.
const _numbered = ['7-Eleven', '99 Speedmart', '1 Utama', '100 Plus', 'Four Seasons'];

/// Followed by these, a number says how many, not how much.
final _counted = RegExp(
  r'^ ?(?:x|times|pieces?|pcs|kg|kilos?|grams?|lit(?:er|re)s?|ml|packs?|packets?|bottles?|pax|people|persons?|of us'
  r'|nights?|days?|months?|hours?|keping|biji|botol|orang|bungkus)\b',
);
final _countedThing = RegExp(r'^ ([a-z]{2,}s)\b');

final _income = RegExp(
  r'\b(?:received|got paid|income|earned|came in|was paid|paid me|gave me|sent me|sold|got (?:rm ?|\$ ?)?\d[\d.,]* ?(?:ringgit |dollars? |bucks )?from|terima|dapat)\b',
);
final _filler = RegExp(
  r'^(?:i|spent|spend|paid|pay|bought|buy|add|for|on|a|an|the|my|of|and|got|received|income|expense|today|yesterday'
  r'|just|me|was|about|earned)$',
);

/// Ends the name of a shop or person.
final _afterName = RegExp(
  r'^(?:with|using|by|cash|card|last|this|morning|afternoon|evening|night|tonight|noon|semalam|kelmarin'
  r'|(?:mon|tues|wednes|thurs|fri|satur|sun)day)$',
);

/// Makes one entry out of what was [heard]: the same words in several ways,
/// the likeliest first. Another way is only used for what the first leaves
/// open. An amount that only another way has is not [Found.sure].
Found parseHeard(
  List<String> heard, {
  required String currency,
  required Iterable<Category> categories,
  required Iterable<Txn> txns,
  required DateTime now,
}) {
  final found = [
    for (final said in heard.isEmpty ? const [''] : heard)
      parseSpoken(said, currency: currency, categories: categories, txns: txns, now: now),
  ];
  final first = found.first;
  if (first.sure) return first;
  // "Twelve fifty" can be written as 1250. Then another way often has the point.
  final cents = found.where((f) => f.sure && first.amount == f.amount! * 100).firstOrNull;
  if (cents != null) return cents;
  for (final f in found.skip(1)) {
    if (!f.sure || (first.currency != null && first.currency != f.currency)) continue;
    if (first.amount == null) return f.doubted();
    // What made the first doubtful can be its amount.
    if (first.amount == f.amount) return f;
  }
  return first;
}

/// [found] with what was missing taken from the [answer] to a question about it.
Found withAnswer(Found found, Found answer, Iterable<Category> categories) {
  final categoryId = found.categoryId ?? answer.categoryId;
  final kind = categories.where((c) => c.id == categoryId).firstOrNull?.kind;
  final asked = found.amount == null ? answer : found;
  return Found(
    type: kind == null ? found.type : (kind == CategoryKind.income ? TxType.income : TxType.expense),
    amount: asked.amount,
    currency: asked.currency,
    payee: found.payee.isEmpty ? answer.payee : found.payee,
    categoryId: categoryId,
    items: found.items.isEmpty ? answer.items : found.items,
    date: found.date ?? answer.date,
    sure: asked.amount != null && categoryId != null && asked.currency == null,
  );
}

/// Words the recognizer should expect: the user's own shops first, then what
/// they buy, then categories and money.
List<String> expectedWords({
  required String currency,
  required Iterable<Category> categories,
  required Iterable<Txn> txns,
}) {
  final shops = <String, int>{};
  for (final t in txns) {
    final name = t.payee.trim();
    if (name.length > 2 && name.length < 40) shops.update(name, (n) => n + 1, ifAbsent: () => 1);
  }
  final often = [...shops.keys]..sort((a, b) => shops[b]!.compareTo(shops[a]!));
  final shown = [
    for (final c in categories)
      if (!c.archived) c,
  ];
  return {
    for (final e in _units.entries)
      if (e.value.contains(currency)) e.key,
    if (const {'MYR', 'IDR', 'BND'}.contains(currency)) 'sen',
    ...often.take(60),
    ...usualItems(txns, {for (final c in shown) c.id}).take(40),
    for (final c in shown) ...[c.name, ...?defaultItems[c.id]],
  }.take(200).toList();
}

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
  var text = said.toLowerCase();
  for (final e in _misheard.entries) {
    text = text.replaceAll(e.key, e.value);
  }
  text = _digits(text);
  final decimals = currencyOf(currency).decimals;

  // Numbers that are no amounts: those in names, and dates and times.
  final (named, unnamed) = _takeNumbered(text, txns);
  final (date, undated) = _takeDate(unnamed, now);
  text = _figures(undated);

  // The amount: a number next to a word or sign for money, else the only one.
  final mine = currencyOf(currency);
  final mark = [
    ..._units.keys.map((u) => '${u}s?'),
    ...{
      for (final c in allCurrencies) ...{
        if (c == mine || !RegExp(r'^[a-zA-Z]$').hasMatch(c.symbol)) c.symbol.toLowerCase(),
        if (c == mine || !_words.contains(c.code.toLowerCase())) c.code.toLowerCase(),
      },
    }.map(RegExp.escape),
  ].join('|');
  final numbers = RegExp(
    '(?:(?<![a-z\$])($mark) ?|(?<![\\w.]))(\\d[\\d,]*(?:\\.\\d+)?)(?![\\w.]*\\w)'
    '(?: ?($mark)(?![a-z]))?(?: (?:and )?(\\d{1,2})(?! ?(?:$mark)(?![a-z]))(?: (${_cents.join('|')}))?(?![\\w.]))?',
  ).allMatches(text).toList();
  var candidates = [
    for (final m in numbers)
      if (m[1] != null || m[3] != null) m,
  ];
  final marked = candidates.isNotEmpty;
  if (!marked) candidates = numbers;
  bool counts(RegExpMatch m) {
    final after = text.substring(m.end);
    return !m[2]!.contains('.') && m[4] == null && (_counted.hasMatch(after) || _countedThing.hasMatch(after));
  }

  // "2 coffees 9.50", "3 shirts for 90".
  if (!marked && candidates.length > 1) {
    for (final better in <bool Function(RegExpMatch)>[
      (m) => !counts(m),
      (m) => m[2]!.contains('.') || m[4] != null,
      (m) => RegExp(r'\b(?:for|cost|costs|was|total|paid|spent)(?: about)? $').hasMatch(text.substring(0, m.start)),
    ]) {
      final left = candidates.where(better).toList();
      if (left.isNotEmpty) candidates = left;
      if (left.length == 1) break;
    }
  }
  final m = candidates.length == 1 ? candidates.single : null;

  var code = currency;
  int? amount;
  var doubtful = false;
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
    if (unit == null) {
      // "Lunch for two 45", and "3 shirts" without a price.
      final thing = _countedThing.firstMatch(text.substring(m.end))?[1];
      doubtful =
          (m[4] != null && m[2]!.length == 1 && text.substring(0, m.start).endsWith('for ')) ||
          _counted.hasMatch(text.substring(m.end)) ||
          (thing != null &&
              value! <= 10 &&
              m[4] == null &&
              !m[2]!.contains('.') &&
              !_isCategory(thing, categories) &&
              !_isShop(thing));
    }
  }

  final rest = (m == null ? text : text.replaceRange(m.start, m.end, ' ')).replaceAll(RegExp(r'\s+'), ' ').trim();
  final hears = _income.hasMatch(text);
  final kind = hears ? TxType.income : null;
  final shop = named == null ? _shop(rest, txns, kind) : knownShop(txns, named, kind ?? TxType.expense);
  final match = _match(rest, categories, txns, hears ? CategoryKind.income : null);
  final byId = {for (final c in categories) c.id: c};
  final (hint, clear) = hears ? (null, false) : spokenCategory('$rest ${named ?? ''}'.trim());
  final certain = match?.category ?? byId[shop?.categoryId];
  final category = certain ?? builtInCategory(categories, hint);
  final income = hears || category?.kind == CategoryKind.income;

  // "Twelve fifty" is also written as 1250. What is usual in the category tells them apart.
  if (m != null && amount != null && decimals == 2 && m[1] == null && m[3] == null && m[4] == null) {
    if (RegExp(r'^[1-9]\d?[1-9]\d$|^[1-9]\d[1-9]0$').hasMatch(m[2]!) && m[2]!.length > 3) {
      final usual = [
        for (final t in txns)
          if (category != null && t.categoryId == category.id && t.currency == currency && t.amount > 0) t.amount,
      ]..sort();
      if (usual.isEmpty) {
        doubtful = true;
      } else {
        // The middle one. Ten times as much as that is where the two are equally far off.
        final middle = usual[usual.length ~/ 2];
        if (amount > middle * 10) (amount, doubtful) = (amount ~/ 100, true);
      }
    }
  }

  return Found(
    type: income ? TxType.income : TxType.expense,
    amount: amount,
    currency: code == currency ? null : code,
    payee: shop?.payee ?? named ?? _name(said, income),
    categoryId: category?.id,
    items: [if (match?.item != null) LineItem(name: match!.item!, amount: 0)],
    date: date,
    sure: amount != null && !doubtful && category != null && (certain != null || clear) && code == currency,
  );
}

/// A shop with a number in its name that [text] is about, and the rest.
(String?, String) _takeNumbered(String text, Iterable<Txn> txns) {
  String plain(String s) => _digits(s.toLowerCase().replaceAll(RegExp(r"[-/']"), ' '));
  for (final name in {for (final t in txns) t.payee.trim(), ..._numbered}) {
    if (!RegExp('[a-zA-Z]').hasMatch(name)) continue;
    final said = plain(name);
    if (!said.contains(RegExp(r'\d'))) continue;
    // "Speed mart" and "speedmart" are the same, 7 11 and 711 are not.
    final letters = said
        .split(' ')
        .map((w) => RegExp(r'^\d').hasMatch(w) ? RegExp.escape(w) : w.split('').map(RegExp.escape).join(' ?'))
        .reduce((a, b) => '$a${RegExp(r'^\d').hasMatch(b) ? '[- /]' : ' ?'}$b');
    final m = RegExp('(?<![\\w.])$letters(?![\\w.]*\\w)').firstMatch(text);
    if (m != null) return (name, text.replaceRange(m.start, m.end, ' '));
  }
  return (null, text);
}

const _weekdays = [
  'monday|isnin', 'tuesday|selasa', 'wednesday|rabu', 'thursday|khamis', 'friday|jumaat', //
  'saturday|sabtu', 'sunday|ahad',
];
const _monthNames = [
  'january|januari|jan', 'february|februari|feb', 'march|mar', 'april|apr', 'may|mei', 'june|jun', //
  'july|julai|jul', 'august|ogos|aug', 'september|sept|sep', 'october|oktober|oct', 'november|nov',
  'december|disember|dec',
];

/// The day [text] names, if it is not today, and the rest. Days are in the past.
(DateTime?, String) _takeDate(String text, DateTime now) {
  // "At 1 pm" says nothing about the day, and is no amount.
  var rest = text.replaceAll(
    RegExp(r"(?:\b(?:at|around) )?(?<![\w.:])\d{1,2}(?:[:.]\d{2})? ?(?:[ap]\.?m\b\.?|o'?clock\b)"),
    ' ',
  );
  DateTime on(int year, int month, int day) => DateTime(year, month, day, now.hour, now.minute);
  DateTime back(int days) => on(now.year, now.month, now.day - days);
  RegExpMatch? take(String pattern) {
    final m = RegExp(pattern).firstMatch(rest);
    if (m != null) rest = rest.replaceRange(m.start, m.end, ' ');
    return m;
  }

  if (take(r'\b(?:the )?day before yesterday\b|\bkelmarin dulu\b') != null) return (back(2), rest);
  if (take(r'\b(?:yesterday|last night|semalam|kelmarin)\b') != null) return (back(1), rest);
  final ago = take(r'\b(\d{1,2}|a|a couple of) days? ago\b|\b(\d{1,2}) hari lepas\b');
  if (ago != null) return (back(int.tryParse(ago[1] ?? ago[2]!) ?? (ago[1] == 'a' ? 1 : 2)), rest);
  for (final (i, names) in _weekdays.indexed) {
    final m = take("\\b(?:on )?(last |this )?(?:hari )?(?:$names)\\b(?!')(?: lepas)?");
    if (m == null) continue;
    final days = (now.weekday - 1 - i) % 7;
    return (days == 0 && m[1] != 'last ' ? null : back(days == 0 ? 7 : days), rest);
  }
  for (final (i, names) in _monthNames.indexed) {
    final m =
        take('\\b(?:on )?(?:the )?(\\d{1,2})(?:st|nd|rd|th)?(?: of)? (?:$names)\\b') ??
        take('\\b(?:on )?(?:$names) (\\d{1,2})(?:st|nd|rd|th)?(?![\\w.])');
    final day = int.parse(m?[1] ?? '0');
    if (day < 1 || day > 31) continue;
    final date = on(now.year, i + 1, day);
    return (date.isAfter(now) ? on(now.year - 1, i + 1, day) : date, rest);
  }
  final day = int.tryParse(take(r'\bon the (\d{1,2})(?:st|nd|rd|th)\b')?[1] ?? '');
  if (day != null && day >= 1 && day <= 31) return (on(now.year, now.month - (day > now.day ? 1 : 0), day), rest);
  return (null, rest);
}

/// [text] with every way to say cents, halves and thousands written as one number.
String _figures(String text) {
  final cents = _cents.join('|');
  var t = text
      // The petrol, not its price.
      .replaceAll(RegExp(r'\bron ?\d{2,3}\b'), 'petrol')
      .replaceAllMapped(RegExp(r'(?<![\w.])(\d+) (?:point|dot|perpuluhan) (\d+)(?![\w.])'), (m) => '${m[1]}.${m[2]}')
      .replaceAllMapped(RegExp(r'(?<![\w.])(\d+) (?:oh|o) (\d)(?![\w.])'), (m) => '${m[1]}.0${m[2]}')
      .replaceAllMapped(RegExp(r'(?<![\w.])(\d+)((?: [a-z]+)?) (?:and a half|setengah)\b'), (m) => '${m[1]}.5${m[2]}')
      .replaceAllMapped(
        RegExp(r'(?<![\w.])((?:rm|\$)? ?)(\d+(?:\.\d+)?) ?(?:k|grand)\b'),
        (m) => '${m[1]}${(double.parse(m[2]!) * 1000).round()}',
      )
      // "80 sen" alone, not "12 ringgit 80 sen".
      .replaceAllMapped(
        RegExp('(?<![\\w.])(?<!\\d(?: ?[a-z]+)?(?: and)? )(\\d{1,2}) ?(?:$cents)\\b'),
        (m) => '0.${m[1]!.padLeft(2, '0')}',
      );
  // "12:50" is what was said as "twelve fifty", unless there is another number.
  final clock = RegExp(r'(?<![\w.:])(\d{1,3}):(\d{2})(?![\w:])');
  final others = RegExp(r'\d').hasMatch(t.replaceAll(clock, ''));
  t = t.replaceAllMapped(clock, (m) => others ? ' ' : '${m[1]}.${m[2]}');
  return t.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Whether [word] is a name that ends in "s", such as Starbucks, and not several of something.
bool _isShop(String word) => spokenCategory(word).$2 && spokenCategory(word.substring(0, word.length - 1)).$1 == null;

bool _isCategory(String word, Iterable<Category> categories) =>
    categories.any((c) => _plain(c.name).split(' ').contains(_plain(word)));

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

  final words = text
      .replaceAll(RegExp(r'(?<=[a-z0-9])-(?=[a-z])|(?<=[a-z])-(?=\d)|(?<=\d)(?=[a-z]{3})'), ' ')
      .replaceAll(RegExp(r'[!?;"]|(?<!\d):|:(?!\d)|[.,](?=\s|$)'), ' ');
  final tokens = words.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  for (var i = 0; i < tokens.length; i++) {
    final w = tokens[i];
    final next = i + 1 < tokens.length ? tokens[i + 1] : null;
    final digit = open ? null : int.tryParse(w);
    var v = _small[w];
    // Malay: "dua belas" is 12, "dua puluh" 20.
    if (v != null && v < 10 && (next == 'belas' || next == 'puluh')) {
      v = next == 'belas' ? v + 10 : v * 10;
      i++;
    }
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
    } else if (w == 'hundred' && (i == 0 || int.tryParse(tokens[i - 1]) == null)) {
      // "Hundred twenty".
      part = 100;
      open = true;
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

/// [s] without what is not heard: signs, and whether it is one or several.
String _plain(String s) => s
    .toLowerCase()
    .replaceAll(RegExp("['’]"), '')
    .split(RegExp(r'[^a-z0-9\u00C0-\uFFFF]+'))
    .where((w) => w.isNotEmpty)
    .map((w) {
      if (w.length < 4 || w.endsWith('ss')) return w;
      if (w.endsWith('ie') || w.endsWith('ies')) return '${w.substring(0, w.lastIndexOf('ie'))}y';
      if (RegExp(r'(?:ch|sh|x|ss)es$').hasMatch(w)) return w.substring(0, w.length - 2);
      return w.endsWith('s') ? w.substring(0, w.length - 1) : w;
    })
    .join(' ');

/// Whether the [name] is in [text], both [_plain].
bool _says(String text, String name) => ' $text '.contains(' $name ');

/// Whether [name] is in [text] with other spaces, or with a letter or two heard differently.
bool _almostSays(String text, String name) {
  final wanted = name.replaceAll(' ', '');
  if (wanted.length < 5 || text.isEmpty) return false;
  final words = text.split(' ');
  final count = name.split(' ').length;
  for (var i = 0; i < words.length; i++) {
    for (var n = count > 1 ? count - 1 : 1; n <= count + 1 && i + n <= words.length; n++) {
      final heard = words.sublist(i, i + n).join();
      if (heard == wanted) return true;
      if (heard[0] == wanted[0] &&
          _apart(heard, wanted) <=
              (wanted.length < 7
                  ? 0
                  : wanted.length < 10
                  ? 1
                  : 2)) {
        return true;
      }
    }
  }
  return false;
}

/// How many letters have to change to make [a] into [b].
int _apart(String a, String b) {
  if ((a.length - b.length).abs() > 2) return 3;
  var row = [for (var j = 0; j <= b.length; j++) j];
  for (var i = 1; i <= a.length; i++) {
    final next = [i];
    for (var j = 1; j <= b.length; j++) {
      final change = row[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1);
      next.add([change, row[j] + 1, next[j - 1] + 1].reduce((x, y) => x < y ? x : y));
    }
    row = next;
  }
  return row.last;
}

/// A shop or person recorded before that is named in [text].
Habit? _shop(String text, Iterable<Txn> txns, TxType? type) {
  final said = _plain(text);
  final names = <String, Txn>{};
  for (final t in txns) {
    if (t.sharedExpenseId != null || t.type == TxType.transfer || (type != null && t.type != type)) continue;
    final name = _plain(t.payee);
    if (name.length > 2) names[name] = t;
  }
  final longestFirst = [...names.keys]..sort((a, b) => b.length.compareTo(a.length));
  final name =
      longestFirst.where((n) => _says(said, n)).firstOrNull ??
      longestFirst.where((n) => _almostSays(said, n)).firstOrNull;
  final last = names[name];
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
  final said = _plain(text);
  void consider(Category c, String name, String? item) {
    final n = _plain(name);
    if (n.length < 3 || n.length <= length || !_says(said, n)) return;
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
  for (final e in _alsoSaid.entries) {
    final c = builtInCategory(categories, e.key);
    if (c == null || (kind != null && c.kind != kind)) continue;
    for (final words in e.value) {
      consider(c, words, null);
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
    if (plain.isEmpty || words.length == 4 || _afterName.hasMatch(plain)) break;
    if (_filler.hasMatch(plain) || RegExp(r'\d').hasMatch(plain) || _small.containsKey(plain)) {
      if (words.isEmpty) continue;
      break;
    }
    final clean = w.replaceAll(RegExp(r'[.,!?]+$'), '');
    words.add(clean[0].toUpperCase() + clean.substring(1));
  }
  return words.join(' ');
}
