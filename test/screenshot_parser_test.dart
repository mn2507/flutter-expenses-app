import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/logic/receipt_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 30, 21);
  List<ParsedReceipt> read(String text) => parseEntries(text, defaultCurrency: 'MYR', now: now);

  test('an e-wallet payment', () {
    final r = read('''
9:41   5G 85%
Transaction Details
-RM12.50
Payment
Merchant   Warung Pak Ali
Date & Time   30/12/2026 13:05:22
Payment Method   eWallet Balance
Wallet Ref   20261230111212800110171
Status   Successful
''').single;
    expect(r.type, TxType.expense);
    expect(r.total, 1250);
    expect(r.merchant, 'Warung Pak Ali');
    expect(r.date, DateTime(2026, 12, 30, 13, 5));
  });

  test('a bank transfer, with labels above their values', () {
    final r = read('''
12:01
Transfer Successful
RM 1,250.00
Recipient
SITI AMINAH 1234 5678 9012
Recipient's bank
Public Bank
From
Savings Account
Reference ID
QR12345678
Date
28 Dec 2026, 1:05 PM
''').single;
    expect(r.type, TxType.expense);
    expect(r.total, 125000);
    expect(r.merchant, 'Siti Aminah');
    expect(r.date, DateTime(2026, 12, 28, 13, 5));
    // "Public Bank" is not a pub.
    expect(r.categoryHint, isNull);
  });

  test('money received', () {
    final r = read('''
You've received
RM 80.00
From: Ahmad Bin Ismail
Yesterday, 8:15 PM
Available balance RM 1,280.00
''').single;
    expect(r.type, TxType.income);
    expect(r.total, 8000);
    expect(r.merchant, 'Ahmad Bin Ismail');
    expect(r.date, DateTime(2026, 12, 29, 20, 15));
  });

  test('a history with a heading for each day', () {
    final list = read('''
9:41   LTE 62%
Transactions
Available balance   RM 3,210.55
30 Dec 2026
STARBUCKS KLCC   -RM 18.90
SHELL SELECT   -RM 60.00
28 Dec 2026
SALARY DEC ACME   +RM 5,000.00
''');
    expect(list.map((e) => e.merchant), ['Starbucks Klcc', 'Shell Select', 'Salary Dec Acme']);
    expect(list.map((e) => e.total), [1890, 6000, 500000]);
    expect(list.map((e) => e.type), [TxType.expense, TxType.expense, TxType.income]);
    expect(list.map((e) => e.date), [DateTime(2026, 12, 30), DateTime(2026, 12, 30), DateTime(2026, 12, 28)]);
    expect(list.map((e) => e.categoryHint), ['cat_food_coffee', 'cat_transport_fuel', 'cat_salary']);
  });

  test('a history with the date under each name and the amount between', () {
    final list = read('''
History
Kedai Kopi Lim
-RM6.50
30 Dec 13:05
Ahmad
+RM20.00
2 Jan 08:00
''');
    expect(list.map((e) => e.merchant), ['Kedai Kopi Lim', 'Ahmad']);
    expect(list.map((e) => e.total), [650, 2000]);
    // The latest 2 January, not one still to come.
    expect(list.map((e) => e.date), [DateTime(2026, 12, 30, 13, 5), DateTime(2026, 1, 2, 8)]);
  });

  test('a history without signs, with amount and date on one row', () {
    final list = read('''
Activity
Ride to KL Sentral
29 Dec 2026, 6:10 PM   RM 14.00
Nasi Lemak House
27 Dec 2026, 12:30 PM   RM 22.40
''');
    expect(list.map((e) => e.merchant), ['Ride to KL Sentral', 'Nasi Lemak House']);
    expect(list.map((e) => e.total), [1400, 2240]);
    expect(list.map((e) => e.date), [DateTime(2026, 12, 29, 18, 10), DateTime(2026, 12, 27, 12, 30)]);
  });

  test('a history with the date between name and amount', () {
    final list = read('''
Kedai Kopi Lim
30 Dec 2026
RM6.50
Pasar Mini
29 Dec 2026
RM20.00
''');
    expect(list.map((e) => e.merchant), ['Kedai Kopi Lim', 'Pasar Mini']);
    expect(list.map((e) => e.date), [DateTime(2026, 12, 30), DateTime(2026, 12, 29)]);
  });

  test('names without what stands around them, and top-ups', () {
    final list = read('''
Reload eWallet   +RM100.00
30 Dec 2026, 9:00 AM
Money received from Mei   +RM45.00
27 Dec 2026, 10:12 AM
''');
    expect(list.map((e) => e.merchant), ['Reload eWallet', 'Mei']);
    expect(list.map((e) => e.isTopUp), [true, false]);
  });

  test('an order with discounts stays one purchase', () {
    final r = read('''
Order Details
Rubber Case   RM 25.00
USB Cable   RM 15.00
Merchandise Subtotal   RM 40.00
Shipping Discount   -RM 5.00
Voucher   -RM 3.00
Order Total   RM 32.00
''').single;
    expect(r.type, TxType.expense);
    expect(r.total, 3200);
    expect(r.items.map((i) => i.name), ['Rubber Case', 'USB Cable']);
  });

  test('a paper receipt is read as before', () {
    final r = read('''
JAYA GROCER SDN BHD
25/12/2026 14:03
MILK 1L   7.90
EGGS   12.90
TOTAL   RM 20.80
CASH RECEIVED   50.00
CHANGE   29.20
''').single;
    expect(r.type, TxType.expense);
    expect(r.total, 2080);
    expect(r.items.length, 2);
  });
}
