import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:intl/intl.dart';

import '../core/currencies.dart';
import '../core/time_zones.dart';
import 'db.dart';
import 'models.dart';

/// Everything read from the database when the app starts.
class BootData {
  BootData({required this.records, required this.settings, required this.rates});

  final Map<String, List<Json>> records;
  final AppSettings settings;
  final Rates rates;
}

Category _cat(String id, String name, CategoryKind kind, String icon, int color, int order, [String? parent]) =>
    Category(id: id, name: name, kind: kind, icon: icon, color: color, order: order, parentId: parent);

/// The categories a new user starts with. They can all be renamed, recolored
/// or removed.
List<Category> defaultCategories() {
  const e = CategoryKind.expense;
  const i = CategoryKind.income;
  var n = 0;
  return [
    _cat('cat_food', 'Food & Drink', e, 'restaurant', 0xFFF97316, n++),
    _cat('cat_food_restaurants', 'Restaurants', e, 'restaurant', 0xFFF97316, n++, 'cat_food'),
    _cat('cat_food_coffee', 'Coffee & Snacks', e, 'cafe', 0xFFF97316, n++, 'cat_food'),
    _cat('cat_food_delivery', 'Delivery', e, 'delivery', 0xFFF97316, n++, 'cat_food'),
    _cat('cat_food_bars', 'Bars & Drinks', e, 'bar', 0xFFF97316, n++, 'cat_food'),
    _cat('cat_groceries', 'Groceries', e, 'grocery', 0xFF22C55E, n++),
    _cat('cat_transport', 'Transport', e, 'car', 0xFF3B82F6, n++),
    _cat('cat_transport_fuel', 'Fuel', e, 'fuel', 0xFF3B82F6, n++, 'cat_transport'),
    _cat('cat_transport_public', 'Public Transport', e, 'train', 0xFF3B82F6, n++, 'cat_transport'),
    _cat('cat_transport_taxi', 'Taxi & Ride-hailing', e, 'taxi', 0xFF3B82F6, n++, 'cat_transport'),
    _cat('cat_transport_parking', 'Parking & Tolls', e, 'parking', 0xFF3B82F6, n++, 'cat_transport'),
    _cat('cat_shopping', 'Shopping', e, 'shopping', 0xFFEC4899, n++),
    _cat('cat_shopping_clothes', 'Clothes', e, 'clothes', 0xFFEC4899, n++, 'cat_shopping'),
    _cat('cat_shopping_electronics', 'Electronics', e, 'devices', 0xFFEC4899, n++, 'cat_shopping'),
    _cat('cat_shopping_gifts', 'Gifts', e, 'gift', 0xFFEC4899, n++, 'cat_shopping'),
    _cat('cat_home', 'Home', e, 'home', 0xFF8B5CF6, n++),
    _cat('cat_home_rent', 'Rent & Mortgage', e, 'rent', 0xFF8B5CF6, n++, 'cat_home'),
    _cat('cat_home_utilities', 'Utilities', e, 'bolt', 0xFF8B5CF6, n++, 'cat_home'),
    _cat('cat_home_internet', 'Internet & Phone', e, 'wifi', 0xFF8B5CF6, n++, 'cat_home'),
    _cat('cat_home_maintenance', 'Maintenance', e, 'tools', 0xFF8B5CF6, n++, 'cat_home'),
    _cat('cat_bills', 'Bills & Subscriptions', e, 'subscriptions', 0xFF06B6D4, n++),
    _cat('cat_health', 'Health', e, 'medical', 0xFFEF4444, n++),
    _cat('cat_health_pharmacy', 'Pharmacy', e, 'pharmacy', 0xFFEF4444, n++, 'cat_health'),
    _cat('cat_health_doctor', 'Doctor', e, 'medical', 0xFFEF4444, n++, 'cat_health'),
    _cat('cat_health_fitness', 'Fitness', e, 'fitness', 0xFFEF4444, n++, 'cat_health'),
    _cat('cat_entertainment', 'Entertainment', e, 'movie', 0xFFA855F7, n++),
    _cat('cat_travel', 'Travel', e, 'flight', 0xFF0EA5E9, n++),
    _cat('cat_education', 'Education', e, 'school', 0xFF6366F1, n++),
    _cat('cat_personal', 'Personal Care', e, 'spa', 0xFFD946EF, n++),
    _cat('cat_family', 'Family & Kids', e, 'child', 0xFFF59E0B, n++),
    _cat('cat_pets', 'Pets', e, 'pet', 0xFF84CC16, n++),
    _cat('cat_insurance', 'Insurance', e, 'insurance', 0xFF14B8A6, n++),
    _cat('cat_taxes', 'Taxes & Fees', e, 'tax', 0xFF64748B, n++),
    _cat('cat_donations', 'Donations', e, 'charity', 0xFFF43F5E, n++),
    _cat('cat_other', 'Other', e, 'other', 0xFF78716C, n++),
    _cat('cat_salary', 'Salary', i, 'salary', 0xFF10B981, n++),
    _cat('cat_business', 'Business', i, 'business', 0xFF0EA5E9, n++),
    _cat('cat_freelance', 'Freelance', i, 'freelance', 0xFF6366F1, n++),
    _cat('cat_investments', 'Investments', i, 'invest', 0xFF22C55E, n++),
    _cat('cat_interest', 'Interest', i, 'interest', 0xFF14B8A6, n++),
    _cat('cat_gifts_in', 'Gifts Received', i, 'gift', 0xFFEC4899, n++),
    _cat('cat_refunds', 'Refunds', i, 'refund', 0xFFF59E0B, n++),
    _cat('cat_other_income', 'Other Income', i, 'coins', 0xFF78716C, n++),
  ];
}

