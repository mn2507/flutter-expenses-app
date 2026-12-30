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
    _cat('cat_personal', 'Personal Care', e, 'spa', 0xFFD946EF, n++),
    _cat('cat_education', 'Education', e, 'school', 0xFF6366F1, n++),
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
    // Added later. New ones go at the end, so the numbers above stay the same.
    // This one takes the number after Transport's, which only a subcategory has.
    _cat('cat_vehicle', 'Vehicle Maintenance', e, 'repair', 0xFF0F766E, 7),
    _cat('cat_groceries_supermarket', 'Supermarket', e, 'cart', 0xFF22C55E, n++, 'cat_groceries'),
    _cat('cat_groceries_market', 'Market', e, 'store', 0xFF22C55E, n++, 'cat_groceries'),
    _cat('cat_groceries_bakery', 'Bakery', e, 'bakery', 0xFF22C55E, n++, 'cat_groceries'),
    _cat('cat_groceries_household', 'Household Items', e, 'cleaning', 0xFF22C55E, n++, 'cat_groceries'),
    _cat('cat_bills_streaming', 'Streaming', e, 'tv', 0xFF06B6D4, n++, 'cat_bills'),
    _cat('cat_bills_software', 'Apps & Software', e, 'cloud', 0xFF06B6D4, n++, 'cat_bills'),
    _cat('cat_bills_memberships', 'Memberships', e, 'card', 0xFF06B6D4, n++, 'cat_bills'),
    _cat('cat_entertainment_movies', 'Movies', e, 'movie', 0xFFA855F7, n++, 'cat_entertainment'),
    _cat('cat_entertainment_games', 'Games', e, 'game', 0xFFA855F7, n++, 'cat_entertainment'),
    _cat('cat_entertainment_music', 'Music', e, 'music', 0xFFA855F7, n++, 'cat_entertainment'),
    _cat('cat_entertainment_events', 'Events', e, 'ticket', 0xFFA855F7, n++, 'cat_entertainment'),
    _cat('cat_entertainment_sports', 'Sports', e, 'sports', 0xFFA855F7, n++, 'cat_entertainment'),
    _cat('cat_travel_flights', 'Flights', e, 'flight', 0xFF0EA5E9, n++, 'cat_travel'),
    _cat('cat_travel_hotels', 'Hotels', e, 'hotel', 0xFF0EA5E9, n++, 'cat_travel'),
    _cat('cat_travel_car', 'Car Rental', e, 'car', 0xFF0EA5E9, n++, 'cat_travel'),
    _cat('cat_travel_activities', 'Activities', e, 'beach', 0xFF0EA5E9, n++, 'cat_travel'),
    _cat('cat_education_tuition', 'Tuition', e, 'school', 0xFF6366F1, n++, 'cat_education'),
    _cat('cat_education_courses', 'Courses', e, 'freelance', 0xFF6366F1, n++, 'cat_education'),
    _cat('cat_education_books', 'Books', e, 'book', 0xFF6366F1, n++, 'cat_education'),
    _cat('cat_personal_hair', 'Haircut', e, 'haircut', 0xFFD946EF, n++, 'cat_personal'),
    _cat('cat_personal_skincare', 'Skincare & Makeup', e, 'star', 0xFFD946EF, n++, 'cat_personal'),
    _cat('cat_personal_spa', 'Spa & Massage', e, 'spa', 0xFFD946EF, n++, 'cat_personal'),
    _cat('cat_family_childcare', 'Childcare', e, 'child', 0xFFF59E0B, n++, 'cat_family'),
    _cat('cat_family_school', 'School', e, 'school', 0xFFF59E0B, n++, 'cat_family'),
    _cat('cat_family_toys', 'Toys', e, 'game', 0xFFF59E0B, n++, 'cat_family'),
    _cat('cat_family_parents', 'Parents', e, 'family', 0xFFF59E0B, n++, 'cat_family'),
    _cat('cat_pets_food', 'Pet Food', e, 'pet', 0xFF84CC16, n++, 'cat_pets'),
    _cat('cat_pets_vet', 'Vet', e, 'medical', 0xFF84CC16, n++, 'cat_pets'),
    _cat('cat_pets_grooming', 'Grooming', e, 'haircut', 0xFF84CC16, n++, 'cat_pets'),
    _cat('cat_insurance_medical', 'Medical Insurance', e, 'medical', 0xFF14B8A6, n++, 'cat_insurance'),
    _cat('cat_insurance_car', 'Car Insurance', e, 'car', 0xFF14B8A6, n++, 'cat_insurance'),
    _cat('cat_insurance_life', 'Life Insurance', e, 'family', 0xFF14B8A6, n++, 'cat_insurance'),
    _cat('cat_taxes_income', 'Income Tax', e, 'tax', 0xFF64748B, n++, 'cat_taxes'),
    _cat('cat_taxes_bank', 'Bank Fees', e, 'bank', 0xFF64748B, n++, 'cat_taxes'),
    _cat('cat_taxes_fines', 'Fines', e, 'flag', 0xFF64748B, n++, 'cat_taxes'),
    _cat('cat_salary_monthly', 'Monthly Pay', i, 'salary', 0xFF10B981, n++, 'cat_salary'),
    _cat('cat_salary_bonus', 'Bonus', i, 'star', 0xFF10B981, n++, 'cat_salary'),
    _cat('cat_salary_overtime', 'Overtime', i, 'work', 0xFF10B981, n++, 'cat_salary'),
    _cat('cat_salary_allowance', 'Allowance', i, 'cash', 0xFF10B981, n++, 'cat_salary'),
    _cat('cat_business_sales', 'Sales', i, 'store', 0xFF0EA5E9, n++, 'cat_business'),
    _cat('cat_business_services', 'Services', i, 'tools', 0xFF0EA5E9, n++, 'cat_business'),
    _cat('cat_freelance_projects', 'Projects', i, 'work', 0xFF6366F1, n++, 'cat_freelance'),
    _cat('cat_freelance_tips', 'Tips', i, 'coins', 0xFF6366F1, n++, 'cat_freelance'),
    _cat('cat_investments_dividends', 'Dividends', i, 'coins', 0xFF22C55E, n++, 'cat_investments'),
    _cat('cat_investments_gains', 'Capital Gains', i, 'invest', 0xFF22C55E, n++, 'cat_investments'),
    _cat('cat_investments_rent', 'Rental Income', i, 'rent', 0xFF22C55E, n++, 'cat_investments'),
    _cat('cat_investments_crypto', 'Crypto', i, 'crypto', 0xFF22C55E, n++, 'cat_investments'),
    _cat('cat_interest_savings', 'Savings Interest', i, 'savings', 0xFF14B8A6, n++, 'cat_interest'),
    _cat('cat_interest_deposit', 'Fixed Deposit', i, 'bank', 0xFF14B8A6, n++, 'cat_interest'),
    _cat('cat_gifts_in_birthday', 'Birthday', i, 'party', 0xFFEC4899, n++, 'cat_gifts_in'),
    _cat('cat_gifts_in_festive', 'Festive', i, 'gift', 0xFFEC4899, n++, 'cat_gifts_in'),
    _cat('cat_gifts_in_family', 'From Family', i, 'family', 0xFFEC4899, n++, 'cat_gifts_in'),
    _cat('cat_refunds_purchase', 'Purchase Refund', i, 'shopping', 0xFFF59E0B, n++, 'cat_refunds'),
    _cat('cat_refunds_tax', 'Tax Refund', i, 'tax', 0xFFF59E0B, n++, 'cat_refunds'),
    _cat('cat_refunds_reimbursement', 'Reimbursement', i, 'handshake', 0xFFF59E0B, n++, 'cat_refunds'),
    _cat('cat_other_income_cashback', 'Cashback', i, 'card', 0xFF78716C, n++, 'cat_other_income'),
    _cat('cat_other_income_selling', 'Sold Items', i, 'store', 0xFF78716C, n++, 'cat_other_income'),
    _cat('cat_other_income_prizes', 'Prizes', i, 'star', 0xFF78716C, n++, 'cat_other_income'),
    _cat('cat_vehicle_service', 'Servicing', e, 'tools', 0xFF0F766E, n++, 'cat_vehicle'),
    _cat('cat_vehicle_tires', 'Tires', e, 'tire', 0xFF0F766E, n++, 'cat_vehicle'),
    _cat('cat_vehicle_windscreen', 'Windscreen', e, 'windscreen', 0xFF0F766E, n++, 'cat_vehicle'),
    _cat('cat_vehicle_repairs', 'Repairs', e, 'build', 0xFF0F766E, n++, 'cat_vehicle'),
    _cat('cat_vehicle_wash', 'Car Wash', e, 'carwash', 0xFF0F766E, n++, 'cat_vehicle'),
    _cat('cat_vehicle_battery', 'Battery', e, 'battery', 0xFF0F766E, n++, 'cat_vehicle'),
    _cat('cat_vehicle_roadtax', 'Road Tax', e, 'tax', 0xFF0F766E, n++, 'cat_vehicle'),
    _cat('cat_bills_ai', 'AI Subscriptions', e, 'ai', 0xFF06B6D4, n++, 'cat_bills'),
    _cat('cat_bills_phone', 'Phone Bill', e, 'phone', 0xFF06B6D4, n++, 'cat_bills'),
    _cat('cat_bills_card', 'Credit Card Payment', e, 'card', 0xFF06B6D4, n++, 'cat_bills'),
    _cat('cat_personal_toiletries', 'Toiletries', e, 'soap', 0xFFD946EF, n++, 'cat_personal'),
  ];
}

