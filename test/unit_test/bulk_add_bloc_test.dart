import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_estimate.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_photo_interpreter.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_text_interpreter.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/estimate_missed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/pick_resolved_matches_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/read_meal_photo_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/read_meal_text_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_portion_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/search_products_usecase.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/bulk_add_bloc.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';

/// What a food needs to be logged; which of it a food lacks matters only to
/// the tests about that.
const _values = MealNutrimentsEntity(
  energyKcal100: 100,
  carbohydrates100: 10,
  fat100: 5,
  proteins100: 5,
  sugars100: null,
  saturatedFat100: null,
  fiber100: null,
);

MealEntity meal(
  String name, {
  double? servingQuantity,
  String? servingUnit,
  String? servingSize,
  String? mealUnit,
  List<MealPortionEntity> portions = const [],
  bool detailed = true,
  MealSourceEntity source = MealSourceEntity.off,
  MealNutrimentsEntity nutriments = _values,
}) => MealEntity(
  code: name,
  name: name,
  url: null,
  mealQuantity: null,
  mealUnit: mealUnit,
  servingQuantity: servingQuantity,
  servingUnit: servingUnit,
  servingSize: servingSize,
  portions: portions,
  detailed: detailed,
  source: source,
  nutriments: nutriments,
);

class _FakeSearch implements SearchProductsUseCase {
  final Map<String, List<MealEntity>> results;
  final bool throws;

  /// The full Open Food Facts record behind a thin hit, by code. Empty
  /// unless a test is about that lookup (#1472).
  final Map<String, MealEntity> fullRecords;

  /// Holds [fetchFullOffRecord] back until it completes.
  final Future<void>? fullRecordGate;

  _FakeSearch(
    this.results, {
    this.throws = false,
    this.fullRecords = const {},
    this.fullRecordGate,
  });

  @override
  Future<SearchProductsResult> searchOFFProductsByString(
    String searchString, {
    bool skipRemote = false,
  }) async {
    if (throws) throw StateError('down');
    return SearchProductsResult(
      meals: results[searchString] ?? const [],
      remoteSourceEmpty: false,
    );
  }

  @override
  Future<SearchProductsResult> searchFDCFoodByString(
    String searchString, {
    bool skipRemote = false,
    bool forResolution = false,
  }) async => const SearchProductsResult(meals: [], remoteSourceEmpty: false);

