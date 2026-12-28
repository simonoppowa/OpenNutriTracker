import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_toggle_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/meal_item_card.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/fake_favourites.dart';

void main() {
  final getIt = GetIt.instance;
  late FakeFavourites favourites;

  setUp(() {
    favourites = FakeFavourites();
    getIt.registerFactory<FavouriteToggleBloc>(
      () => FavouriteToggleBloc(favourites.get, favourites.toggle),
    );
  });

  tearDown(() async {
    await getIt.reset();
    await favourites.dispose();
  });

  Future<List<String?>> textsOnCard(WidgetTester tester, String source) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: MealItemCard(
            day: DateTime(2026, 10, 4),
            mealEntity: MealEntity(
              code: '1',
              name: 'Yam',
              url: null,
              mealQuantity: null,
              mealUnit: 'g',
              servingQuantity: null,
              servingUnit: null,
              servingSize: null,
              nutriments: MealNutrimentsEntity.empty(),
              source: MealSourceEntity.fdc,
              backendSource: source,
            ),
            addMealType: AddMealType.lunchType,
            usesImperialUnits: false,
          ),
        ),
      ),
    );
    await tester.pump();
    return tester
        .widgetList<Text>(find.byType(Text))
        .map((text) => text.data)
        .toList();
  }

  testWidgets('a TFDA food carries its source', (tester) async {
    expect(await textsOnCard(tester, 'tfda'), contains('TFDA'));
  });

  testWidgets('an unknown source shows no label', (tester) async {
    final unknown = await textsOnCard(tester, 'not_a_known_source');
    final known = await textsOnCard(tester, 'tfda');

    expect(known.where((text) => text != 'TFDA'), unknown);
  });
}
