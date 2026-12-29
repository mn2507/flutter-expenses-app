import 'package:expense_tracker/core/money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseDecimal', () {
    test('reads dot and comma decimals', () {
      expect(parseDecimal('12.5'), 12.5);
      expect(parseDecimal('12,50'), 12.5);
      expect(parseDecimal('1,234.50'), 1234.5);
      expect(parseDecimal('1.234,50'), 1234.5);
      expect(parseDecimal('1,234'), 1234);
      expect(parseDecimal('1,234,567'), 1234567);
      expect(parseDecimal(r'$ 45.00'), 45);
    });

    test('rejects text', () {
      expect(parseDecimal(''), isNull);
      expect(parseDecimal('abc'), isNull);
    });
  });

  group('minor units', () {
    test('respect each currency', () {
      expect(parseMoney('12.34', 'USD'), 1234);
      expect(parseMoney('1200', 'JPY'), 1200);
      expect(parseMoney('1.234', 'KWD'), 1234);
      expect(plainAmount(1234, 'USD'), '12.34');
      expect(plainAmount(5, 'USD'), '0.05');
      expect(plainAmount(1200, 'JPY'), '1200');
      expect(plainAmount(-1234, 'KWD'), '-1.234');
    });

    test('format with symbol and sign', () {
      expect(formatMoney(123456, 'USD'), r'$1,234.56');
      expect(formatMoney(500, 'USD', sign: true), r'+$5.00');
      expect(formatMoney(1200, 'JPY'), '¥1,200');
    });
  });

  group('splitting', () {
    test('even split never loses a cent', () {
      expect(splitEvenly(1000, 3), [334, 333, 333]);
      expect(splitEvenly(100, 4), [25, 25, 25, 25]);
      expect(splitEvenly(1, 3), [1, 0, 0]);
      expect(splitEvenly(-1000, 3), [-334, -333, -333]);
      for (final total in [1, 7, 99, 100, 1001, 12345]) {
        for (var n = 1; n <= 7; n++) {
          expect(splitEvenly(total, n).reduce((a, b) => a + b), total);
        }
      }
    });

    test('weighted split adds up exactly', () {
      expect(splitByWeights(1000, [1, 1, 1]).reduce((a, b) => a + b), 1000);
      expect(splitByWeights(1000, [50, 30, 20]), [500, 300, 200]);
      expect(splitByWeights(100, [2, 1]), [67, 33]);
      expect(splitByWeights(100, [0, 0]), [0, 0]);
      expect(splitByWeights(999, [33.3, 33.3, 33.4]).reduce((a, b) => a + b), 999);
    });
  });
}