  @override
  Future<MealEntity?> fetchFullOffRecord(MealEntity meal) async {
    await fullRecordGate;
    return fullRecords[meal.code];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// No credential stored, so the use case always takes the parser path —
/// these tests are about the bloc, not about which reader produced the items.
ReadMealTextUseCase parserOnlyReader() => ReadMealTextUseCase(
  AiCredentialStorage(_EmptyStorage()),
  (_) => throw StateError('must not be built without a key'),
);

/// Same idea for photos: no credential, so the use case reports the feature
/// unavailable without ever building an interpreter.
ReadMealPhotoUseCase photoReaderWithoutKey() => ReadMealPhotoUseCase(
  AiCredentialStorage(_EmptyStorage()),
  (_) => throw StateError('must not be built without a key'),
);

/// A key *is* stored here, so the use case really builds an interpreter and
/// really takes the model path — which is the only way to exercise what
/// happens when that path fails.
ReadMealTextUseCase readerFailingWith(MealInterpreterException failure) {
  return ReadMealTextUseCase(
    AiCredentialStorage(
      _MapStorage({
        'AiApiKeyTag.anthropic': 'sk-test',
        'AiAssistEnabledTag': 'true',
      }),
    ),
    (_) => _AlwaysFailsInterpreter(failure),
  );
}

class _AlwaysFailsInterpreter implements MealTextInterpreter {
  final MealInterpreterException failure;

  _AlwaysFailsInterpreter(this.failure);

  @override
  Future<MealTextParseResult> interpret(String input, {String? localeCode}) =>
      throw failure;
}

/// A model that answers with exactly these items. The sibling of
/// [readerFailingWith]: a key is stored, so the use case really takes the
/// model path rather than falling back to the parser.
ReadMealTextUseCase readerReturning(List<ParsedMealItem> items) =>
    ReadMealTextUseCase(
      AiCredentialStorage(
        _MapStorage({
          'AiApiKeyTag.anthropic': 'sk-test',
          'AiAssistEnabledTag': 'true',
        }),
      ),
      (_) => _FixedInterpreter(items),
    );

class _FixedInterpreter implements MealTextInterpreter {
  final List<ParsedMealItem> items;

  _FixedInterpreter(this.items);

  @override
  Future<MealTextParseResult> interpret(String input, {String? localeCode}) async =>
      MealTextParseResult(items: items, errors: const []);
}

BulkAddBloc blocWithModelReply(
  Map<String, List<MealEntity>> results,
  List<ParsedMealItem> items,
) => BulkAddBloc(
  ResolveParsedMealsUseCase(_FakeSearch(results)),
  readerReturning(items),
  photoReaderWithoutKey(),
);

/// [blocWithModelReply] whose search also answers the full Open Food Facts
/// record behind a thin hit, by code (#1472).
BulkAddBloc blocWithFullRecords(
  Map<String, List<MealEntity>> results,
  Map<String, MealEntity> fullRecords,
  List<ParsedMealItem> items,
) => BulkAddBloc(
  ResolveParsedMealsUseCase(_FakeSearch(results, fullRecords: fullRecords)),
  readerReturning(items),
  photoReaderWithoutKey(),
);

BulkAddBloc blocWithFailingReader(
  Map<String, List<MealEntity>> results,
  MealInterpreterException failure,
) => BulkAddBloc(
  ResolveParsedMealsUseCase(_FakeSearch(results)),
  readerFailingWith(failure),
  photoReaderWithoutKey(),
);

BulkAddBloc blocWith(
  Map<String, List<MealEntity>> results, {
  ReadMealPhotoUseCase? photoReader,
}) => BulkAddBloc(
  ResolveParsedMealsUseCase(_FakeSearch(results)),
  parserOnlyReader(),
  photoReader ?? photoReaderWithoutKey(),
);

/// The only row, once [event] has changed the state. An event that changes
/// nothing emits nothing, and would leave this waiting.
Future<BulkAddRow> rowAfter(BulkAddBloc bloc, BulkAddEvent event) async {
  final next = bloc.stream.first;
  bloc.add(event);
  return (await next as BulkAddLoadedState).rows.single;
}

/// Candidates come back ranked, not in the order they were faked, so tests
/// that switch candidates have to look the wanted one up by name.
int _indexOf(BulkAddRow row, String name) =>
    row.resolved.candidates.indexWhere((c) => c.name == name);

Future<BulkAddLoadedState> parse(
  BulkAddBloc bloc,
  String text, {
  bool imperial = false,
}) async {
  bloc.add(ParseBulkTextEvent(text: text, usesImperialUnits: imperial));
  return await bloc.stream.firstWhere((s) => s is BulkAddLoadedState)
      as BulkAddLoadedState;
}

const _estimate = MealEstimate(kcal: 520, carbs: 60, fat: 20, protein: 25);

/// Answers when [gate] completes, and records what it was asked.
class _FakeEstimates extends Fake implements EstimateMissedMealsUseCase {
  final gate = Completer<Map<int, MealEstimate>>();
  final asked = <List<String>>[];

  @override
  Future<Map<int, MealEstimate>> estimate(List<ParsedMealItem> foods) {
    asked.add([for (final food in foods) food.query]);
    return gate.future;
  }
}

/// A bloc whose model read [items] and whose estimates wait on [estimates].
BulkAddBloc _blocEstimating(
  _FakeEstimates estimates,
  List<ParsedMealItem> items, {
  Map<String, List<MealEntity>> results = const {},
}) => BulkAddBloc(
  ResolveParsedMealsUseCase(_FakeSearch(results)),
  readerReturning(items),
  photoReaderWithoutKey(),
  estimateMissedMeals: estimates,
);

const _toast = ParsedMealItem(query: 'toast', quantity: 1, unit: null);
const _roti = ParsedMealItem(query: 'kottu roti', quantity: 2, unit: null);

/// Answers the match-picking request with [items] and counts the requests.
class _PickingApi extends Fake implements MealItemsApi {
  final List<ParsedMealItem> items;
  int calls = 0;

  /// Completes with the first request.
  final asked = Completer<void>();

  /// Holds the answer back until it completes, when set.
  Completer<void>? gate;

  _PickingApi(this.items);

  @override
  Future<MealTextParseResult> requestItems({
    required MealContent content,
    required String system,
  }) async {
    calls++;
    if (!asked.isCompleted) asked.complete();
    await gate?.future;
    return MealTextParseResult(items: items, errors: const []);
  }
}

PickResolvedMatchesUseCase _pickerWith(_PickingApi api) =>
    PickResolvedMatchesUseCase(
      AiCredentialStorage(
        _MapStorage({
          'AiApiKeyTag.anthropic': 'sk-test',
          'AiAssistEnabledTag': 'true',
        }),
      ),
      (_) => api,
    );

void main() {
  group('an estimate for a food no database has (#1640)', () {
    Future<BulkAddRow> estimatedRow(
      BulkAddBloc bloc,
      _FakeEstimates estimates, {
      int index = 0,
    }) async {
      await parse(bloc, 'x');
      estimates.gate.complete({0: _estimate});
      final state = await bloc.stream.first as BulkAddLoadedState;
      return state.rows[index];
    }

    Future<BulkAddRow> after(BulkAddBloc bloc, BulkAddEvent event) async {
      bloc.add(event);
      return (await bloc.stream.first as BulkAddLoadedState).rows.first;
    }

    test('is asked for the misses alone, after the rows are shown', () async {
      final estimates = _FakeEstimates();
      final bloc = _blocEstimating(
        estimates,
        [_toast, _roti],
        results: {
          'toast': [meal('Toast')],
        },
      );
      final first = await parse(bloc, 'x');
      expect(first.rows.map((r) => r.estimatePending), [false, true]);

      estimates.gate.complete({0: _estimate});
      final second = await bloc.stream.first as BulkAddLoadedState;
      expect(estimates.asked, [
        ['kottu roti'],
      ]);
      expect(second.rows[0].estimate, isNull);
      expect(second.rows[1].estimate, _estimate);
      expect(second.rows[1].estimatePending, isFalse);
    });

    test('is not asked for when everything matched', () async {
      final estimates = _FakeEstimates();
      await parse(
        _blocEstimating(
          estimates,
          [_toast],
          results: {
            'toast': [meal('Toast')],
          },
        ),
        'x',
      );
      expect(estimates.asked, isEmpty);
    });

    test('is not asked for when the parser read the text', () async {
      final estimates = _FakeEstimates();
      for (final reader in [
        parserOnlyReader(),
        readerFailingWith(const MealInterpreterException('down')),
      ]) {
        final state = await parse(
          BulkAddBloc(
            ResolveParsedMealsUseCase(_FakeSearch(const {})),
            reader,
            photoReaderWithoutKey(),
            estimateMissedMeals: estimates,
          ),
          'kottu roti',
        );
        expect(state.rows.single.estimatePending, isFalse);
      }
      expect(estimates.asked, isEmpty);
    });

    test('is not asked for when a food source was down', () async {
      final estimates = _FakeEstimates();
      final bloc = BulkAddBloc(
        ResolveParsedMealsUseCase(_FakeSearch(const {}, throws: true)),
        readerReturning([_roti]),
        photoReaderWithoutKey(),
        estimateMissedMeals: estimates,
      );
      final state = await parse(bloc, 'x');
      expect(state.rows.single.estimatePending, isFalse);
      expect(estimates.asked, isEmpty);
    });

    // The 2 of "2 dl kottu roti" is no count. An estimate for it would be one
    // for two servings, and accepting it would settle the amount (#1759).
    test('is not asked for when the line does not confirm the amount', () async {
      final estimates = _FakeEstimates();
      final bloc = _blocEstimating(estimates, const [
        ParsedMealItem(
          query: 'kottu roti',
          quantity: 2,
          unit: null,
          unitUnconfirmed: true,
        ),
        _toast,
      ]);
      final state = await parse(bloc, 'x');
      expect(state.rows.map((r) => r.estimatePending), [false, true]);
      expect(estimates.asked, [
        ['toast'],
      ]);
    });

    test('a miss the model has no estimate for stays a plain miss', () async {
      final estimates = _FakeEstimates();
      final bloc = _blocEstimating(estimates, [_roti]);
      await parse(bloc, 'x');
      estimates.gate.complete(const {});
      final row = (await bloc.stream.first as BulkAddLoadedState).rows.single;
      expect(row.estimatePending, isFalse);
      expect(row.estimate, isNull);
      expect(row.isResolved, isFalse);
    });

    test('is not logged until it is accepted', () async {
      final estimates = _FakeEstimates();
      final bloc = _blocEstimating(estimates, [_roti]);
      final row = await estimatedRow(bloc, estimates);
      expect(row.willBeLogged, isFalse);

      final used = await after(bloc, const UseRowEstimateEvent(0, _estimate));
      expect(used.willBeLogged, isTrue);
      expect(used.usesEstimate, isTrue);
      expect((used.amountText, used.effectiveUnit), ('2', 'serving'));
      expect(used.allowedUnits, ['serving']);
      expect(used.amountNeedsCheck, isFalse);
      expect(used.isLowConfidence, isFalse);
    });

    test('a stated weight and a missing amount keep their meaning', () async {
      for (final (parsed, amount, unit) in [
        (
          const ParsedMealItem(query: 'a', quantity: 300, unit: 'g'),
          '300',
          'g',
        ),
        (
          const ParsedMealItem(query: 'a', quantity: null, unit: null),
          '1',
          'serving',
        ),
      ]) {
        final estimates = _FakeEstimates();
        final bloc = _blocEstimating(estimates, [parsed]);
        await estimatedRow(bloc, estimates);
        final row = await after(bloc, const UseRowEstimateEvent(0, _estimate));
        expect((row.amountText, row.effectiveUnit), (amount, unit));
        expect(row.amountIsProvisional, isFalse);
      }
    });

    test('an edit after accepting changes the food, not the amount', () async {
      final estimates = _FakeEstimates();
      final bloc = _blocEstimating(estimates, [_roti]);
      await estimatedRow(bloc, estimates);
      await after(bloc, const UseRowEstimateEvent(0, _estimate));
      await after(bloc, const ChangeRowAmountEvent(0, '3'));
      final row = await after(
        bloc,
        const UseRowEstimateEvent(
          0,
          MealEstimate(kcal: 600, carbs: 60, fat: 20, protein: 45),
        ),
      );
      expect(row.amountText, '3');
      expect(row.meal!.nutriments.energyKcal100, 300);
      expect(row.meal!.source, MealSourceEntity.aiEstimate);
    });

    test('a searched food replaces it, with defaults of its own', () async {
      final estimates = _FakeEstimates();
      final bloc = _blocEstimating(estimates, [_roti]);
      await estimatedRow(bloc, estimates);
      await after(bloc, const UseRowEstimateEvent(0, _estimate));
      await after(bloc, const ChangeRowAmountEvent(0, '3'));
      final row = await after(
        bloc,
        ReplaceRowFoodEvent(0, meal('Roti', mealUnit: 'g')),
      );
      expect(row.meal!.name, 'Roti');
      expect(row.usesEstimate, isFalse);
      expect(row.estimate, isNull);
      // "3 servings" must not become 3 g; the count is held back instead.
      expect(row.amountText, '2');
      expect(row.willBeLogged, isFalse);
    });

    test('is asked for no more foods than one reply can hold', () async {
      final estimates = _FakeEstimates();
      final bloc = _blocEstimating(estimates, [
        for (var i = 0; i < maxEstimatedFoods + 5; i++)
          ParsedMealItem(query: 'dish $i', quantity: 1, unit: null),
      ]);
      final state = await parse(bloc, 'x');
      expect(estimates.asked.single, hasLength(maxEstimatedFoods));
      expect(
        state.rows.where((row) => row.estimatePending),
        hasLength(maxEstimatedFoods),
      );
    });

    test('a wrong pick can be taken back, estimate and all', () async {
      final estimates = _FakeEstimates();
      final bloc = _blocEstimating(estimates, [_roti]);
      await estimatedRow(bloc, estimates);
      await after(bloc, const UseRowEstimateEvent(0, _estimate));
      final accepted = await after(bloc, const ChangeRowAmountEvent(0, '3'));
      await after(bloc, ReplaceRowFoodEvent(0, meal('Rotini')));
      await after(bloc, const ChangeRowAmountEvent(0, '80'));
      final row = await after(bloc, const UndoReplaceRowFoodEvent(0));
      expect(row, accepted);
      expect((row.amountText, row.effectiveUnit), ('3', 'serving'));
      expect(row.meal!.isAiEstimate, isTrue);
      expect(row.beforeReplace, isNull);
    });

    test('taken back while the full record loads, it stays so', () async {
      final gate = Completer<void>();
      final estimates = _FakeEstimates();
      final bloc = BulkAddBloc(
        ResolveParsedMealsUseCase(
          _FakeSearch(
            const {},
            fullRecords: {'Rotini': meal('Rotini', servingQuantity: 90)},
            fullRecordGate: gate.future,
          ),
        ),
        readerReturning([_roti]),
        photoReaderWithoutKey(),
        estimateMissedMeals: estimates,
      );
      await estimatedRow(bloc, estimates);
      await after(
        bloc,
        ReplaceRowFoodEvent(0, meal('Rotini', detailed: false)),
      );
      await after(bloc, const UndoReplaceRowFoodEvent(0));
      gate.complete();
      await pumpEventQueue();
      final row = (bloc.state as BulkAddLoadedState).rows.single;
      expect(row.isResolved, isFalse);
      expect(row.estimate, _estimate);
    });

    test('there is nothing to take back on a row nobody replaced', () async {
      final estimates = _FakeEstimates();
      final bloc = _blocEstimating(estimates, [_roti]);
      final row = await estimatedRow(bloc, estimates);
      bloc.add(const UndoReplaceRowFoodEvent(0));
      await pumpEventQueue();
      expect((bloc.state as BulkAddLoadedState).rows.single, row);
    });

    group('a searched Open Food Facts food gets its full record', () {
      final hit = meal('Roti', mealUnit: 'g', detailed: false);
      final full = meal('Roti', mealUnit: 'g', servingQuantity: 180);

      Future<(BulkAddBloc, Completer<void>)> replaced({
        Map<String, MealEntity>? records,
      }) async {
        final gate = Completer<void>();
        final estimates = _FakeEstimates();
        final bloc = BulkAddBloc(
          ResolveParsedMealsUseCase(
            _FakeSearch(
              const {},
              fullRecords: records ?? {'Roti': full},
              fullRecordGate: gate.future,
            ),
          ),
          readerReturning([_roti]),
          photoReaderWithoutKey(),
          estimateMissedMeals: estimates,
        );
        await estimatedRow(bloc, estimates);
        await after(bloc, const UseRowEstimateEvent(0, _estimate));
        await after(bloc, const ChangeRowAmountEvent(0, '3'));
        final row = await after(bloc, ReplaceRowFoodEvent(0, hit));
        expect(row.willBeLogged, isFalse);
        return (bloc, gate);
      }

      Future<BulkAddRow> settled(BulkAddBloc bloc) async {
        await pumpEventQueue();
        return (bloc.state as BulkAddLoadedState).rows.single;
      }

      test('so a count can be logged in its servings', () async {
        final (bloc, gate) = await replaced();
        gate.complete();
        final row = await settled(bloc);
        expect(row.meal!.servingQuantity, 180);
        expect((row.amountText, row.effectiveUnit), ('3', 'serving'));
        expect(row.willBeLogged, isTrue);
        expect(row.usesEstimate, isFalse);
      });

      test('without undoing what the user did meanwhile', () async {
        final (bloc, gate) = await replaced();
        await after(bloc, const ChangeRowUnitEvent(0, 'g'));
        await after(bloc, const ChangeRowAmountEvent(0, '250'));
        gate.complete();
        final row = await settled(bloc);
        expect(row.meal!.servingQuantity, 180);
        expect((row.amountText, row.effectiveUnit), ('250', 'g'));
      });

      test('unless the row has another food by then', () async {
        final (bloc, gate) = await replaced();
        final other = meal('Naan', mealUnit: 'g', servingQuantity: 90);
        await after(bloc, ReplaceRowFoodEvent(0, other));
        gate.complete();
        expect((await settled(bloc)).meal!.name, 'Naan');
      });

      test('unless another search has started', () async {
        final (bloc, gate) = await replaced();
        await parse(bloc, 'y');
        gate.complete();
        expect((await settled(bloc)).meal, isNull);
      });

      test('and keeps the hit when there is none', () async {
        final (bloc, gate) = await replaced(records: const {});
        gate.complete();
        final row = await settled(bloc);
        expect(row.meal, same(hit));
        expect(row.willBeLogged, isFalse);
      });
    });

    test('an amount the new food can hold is kept', () async {
      final estimates = _FakeEstimates();
      final bloc = _blocEstimating(estimates, const [
        ParsedMealItem(query: 'stew', quantity: 300, unit: 'g'),
      ]);
      await estimatedRow(bloc, estimates);
      await after(bloc, const UseRowEstimateEvent(0, _estimate));
      await after(bloc, const ChangeRowAmountEvent(0, '250'));
      final row = await after(
        bloc,
        ReplaceRowFoodEvent(0, meal('Stew', mealUnit: 'g')),
      );
      expect((row.amountText, row.effectiveUnit), ('250', 'g'));
      expect(row.willBeLogged, isTrue);
    });

    test('a weight is not logged as servings of a food without one', () async {
      final estimates = _FakeEstimates();
      final bloc = _blocEstimating(estimates, const [
        ParsedMealItem(query: 'stew', quantity: 300, unit: 'g'),
      ]);
      await estimatedRow(bloc, estimates);
      await after(bloc, const UseRowEstimateEvent(0, _estimate));
      await after(bloc, const ChangeRowAmountEvent(0, '250'));
      final row = await after(
        bloc,
        ReplaceRowFoodEvent(0, meal('Stew').asCountedInServings()),
      );
      expect(row.allowedUnits, ['serving']);
      expect(row.amountNeedsCheck, isTrue);
      expect(row.willBeLogged, isFalse);
    });

    test('skipping an accepted estimate leaves it out', () async {
      final estimates = _FakeEstimates();
      final bloc = _blocEstimating(estimates, [_roti]);
      await estimatedRow(bloc, estimates);
      await after(bloc, const UseRowEstimateEvent(0, _estimate));
      final row = await after(bloc, const ToggleRowSkippedEvent(0));
      expect(row.willBeLogged, isFalse);
    });

    test('never overwrites a database food', () async {
      final bloc = _blocEstimating(
        _FakeEstimates(),
        [_toast],
        results: {
          'toast': [meal('Toast', servingQuantity: 30)],
        },
      );
      await parse(bloc, 'x');
      bloc.add(const UseRowEstimateEvent(0, _estimate));
      await pumpEventQueue();
      final row = (bloc.state as BulkAddLoadedState).rows.single;
      expect(row.meal!.name, 'Toast');
    });

    test('arriving late, it leaves alone what the user did', () async {
      final estimates = _FakeEstimates();
      final bloc = _blocEstimating(estimates, [
        _roti,
        const ParsedMealItem(query: 'stew', quantity: 1, unit: null),
      ]);
      await parse(bloc, 'x');
      await after(bloc, ReplaceRowFoodEvent(0, meal('Roti')));
      bloc.add(const ToggleRowSkippedEvent(1));
      await bloc.stream.first;
      estimates.gate.complete({0: _estimate, 1: _estimate});
      final state = await bloc.stream.first as BulkAddLoadedState;
      expect(state.rows[0].meal!.name, 'Roti');
      expect(state.rows[0].estimate, isNull);
      expect(state.rows[1].skipped, isTrue);
      expect(state.rows[1].estimate, _estimate);
    });

    test('for an earlier search, it is dropped', () async {
      final estimates = _FakeEstimates();
      final bloc = _blocEstimating(estimates, [_roti]);
      await parse(bloc, 'x');
      bloc.add(
        const ReadMealPhotoFailedEvent(BulkAddPhotoError.camera),
      );
      await bloc.stream.first;
      estimates.gate.complete({0: _estimate});
      await pumpEventQueue();
      expect(bloc.state, isA<BulkAddPhotoErrorState>());
    });

    test('arriving after the screen closed, it does nothing', () async {
      final estimates = _FakeEstimates();
      final bloc = _blocEstimating(estimates, [_roti]);
      await parse(bloc, 'x');
      final closing = bloc.close();
      estimates.gate.complete({0: _estimate});
      await closing;
    });
  });

  test('a parsed line becomes one row per item', () async {
    final bloc = blocWith({
      'toast': [meal('Toast')],
      'eggs': [meal('Egg')],
    });

    final state = await parse(bloc, '100g toast, 2 eggs');

    expect(state.rows, hasLength(2));
    expect(state.rows[0].meal!.name, 'Toast');
    expect(state.rows[0].amountText, '100');
    expect(state.rows[0].unit, 'g');
    expect(state.rows[1].amountText, '2');
  });

  test(
    'an item with no stated quantity falls back to the metric default',
    () async {
      final bloc = blocWith({
        'black coffee': [meal('Black coffee')],
      });

      final state = await parse(bloc, 'black coffee');

      expect(state.rows.single.amountText, '100');
      expect(state.rows.single.unit, 'g/ml');
    },
  );

  test('the imperial default is used when the profile is imperial', () async {
    final bloc = blocWith({
      'black coffee': [meal('Black coffee')],
    });

    final state = await parse(bloc, 'black coffee', imperial: true);

    expect(state.rows.single.amountText, '1');
    expect(state.rows.single.unit, 'oz');
  });

  test('a food with serving values defaults to its serving', () async {
    final bloc = blocWith({
      'yoghurt': [meal('Yoghurt', servingQuantity: 125, servingUnit: 'g')],
    });

    final state = await parse(bloc, 'yoghurt');

    expect(state.rows.single.amountText, '125');
    expect(state.rows.single.unit, 'g');
  });

  // The submit check accepts at most two decimals. A prefill it refuses is a
  // row that cannot be logged as it stands, and the check aborts the whole
  // batch on it. The pattern itself rather than a copy of it: a copy is a test
  // that can pass while the check it claims to speak for says something else.
  final fieldPattern = bulkAddQuantityPattern;

  test(
    'a pound quantity is prefilled at a precision the field accepts',
    () async {
      final bloc = blocWith({
        'mince': [meal('Mince')],
      });

      // 1 lb is 453.59237 g. Prefilled verbatim it was unloggable.
      final state = await parse(bloc, '1 lb mince');

      expect(state.rows.single.amountText, '453.59');
      expect(state.rows.single.unit, 'g');
      expect(fieldPattern.hasMatch(state.rows.single.amountText), isTrue);
    },
  );

  test('one refused row no longer blocks the rows beside it', () async {
    final bloc = blocWith({
      'mince': [meal('Mince')],
      'rice': [meal('Rice')],
    });

    final state = await parse(bloc, '1 lb mince, 100 g rice');

    expect(state.rows, hasLength(2));
    for (final row in state.rows) {
      expect(
        fieldPattern.hasMatch(row.amountText),
        isTrue,
        reason: '${row.meal?.name}: "${row.amountText}" fails the submit '
            'check, and that check refuses the entire batch',
      );
    }
  });

  test('a serving weight carrying more decimals is rounded too', () async {
    final bloc = blocWith({
      'almonds': [
        meal('Almonds', servingQuantity: 226.796185, servingUnit: 'g'),
      ],
    });

    final state = await parse(bloc, 'almonds');

    expect(state.rows.single.amountText, '226.8');
    expect(fieldPattern.hasMatch(state.rows.single.amountText), isTrue);
  });

  test(
    'a positive quantity below the rounding floor does not become zero',
    () async {
      final bloc = blocWith({
        'saffron': [meal('Saffron', servingQuantity: 0.004, servingUnit: 'g')],
      });

      final state = await parse(bloc, 'saffron');

      // Rounding alone gives "0.00", which the submit check rejects for
      // being non-positive — the same dead end by the other route.
      expect(state.rows.single.amountText, '0.01');
      expect(fieldPattern.hasMatch(state.rows.single.amountText), isTrue);
    },
  );

  group('a food counted in servings (#1751)', () {
    MealEntity counted(String name) => meal(
      name,
      mealUnit: 'g/ml',
      servingQuantity: MealEntity.countedServing,
      servingUnit: MealEntity.countedServingUnit,
    );

    test('starts at one serving and offers no weight', () async {
      final bloc = blocWith({
        'stew': [counted('Stew')],
      });
      final row = (await parse(bloc, 'stew')).rows.single;

      expect(row.amountText, '1');
      expect(row.effectiveUnit, 'serving');
      expect(row.allowedUnits, ['serving']);
      expect(row.willBeLogged, isTrue);
    });

    test('takes a count as servings', () async {
      final bloc = blocWith({
        'stew': [counted('Stew')],
      });
      final row = (await parse(bloc, '2 stew')).rows.single;

      expect(row.amountText, '2');
      expect(row.effectiveUnit, 'serving');
      expect(row.willBeLogged, isTrue);
    });

    test('does not log a stated weight as servings', () async {
      final bloc = blocWith({
        'stew': [counted('Stew')],
      });
      final row = (await parse(bloc, '200g stew')).rows.single;

      expect(row.amountNeedsCheck, isTrue);
      expect(row.willBeLogged, isFalse);
    });

    test('drops a weight typed for the food picked before', () async {
      final bloc = blocWith({
        'stew': [
          meal('Stew', mealUnit: 'g'),
          counted('Stew, homemade and very good'),
        ],
      });
      final before = (await parse(bloc, 'stew')).rows.single;
      expect(before.meal?.name, 'Stew');

      bloc.add(const ChangeRowUnitEvent(0, 'g'));
      await bloc.stream.first;
      bloc.add(const ChangeRowAmountEvent(0, '250'));
      await bloc.stream.first;
      bloc.add(
        ChangeRowCandidateEvent(
          0,
          _indexOf(before, 'Stew, homemade and very good'),
        ),
      );
      final row = (await bloc.stream.first as BulkAddLoadedState).rows.single;

      expect(row.amountText, '1');
      expect(row.effectiveUnit, 'serving');
    });
  });

  test('changing candidates falls back from unsupported units', () async {
    final bloc = blocWith({
      'drink': [
        meal('Drink', servingQuantity: 330, servingUnit: 'ml'),
        meal('Alternative'),
      ],
    });
    await parse(bloc, 'drink');

    bloc.add(const ChangeRowUnitEvent(0, 'serving'));
    await bloc.stream.first;
    bloc.add(const ChangeRowCandidateEvent(0, 1));
    final state = await bloc.stream.first as BulkAddLoadedState;

    expect(state.rows.single.effectiveUnit, 'g/ml');
  });

  group('a bare count (#622)', () {
    test('flags a count past what a recipe batch makes', () async {
      // A recipe's serving is a share of the batch: "14 pelmeni" against six
      // servings of pelmeni would log more than twice the batch. Five tarts
      // of a twelve-tart batch are five servings, as before.
      MealEntity recipe(String name, int servings) => MealEntity(
        code: name,
        name: name,
        url: null,
        mealQuantity: '1200.0',
        mealUnit: 'g',
        servingQuantity: 1200 / servings,
        servingUnit: 'g',
        servingSize: '$servings servings',
        source: MealSourceEntity.recipe,
        nutriments: _values,
      );
      final bloc = blocWith({
        'pelmeni': [recipe('Pelmeni', 6)],
        'tarts': [recipe('Tarts', 12)],
      });

      final state = await parse(bloc, '14 pelmeni, 5 tarts');

      expect(state.rows[0].unit, 'serving');
      expect(state.rows[0].amountNeedsCheck, isTrue);
      expect(state.rows[0].willBeLogged, isFalse);
      expect(state.rows[1].amountNeedsCheck, isFalse);
      expect(state.loggableCount, 1);
    });

    test('a corrected recipe count clears the flag, a still-too-big one not',
        () async {
      // The flag asks the user to settle the count, and typing a count the
      // batch makes is the answer: "14 pelmeni" corrected to 5 servings of a
      // 6-serving batch is logged. 9 servings would still be past the batch.
      final pelmeni = MealEntity(
        code: 'pelmeni',
        name: 'Pelmeni',
        url: null,
        mealQuantity: '1200.0',
        mealUnit: 'g',
        servingQuantity: 200,
        servingUnit: 'g',
        servingSize: '6 servings',
        source: MealSourceEntity.recipe,
        nutriments: _values,
      );
      final bloc = blocWith({
        'pelmeni': [pelmeni],
      });
      expect((await parse(bloc, '14 pelmeni')).rows.single.amountNeedsCheck,
          isTrue);

      bloc.add(const ChangeRowAmountEvent(0, '9'));
      final tooMany =
          (await bloc.stream.first as BulkAddLoadedState).rows.single;
      expect(tooMany.amountNeedsCheck, isTrue);
      expect(tooMany.willBeLogged, isFalse);

      bloc.add(const ChangeRowAmountEvent(0, '5'));
      final corrected =
          (await bloc.stream.first as BulkAddLoadedState).rows.single;
      expect(corrected.unit, 'serving');
      expect(corrected.amountNeedsCheck, isFalse);
      expect(corrected.willBeLogged, isTrue);
    });

    test('counts a food that has serving data as servings', () async {
      // "2 eggs" means two of them. When the record carries serving data
      // that is exactly a serving, so the unit must be `serving` and not
      // grams — logging 2 g of egg was the bug.
      final bloc = blocWith({
        'eggs': [meal('Egg', servingQuantity: 50)],
      });

      final row = (await parse(bloc, '2 eggs')).rows.single;

      expect(row.amountText, '2');
      expect(row.unit, 'serving');
      expect(row.amountNeedsCheck, isFalse);
    });

    test('flags a count when the food has no serving data', () async {
      // Nothing to count, so the amount falls back to a weight. The row is
      // marked, and held out of the batch until the user settles it.
      final bloc = blocWith({
        'eggs': [meal('Egg')],
      });

      final row = (await parse(bloc, '2 eggs')).rows.single;

      expect(row.amountText, '2');
      expect(row.amountNeedsCheck, isTrue);
      expect(row.willBeLogged, isFalse);
    });

    test('a harmless substitution still logs', () async {
      // A record measured in grams offers no `ml`, so a typed `200ml`
      // becomes `200 g/ml` — same number, same base quantity, same energy.
      // The #973 guard (#975) held these back too, refusing an amount the
      // user had typed correctly and the app had understood correctly.
      final bloc = blocWith({
        'milk': [meal('Milk', mealUnit: 'g')],
      });

      final state = await parse(bloc, '200ml milk');

      final row = state.rows.single;
      expect(row.effectiveUnit, 'g/ml');
      expect(row.amountText, '200');
      expect(
        row.amountNeedsCheck,
        isTrue,
        reason: 'the swap is still worth pointing at',
      );
      expect(
        row.amountWouldBeWrong,
        isFalse,
        reason: 'but it does not move the number',
      );
      expect(state.loggableCount, 1);
    });

    test('a substitution that moves the number is kept out', () async {
      // `4oz` against a record that cannot honour ounces becomes `4 g/ml`:
      // a 28-fold under-count, and exactly the shape the guard is for.
      final bloc = blocWith({
        'steak': [meal('Steak', mealUnit: 'ml')],
      });

      final state = await parse(bloc, '4oz steak');

      expect(state.rows.single.amountWouldBeWrong, isTrue);
      expect(state.loggableCount, 0);
    });

    test('a flagged count is kept out of the batch', () async {
      // #973. Typing `zwei Eier und drei Scheiben Brot` on a device gave two
      // flagged rows at 2 g/ml and 3 g/ml, and Save all wrote both — 11 kcal
      // for a breakfast. The flag was right and the batch ignored it.
      final bloc = blocWith({
        'eggs': [meal('Egg')],
        'bread': [meal('Bread')],
      });

      final state = await parse(bloc, '2 eggs, 3 bread');

      expect(state.rows.length, 2);
      expect(state.rows.every((r) => r.amountNeedsCheck), isTrue);
      expect(state.loggableCount, 0);
    });

    test('picking a unit returns a flagged row to the batch', () async {
      // The way out has to be reachable from the row itself, or excluding it
      // just strands the user. Choosing a unit is the call the warning asks
      // for, so it both clears the flag and restores the row.
      final bloc = blocWith({
        'eggs': [meal('Egg')],
      });
      await parse(bloc, '2 eggs');

      bloc.add(const ChangeRowUnitEvent(0, 'g'));
      final state = await bloc.stream.first as BulkAddLoadedState;

      expect(state.rows.single.amountNeedsCheck, isFalse);
      expect(state.rows.single.willBeLogged, isTrue);
      expect(state.loggableCount, 1);
    });

    test('a countable food is unaffected and still logs in one pass', () async {
      // The guard must not cost the case that already worked: a record with
      // serving data counts as servings and goes straight into the batch.
      final bloc = blocWith({
        'eggs': [meal('Egg', servingQuantity: 50)],
      });

      final state = await parse(bloc, '2 eggs');

      expect(state.rows.single.unit, 'serving');
      expect(state.rows.single.amountNeedsCheck, isFalse);
      expect(state.loggableCount, 1);
    });

    test('a stated weight is unaffected and still logs in one pass', () async {
      // The deterministic path with an explicit unit is the common case and
      // must be untouched by this.
      final bloc = blocWith({
        'toast': [meal('Toast', servingQuantity: 30)],
      });

      final state = await parse(bloc, '100g toast');

      expect(state.rows.single.unit, 'g');
      expect(state.loggableCount, 1);
    });

    test('a stated unit is never second-guessed', () async {
      final bloc = blocWith({
        'toast': [meal('Toast', servingQuantity: 30)],
      });

      final row = (await parse(bloc, '100g toast')).rows.single;

      expect(row.unit, 'g');
      expect(row.amountNeedsCheck, isFalse);
    });

    test('no quantity at all keeps the serving default, not a count', () async {
      // Distinct from a bare count: nothing was stated, so the row falls
      // back to one serving expressed the way the record expresses it.
      final bloc = blocWith({
        'yoghurt': [meal('Yoghurt', servingQuantity: 125, servingUnit: 'g')],
      });

      final row = (await parse(bloc, 'yoghurt')).rows.single;

      expect(row.amountText, '125');
      expect(row.unit, 'g');
      expect(row.amountNeedsCheck, isFalse);
    });

    test('an unresolved row is never flagged for its amount', () async {
      final bloc = blocWith({});

      final row = (await parse(bloc, '2 unicorn steaks')).rows.single;

      expect(row.isResolved, isFalse);
      expect(row.amountNeedsCheck, isFalse);
      expect(row.willBeLogged, isFalse);
    });

    test('a stated unit the food cannot honour is flagged', () async {
      // Found by live probing: the model answers "three slices of bread"
      // as `3 serving`. On a record with no scalable serving that becomes
      // 3 g/ml — and the old condition only looked at a *missing* unit, so
      // nothing warned. A substituted unit is just as wrong and less
      // visible than a missing one.
      final bloc = blocWith({
        'bread': [meal('Sliced bread')],
      });
      final row = (await parse(bloc, 'bread')).rows.single;

      // The parser never emits `serving` as a unit, so build the row the
      // model produces.
      final modelRow = BulkAddRow(
        resolved: ResolvedMealItem(
          parsed: const ParsedMealItem(
            query: 'bread',
            quantity: 3,
            unit: 'serving',
          ),
          candidates: row.resolved.candidates,
          selectedIndex: 0,
          confidence: 0.9,
        ),
        selectedIndex: 0,
        amountText: '3',
        unit: 'serving',
      );

      expect(modelRow.effectiveUnit, isNot('serving'));
      expect(modelRow.amountNeedsCheck, isTrue);
    });

    test('a stated unit the food can honour is not flagged', () async {
      final bloc = blocWith({
        'bread': [meal('Sliced bread', servingQuantity: 30)],
      });
      final base = (await parse(bloc, 'bread')).rows.single;

      final modelRow = BulkAddRow(
        resolved: ResolvedMealItem(
          parsed: const ParsedMealItem(
            query: 'bread',
            quantity: 3,
            unit: 'serving',
          ),
          candidates: base.resolved.candidates,
          selectedIndex: 0,
          confidence: 0.9,
        ),
        selectedIndex: 0,
        amountText: '3',
        unit: 'serving',
      );

      expect(modelRow.effectiveUnit, 'serving');
      expect(modelRow.amountNeedsCheck, isFalse);
    });

    test('a serving that cannot be scaled is not offered as a unit', () async {
      // The trap this closes: the row is flagged, the user reads "check the
      // unit", picks the one that obviously means "two of them" — and the
      // app relabels the row, drops the warning and logs the same 2 g.
      final bloc = blocWith({
        'eggs': [meal('Egg', servingSize: '1 egg')],
        'yoghurt': [meal('Yoghurt', servingQuantity: 125)],
      });

      final rows = (await parse(bloc, '2 eggs, yoghurt')).rows;

      expect(rows[0].allowedUnits, isNot(contains('serving')));
      expect(rows[1].allowedUnits, contains('serving'));
    });

    test('unparseable serving text is not read as a count', () async {
      // OFF derives `serving_quantity` by parsing the `serving_size` text;
      // strings like "1 egg" do not parse, so quantity stays null while
      // hasServingValues is still true. convertQuantityToBaseUnit cannot
      // scale such a record, so calling the unit `serving` would leave
      // "2 eggs" logging 2 g under a label that reads correct.
      final bloc = blocWith({
        'eggs': [meal('Egg', servingSize: '1 egg')],
      });

      final row = (await parse(bloc, '2 eggs')).rows.single;

      expect(row.unit, isNot('serving'));
      expect(row.amountNeedsCheck, isTrue);
    });

    test('switching to a countable candidate clears the flag', () async {
      final bloc = blocWith({
        'eggs': [meal('Eggs'), meal('Eggs boxed', servingQuantity: 60)],
      });
      final before = (await parse(bloc, '2 eggs')).rows.single;
      // Guard the premise: the ranker, not the list order, decides what is
      // selected, and the test only means anything from the flagged one.
      // It has to lead on the text by more than the count penalty: on a
      // tie the countable candidate is the one selected (#1472).
      expect(before.meal?.name, 'Eggs');
      expect(before.amountNeedsCheck, isTrue);

      bloc.add(ChangeRowCandidateEvent(0, _indexOf(before, 'Eggs boxed')));
      final after = (await bloc.stream.first as BulkAddLoadedState).rows.single;

      expect(after.amountNeedsCheck, isFalse);
    });

    test('switching to an uncountable candidate raises the flag', () async {
      // The direction that matters: correcting the food must not carry a
      // stale "all clear" forward and leave 2 g unmarked.
      final bloc = blocWith({
        'eggs': [meal('Eggs boxed', servingQuantity: 60), meal('Eggs plain')],
      });
      final before = (await parse(bloc, '2 eggs')).rows.single;
      expect(before.meal?.name, 'Eggs boxed');
      expect(before.amountNeedsCheck, isFalse);

      bloc.add(ChangeRowCandidateEvent(0, _indexOf(before, 'Eggs plain')));
      final after = (await bloc.stream.first as BulkAddLoadedState).rows.single;

      expect(after.amountNeedsCheck, isTrue);
    });

    test(
      'switching candidates re-derives the unit, not just the flag',
      () async {
        // Found on a Pixel 6: clearing the warning while the row kept the
        // previous candidate's weight unit left "2 chicken breasts" reading
        // 2 oz with no warning — #622 again, minus the signal.
        final bloc = blocWith({
          'eggs': [meal('Eggs'), meal('Eggs boxed', servingQuantity: 60)],
        });
        final before = (await parse(bloc, '2 eggs')).rows.single;
        expect(before.unit, isNot('serving'));

        bloc.add(ChangeRowCandidateEvent(0, _indexOf(before, 'Eggs boxed')));
        final after =
            (await bloc.stream.first as BulkAddLoadedState).rows.single;

        expect(after.unit, 'serving');
        expect(after.amountText, '2');
        expect(after.amountNeedsCheck, isFalse);
      },
    );

    test('a hand-typed amount is never reinterpreted as a count', () async {
      // The dangerous case: re-deriving the unit under an amount the user
      // typed would turn "150" grams into 150 servings.
      final bloc = blocWith({
        'eggs': [meal('Eggs'), meal('Eggs boxed', servingQuantity: 60)],
      });
      final before = (await parse(bloc, '2 eggs')).rows.single;

      bloc.add(const ChangeRowAmountEvent(0, '150'));
      await bloc.stream.first;
      bloc.add(ChangeRowCandidateEvent(0, _indexOf(before, 'Eggs boxed')));
      final after = (await bloc.stream.first as BulkAddLoadedState).rows.single;

      expect(after.amountText, '150');
      expect(after.unit, isNot('serving'));
    });

    test('a chosen unit survives a candidate switch', () async {
      final bloc = blocWith({
        'eggs': [meal('Eggs'), meal('Eggs boxed', servingQuantity: 60)],
      });
      final before = (await parse(bloc, '2 eggs')).rows.single;

      bloc.add(const ChangeRowUnitEvent(0, 'oz'));
      await bloc.stream.first;
      bloc.add(ChangeRowCandidateEvent(0, _indexOf(before, 'Eggs boxed')));
      final after = (await bloc.stream.first as BulkAddLoadedState).rows.single;

      expect(after.unit, 'oz');
    });

    test('choosing a unit settles the flag', () async {
      final bloc = blocWith({
        'eggs': [meal('Egg')],
      });
      await parse(bloc, '2 eggs');

      bloc.add(const ChangeRowUnitEvent(0, 'oz'));
      final state = await bloc.stream.first as BulkAddLoadedState;

      expect(state.rows.single.amountNeedsCheck, isFalse);
    });
  });

  group('another food without the unit', () {
    MealPortionEntity portion(String label, double grams, {String? english}) =>
        MealPortionEntity(
          label: label,
          gramWeight: grams,
          localized: english != null,
          englishLabel: english,
        );
    final large = portion('1 large', 50);
    final medium = portion('1 medium', 44);
    final cup = portion('1 cup', 240);
    MealEntity withPortions(String name, List<MealPortionEntity> portions) =>
        meal(
          name,
          servingQuantity: portions.first.gramWeight,
          portions: portions,
        );

    /// Eggs with [medium, large], and [other] to switch to.
    Future<(BulkAddBloc, BulkAddRow)> eggsAnd(
      MealEntity other, {
      String text = '2 eggs',
    }) async {
      final bloc = blocWith({
        'eggs': [
          withPortions('Eggs', [medium, large]),
          other,
        ],
      });
      return (bloc, (await parse(bloc, text)).rows.single);
    }

    Future<BulkAddRow> switchTo(
      BulkAddBloc bloc,
      BulkAddRow row,
      String name,
    ) => rowAfter(bloc, ChangeRowCandidateEvent(0, _indexOf(row, name)));

    test('a portion follows its name, not its position', () async {
      final (bloc, row) = await eggsAnd(
        withPortions('Eggs boxed', [cup, portion('1 Large', 56), medium]),
      );
      await rowAfter(bloc, const ChangeRowUnitEvent(0, 'serving#1'));

      final after = await switchTo(bloc, row, 'Eggs boxed');

      expect(after.meal!.portions[1].gramWeight, 56);
      expect(after.effectiveUnit, 'serving#1');
      expect(after.unitChosenByUser, isTrue);
      expect(after.willBeLogged, isTrue);

      // And from the first place to another one.
      await rowAfter(bloc, const ChangeRowUnitEvent(0, 'serving#2'));
      expect((await switchTo(bloc, row, 'Eggs')).effectiveUnit, 'serving');
    });

    test('a translated name is compared in English', () async {
      final (bloc, row) = await eggsAnd(
        withPortions('Eggs boxed', [
          portion('1 großes', 56, english: '1 large'),
          portion('1 Tasse', 240, english: '1 cup'),
        ]),
      );
      await rowAfter(bloc, const ChangeRowUnitEvent(0, 'serving#1'));

      final after = await switchTo(bloc, row, 'Eggs boxed');

      expect(after.effectiveUnit, 'serving');
      expect(after.unitChosenByUser, isTrue);
    });

    test('a portion the food lacks starts the row over', () async {
      final (bloc, row) = await eggsAnd(
        withPortions('Eggs boxed', [cup, portion('1 carton', 300)]),
      );
      await rowAfter(bloc, const ChangeRowUnitEvent(0, 'serving#1'));

      final after = await switchTo(bloc, row, 'Eggs boxed');

      // As a row nobody touched: the food's own first portion, not the
      // carton that stands where "1 large" stood.
      expect(after.effectiveUnit, 'serving');
      expect(after.amountText, '2');
      expect(after.isPristine, isTrue);
    });

    test('and is held back where the count has nothing to count', () async {
      final (bloc, row) = await eggsAnd(meal('Eggs loose'));
      await rowAfter(bloc, const ChangeRowUnitEvent(0, 'serving#1'));

      final after = await switchTo(bloc, row, 'Eggs loose');

      expect(after.amountNeedsCheck, isTrue);
      expect(after.willBeLogged, isFalse);
    });

    test('an amount typed for it is kept and asks for the unit', () async {
      for (final other in [
        meal('Eggs other'),
        meal('Eggs other', servingQuantity: 60),
        withPortions('Eggs other', [cup, portion('1 carton', 300)]),
      ]) {
        // "eggs" states no amount, so nothing in the line can hold it back.
        for (final text in ['eggs', '2 eggs', '200g eggs']) {
          final (bloc, row) = await eggsAnd(other, text: text);
          await rowAfter(bloc, const ChangeRowUnitEvent(0, 'serving#1'));
          await rowAfter(bloc, const ChangeRowAmountEvent(0, '3'));

          final after = await switchTo(bloc, row, 'Eggs other');

          expect(after.amountText, '3', reason: text);
          expect(after.amountNeedsCheck, isTrue, reason: text);
          expect(after.willBeLogged, isFalse, reason: text);
          expect(after.countIsPastRecipe, isFalse, reason: text);
          expect(after.allowedUnits, contains(after.effectiveUnit));

          // Another amount does not say what it counts, a unit does.
          expect(
            (await rowAfter(
              bloc,
              const ChangeRowAmountEvent(0, '4'),
            )).willBeLogged,
            isFalse,
          );
          final settled = await rowAfter(
            bloc,
            const ChangeRowUnitEvent(0, 'g'),
          );
          expect(settled.effectiveUnit, 'g');
          expect(settled.willBeLogged, isTrue);
        }
      }
    });

    test('also when the app chose the portion', () async {
      // "2 slices of bread" starts on the slice, and only the 3 is typed.
      final slice = portion('1 slice', 28);
      final bloc = blocWith({
        'slices of bread': [
          withPortions('Bread', [cup, slice]),
          withPortions('Bread rye', [cup, portion('1 loaf', 800)]),
        ],
      });
      final row = (await parse(bloc, '2 slices of bread')).rows.single;
      final other = row.meal!.name == 'Bread' ? 'Bread rye' : 'Bread';
      expect(row.meal!.name, 'Bread');
      expect(row.effectiveUnit, 'serving#1');
      await rowAfter(bloc, const ChangeRowAmountEvent(0, '3'));

      expect((await switchTo(bloc, row, other)).willBeLogged, isFalse);
    });

    test('going back to the food that has it restores the unit', () async {
      final (bloc, row) = await eggsAnd(
        withPortions('Eggs boxed', [cup, portion('1 carton', 300)]),
      );
      await rowAfter(bloc, const ChangeRowUnitEvent(0, 'serving#1'));
      await rowAfter(bloc, const ChangeRowAmountEvent(0, '3'));
      await switchTo(bloc, row, 'Eggs boxed');

      final back = await switchTo(bloc, row, 'Eggs');

      expect(back.effectiveUnit, 'serving#1');
      expect(back.amountText, '3');
      expect(back.willBeLogged, isTrue);
    });

    test('a third food is searched for the unit of the first', () async {
      final bloc = blocWith({
        'eggs': [
          withPortions('Eggs', [medium, large]),
          withPortions('Eggs boxed', [cup, portion('1 carton', 300)]),
          withPortions('Eggs fresh', [large, portion('1 carton', 300)]),
        ],
      });
      final row = (await parse(bloc, '2 eggs')).rows.single;
      expect(row.meal!.name, 'Eggs');
      await rowAfter(bloc, const ChangeRowUnitEvent(0, 'serving#1'));
      await rowAfter(bloc, const ChangeRowAmountEvent(0, '3'));
      await switchTo(bloc, row, 'Eggs boxed');

      final after = await switchTo(bloc, row, 'Eggs fresh');

      expect(after.effectiveUnit, 'serving');
      expect(after.willBeLogged, isTrue);
    });

    test('a serving stays a serving where both foods have one', () async {
      final bloc = blocWith({
        'eggs': [
          meal('Eggs', servingQuantity: 50),
          meal('Eggs boxed', servingQuantity: 60),
          meal('Eggs loose'),
        ],
      });
      final row = (await parse(bloc, 'eggs')).rows.single;
      final other = row.meal!.name == 'Eggs' ? 'Eggs boxed' : 'Eggs';
      await rowAfter(bloc, const ChangeRowUnitEvent(0, 'serving'));
      await rowAfter(bloc, const ChangeRowAmountEvent(0, '2'));

      final kept = await switchTo(bloc, row, other);
      expect(kept.effectiveUnit, 'serving');
      expect(kept.willBeLogged, isTrue);

      final lost = await switchTo(bloc, row, 'Eggs loose');
      expect(lost.amountText, '2');
      expect(lost.willBeLogged, isFalse);
    });

    test('a food only counted in servings starts the row over', () async {
      final bloc = blocWith({
        'eggs': [
          withPortions('Eggs', [medium, large]),
          meal('Eggs dish').asCountedInServings(),
        ],
      });
      final row = (await parse(bloc, '2 eggs')).rows.single;
      final counted = row.resolved.candidates
          .firstWhere((food) => food.isCountedInServings)
          .name!;
      if (row.meal!.isCountedInServings) await switchTo(bloc, row, 'Eggs');
      await rowAfter(bloc, const ChangeRowUnitEvent(0, 'serving#1'));
      await rowAfter(bloc, const ChangeRowAmountEvent(0, '30'));

      final after = await switchTo(bloc, row, counted);

      expect(after.amountText, '2');
      expect(after.effectiveUnit, 'serving');
      expect(after.willBeLogged, isTrue);
    });

    test('grams on a drink are the same number, ounces are fluid', () async {
      Future<BulkAddRow> typedAs(String unit) async {
        final bloc = blocWith({
          'cream': [
            meal('Cream', mealUnit: 'g'),
            meal('Cream liquid', mealUnit: 'ml'),
          ],
        });
        final row = (await parse(bloc, 'cream')).rows.single;
        if (row.meal!.isLiquid) await switchTo(bloc, row, 'Cream');
        await rowAfter(bloc, ChangeRowUnitEvent(0, unit));
        await rowAfter(bloc, const ChangeRowAmountEvent(0, '8'));
        return switchTo(bloc, row, 'Cream liquid');
      }

      final grams = await typedAs('g');
      expect(grams.effectiveUnit, 'g/ml');
      expect(grams.willBeLogged, isTrue);
      final ounces = await typedAs('oz');
      expect(ounces.effectiveUnit, 'fl.oz');
      expect(ounces.amountText, '8');
      expect(ounces.willBeLogged, isTrue);
    });

    test('a held-back row that is skipped comes back held back', () async {
      final (bloc, row) = await eggsAnd(meal('Eggs loose'));
      await rowAfter(bloc, const ChangeRowUnitEvent(0, 'serving#1'));
      await rowAfter(bloc, const ChangeRowAmountEvent(0, '3'));
      await switchTo(bloc, row, 'Eggs loose');

      await rowAfter(bloc, const ToggleRowSkippedEvent(0));
      final restored = await rowAfter(bloc, const ToggleRowSkippedEvent(0));

      expect(restored.skipped, isFalse);
      expect(restored.amountText, '3');
      expect(restored.willBeLogged, isFalse);
    });
  });

  group('a food that lacks a value it needs', () {
    MealNutrimentsEntity values({
      double? energy = 0,
      double? carbs = 0,
      double? fat = 0,
      double? protein = 0,
    }) => MealNutrimentsEntity(
      energyKcal100: energy,
      carbohydrates100: carbs,
      fat100: fat,
      proteins100: protein,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    );

    Future<bool> logged(
      MealNutrimentsEntity nutriments, {
      MealSourceEntity source = MealSourceEntity.off,
    }) async {
      final bloc = blocWith({
        'toast': [meal('Toast', nutriments: nutriments, source: source)],
      });
      return (await parse(bloc, '100g toast')).rows.single.willBeLogged;
    }

    test('is left out, whichever one it is', () async {
      expect(await logged(values(energy: null)), isFalse);
      expect(await logged(values(carbs: null)), isFalse);
      expect(await logged(values(fat: null)), isFalse);
      expect(await logged(values(protein: null)), isFalse);
    });

    test('a measured 0 is a value', () async {
      expect(await logged(values()), isTrue);
    });

    test('a food the user made needs energy only (#1295)', () async {
      const custom = MealSourceEntity.custom;
      final noMacros = values(carbs: null, fat: null, protein: null);
      expect(await logged(noMacros, source: custom), isTrue);
      expect(await logged(values(energy: null), source: custom), isFalse);
    });

    test('a unit does not include it, another match does', () async {
      final bloc = blocWith({
        'eggs': [
          meal('Eggs', nutriments: values(fat: null)),
          meal('Eggs boxed', servingQuantity: 60),
        ],
      });
      final row = (await parse(bloc, '2 eggs')).rows.single;
      if (row.meal!.name != 'Eggs') {
        await rowAfter(bloc, ChangeRowCandidateEvent(0, _indexOf(row, 'Eggs')));
      }
      final picked = await rowAfter(bloc, const ChangeRowUnitEvent(0, 'g'));
      expect(picked.willBeLogged, isFalse);

      final other = await rowAfter(
        bloc,
        ChangeRowCandidateEvent(0, _indexOf(row, 'Eggs boxed')),
      );
      expect(other.willBeLogged, isTrue);
    });

    test('and is still left out after a skip taken back', () async {
      final bloc = blocWith({
        'toast': [meal('Toast', nutriments: values(energy: null))],
      });
      await parse(bloc, '100g toast');
      await rowAfter(bloc, const ToggleRowSkippedEvent(0));
      final restored = await rowAfter(bloc, const ToggleRowSkippedEvent(0));

      expect(restored.skipped, isFalse);
      expect(restored.willBeLogged, isFalse);
    });
  });

  test('unresolved rows are kept and are not loggable', () async {
    final bloc = blocWith({
      'toast': [meal('Toast')],
    });

    final state = await parse(bloc, 'toast, unicorn steak');

    expect(state.rows, hasLength(2));
    expect(state.hasUnresolved, isTrue);
    expect(state.loggableCount, 1);
  });

  test('parser errors survive alongside the rows that did parse', () async {
    final bloc = blocWith({
      'toast': [meal('Toast')],
    });

    // '123' has no letters; 'toast' is fine. One bad segment must not
    // discard the good one.
    final state = await parse(bloc, '123, toast');

    expect(state.rows, hasLength(1));
    expect(state.parseErrors, hasLength(1));
    expect(state.loggableCount, 1);
  });

  test('input that parses to nothing yields no rows and no crash', () async {
    final bloc = blocWith({});

    final state = await parse(bloc, '   ');

    expect(state.rows, isEmpty);
    expect(state.parseErrors, isEmpty);
    expect(state.loggableCount, 0);
  });

  test(
    'skipping a row removes it from the loggable set but keeps it visible',
    () async {
      final bloc = blocWith({
        'toast': [meal('Toast')],
        'eggs': [meal('Egg')],
      });
      await parse(bloc, 'toast, eggs');

      bloc.add(const ToggleRowSkippedEvent(0));
      final state = await bloc.stream.first as BulkAddLoadedState;

      expect(state.rows, hasLength(2));
      expect(state.rows[0].skipped, isTrue);
      expect(state.loggableCount, 1);
    },
  );

  test('editing an amount does not disturb the other rows', () async {
    final bloc = blocWith({
      'toast': [meal('Toast')],
      'eggs': [meal('Egg')],
    });
    await parse(bloc, '100g toast, 2 eggs');

    bloc.add(const ChangeRowAmountEvent(0, '75'));
    final state = await bloc.stream.first as BulkAddLoadedState;

    expect(state.rows[0].amountText, '75');
    expect(state.rows[1].amountText, '2');
  });

  test('picking a candidate clears the low-confidence flag', () async {
    // 'Cadbury Creme Eggs Multipack' is a weak match for 'eggs', so the
    // resolver's own choice is flagged. Once the user picks for themselves
    // the machine's doubt is no longer relevant.
    final bloc = blocWith({
      'eggs': [
        meal('Cadbury Creme Eggs Multipack 5 Pack'),
        meal('Egg salad sandwich'),
      ],
    });
    final initial = await parse(bloc, 'eggs');
    expect(initial.rows.single.isLowConfidence, isTrue);

    bloc.add(const ChangeRowCandidateEvent(0, 1));
    final state = await bloc.stream.first as BulkAddLoadedState;

    expect(state.rows.single.isLowConfidence, isFalse);
  });

  test('a resolution failure surfaces as an error state', () async {
    final bloc = BulkAddBloc(
      ResolveParsedMealsUseCase(_FakeSearch({}, throws: true)),
      parserOnlyReader(),
      photoReaderWithoutKey(),
    );

    bloc.add(const ParseBulkTextEvent(text: 'toast', usesImperialUnits: false));
    final state = await bloc.stream.firstWhere(
      (s) => s is BulkAddLoadedState || s is BulkAddErrorState,
    );

    // The resolver swallows per-source failures, so this is an unresolved
    // row rather than an error — the batch still shows the user what
    // happened instead of a dead end.
    expect(state, isA<BulkAddLoadedState>());
    expect((state as BulkAddLoadedState).hasUnresolved, isTrue);
  });

  test('out-of-range rows never become loggable', () async {
    final bloc = blocWith({
      'flour': [meal('Flour')],
    });

    // 15 kg -> 15000 g, rejected by the parser before resolution.
    final state = await parse(bloc, '15kg flour');

    expect(state.rows, isEmpty);
    expect(state.parseErrors, hasLength(1));
  });

  group('a weight or volume the line does not confirm (#1759)', () {
    // The reply goes through the same check the clients run it through.
    Future<BulkAddLoadedState> read(
      BulkAddBloc Function(List<ParsedMealItem>) bloc,
      String line,
      List<ParsedMealItem> reply,
    ) =>
        parse(bloc(validateParsedMealItems(reply, statedIn: line).items), line);

    const otherFoods = ['coffee', 'eggs', 'apple', 'milk', 'toast', 'peanuts'];

    BulkAddBloc Function(List<ParsedMealItem>) blocFor({double? serving}) =>
        (items) => blocWithModelReply({
          for (final name in [...otherFoods, 'food'])
            name: [
              meal(
                name,
                servingQuantity: serving,
                servingUnit: serving == null ? null : 'g',
              ),
            ],
        }, items);

    for (final serving in [30.0, null]) {
      final food = serving == null ? 'no serving' : 'a serving';

      // Every row of the issue's table. The first three hold an amount in
      // the middle of a phrase. `textStatesAUnit` decides whether that is
      // read, so either answer is right here: the typed amount, or held back.
      for (final (line, quantity, unit) in [
        ('a cup of coffee with 50 ml milk', 50.0, 'ml'),
        ('zwei Eier, 1 Apfel und 200 g Joghurt', 200.0, 'g'),
        ('ein Glas Milch und 100g Toast', 100.0, 'g'),
      ]) {
        test('"$line" is never $quantity servings, food with $food', () async {
          final state = await read(blocFor(serving: serving), line, [
            ParsedMealItem(query: 'food', quantity: quantity, unit: unit),
          ]);

          final row = state.rows.single;
          if (row.willBeLogged) {
            expect(row.unit, unit);
            expect(row.amountText, '${quantity.toInt()}');
          } else {
            expect(row.amountNeedsCheck, isTrue);
          }
        });
      }

      for (final (line, quantity, unit) in [
        ('a pint of beer, 100g peanuts', 1.0, 'fl.oz'),
        ('ein Glas Milch, 100g Toast', 1.0, 'l'),
        ('two kg potatoes', 2.0, 'kg'),
        ('3 x 330 ml beer', 3.0, 'ml'),
      ]) {
        test('"$line" holds $quantity $unit back, food with $food', () async {
          final state = await read(blocFor(serving: serving), line, [
            ParsedMealItem(query: 'food', quantity: quantity, unit: unit),
          ]);

          final row = state.rows.single;
          expect(row.amountText, '${quantity.toInt()}');
          // Not `serving`: the number is no count, and whoever wants one
          // could only pick what is already selected.
          expect(row.unit, 'g/ml');
          expect(row.amountNeedsCheck, isTrue);
          expect(row.willBeLogged, isFalse);
          expect(state.loggableCount, 0);
        });
      }

      test('a confirmed weight is logged, food with $food', () async {
        final state = await read(
          blocFor(serving: serving),
          'ein Glas Milch, 100g Toast',
          const [
            ParsedMealItem(query: 'milk', quantity: 1, unit: 'l'),
            ParsedMealItem(query: 'toast', quantity: 100, unit: 'g'),
          ],
        );

        expect(state.rows[0].willBeLogged, isFalse);
        expect(state.rows[1].unit, 'g');
        expect(state.rows[1].amountText, '100');
        expect(state.rows[1].amountNeedsCheck, isFalse);
        expect(state.loggableCount, 1);
      });
    }

    test('a plain count beside it is not held', () async {
      final state = await read(blocFor(serving: 30), 'two kg food, 2 eggs', [
        const ParsedMealItem(query: 'food', quantity: 2, unit: 'kg'),
        const ParsedMealItem(query: 'eggs', quantity: 2),
      ]);

      expect(state.rows.map((r) => r.willBeLogged), [false, true]);
    });

    test('an amount alone does not settle it, a unit does', () async {
      final bloc = blocFor(serving: 30)(
        validateParsedMealItems(const [
          ParsedMealItem(query: 'food', quantity: 2, unit: 'kg'),
        ], statedIn: 'two kg food').items,
      );
      await parse(bloc, 'two kg food');

      bloc.add(const ChangeRowAmountEvent(0, '2000'));
      final edited = await bloc.stream.first as BulkAddLoadedState;
      expect(edited.rows.single.willBeLogged, isFalse);

      bloc.add(const ChangeRowUnitEvent(0, 'g'));
      final settled = await bloc.stream.first as BulkAddLoadedState;
      expect(settled.rows.single.amountNeedsCheck, isFalse);
      expect(settled.rows.single.willBeLogged, isTrue);
    });

    test('another food does not settle it', () async {
      final bloc = blocWithModelReply(
        {
          'potatoes': [
            meal('Potatoes'),
            meal('Potatoes baked', servingQuantity: 200),
          ],
        },
        validateParsedMealItems(const [
          ParsedMealItem(query: 'potatoes', quantity: 2, unit: 'kg'),
        ], statedIn: 'two kg potatoes').items,
      );
      final before = await parse(bloc, 'two kg potatoes');
      final other = 1 - before.rows.single.selectedIndex;

      bloc.add(ChangeRowCandidateEvent(0, other));
      final after = await bloc.stream.first as BulkAddLoadedState;

      expect(after.rows.single.selectedIndex, other);
      expect(after.rows.single.willBeLogged, isFalse);
    });

    test('a portion of the food does not settle it', () async {
      const bag = MealPortionEntity(
        label: '1 bag',
        gramWeight: 500,
        localized: false,
      );
      final bloc = blocWithModelReply(
        {
          'rice': [
            meal('Rice', servingQuantity: 500, portions: [bag]),
          ],
        },
        validateParsedMealItems(const [
          ParsedMealItem(
            query: 'rice',
            quantity: 2,
            unit: 'kg',
            portion: 'bag',
          ),
        ], statedIn: 'two kg bag of rice').items,
      );

      final row = (await parse(bloc, 'two kg bag of rice')).rows.single;

      expect(row.unit, 'g/ml');
      expect(row.amountNeedsCheck, isTrue);
      expect(row.willBeLogged, isFalse);
    });
  });

  group('reading a photo', () {
    Future<BulkAddState> readPhoto(
      Map<String, List<MealEntity>> results,
      MealPhotoReadResult reading,
    ) async {
      final bloc = blocWith(results, photoReader: _StubPhotoReader(reading));
      bloc.add(ReadMealPhotoEvent(photo: _photo, usesImperialUnits: false));
      return bloc.stream.firstWhere((s) => s is! BulkAddLoadingState);
    }

    test('hands the note typed with the photo to the reader', () async {
      final reader = _StubPhotoReader(
        const MealPhotoRead(MealTextParseResult(items: [], errors: [])),
      );
      final bloc = blocWith(const {}, photoReader: reader);
      bloc.add(
        ReadMealPhotoEvent(
          photo: _photo,
          usesImperialUnits: false,
          note: 'the cheese is sulguni',
        ),
      );
      await bloc.stream.firstWhere((s) => s is! BulkAddLoadingState);

      expect(reader.sawNote, 'the cheese is sulguni');
    });

    test('resolves the foods a photo produced', () async {
      final state = await readPhoto(
        {
          'egg': [meal('Egg', servingQuantity: 50)],
        },
        const MealPhotoRead(
          MealTextParseResult(
            items: [ParsedMealItem(query: 'egg', quantity: 2)],
            errors: [],
          ),
        ),
      );

      expect(state, isA<BulkAddLoadedState>());
      final loaded = state as BulkAddLoadedState;
      expect(loaded.rows.single.meal?.name, 'Egg');
      // A bare count against a scalable record is servings, same rule the
      // text path uses — the reader changes, the row logic does not.
      expect(loaded.rows.single.amountText, '2');
      expect(loaded.rows.single.unit, 'serving');
    });

    test('marks the batch as read from a photo', () async {
      final state = await readPhoto(
        {
          'egg': [meal('Egg')],
        },
        const MealPhotoRead(
          MealTextParseResult(
            items: [ParsedMealItem(query: 'egg')],
            errors: [],
          ),
        ),
      );

      expect(
        (state as BulkAddLoadedState).source,
        BulkAddReadSource.photo,
        reason:
            'the review notice is the only thing telling the user a machine '
            'identified this food from a picture',
      );
    });

    test('a rejected key reaches the state, not just the log', () async {
      // Before this, a wrong key produced a screen indistinguishable from a
      // working one. The rows are still the parser's — what changes is that
      // the user is told the better reader never ran.
      final bloc = blocWithFailingReader({
        'toast': [meal('Toast')],
      }, const MealInterpreterException(
        'unauthorized',
        failure: MealInterpreterFailure.auth,
        statusCode: 401,
      ));
      addTearDown(bloc.close);

      final state = await parse(bloc, '100g toast');

      expect(state.modelFailure, MealTextModelFailure.auth);
      expect(state.source, BulkAddReadSource.parser);
      expect(
        state.rows,
        isNotEmpty,
        reason: 'reporting the failure must not cost the user their rows',
      );
    });

    test('a model nothing can serve reaches the state', () async {
      final bloc = blocWithFailingReader({
        'toast': [meal('Toast')],
      }, const MealInterpreterException(
        'no endpoints',
        failure: MealInterpreterFailure.unsupported,
        statusCode: 404,
      ));
      addTearDown(bloc.close);

      final state = await parse(bloc, '100g toast');

      expect(state.modelFailure, MealTextModelFailure.unsupported);
      expect(state.rows, isNotEmpty);
    });

    test('a transient failure stays out of the state', () async {
      // Deliberate. A banner that fires on a dropped connection is one
      // people learn to scroll past, and it would cost the notice the value
      // it has for the failures that never fix themselves.
      final bloc = blocWithFailingReader({
        'toast': [meal('Toast')],
      }, const MealInterpreterException(
        'rate limited',
        failure: MealInterpreterFailure.transient,
        statusCode: 429,
      ));
      addTearDown(bloc.close);

      final state = await parse(bloc, '100g toast');

      expect(state.modelFailure, isNull);
      expect(state.rows, isNotEmpty);
    });

    test(
      'a photo with no food lands on the empty state, not an error',
      () async {
        final state = await readPhoto(
          {},
          const MealPhotoRead(MealTextParseResult(items: [], errors: [])),
        );

        expect(state, isA<BulkAddLoadedState>());
        expect((state as BulkAddLoadedState).rows, isEmpty);
      },
    );

    test(
      'the feature being off is its own error, not a generic failure',
      () async {
        final state = await readPhoto({}, const MealPhotoUnavailable());

        expect(state, isA<BulkAddPhotoErrorState>());
        expect(
          (state as BulkAddPhotoErrorState).error,
          BulkAddPhotoError.unavailable,
        );
      },
    );

    test('a rejected key says so rather than "try again"', () async {
      final state = await readPhoto(
        {},
        const MealPhotoFailed(MealPhotoFailure.auth),
      );

      expect((state as BulkAddPhotoErrorState).error, BulkAddPhotoError.auth);
    });

    test('exhausted credit is not offered as retryable or an auth fix', () async {
      final state = await readPhoto(
        {},
        const MealPhotoFailed(MealPhotoFailure.billing),
      );

      expect(
        (state as BulkAddPhotoErrorState).error,
        BulkAddPhotoError.billing,
      );
    });

    test('a refusal by the provider is not "try another photo"', () async {
      final state = await readPhoto(
        {},
        const MealPhotoFailed(MealPhotoFailure.forbidden),
      );

      expect(
        (state as BulkAddPhotoErrorState).error,
        BulkAddPhotoError.forbidden,
      );
    });

    test('a transient failure is offered as retryable', () async {
      final state = await readPhoto(
        {},
        const MealPhotoFailed(MealPhotoFailure.transient),
      );

      expect(
        (state as BulkAddPhotoErrorState).error,
        BulkAddPhotoError.transient,
      );
    });

    test('a cut-off reply is not offered as a connection problem', () async {
      final state = await readPhoto(
        {},
        const MealPhotoFailed(MealPhotoFailure.cutOff),
      );

      expect((state as BulkAddPhotoErrorState).error, BulkAddPhotoError.cutOff);
    });

    test('a refused plaintext photo points at the address, not the model', () async {
      final state = await readPhoto(
        {},
        const MealPhotoFailed(MealPhotoFailure.insecureDestination),
      );

      expect(
        (state as BulkAddPhotoErrorState).error,
        BulkAddPhotoError.insecureDestination,
      );
    });

    test('a photo that never encoded reaches the same error surface', () async {
      final bloc = blocWith({});
      bloc.add(const ReadMealPhotoFailedEvent(BulkAddPhotoError.unreadable));

      final state = await bloc.stream.first;

      expect(
        (state as BulkAddPhotoErrorState).error,
        BulkAddPhotoError.unreadable,
      );
    });
  });

  group('a defaulted amount says so (#864)', () {
    BulkAddRow rowFor(
      MealEntity food, {
      double? statedQuantity,
      bool amountEdited = false,
    }) => BulkAddRow(
      resolved: ResolvedMealItem(
        parsed: ParsedMealItem(query: food.name!, quantity: statedQuantity),
        candidates: [food],
        selectedIndex: 0,
        confidence: 0.9,
      ),
      selectedIndex: 0,
      amountText: '100',
      unit: 'g',
      amountEditedByUser: amountEdited,
    );

    test('nobody stated an amount and the record carries none', () {
      // The flat 100 g. `amountNeedsCheck` cannot see this case at all,
      // because it requires a stated quantity — so before this getter the
      // row where the app guesses hardest was the one row saying nothing.
      final row = rowFor(meal('toast'));
      expect(row.amountIsProvisional, isTrue);
      expect(row.amountNeedsCheck, isFalse);
    });

    test('the record supplied the amount, so it is not the app guessing', () {
      final row = rowFor(meal('bread', servingQuantity: 38));
      expect(row.amountIsProvisional, isFalse);
    });

    test('serving *text* alone is still the flat fallback', () {
      // OFF's real shape: no numeric field, a weight only in the text.
      // `scalableServingQuantity` reads the 30 out of it (#629) but
      // `_initialAmount` does not — it gates on `servingQuantity` — so the
      // row shows 100 and this must say so.
      //
      // The example matters. An earlier version used "1 egg", where
      // `scalableServingQuantity` is *also* null, so the test passed against
      // either gate and pinned nothing.
      final row = rowFor(meal('yoghurt', servingSize: '30 g'));
      expect(row.meal!.hasServingValues, isTrue);
      expect(row.meal!.scalableServingQuantity, 30);
      expect(row.meal!.servingQuantity, isNull);
      expect(row.amountIsProvisional, isTrue);
    });

    test('a stated amount is never provisional', () {
      // That number is the user's or the model's. Whether it means what
      // they think is `amountNeedsCheck`'s question, not this one.
      final row = rowFor(meal('toast'), statedQuantity: 2);
      expect(row.amountIsProvisional, isFalse);
    });

    test('typing an amount answers it', () {
      final row = rowFor(meal('toast'), amountEdited: true);
      expect(row.amountIsProvisional, isFalse);
    });

    test('an unresolved row has nothing to be provisional about', () {
      final row = BulkAddRow(
        resolved: const ResolvedMealItem(
          parsed: ParsedMealItem(query: 'zzzz'),
          candidates: [],
          selectedIndex: 0,
          confidence: 0,
        ),
        selectedIndex: 0,
        amountText: '100',
        unit: 'g',
      );
      expect(row.isResolved, isFalse);
      expect(row.amountIsProvisional, isFalse);
    });

    test('the two flags never fire together', () {
      // The screen renders them in one exclusive chain, so an overlap would
      // silently hide the louder of the two rather than show both.
      for (final food in [
        meal('toast'),
        meal('bread', servingQuantity: 38),
        meal('egg', servingSize: '1 egg'),
      ]) {
        for (final stated in [null, 2.0]) {
          final row = rowFor(food, statedQuantity: stated);
          expect(
            row.amountIsProvisional && row.amountNeedsCheck,
            isFalse,
            reason: '${food.name} stated=$stated',
          );
        }
      }
    });
  });


  group('the typed word picks the portion (#864)', () {
    const cup = MealPortionEntity(
        label: '1 cup', gramWeight: 244, localized: false);
    const slice = MealPortionEntity(
        label: '1 slice', gramWeight: 38, localized: false);

    test('"3 slices of bread" preselects the slice, not the cup', () async {
      // The whole point. Without this the row takes the first portion and
      // three slices log as three cups — 732 g of bread.
      final bloc = blocWith({
        'slices of bread': [
          meal('Bread', servingQuantity: 244, portions: [cup, slice]),
        ],
      });

      final row = (await parse(bloc, '3 slices of bread')).rows.single;

      expect(row.unit, 'serving#1');
      expect(row.amountText, '3');
    });

    test('naming no portion leaves the preselection exactly as it was',
        () async {
      // Decision 7: this only ever narrows. A bare count with no word still
      // means the default portion, which is what the row did before.
      final bloc = blocWith({
        'bread': [meal('Bread', servingQuantity: 244, portions: [cup, slice])],
      });

      final row = (await parse(bloc, '3 bread')).rows.single;

      expect(row.unit, 'serving');
    });

    test('a stated unit still wins over a named portion', () async {
      // "100g toast" is grams whatever else the text says: the parser
      // already resolved it, and second-guessing that would let a food name
      // override an explicit measurement.
      final bloc = blocWith({
        'slices of bread': [
          meal('Bread', servingQuantity: 244, portions: [cup, slice]),
        ],
      });

      final row = (await parse(bloc, '100g slices of bread')).rows.single;

      expect(row.unit, 'g');
    });

    test('naming a portion with no count does not preselect it', () async {
      // The gate on a stated quantity is load-bearing, not tidiness.
      // `_initialAmount` falls back to the *default* portion's weight, so
      // preselecting the slice here would pair the slice's name with the
      // cup's 244 g and the row would read "244 slice".
      final bloc = blocWith({
        'slices of bread': [
          meal('Bread', servingQuantity: 244, portions: [cup, slice]),
        ],
      });

      final row = (await parse(bloc, 'slices of bread')).rows.single;

      expect(row.unit, isNot('serving#1'));
      expect(row.amountText, '244');
    });

    test("the model's own word picks the portion", () async {
      // A photograph has no typed text to search, so the key is the only
      // thing that can name a slice on that path. Driven here through the
      // text interpreter, which is the same ParsedMealItem either way.
      final bloc = blocWithModelReply(
        {'bread': [meal('Bread', servingQuantity: 244, portions: [cup, slice])]},
        const [ParsedMealItem(query: 'bread', quantity: 3, portion: 'slice')],
      );

      final row = (await parse(bloc, 'bread')).rows.single;

      expect(row.unit, 'serving#1');
    });

    test('a key that matches nothing leaves the row alone', () async {
      // The weak failure this design chose: an unusable key is ignored, and
      // the row keeps the preselection it would have had.
      final bloc = blocWithModelReply(
        {'bread': [meal('Bread', servingQuantity: 244, portions: [cup, slice])]},
        const [ParsedMealItem(query: 'bread', quantity: 3, portion: 'thimble')],
      );

      final row = (await parse(bloc, 'bread')).rows.single;

      expect(row.unit, 'serving');
    });

    test('a food with no portion list is untouched', () async {
      final bloc = blocWith({
        'slices of bread': [meal('Bread', servingQuantity: 30)],
      });

      final row = (await parse(bloc, '3 slices of bread')).rows.single;

      expect(row.unit, 'serving');
    });
  });

  group('a counted meal from thin search hits is addable (#1472)', () {
    // "2 Eier und eine Scheibe Vollkornbrot" ended at "Add 0 items": both
    // rows matched a text-search hit with no serving fields. The products
    // behind them are looked up in full, and the one that declares a
    // serving is the one the row counts on.
    MealEntity product(
      String name,
      String brand, {
      double? serving,
      bool detailed = false,
    }) => MealEntity(
      code: brand,
      name: name,
      brands: brand,
      url: null,
      mealQuantity: null,
      mealUnit: 'g',
      servingQuantity: serving,
      servingUnit: 'g',
      servingSize: serving == null ? null : '$serving g',
      source: MealSourceEntity.off,
      detailed: detailed,
      nutriments: _values,
    );
    MealEntity thin(String name, String brand) => product(name, brand);
    MealEntity full(String name, String brand, double? serving) =>
        product(name, brand, serving: serving, detailed: true);

    final results = {
      'Eier': [thin('Eier', 'lidl'), thin('Eier', 'aldi')],
      'Vollkornbrot': [
        thin('Vollkornbrot', 'kaufland'),
        thin('Vollkornbrot', 'jacquet'),
      ],
    };
    const items = [
      ParsedMealItem(query: 'Eier', quantity: 2),
      ParsedMealItem(query: 'Vollkornbrot', quantity: 1, portion: 'slice'),
    ];

    test('both rows are counted in servings and join the batch', () async {
      final bloc = blocWithFullRecords(results, {
        'lidl': full('Eier', 'lidl', null),
        'aldi': full('Eier', 'aldi', 59),
        'kaufland': full('Vollkornbrot', 'kaufland', null),
        'jacquet': full('Vollkornbrot', 'jacquet', 62.5),
      }, items);

      final state = await parse(bloc, '2 Eier und eine Scheibe Vollkornbrot');

      expect([for (final r in state.rows) r.meal!.brands], ['aldi', 'jacquet']);
      expect([for (final r in state.rows) r.unit], ['serving', 'serving']);
      expect([for (final r in state.rows) r.amountText], ['2', '1']);
      expect(state.rows.any((r) => r.amountNeedsCheck), isFalse);
      expect(state.loggableCount, 2);
    });

    test('a count nothing can honour is still held back (#973)', () async {
      final bloc = blocWithFullRecords(results, {
        'lidl': full('Eier', 'lidl', null),
        'aldi': full('Eier', 'aldi', null),
      }, items.sublist(0, 1));

      final row = (await parse(bloc, '2 Eier')).rows.single;

      expect(row.amountNeedsCheck, isTrue);
      expect(row.willBeLogged, isFalse);
    });
  });

  group(
    'a count on a serving that says nothing about it is marked (#1596)',
    () {
      // The breakfast from the report, as the foods it matched carry it: Open
      // Food Facts servings that are a weight and no more.
      final foods = {
        'Toast': [meal('Toast', servingQuantity: 25, servingSize: '25 g')],
        'Butter': [meal('Butter', servingQuantity: 25, servingSize: '25 g')],
        'Käse': [meal('Käse', servingQuantity: 100, servingSize: '100 g')],
        'Kochschinken': [
          meal('Kochschinken', servingQuantity: 20, servingSize: '20g'),
        ],
        'Kaffee': [
          meal(
            'Kaffee',
            servingQuantity: 240,
            mealUnit: 'ml',
            portions: const [
              MealPortionEntity(
                label: '1 cup',
                gramWeight: 240,
                localized: false,
              ),
              MealPortionEntity(
                label: '1 medium',
                gramWeight: 480,
                localized: false,
              ),
            ],
          ),
        ],
        'Milch': [
          meal(
            'Milch',
            servingQuantity: 100,
            servingSize: '1 serving (100 ml)',
            mealUnit: 'ml',
          ),
        ],
      };
      const reply = [
        ParsedMealItem(query: 'Toast', quantity: 4),
        ParsedMealItem(query: 'Butter', quantity: 4),
        ParsedMealItem(query: 'Käse', quantity: 2, portion: 'slice'),
        ParsedMealItem(query: 'Kochschinken', quantity: 2, portion: 'slice'),
        ParsedMealItem(query: 'Kaffee', quantity: 2, portion: 'medium'),
        ParsedMealItem(query: 'Milch', quantity: 1, portion: 'splash'),
      ];

      Future<BulkAddRow> rowFor(MealEntity food, ParsedMealItem item) async =>
          (await parse(
            blocWithModelReply(
              {
                item.query: [food],
              },
              [item],
            ),
            'a meal',
          )).rows.single;

      test('the reported breakfast no longer looks settled', () async {
        final state = await parse(
          blocWithModelReply(foods, reply),
          'Zwei toasties, also insgesamt 4 Seiten',
        );

        expect(
          {for (final row in state.rows) row.meal!.name: row.servingIsAssumed},
          {
            'Toast': true,
            'Butter': true,
            'Käse': true,
            'Kochschinken': true,
            // A portion row of its own answered this one.
            'Kaffee': false,
            'Milch': true,
          },
        );
        // Marked, not held back: the meal can still be logged as it stands.
        expect(state.loggableCount, 6);
        expect(state.rows.any((row) => row.amountNeedsCheck), isFalse);
      });

      test('a slice the food has rows for is used, and unmarked', () async {
        final row = await rowFor(
          meal(
            'Käse',
            servingQuantity: 100,
            portions: const [
              MealPortionEntity(
                label: '1 cup',
                gramWeight: 132,
                localized: false,
              ),
              MealPortionEntity(
                label: '1 Scheibe',
                englishLabel: '1 slice',
                gramWeight: 21,
                localized: true,
              ),
            ],
          ),
          const ParsedMealItem(query: 'Käse', quantity: 2, portion: 'slice'),
        );

        expect(row.unit, 'serving#1');
        expect(row.servingIsAssumed, isFalse);
      });

      test('a product serving that is one slice is unmarked', () async {
        final row = await rowFor(
          meal('Käse', servingQuantity: 20, servingSize: '1 slice (20 g)'),
          const ParsedMealItem(query: 'Käse', quantity: 2, portion: 'slice'),
        );

        expect(row.unit, 'serving');
        expect(row.servingIsAssumed, isFalse);
      });

      test('a serving that names the food in the user\'s words is unmarked, '
          'where the query is in English', () async {
        final row = await rowFor(
          meal('Huevos', servingQuantity: 60, servingSize: '1 huevo (60 g)'),
          const ParsedMealItem(
            query: 'eggs',
            userQuery: 'huevos',
            quantity: 2,
          ),
        );

        expect(row.unit, 'serving');
        expect(row.servingIsAssumed, isFalse);
      });

      test('a stated weight is unmarked', () async {
        final row = await rowFor(
          meal('Käse', servingQuantity: 100, servingSize: '100 g'),
          const ParsedMealItem(query: 'Käse', quantity: 40, unit: 'g'),
        );

        expect(row.amountText, '40');
        expect(row.servingIsAssumed, isFalse);

        final slices = await rowFor(
          meal('Käse', servingQuantity: 100, servingSize: '100 g'),
          const ParsedMealItem(
            query: 'Käse',
            quantity: 40,
            unit: 'g',
            portion: 'slice',
          ),
        );
        expect(slices.servingIsAssumed, isFalse);
      });

      test('a stated serving is the label serving, unless a piece was named '
          'too', () async {
        final food = meal('Käse', servingQuantity: 100, servingSize: '100 g');
        final stated = await rowFor(
          food,
          const ParsedMealItem(query: 'Käse', quantity: 2, unit: 'serving'),
        );
        final slices = await rowFor(
          food,
          const ParsedMealItem(
            query: 'Käse',
            quantity: 2,
            unit: 'serving',
            portion: 'slice',
          ),
        );

        expect(stated.servingIsAssumed, isFalse);
        expect(slices.servingIsAssumed, isTrue);
      });

      test('no count, no assumption about one', () async {
        final row = await rowFor(
          meal('Käse', servingQuantity: 100, servingSize: '100 g'),
          const ParsedMealItem(query: 'Käse', portion: 'slice'),
        );

        expect(row.servingIsAssumed, isFalse);
      });

      test('the serving of the user\'s own food is their own', () async {
        for (final source in [
          MealSourceEntity.custom,
          MealSourceEntity.recipe,
        ]) {
          final row = await rowFor(
            meal(
              'Lasagne',
              servingQuantity: 300,
              servingSize: '6 servings',
              source: source,
            ),
            const ParsedMealItem(query: 'Lasagne', quantity: 2),
          );
          expect(row.servingIsAssumed, isFalse, reason: '$source');
        }
      });

      test(
        'a food with nothing to scale stays with amountNeedsCheck',
        () async {
          final row = await rowFor(
            meal('Käse', servingSize: '100 g'),
            const ParsedMealItem(query: 'Käse', quantity: 2, portion: 'slice'),
          );

          expect(row.amountNeedsCheck, isTrue);
          expect(row.servingIsAssumed, isFalse);
        },
      );

      test(
        'a photo keeps its size word quiet, and marks a bare weight',
        () async {
          Future<BulkAddRow> photoRow(String servingSize) async {
            final bloc = blocWith(
              {
                'banana': [
                  meal(
                    'Banana',
                    servingQuantity: 126,
                    servingSize: servingSize,
                  ),
                ],
              },
              photoReader: _StubPhotoReader(
                const MealPhotoRead(
                  MealTextParseResult(
                    items: [
                      ParsedMealItem(
                        query: 'banana',
                        quantity: 1,
                        portion: 'large',
                      ),
                    ],
                    errors: [],
                  ),
                ),
              ),
            );
            bloc.add(
              ReadMealPhotoEvent(photo: _photo, usesImperialUnits: false),
            );
            final state =
                await bloc.stream.firstWhere((s) => s is BulkAddLoadedState)
                    as BulkAddLoadedState;
            return state.rows.single;
          }

          expect((await photoRow('1 piece (126 g)')).servingIsAssumed, isFalse);
          expect((await photoRow('126 g')).servingIsAssumed, isTrue);
        },
      );

      group('and the user settles it', () {
        Future<BulkAddRow> after(BulkAddEvent event) async {
          final bloc = blocWithModelReply(
            {
              'Käse': [
                meal('Käse', servingQuantity: 100, servingSize: '100 g'),
                meal(
                  'Käse Scheiben',
                  servingQuantity: 20,
                  servingSize: '1 slice (20 g)',
                ),
              ],
            },
            const [
              ParsedMealItem(query: 'Käse', quantity: 2, portion: 'slice'),
            ],
          );
          final row = (await parse(bloc, 'Zwei Scheiben Käse')).rows.single;
          expect(row.meal!.name, 'Käse');
          expect(row.servingIsAssumed, isTrue);

          bloc.add(event);
          return (await bloc.stream.first as BulkAddLoadedState).rows.single;
        }

        test('by picking a unit', () async {
          final row = await after(const ChangeRowUnitEvent(0, 'g'));
          expect(row.servingIsAssumed, isFalse);
        });

        test('by typing an amount', () async {
          final row = await after(const ChangeRowAmountEvent(0, '0.4'));
          expect(row.servingIsAssumed, isFalse);
        });

        test('by picking a food whose serving is one slice', () async {
          final row = await after(const ChangeRowCandidateEvent(0, 1));
          expect(row.meal!.name, 'Käse Scheiben');
          expect(row.servingIsAssumed, isFalse);
        });

        test('but not by skipping the row and taking it back', () async {
          final bloc = blocWithModelReply(
            {
              'Käse': [
                meal('Käse', servingQuantity: 100, servingSize: '100 g'),
              ],
            },
            const [
              ParsedMealItem(query: 'Käse', quantity: 2, portion: 'slice'),
            ],
          );
          await parse(bloc, 'Zwei Scheiben Käse');

          final skipped = await rowAfter(bloc, const ToggleRowSkippedEvent(0));
          expect(skipped.skipped, isTrue);
          final included = await rowAfter(bloc, const ToggleRowSkippedEvent(0));
          expect(included.skipped, isFalse);
          expect(included.servingIsAssumed, isTrue);
        });
      });

      group('and a different food is judged afresh', () {
        // Opens on a slice that weighs 20 g, unmarked; the other food says
        // no more than 100 g.
        Future<BulkAddBloc> onTheSlice() async {
          final bloc = blocWithModelReply(
            {
              'Käse': [
                meal(
                  'Käse',
                  servingQuantity: 20,
                  servingSize: '1 slice (20 g)',
                ),
                meal(
                  'Käse am Block',
                  servingQuantity: 100,
                  servingSize: '100 g',
                ),
              ],
            },
            const [
              ParsedMealItem(query: 'Käse', quantity: 2, portion: 'slice'),
            ],
          );
          final row = (await parse(bloc, 'Zwei Scheiben Käse')).rows.single;
          expect(row.meal!.name, 'Käse');
          expect(row.servingIsAssumed, isFalse);
          return bloc;
        }

        test('after an amount was typed', () async {
          final bloc = await onTheSlice();
          await rowAfter(bloc, const ChangeRowAmountEvent(0, '3'));

          final moved = await rowAfter(
            bloc,
            const ChangeRowCandidateEvent(0, 1),
          );
          expect(moved.amountText, '3');
          expect(moved.servingIsAssumed, isTrue);

          // Typing the same number again is still an answer.
          final settled = await rowAfter(
            bloc,
            const ChangeRowAmountEvent(0, '3'),
          );
          expect(settled.servingIsAssumed, isFalse);

          // And so is keeping the food the row already has.
          bloc.add(const ChangeRowCandidateEvent(0, 1));
          bloc.add(const ToggleRowSkippedEvent(0));
          final kept = await bloc.stream.firstWhere(
            (s) => (s as BulkAddLoadedState).rows.single.skipped,
          );
          expect(
            (kept as BulkAddLoadedState).rows.single.servingIsAssumed,
            isFalse,
          );
        });

        test('after the serving was picked by hand', () async {
          final bloc = await onTheSlice();
          await rowAfter(bloc, const ChangeRowUnitEvent(0, 'g'));
          await rowAfter(bloc, const ChangeRowUnitEvent(0, 'serving'));

          final moved = await rowAfter(
            bloc,
            const ChangeRowCandidateEvent(0, 1),
          );
          expect(moved.servingIsAssumed, isTrue);
        });

        test('and stays unmarked on a weight', () async {
          final bloc = await onTheSlice();
          await rowAfter(bloc, const ChangeRowUnitEvent(0, 'g'));

          final moved = await rowAfter(
            bloc,
            const ChangeRowCandidateEvent(0, 1),
          );
          expect(moved.effectiveUnit, 'g');
          expect(moved.servingIsAssumed, isFalse);
        });
      });
    },
  );

  group('a named portion the food cannot honour is marked (#1159)', () {
    // Almonds, as the backend serves them: one row, and "handful" is not it.
    const nut = MealPortionEntity(
      label: '1 nut',
      gramWeight: 1.2,
      localized: false,
    );
    const cup = MealPortionEntity(
      label: '1 cup',
      gramWeight: 244,
      localized: false,
    );
    const slice = MealPortionEntity(
      label: '1 slice',
      gramWeight: 38,
      localized: false,
    );

    test(
      'the case this exists for: "a handful of almonds" logs 1 nut',
      () async {
        // The key misses, `_initialUnit` falls to the bare-count rule, and the
        // row reads `1 serving` = 1.2 g with nothing to say it is not what was
        // asked. The user's word was discarded and a default took its place
        // looking settled — the case `amountNeedsCheck` exists for, and the
        // dropdown holds the answer.
        final bloc = blocWithModelReply(
          {
            'almonds': [
              meal('Almonds', servingQuantity: 1.2, portions: [nut]),
            ],
          },
          const [
            ParsedMealItem(query: 'almonds', quantity: 1, portion: 'handful'),
          ],
        );

        final row = (await parse(bloc, 'a handful of almonds')).rows.single;

        expect(row.unit, 'serving');
        expect(row.portionKeyMissed, isTrue);
        expect(row.amountNeedsCheck, isTrue);
        expect(row.willBeLogged, isFalse);
      },
    );

    test('a key that matched is unmarked', () async {
      // The row shows the user's own word back; nothing to warn about.
      final bloc = blocWithModelReply(
        {
          'bread': [
            meal('Bread', servingQuantity: 244, portions: [cup, slice]),
          ],
        },
        const [ParsedMealItem(query: 'bread', quantity: 3, portion: 'slice')],
      );

      final row = (await parse(bloc, '3 slices of bread')).rows.single;

      expect(row.unit, 'serving#1');
      expect(row.portionKeyMissed, isFalse);
      expect(row.amountNeedsCheck, isFalse);
    });

    test('the query words matching is a hit too', () async {
      // Precedence is key, then query words: a key that missed while the
      // words the model left in the query landed is the row the user asked
      // for, and `_initialUnit` picked it.
      final bloc = blocWithModelReply(
        {
          'slices of bread': [
            meal('Bread', servingQuantity: 244, portions: [cup, slice]),
          ],
        },
        const [
          ParsedMealItem(
            query: 'slices of bread',
            quantity: 3,
            portion: 'thimble',
          ),
        ],
      );

      final row = (await parse(bloc, '3 slices of bread')).rows.single;

      expect(row.unit, 'serving#1');
      expect(row.portionKeyMissed, isFalse);
      expect(row.amountNeedsCheck, isFalse);
    });

    test('a food with no portion rows is not held back', () async {
      // The addendum's gate. Measured over 999 live calls, the ungated
      // clause fired on 40 of 48 German rows because the record had no
      // portion rows at all — and on such a row the dropdown offers `g`,
      // `oz`, `g/ml` and nothing that means *a slice*, so the warning would
      // point at a control that cannot answer it (#973). A wrong record is
      // #1164's and #1165's to fix, not a missed word.
      final bloc = blocWithModelReply(
        {
          'almonds': [meal('Almonds', servingQuantity: 1.2)],
        },
        const [
          ParsedMealItem(query: 'almonds', quantity: 1, portion: 'handful'),
        ],
      );

      final row = (await parse(bloc, 'a handful of almonds')).rows.single;

      expect(row.portionKeyMissed, isFalse);
      expect(row.amountNeedsCheck, isFalse);
      expect(row.willBeLogged, isTrue);
      // Quiet about the portion rows it lacks, not about the serving the
      // count fell to (#1596).
      expect(row.servingIsAssumed, isTrue);
    });

    test('an unavailable portion lookup stays quiet too', () async {
      // The list is empty for a different reason — the backend could not be
      // asked — and a transient outage says nothing about the food. Raising
      // the flag here would mark a row the next search would clear.
      final bloc = blocWithModelReply(
        {
          'almonds': [
            meal('Almonds', servingQuantity: 1.2).withPortionsUnavailable(),
          ],
        },
        const [
          ParsedMealItem(query: 'almonds', quantity: 1, portion: 'handful'),
        ],
      );

      final row = (await parse(bloc, 'a handful of almonds')).rows.single;

      expect(row.meal?.portionsUnavailable, isTrue);
      expect(row.portionKeyMissed, isFalse);
      expect(row.amountNeedsCheck, isFalse);
      expect(row.servingIsAssumed, isFalse);

      // The rule is the flag, not the list's length. The repository never
      // pairs the flag with a list today, so this state is constructed
      // rather than reached — but a path that one day kept a stale list
      // beside the flag must still stay quiet, and the empty-list gate
      // above would not catch it.
      final stale = BulkAddRow(
        resolved: ResolvedMealItem(
          parsed: const ParsedMealItem(
            query: 'almonds',
            quantity: 1,
            portion: 'handful',
          ),
          candidates: [
            MealEntity(
              code: 'almonds',
              name: 'Almonds',
              url: null,
              mealQuantity: null,
              mealUnit: null,
              servingQuantity: 1.2,
              servingUnit: null,
              servingSize: null,
              portions: const [nut],
              portionsUnavailable: true,
              source: MealSourceEntity.off,
              nutriments: _values,
            ),
          ],
          selectedIndex: 0,
          confidence: 0.9,
        ),
        selectedIndex: 0,
        amountText: '1',
        unit: 'serving',
      );
      expect(stale.portionKeyMissed, isFalse);
    });

    test('a photo miss stays quiet', () async {
      // "banana, 1, large" with no large row logs the default row — the same
      // one the count alone would have produced. Most survey records the app
      // can see carry no size row, so a warning here would fire on most
      // photo rows and become wallpaper; the batch banner is the marker.
      // The rows are chosen so that neither the key nor the query word
      // lands: only the photo gate keeps this quiet.
      final bloc = blocWith(
        {
          'banana': [
            meal(
              'Banana',
              servingQuantity: 126,
              portions: const [
                MealPortionEntity(
                  label: '1 small',
                  gramWeight: 101,
                  localized: false,
                ),
                MealPortionEntity(
                  label: '1 cup, sliced',
                  gramWeight: 150,
                  localized: false,
                ),
              ],
            ),
          ],
        },
        photoReader: _StubPhotoReader(
          const MealPhotoRead(
            MealTextParseResult(
              items: [
                ParsedMealItem(query: 'banana', quantity: 1, portion: 'large'),
              ],
              errors: [],
            ),
          ),
        ),
      );
      bloc.add(ReadMealPhotoEvent(photo: _photo, usesImperialUnits: false));
      final state =
          await bloc.stream.firstWhere((s) => s is BulkAddLoadedState)
              as BulkAddLoadedState;

      final row = state.rows.single;
      expect(state.source, BulkAddReadSource.photo);
      expect(row.fromPhoto, isTrue);
      expect(row.unit, 'serving');
      expect(row.portionKeyMissed, isFalse);
      expect(row.amountNeedsCheck, isFalse);
      expect(row.willBeLogged, isTrue);

      // The gate has to survive the row being edited: `copyWith` carries
      // `fromPhoto`, and resetting it there would let the miss fire the
      // moment the user touched the amount. Read straight after the load,
      // the assertions above cannot tell.
      bloc.add(const ChangeRowAmountEvent(0, '2'));
      final edited =
          (await bloc.stream.first as BulkAddLoadedState).rows.single;
      expect(edited.amountText, '2');
      expect(edited.fromPhoto, isTrue);
      expect(edited.portionKeyMissed, isFalse);
      expect(edited.amountNeedsCheck, isFalse);
    });

    test('picking a unit settles it, like the other clauses', () async {
      // The flag points at the dropdown, and the dropdown holds every
      // portion the food has. Choosing one is the answer.
      final bloc = blocWithModelReply(
        {
          'almonds': [
            meal('Almonds', servingQuantity: 1.2, portions: [nut]),
          ],
        },
        const [
          ParsedMealItem(query: 'almonds', quantity: 1, portion: 'handful'),
        ],
      );
      await parse(bloc, 'a handful of almonds');

      bloc.add(const ChangeRowUnitEvent(0, 'g'));
      final state = await bloc.stream.first as BulkAddLoadedState;

      final row = state.rows.single;
      expect(row.unitChosenByUser, isTrue);
      expect(row.amountNeedsCheck, isFalse);
      expect(row.willBeLogged, isTrue);
    });

    test('no key, no miss: the typed path cannot see one', () async {
      // The deterministic parser keeps the word inside the query and sets no
      // key, so "a handful of almonds" typed without a model is
      // indistinguishable from no word at all. The same 1 nut, unmarked —
      // the asymmetry #1159 records and does not fix.
      final bloc = blocWith({
        'handful of almonds': [
          meal('Almonds', servingQuantity: 1.2, portions: [nut]),
        ],
      });

      final row = (await parse(bloc, '1 handful of almonds')).rows.single;

      expect(row.resolved.parsed.portion, isNull);
      expect(row.portionKeyMissed, isFalse);
      expect(row.amountNeedsCheck, isFalse);
    });

    test('a key with no count never reached the matcher', () async {
      // `_initialUnit` only consults the word under a stated quantity, so
      // there was no match to miss; the row takes the serving default and
      // `amountNeedsCheck` keeps its own gate on a stated quantity.
      final bloc = blocWithModelReply(
        {
          'almonds': [
            meal('Almonds', servingQuantity: 1.2, portions: [nut]),
          ],
        },
        const [ParsedMealItem(query: 'almonds', portion: 'handful')],
      );

      final row = (await parse(bloc, 'almonds')).rows.single;

      expect(row.portionKeyMissed, isFalse);
      expect(row.amountNeedsCheck, isFalse);
    });
  });

  group('a refused quantity says which refusal it is (#1013)', () {
    /// A perfectly ordinary loggable row, with [amount] typed into it.
    Future<BulkAddRow> rowWithAmount(String amount) async {
      final bloc = blocWith({
        'rice': [meal('Rice')],
      });
      final state = await parse(bloc, '100g rice');
      return state.rows.single.copyWith(amountText: amount);
    }

    test('zero is refused for being zero', () async {
      final row = await rowWithAmount('0');

      expect(row.quantityError, BulkAddQuantityError.tooSmall);
    });

    test('and so is a zero written with decimals', () async {
      final row = await rowWithAmount('0.00');

      expect(row.quantityError, BulkAddQuantityError.tooSmall);
    });

    test('past the bound is refused for being past the bound', () async {
      final row = await rowWithAmount('${bulkAddMaxQuantity + 1}');

      expect(row.quantityError, BulkAddQuantityError.tooLarge);
    });

    test('the bound itself is allowed', () async {
      final row = await rowWithAmount('$bulkAddMaxQuantity');

      expect(row.quantityError, isNull);
    });

    test('a third decimal is refused for its shape, not its size', () async {
      // The rule nothing on the screen states. Reported as itself rather
      // than as "too small", which is what a check that parsed first would
      // have called 0.001.
      final row = await rowWithAmount('0.001');

      expect(row.quantityError, BulkAddQuantityError.malformed);
    });

    test('an emptied field is refused the same way', () async {
      final row = await rowWithAmount('');

      expect(row.quantityError, BulkAddQuantityError.malformed);
    });

    test('a decimal comma is a number, not a fault', () async {
      final row = await rowWithAmount('1,5');

      expect(row.quantityError, isNull);
    });

    test('surrounding space is not a fault either', () async {
      final row = await rowWithAmount(' 100 ');

      expect(row.quantityError, isNull);
    });

    test('the three refusals are three distinct answers', () async {
      final errors = {
        (await rowWithAmount('0')).quantityError,
        (await rowWithAmount('99999')).quantityError,
        (await rowWithAmount('1.234')).quantityError,
      };

      // One message for all three was the bug: `Rice: Quantity`, whichever
      // of them had happened.
      expect(errors, hasLength(3));
    });

    test('a refused row is still part of the batch', () async {
      // The batch is all-or-nothing, so a bad amount has to be handed back
      // to the user rather than filtered out of the write — dropping it
      // would log everything else and say nothing about the row that was
      // meant to be there.
      final row = await rowWithAmount('0');

      expect(row.quantityError, isNotNull);
      expect(row.willBeLogged, isTrue);
    });
  });

  group('match picking', () {
    final eggs = {
      'eggs': [meal('Egg yolk, raw'), meal('Egg, whole, raw')],
    };

    test('a line the model read takes the candidate it picked', () async {
      final api = _PickingApi(const [ParsedMealItem(query: '1:c1')]);
      final bloc = BulkAddBloc(
        ResolveParsedMealsUseCase(_FakeSearch(eggs)),
        readerReturning(const [ParsedMealItem(query: 'eggs', quantity: 2)]),
        photoReaderWithoutKey(),
        matchPicker: _pickerWith(api),
      );

      final state = await parse(bloc, 'two eggs');

      expect(api.calls, 1);
      final row = state.rows.single;
      expect(row.meal, same(row.resolved.candidates[1]));
      expect(row.amountText, '2');
    });

    test('a food it finds no match for is flagged, not estimated', () async {
      final api = _PickingApi(const [ParsedMealItem(query: '1:none')]);
      final estimates = _FakeEstimates();
      final bloc = BulkAddBloc(
        ResolveParsedMealsUseCase(_FakeSearch(eggs)),
        readerReturning(const [
          ParsedMealItem(query: 'eggs', quantity: 2),
          _roti,
        ]),
        photoReaderWithoutKey(),
        estimateMissedMeals: estimates,
        matchPicker: _pickerWith(api),
      );

      final state = await parse(bloc, 'two eggs, 2 kottu roti');

      expect(state.rows.first.isLowConfidence, isTrue);
      expect(state.rows.first.estimatePending, isFalse);
      expect(estimates.asked, [
        ['kottu roti'],
      ]);
      estimates.gate.complete(const {});
    });

    test('an answer after the wait was cancelled is dropped', () async {
      final api = _PickingApi(const [ParsedMealItem(query: '1:c1')])
        ..gate = Completer<void>();
      final bloc = BulkAddBloc(
        ResolveParsedMealsUseCase(_FakeSearch(eggs)),
        readerReturning(const [ParsedMealItem(query: 'eggs', quantity: 2)]),
        photoReaderWithoutKey(),
        matchPicker: _pickerWith(api),
      );
      final states = <BulkAddState>[];
      final sub = bloc.stream.listen(states.add);

      bloc.add(
        const ParseBulkTextEvent(text: 'two eggs', usesImperialUnits: false),
      );
      await api.asked.future;
      bloc.add(const CancelBulkReadEvent());
      await pumpEventQueue();
      api.gate!.complete();
      await pumpEventQueue();

      expect(states.whereType<BulkAddLoadedState>(), isEmpty);
      expect(bloc.state, const BulkAddInitial());
      await sub.cancel();
      await bloc.close();
    });

    test('a line the parser read is never sent for picking', () async {
      final api = _PickingApi(const [ParsedMealItem(query: '1:c1')]);
      final bloc = BulkAddBloc(
        ResolveParsedMealsUseCase(_FakeSearch(eggs)),
        parserOnlyReader(),
        photoReaderWithoutKey(),
        matchPicker: _pickerWith(api),
      );

      final state = await parse(bloc, '2 eggs');

      expect(api.calls, 0);
      expect(state.rows.single.selectedIndex, 0);
    });
  });
}

final _photo = MealPhoto(
  bytes: Uint8List.fromList([1, 2, 3]),
  mediaType: 'image/webp',
);

/// Returns a fixed reading without touching a credential or a network.
class _StubPhotoReader implements ReadMealPhotoUseCase {
  final MealPhotoReadResult reading;

  _StubPhotoReader(this.reading);

  @override
  Future<MealPhotoReadResult> read(
    MealPhoto photo, {
    String? localeCode,
    String? note,
  }) async {
    sawNote = note;
    return reading;
  }

  String? sawNote;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A keystore with nothing in it, so the read use case always takes the
/// deterministic path.
/// Holds what it is given, so a test can put the use case on the model path
/// instead of the parser one.
class _MapStorage implements FlutterSecureStorage {
  final Map<String, String> values;

  /// Seeds the agreement unless a test says otherwise.
  ///
  /// A stored credential is only usable once the user has agreed to what
  /// leaves the device (#836), so a map holding a key and no agreement is a
  /// state the app cannot reach.
  _MapStorage(Map<String, String> values)
    : values = {'AiTermsAcceptedTag': 'true', ...values};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => values[key];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _EmptyStorage implements FlutterSecureStorage {
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