/// The device's time zone, such as Asia/Kuala_Lumpur. Set when the app starts.
String? deviceTimeZone;

/// The currency used where the device is, such as MYR in Malaysia. The time
/// zone tells the country without asking for the location. When it does not,
/// the device's region decides, and after that it is US dollars.
String localCurrency() {
  final here = currencyOfTimeZone(deviceTimeZone);
  if (here != null) return here;
  try {
    final code = NumberFormat.simpleCurrency(locale: Intl.defaultLocale).currencyName;
    if (code != null && isKnownCurrency(code)) return code;
  } catch (_) {}
  return 'USD';
}

/// The id of the app's owner in shared bills. It is the same on every device,
/// so the owner stays one person when devices sync.
const ownerId = 'me';

/// Gives the owner in [records] the fixed [ownerId], also on every bill and
/// group. Earlier versions made up an id on each device.
Map<String, List<Json>> withFixedOwner(Map<String, List<Json>> records) {
  final old = records[Stores.people]?.where((p) => p['isMe'] == true).firstOrNull?['id'];
  if (old is! String || old == ownerId) return records;
  return {
    for (final e in records.entries)
      e.key: [
        for (final r in e.value) jsonDecode(jsonEncode(r).replaceAll(jsonEncode(old), jsonEncode(ownerId))) as Json,
      ],
  };
}

/// Reads all stored data and, on first launch, creates the starting
/// categories and the owner's own entry for shared bills.
Future<BootData> loadBoot(AppDb db) async {
  final stored = <String, List<Json>>{for (final s in Stores.collections) s: await db.all(s)};
  final records = withFixedOwner(stored);
  if (!identical(records, stored)) {
    for (final s in [Stores.people, Stores.groups, Stores.sharedExpenses, Stores.activity]) {
      await db.replace(s, {for (final r in records[s]!) str(r, 'id'): r}, old: stored[s]!.map((r) => str(r, 'id')));
    }
  }

  final defaults = {for (final c in defaultCategories()) c.id: c.toJson()};
  await db.stampOldRecords({
    for (final e in records.entries)
      // Only looked through the one time there is something to stamp.
      e.key: e.value
          .where((r) => !const DeepCollectionEquality().equals(r, defaults[r['id']]))
          .map((r) => str(r, 'id')),
  });

  final settingsJson = await db.get(Stores.kv, 'settings');
  final settings = settingsJson == null
      ? AppSettings(baseCurrency: localCurrency())
      : AppSettings.fromJson(settingsJson);
  final ratesJson = await db.get(Stores.kv, 'rates');
  final rates = ratesJson == null ? const Rates() : Rates.fromJson(ratesJson);

  if (records[Stores.categories]!.isEmpty) {
    await db.putDefaults(Stores.categories, defaults);
    records[Stores.categories] = [...defaults.values];
  }
  if (!records[Stores.people]!.any((p) => p['isMe'] == true)) {
    const me = Person(id: ownerId, name: 'You', color: 0xFF5B5BD6, isMe: true);
    await db.putDefaults(Stores.people, {me.id: me.toJson()});
    records[Stores.people] = [...records[Stores.people]!, me.toJson()];
  }
  return BootData(records: records, settings: settings, rates: rates);
}