/// What a device that started with an earlier version lacks of the built-in
/// categories, and those built-in ones that have changed since.
///
/// A category that was renamed or archived gets nothing new inside it, and
/// neither does one that already has something of the same name. Nothing the
/// user changed is touched, and nothing deleted comes back.
Map<String, Json> _newDefaults(AppDb db, List<Json> stored) {
  final here = {for (final c in stored.map(Category.fromJson)) c.id: c};
  final defaults = {for (final c in defaultCategories()) c.id: c};
  final later = defaults.keys.skipWhile((id) => id != 'cat_vehicle').toSet();
  bool fits(Category c) {
    if (here.values.any((h) => h.parentId == c.parentId && h.kind == c.kind && _sameName(h, c))) return false;
    if (c.parentId == null) return true;
    final parent = here[c.parentId] ?? (later.contains(c.parentId) ? defaults[c.parentId] : null);
    return parent != null && !parent.archived && parent.name == defaults[c.parentId]!.name;
  }

  final result = <String, Json>{};
  for (final c in defaults.values) {
    // A record with a stamp was changed or deleted, here or on another device.
    if (db.wasStored(Stores.categories, c.id)) continue;
    final old = here[c.id];
    final add = old == null
        ? later.contains(c.id) && fits(c)
        : !const DeepCollectionEquality().equals(old.toJson(), c.toJson());
    if (add) result[c.id] = c.toJson();
  }
  // Without its category a subcategory has no place.
  result.removeWhere(
    (_, c) => c['parentId'] != null && !here.containsKey(c['parentId']) && !result.containsKey(c['parentId']),
  );
  return result;
}

bool _sameName(Category a, Category b) => a.name.toLowerCase() == b.name.toLowerCase();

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
  } else {
    final added = _newDefaults(db, records[Stores.categories]!);
    if (added.isNotEmpty) {
      await db.putDefaults(Stores.categories, added);
      records[Stores.categories] = [
        for (final c in records[Stores.categories]!)
          if (!added.containsKey(c['id'])) c,
        ...added.values,
      ];
    }
  }
  if (!records[Stores.people]!.any((p) => p['isMe'] == true)) {
    const me = Person(id: ownerId, name: 'You', color: 0xFF5B5BD6, isMe: true);
    await db.putDefaults(Stores.people, {me.id: me.toJson()});
    records[Stores.people] = [...records[Stores.people]!, me.toJson()];
  }
  return BootData(records: records, settings: settings, rates: rates);
}
