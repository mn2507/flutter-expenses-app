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
    expect(r.categoryHint, 'Food & Drink');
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
    expect(r.categoryHint, 'Groceries');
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
    expect(r.categoryHint, 'Health');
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
}
