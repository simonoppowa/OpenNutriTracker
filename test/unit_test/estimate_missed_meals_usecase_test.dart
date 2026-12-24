import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_estimate.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/estimate_missed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';

const _estimate = MealEstimate(kcal: 520, carbs: 60, fat: 20, protein: 25);

class _Credentials extends Fake implements AiCredentialStorage {
  final AiSelection? selection;

  _Credentials(this.selection);

  @override
  Future<AiSelection?> readSelection() async => selection;
}

class _Selection extends Fake implements AiSelection {}

class _Api extends Fake implements MealItemsApi {
  final Object? error;
  List<ParsedMealItem>? asked;

  _Api([this.error]);

  @override
  Future<Map<int, MealEstimate>> requestEstimates(
    List<ParsedMealItem> foods,
  ) async {
    asked = foods;
    if (error != null) throw error!;
    return {0: _estimate};
  }
}

List<ParsedMealItem> _foods(int count) => [
  for (var i = 0; i < count; i++)
    ParsedMealItem(query: 'secret food $i', quantity: null, unit: null),
];

void main() {
  test('asks the configured model', () async {
    final useCase = EstimateMissedMealsUseCase(
      _Credentials(_Selection()),
      (_) => _Api(),
    );
    expect(await useCase.estimate(_foods(1)), {0: _estimate});
  });

  test('sends nothing without a usable provider, or without a miss', () async {
    MealItemsApi never(_) => throw StateError('must not be built');
    expect(
      await EstimateMissedMealsUseCase(
        _Credentials(null),
        never,
      ).estimate(_foods(1)),
      isEmpty,
    );
    expect(
      await EstimateMissedMealsUseCase(
        _Credentials(_Selection()),
        never,
      ).estimate(const []),
      isEmpty,
    );
  });

  test('a long list is cut to what one reply can hold', () async {
    final api = _Api();
    await EstimateMissedMealsUseCase(
      _Credentials(_Selection()),
      (_) => api,
    ).estimate(_foods(maxEstimatedFoods + 5));
    expect(api.asked, hasLength(maxEstimatedFoods));
  });

  test('every failure is an absent estimate, and logs no food', () async {
    final logged = <String>[];
    final subscription = Logger.root.onRecord.listen(
      (r) => logged.add('${r.message} ${r.error}'),
    );
    addTearDown(subscription.cancel);
    for (final error in [
      const MealInterpreterException('refused'),
      StateError('failed on secret food 0'),
    ]) {
      final useCase = EstimateMissedMealsUseCase(
        _Credentials(_Selection()),
        (_) => _Api(error),
      );
      expect(await useCase.estimate(_foods(1)), isEmpty);
    }
    expect(logged, isNotEmpty);
    expect(logged.join(), isNot(contains('secret food')));
  });
}
