import '../data/models.dart';
import 'quick.dart';

/// Things often bought in the built-in categories, by category id, offered as
/// details of an entry. What the user adds is offered too (see [itemChoices]).
const defaultItems = <String, List<String>>{
  'cat_food': ['Breakfast', 'Lunch', 'Dinner', 'Supper', 'Snacks', 'Drinks', 'Dessert'],
  'cat_food_coffee': ['Coffee', 'Tea', 'Juice', 'Cake'],
  'cat_groceries': [
    'Milk', 'Milk Powder', 'Eggs', 'Bread', 'Rice', 'Vegetables', 'Fruits', 'Chicken', //
    'Fish', 'Meat', 'Cooking Oil', 'Noodles', 'Snacks', 'Drinks', 'Sauces', 'Frozen Food',
  ],
  'cat_groceries_household': ['Detergent', 'Dish Soap', 'Tissue', 'Trash Bags', 'Floor Cleaner'],
  'cat_vehicle': ['Engine Oil', 'Oil Filter', 'Brake Pads', 'Wiper Blades', 'Air-con', 'Alignment'],
  'cat_vehicle_tires': ['New Tires', 'Puncture Repair', 'Balancing', 'Rotation'],
  'cat_shopping': ['Shirt', 'Pants', 'Shoes', 'Bag', 'Accessories'],
  'cat_home': ['Furniture', 'Light Bulbs', 'Plumbing', 'Electrical', 'Kitchenware'],
  'cat_bills_ai': ['ChatGPT', 'Claude', 'Gemini', 'Copilot'],
  'cat_bills_streaming': ['Netflix', 'Spotify', 'YouTube Premium', 'Disney+'],
  'cat_health': ['Medicine', 'Vitamins', 'Checkup', 'Dental', 'Glasses'],
  'cat_education': ['Textbooks', 'Stationery', 'Exam Fees'],
  'cat_personal': [
    'Face Wash', 'Toothpaste', 'Mouthwash', 'Body Wash', 'Shampoo', 'Toothbrush', //
    'Deodorant', 'Moisturizer', 'Sunscreen', 'Razor', 'Sanitary Pads',
  ],
  'cat_family': ['Diapers', 'Formula Milk', 'Baby Wipes', 'Clothes', 'Toys'],
  'cat_pets': ['Food', 'Litter', 'Treats', 'Medicine'],
};

/// The items to offer for [category], each once: those recorded before in its
/// family, most often first, then the built-in ones. Pass no [txns] for the
/// built-in ones alone, where others can see the screen.
List<String> itemChoices(Category category, Iterable<Category> categories, Iterable<Txn> txns) {
  final family = {category.id, for (final c in suboptions(categories, category)) c.id};
  final counts = <String, int>{};
  final names = <String, String>{};
  for (final t in txns) {
    if (!family.contains(t.categoryId)) continue;
    // A line with a price came from a receipt, where names are often cryptic.
    for (final i in t.items.where((i) => i.amount == 0)) {
      final key = i.name.toLowerCase();
      counts.update(key, (n) => n + 1, ifAbsent: () => 1);
      names.putIfAbsent(key, () => i.name);
    }
  }
  final used = names.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  final result = {for (final k in used) k: names[k]!};
  for (final id in {category.id, ?category.parentId}) {
    for (final name in defaultItems[id] ?? const <String>[]) {
      result.putIfAbsent(name.toLowerCase(), () => name);
    }
  }
  return [...result.values];
}

/// The items of an entry on one line.
String itemLine(Iterable<LineItem> items) => items.map((i) => i.name).join(', ');

/// Paying off a card. With the card kept as an account this is a transfer to
/// it: what was bought with the card is already counted as spending.
const cardPaymentCategory = 'cat_bills_card';
