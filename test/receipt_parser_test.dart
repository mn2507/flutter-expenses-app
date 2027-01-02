import 'dart:math' as math;

import 'package:expense_tracker/logic/receipt_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 27);

  test('reads a restaurant receipt', () {
    const text = '''
THE HUNGRY FORK
123 Main Street, Springfield
Tel: 555-0134
Date: 12/20/2026 7:45 PM
Table 12   Guests 2

2 Margherita Pizza      28.00
1 Caesar Salad           9.50
Sparkling Water x 2      6.00

Subtotal                43.50
Tax 8%                   3.48
Tip                      8.00
TOTAL                  \$54.98
VISA ****1234           54.98
Thank you!
''';
    final r = parseReceipt(text, defaultCurrency: 'USD', monthFirst: true, now: now);
    expect(r.merchant, 'The Hungry Fork');
    expect(r.total, 5498);
    expect(r.subtotal, 4350);
    expect(r.tax, 348);
    expect(r.tip, 800);
    expect(r.currency, 'USD');
    expect(r.date, DateTime(2026, 12, 20, 19, 45));
    expect(r.items.map((i) => i.name), ['Margherita Pizza', 'Caesar Salad', 'Sparkling Water']);
    expect(r.items.map((i) => i.amount), [2800, 950, 600]);
    expect(r.items.first.quantity, 2);
    expect(r.categoryHint, 'cat_food_restaurants');
  });

  test('reads a Malaysian grocery receipt with day-first dates', () {
    const text = '''
JAYA GROCER SDN BHD
(Co. No. 123456-X)
Lot G-01, The Gardens Mall
SST ID: W10-1808-32000001
25/12/2026 14:03

MILK 1L                    7.90
BREAD WHOLEMEAL            4.50
EGGS GRADE A 10S          12.90
BANANA                     3.25

TOTAL ITEMS: 4
SUBTOTAL               RM 28.55
ROUNDING                   0.00
TOTAL                  RM 28.55
CASH                      50.00
CHANGE                    21.45
''';
    final r = parseReceipt(text, defaultCurrency: 'USD', now: now);
    expect(r.merchant, 'Jaya Grocer Sdn Bhd');
    expect(r.currency, 'MYR');
    expect(r.currencyDetected, isTrue);
    expect(r.total, 2855);
    expect(r.date, DateTime(2026, 12, 25, 14, 3));
    expect(r.items.length, 4);
    expect(r.items.last.name, 'Banana');
    expect(r.categoryHint, 'cat_groceries');
  });

  group('works out what was bought', () {
    (String?, bool) category(String text) {
      final r = parseReceipt(text, defaultCurrency: 'MYR', now: now);
      return (r.categoryHint, r.categoryClear);
    }

    test('petrol, even from a station with a shop', () {
      expect(category('PETRONAS\nKEDAI MESRA MART\nPump 4\nPRIMAX 95\n29.27 LITRE x 2.05\nTotal RM 60.00'), (
        'cat_transport_fuel',
        true,
      ));
      expect(category('SHELL SELECT\nV-POWER 97\nPUMP NO: 3\n20.100 L   3.35\nTOTAL   67.34'), (
        'cat_transport_fuel',
        true,
      ));
      // The name of the station did not come out.
      expect(category('ABC ENTERPRISE\nRON95\nPump 2\n12.20 litre\nTotal 25.00'), ('cat_transport_fuel', true));
    });

    test('words inside other words do not count', () {
      // "Steak" is not tea, "Smart" is not a mart.
      expect(category('SMART SOLUTIONS\nService   10.00\nTotal 10.00').$1, isNull);
    });

    test('nothing to go by', () => expect(category('ALPHA BETA\nThing 5.00\nTotal 5.00'), (null, false)));
  });

  group('dates that came out badly', () {
    DateTime? date(String line) =>
        parseReceipt('SHOP\n$line\nTotal 5.00', defaultCurrency: 'MYR', monthFirst: false, now: now).date;

    test('without the lines between', () {
      expect(date('ID:22092026 10:52'), DateTime(2026, 9, 22, 10, 52));
      expect(date('Date 2209-2026'), DateTime(2026, 9, 22));
      expect(date('22-04   26 18:37'), DateTime(2026, 4, 22, 18, 37));
    });

    test('with letters for digits', () {
      expect(date('Date: O3/1O/2O26'), DateTime(2026, 10, 3));
      expect(date('Date: 1l/0S/2026'), DateTime(2026, 5, 11));
    });

    test('the day and month swapped, when it would be in the future', () {
      final r = parseReceipt(
        'SHOP\n02/12/2026 08:14',
        defaultCurrency: 'USD',
        monthFirst: false,
        now: DateTime(2026, 3),
      );
      expect(r.date, DateTime(2026, 2, 12, 8, 14));
    });

    test('other numbers stay numbers', () {
      expect(date('Tel 03 12 2026'), isNull);
      expect(date('GST ID: 000120122026'), isNull);
      expect(date('Receipt 10:52'), isNull);
    });
  });

  test('handles European decimals and the euro', () {
    const text = '''
Café de Paris
14.11.2026
Croissant            2,40 €
Café crème           4,20 €
TOTAL TTC            6,60 €
''';
    final r = parseReceipt(text, defaultCurrency: 'USD', now: now);
    expect(r.currency, 'EUR');
    expect(r.total, 660);
    expect(r.date, DateTime(2026, 11, 14));
    expect(r.items.map((i) => i.amount), [240, 420]);
  });

  test('takes the total from the next line when label and value are split', () {
    const text = '''
Corner Pharmacy
2026-12-01
Vitamin C   12.00
Grand Total
12.00
''';
    final r = parseReceipt(text, defaultCurrency: 'USD', now: now);
    expect(r.total, 1200);
    expect(r.date, DateTime(2026, 12, 1));
    expect(r.categoryHint, 'cat_health_pharmacy');
  });

  test('zero-decimal currencies', () {
    const text = '''
ファミリーマート
2026/12/24
おにぎり ¥150
お茶 ¥120
合計 ¥270
''';
    final r = parseReceipt(text, defaultCurrency: 'USD', now: now);
    expect(r.currency, 'JPY');
    expect(r.total, 270);
  });

  test('falls back to the largest amount without a total line', () {
    const text = '''
Quick Stop
Coffee 3.50
Bagel 2.75
6.25
''';
    final r = parseReceipt(text, defaultCurrency: 'USD', now: now);
    expect(r.total, 625);
    expect(r.currencyDetected, isFalse);
  });

  test('ignores dates in the future and nonsense input', () {
    final r = parseReceipt('hello world\n31/12/2099', defaultCurrency: 'USD', now: now);
    expect(r.date, isNull);
    expect(r.total, isNull);
    expect(parseReceipt('', defaultCurrency: 'USD', now: now).isEmpty, isTrue);
  });

  test('rebuilds rows from text fragments', () {
    final rows = rowsFromLines(const [
      OcrLine('12.50', 300, 102, 350, 118),
      OcrLine('Burger', 10, 100, 120, 116),
      OcrLine('TOTAL', 10, 140, 90, 156),
      OcrLine('12.50', 300, 141, 350, 157),
    ]);
    expect(rows, 'Burger   12.50\nTOTAL   12.50');
  });

  // language: (text, currency, total, date, number of items)
  final languages = {
    'Chinese, in Malaysia': (
      '''
海底捞火锅（吉隆坡店）
电话：03-21418888
日期：2026年12月24日 19:32
桌号：A12   人数：4
品名   数量  金额
番茄锅底   1   38.00
肥牛   2   76.00
虾滑   1   32.00
酸梅汤   4   24.00
小计   170.00
服务费 10%   17.00
合计   RM 187.00
现金   200.00
找零   13.00
谢谢惠顾''',
      'MYR',
      18700,
      DateTime(2026, 12, 24, 19, 32),
      4,
    ),
    'Chinese': (
      '''
永辉超市
2026-11-03 10:15:22
蒙牛纯牛奶   65.00
苹果   12.80
面包   9.90
商品总数   3
应付金额   ¥87.70
优惠   7.70
实付金额   ¥80.00
微信支付   80.00''',
      'CNY',
      8000,
      DateTime(2026, 11, 3, 10, 15),
      3,
    ),
    'Japanese': (
      '''
セブン-イレブン
東京都千代田区
2026年12月20日(日) 08:45
おにぎり 鮭   ¥150
お茶 500ml   ¥120
サンドイッチ   ¥330
小計   ¥600
消費税(8%)   ¥48
合計   ¥648
お預り   ¥1,000
お釣り   ¥352''',
      'JPY',
      648,
      DateTime(2026, 12, 20, 8, 45),
      3,
    ),
    'Korean': (
      '''
스타벅스 강남점
2026-12-19 14:20
아메리카노   4,500
카페라떼   5,000
치즈케이크   7,500
소계   17,000
합계   17,000원
카드   17,000''',
      'KRW',
      17000,
      DateTime(2026, 12, 19, 14, 20),
      3,
    ),
    'Hindi': (
      '''
शर्मा किराना स्टोर
दिनांक: 15/12/2026
चावल   120.00
दाल   85.00
तेल   150.00
उप योग   355.00
कर   17.75
कुल राशि   ₹372.75
नकद   400.00
वापसी   27.25''',
      'INR',
      37275,
      DateTime(2026, 12, 15),
      3,
    ),
    'Tamil': (
      '''
முருகன் மளிகை கடை
தேதி: 14/12/2026
அரிசி   25.00
பருப்பு   8.50
எண்ணெய்   18.00
மொத்தம்   RM 51.50
ரொக்கம்   60.00
மீதி   8.50''',
      'MYR',
      5150,
      DateTime(2026, 12, 14),
      3,
    ),
    'Malay': (
      '''
Restoran Nasi Kandar Pelita
Tarikh: 23/12/2026 13:05
Nasi Kandar   12.50
Teh Ais   2.80
Ayam Goreng   7.00
Jumlah Kecil   22.30
Cukai SST 6%   1.34
Pelarasan Penggenapan   0.01
Jumlah Besar   RM 23.65
Tunai   50.00
Baki   26.35''',
      'MYR',
      2365,
      DateTime(2026, 12, 23, 13, 5),
      3,
    ),
    'Indonesian': (
      '''
WARUNG BU TINI
Jl. Sudirman No 12, Jakarta
20/12/2026 12:40
2 NASI GORENG   50,000
1 ES TEH MANIS   8,000
Sub Total   58,000
PB1 10%   5,800
TOTAL   63,800
TUNAI   100,000
KEMBALI   36,200''',
      'IDR',
      6380000,
      DateTime(2026, 12, 20, 12, 40),
      2,
    ),
  };
  for (final MapEntry(key: language, value: (text, currency, total, date, items)) in languages.entries) {
    test('reads a receipt in $language', () {
      final r = parseReceipt(text, defaultCurrency: 'MYR', now: now);
      expect((r.currency, r.total, r.date, r.items.length), (currency, total, date, items));
      expect(r.merchant, isNotNull);
      expect(r.otherTotals, isEmpty);
    });
  }

  test('pays what is left after rounding, and Sdn Bhd is no dinar', () {
    const text = '''
99 SPEED MART S/B (519537-X)
SDN BHD 5
12-11-26 8:15PM
DETTOL SOAP
9556001   2 X 4.25   8.50
MILO 1KG
9556002   18.99
TOTAL SALES (INCLUSIVE GST)   27.49
ROUNDING ADJ   0.01
ROUNDED TOTAL (RM)   27.50
CASH   50.00
CHANGE   22.50
''';
    final r = parseReceipt(text, defaultCurrency: 'MYR', now: now);
    expect((r.currency, r.total), ('MYR', 2750));
    expect(r.items.map((i) => (i.name, i.quantity, i.amount)), [('Dettol Soap', 2, 850), ('Milo 1kg', 1, 1899)]);
  });

  test('offers the other totals when the figures do not settle it', () {
    final r = parseReceipt('KEDAI KITA\nTotal   18.00\nTotal   16.20\n', defaultCurrency: 'MYR', now: now);
    expect({r.total, ...r.otherTotals}, {1800, 1620});
    expect(r.withTotal(r.otherTotals.first).total, r.otherTotals.first);
  });

  /// [text] at [x], [y], as seen on a photo turned by [degrees].
  OcrPiece piece(String text, double x, double y, double degrees, {double width = 200, double confidence = 1}) {
    final a = degrees * math.pi / 180;
    math.Point<double> at(double x, double y) =>
        math.Point(x * math.cos(a) - y * math.sin(a), x * math.sin(a) + y * math.cos(a));
    return OcrPiece(text, [at(x, y), at(x + width, y), at(x + width, y + 24), at(x, y + 24)], confidence: confidence);
  }

  for (final degrees in [0.0, 9.0, -14.0, 90.0, 180.0]) {
    test('keeps prices on their rows on a photo turned by $degrees degrees', () {
      final rows = rowsFromLines(
        straighten([
          for (final (i, name) in ['Milk', 'Bread', 'Eggs', 'Total'].indexed) ...[
            piece(name, 0, i * 32, degrees),
            piece('$i.50', 600, i * 32, degrees, width: 50),
          ],
        ]),
      );
      expect(rows, 'Milk   0.50\nBread   1.50\nEggs   2.50\nTotal   3.50');
    });
  }

  test('reads sums that are written without cents', () {
    ParsedReceipt read(String text) => parseReceipt(text, defaultCurrency: 'MYR', now: DateTime(2026, 12, 27));
    expect(read('TAXI\nDate: 05/11/24\nMiles: 11.4\nGR. Total: £81').total, 8100);
    final bill = read('Warung Pak Din\n12/11/26\nNasi lemak 7\nTeh ais 3/-\nJumlah RM 10/-');
    expect(bill.total, 1000);
    expect(bill.items.map((i) => (i.name, i.amount)), [('Nasi lemak', 700), ('Teh ais', 300)]);
    // Nothing of the kind where sums do have cents.
    expect(read('Kedai\nTable 12\nKopi 2.50\nTotal 2.50').items.single.name, 'Kopi');
  });

  test('does not take ground coffee for a rounded total', () {
    final r = parseReceipt('Kedai Kopi\nGround coffee 58.00\nKaya 8.00\nTotal 66.00', defaultCurrency: 'MYR');
    expect((r.total, r.items.length), (6600, 2));
  });

  test('takes the last figure for the total when the ones above add up to it', () {
    final bill = parseReceipt('Ali Trading\nPaku 12.50\nCat 30.00\nBerus 7.50\n50.00', defaultCurrency: 'MYR');
    expect(bill.total, 5000);
    expect(bill.otherTotals, isEmpty);
    // One was misread, so there is a choice.
    final misread = parseReceipt('Ali Trading\nPaku 12.50\nCat 80.00\nBerus 7.50\n150.00', defaultCurrency: 'MYR');
    expect(misread.total, 15000);
    expect(misread.otherTotals, [10000]);
  });

  test('reads Thai and Arabic labels, and the digits of other scripts', () {
    final thai = parseReceipt('ร้านอาหาร\nข้าวผัด 60.00\nรวมทั้งสิ้น 60.00', defaultCurrency: 'MYR');
    expect((thai.total, thai.currency), (6000, 'THB'));
    expect(parseReceipt('مطعم\n٤٥.٥٠ المجموع', defaultCurrency: 'AED').total, 4550);
  });
}
