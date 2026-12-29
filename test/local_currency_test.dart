import 'package:expense_tracker/core/currencies.dart';
import 'package:expense_tracker/core/time_zones.dart';
import 'package:expense_tracker/data/boot.dart';
import 'package:expense_tracker/data/db.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

void main() {
  setUp(() => Intl.defaultLocale = 'en_US');
  tearDown(() {
    Intl.defaultLocale = null;
    deviceTimeZone = null;
  });

  test('the first currency follows the location, not the language', () async {
    for (final (zone, currency) in [
      ('Asia/Kuala_Lumpur', 'MYR'),
      ('Asia/Kuching', 'MYR'),
      ('Asia/Singapore', 'SGD'),
      ('Asia/Calcutta', 'INR'),
      ('Asia/Kolkata', 'INR'),
      ('Europe/Berlin', 'EUR'),
      ('Europe/Sofia', 'EUR'),
      ('Europe/London', 'GBP'),
      ('America/New_York', 'USD'),
    ]) {
      deviceTimeZone = zone;
      final boot = await loadBoot(await AppDb.memory());
      expect(boot.settings.baseCurrency, currency, reason: zone);
      expect(isKnownCurrency(currencyOfTimeZone(zone)!), isTrue);
    }
  });

  test('without a known time zone it follows the region of the device', () {
    Intl.defaultLocale = 'en_GB';
    for (final zone in [null, 'UTC', 'Etc/GMT-8']) {
      deviceTimeZone = zone;
      expect(localCurrency(), 'GBP');
    }
  });

  test('a currency already chosen stays when the location changes', () async {
    final db = await AppDb.memory();
    deviceTimeZone = 'Asia/Kuala_Lumpur';
    final first = await loadBoot(db);
    await db.putDocument('settings', first.settings.toJson());
    deviceTimeZone = 'Asia/Bangkok';
    expect((await loadBoot(db)).settings.baseCurrency, 'MYR');
  });
}
