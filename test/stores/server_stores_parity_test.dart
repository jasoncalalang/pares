import 'dart:convert';
import 'dart:io';

import 'package:mealpal_ph/data/shopping_stops.dart';
import 'package:mealpal_ph/data/store_tiles.dart';
import 'package:mealpal_ph/mealpal_ph.dart';
import 'package:test/test.dart';

/// The server prices each ingredient at the store this app will list it
/// under, from its own copy of the rule (stores.json). If the two drift, the
/// grocery list shows one store's name over another store's price.
void main() {
  final json =
      jsonDecode(
            File('server/src/main/resources/stores.json').readAsStringSync(),
          )
          as Map<String, dynamic>;
  final stores = (json['stores'] as List).cast<Map<String, dynamic>>();
  final sells = (json['sells'] as Map<String, dynamic>).map(
    (kind, types) => MapEntry(kind, (types as List).cast<String>()),
  );

  test('the server has the stores a person can pick, in the same order', () {
    expect(
      [for (final s in stores) (s['id'], s['type'])],
      [
        for (final t in [...chainTiles, ...localTiles])
          (t.id, storeById(t.id)!.type.name),
      ],
    );
  });

  test('for every choice of stores, both file every kind at the same one', () {
    final week = [
      DayPlan(
        weekday: Weekday.mon,
        meals: [
          PlannedMeal(
            slot: MealSlot.lunch,
            name: 'One of each',
            kcal: 500,
            pricePhp: 13,
            ingredients: [
              for (final k in GroceryKind.values)
                MealIngredient(
                  id: k.name,
                  name: k.name,
                  kind: k,
                  unit: IngredientUnit.g,
                  qty: 1,
                  pricePhp: 1,
                ),
            ],
          ),
        ],
      ),
    ];
    final ids = [for (final s in stores) s['id'] as String];

    // The rule as StoreMap.java applies it.
    String serverStore(String kind, Set<String> picked) {
      for (final type in sells[kind]!) {
        for (final s in stores) {
          if (s['type'] == type && picked.contains(s['id'])) {
            return s['id'] as String;
          }
        }
      }
      return 'elsewhere';
    }

    for (var bits = 0; bits < 1 << ids.length; bits++) {
      final picked = {
        for (var i = 0; i < ids.length; i++)
          if (bits & (1 << i) != 0) ids[i],
      };
      final list = groceryListFor(
        week: week,
        stops: shoppingStopsFor(picked),
        budgetPhp: 2000,
      );
      final app = {
        for (final section in list.sections)
          for (final item in section.items) item.id!: section.storeId,
      };
      expect(app, {
        for (final k in GroceryKind.values)
          k.name: serverStore(k.name, picked),
      }, reason: 'picked $picked');
    }
  });
}
