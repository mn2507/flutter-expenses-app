import 'package:expense_tracker/data/boot.dart';
import 'package:expense_tracker/data/db.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

/// A device that started with an earlier version, without the subcategories
/// that came later.
Future<AppDb> earlierVersion() async {
  final db = await AppDb.memory();
  final before = defaultCategories().takeWhile((c) => c.id != 'cat_vehicle');
  await db.putDefaults(Stores.categories, {for (final c in before) c.id: c.toJson()});
  return db;
}

Future<Set<String>> inside(AppDb db, String parent) async => {
  for (final c in (await loadBoot(db)).records[Stores.categories]!)
    if (c['parentId'] == parent) c['name']! as String,
};

void main() {
  test('someone who already uses the app gets the new subcategories once', () async {
    final db = await earlierVersion();
    expect(await inside(db, 'cat_salary'), {'Monthly Pay', 'Bonus', 'Overtime', 'Allowance'});

    await db.deleteAll(Stores.categories, [
      for (final id in ['monthly', 'bonus', 'overtime', 'allowance']) 'cat_salary_$id',
    ]);
    expect(await inside(db, 'cat_salary'), isEmpty, reason: 'what was deleted stays deleted');
  });

  test('what the user changed is left alone, and nothing comes twice', () async {
    final db = await earlierVersion();
    Category builtIn(String id) => defaultCategories().firstWhere((c) => c.id == id);
    await db.putAll(Stores.categories, {
      'cat_pets': builtIn('cat_pets').copyWith(name: 'Cats').toJson(),
      'mine': const Category(
        id: 'mine',
        name: 'bakery',
        kind: CategoryKind.expense,
        icon: 'store',
        color: 1,
        parentId: 'cat_groceries',
      ).toJson(),
    });
    await db.delete(Stores.categories, 'cat_travel');

    expect(await inside(db, 'cat_pets'), isEmpty);
    expect(await inside(db, 'cat_groceries'), {'bakery', 'Supermarket', 'Market', 'Household Items'});
    expect(await inside(db, 'cat_travel'), isEmpty);
    expect(await inside(db, 'cat_education'), isNotEmpty);
  });

  test('vehicle maintenance arrives as a whole, after transport', () async {
    final db = await earlierVersion();
    expect(await inside(db, 'cat_vehicle'), containsAll(['Tires', 'Windscreen', 'Repairs', 'Car Wash']));
    final top = [
      for (final c in (await loadBoot(db)).records[Stores.categories]!.map(Category.fromJson))
        if (c.parentId == null && c.kind == CategoryKind.expense) c,
    ]..sort((a, b) => a.order.compareTo(b.order));
    expect(top.map((c) => c.id).take(4), ['cat_food', 'cat_groceries', 'cat_transport', 'cat_vehicle']);
    expect(top.take(11).map((c) => c.id), contains('cat_personal'));
  });

  test('someone who made their own vehicle category does not get another', () async {
    final db = await earlierVersion();
    await db.put(
      Stores.categories,
      'mine',
      const Category(
        id: 'mine',
        name: 'Vehicle maintenance',
        kind: CategoryKind.expense,
        icon: 'car',
        color: 1,
      ).toJson(),
    );
    expect(await inside(db, 'cat_vehicle'), isEmpty);
  });
}
