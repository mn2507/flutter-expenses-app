import 'package:expense_tracker/data/boot.dart';
import 'package:expense_tracker/data/db.dart';
import 'package:expense_tracker/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

/// A device that started with an earlier version, without the subcategories
/// that came later.
Future<AppDb> earlierVersion() async {
  final db = await AppDb.memory();
  final before = defaultCategories().takeWhile((c) => c.id != 'cat_groceries_supermarket');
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

  test('a category the user made their own is left alone', () async {
    final db = await earlierVersion();
    Category builtIn(String id) => defaultCategories().firstWhere((c) => c.id == id);
    await db.putAll(Stores.categories, {
      'cat_pets': builtIn('cat_pets').copyWith(name: 'Cats').toJson(),
      'mine': const Category(
        id: 'mine',
        name: 'Night market',
        kind: CategoryKind.expense,
        icon: 'store',
        color: 1,
        parentId: 'cat_groceries',
      ).toJson(),
    });
    await db.delete(Stores.categories, 'cat_travel');

    expect(await inside(db, 'cat_pets'), isEmpty);
    expect(await inside(db, 'cat_groceries'), {'Night market'});
    expect(await inside(db, 'cat_travel'), isEmpty);
    expect(await inside(db, 'cat_education'), isNotEmpty);
  });
}
