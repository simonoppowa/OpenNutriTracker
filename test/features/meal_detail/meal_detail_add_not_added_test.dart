import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_bottom_sheet.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../../helpers/test_l10n.dart';

class _FakeAddIntakeUsecase extends Fake implements AddIntakeUsecase {}

class _FakeAddTrackedDayUsecase extends Fake implements AddTrackedDayUsecase {}

class _FakeGetKcalGoalUsecase extends Fake implements GetKcalGoalUsecase {}

class _FakeGetMacroGoalUsecase extends Fake implements GetMacroGoalUsecase {}

class _FakeGetTrackedDayUsecase extends Fake implements GetTrackedDayUsecase {}

class _FakeProductsRepository extends Fake implements ProductsRepository {}

class _FakeRemoteSearchCacheDataSource extends Fake
    implements RemoteSearchCacheDataSource {}

/// Nothing logged yet, so the duplicate check lets every tap through.
class _NothingLoggedGetIntakeUsecase extends Fake implements GetIntakeUsecase {
  @override
  Future<List<IntakeEntity>> getBreakfastIntakeByDay(
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async => [];
}

class _DefaultConfig extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _FakeHomeBloc extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) => homeRefreshes++;
}

var homeRefreshes = 0;

class _FakeDiaryBloc extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) {}
}

/// Answers every add the way [outcome] says: stored, dropped by a profile
/// switch, or failed.
class _OutcomeMealDetailBloc extends MealDetailBloc {
  _OutcomeMealDetailBloc(this.outcome)
    : super(
        _FakeAddIntakeUsecase(),
        _FakeAddTrackedDayUsecase(),
        _FakeGetKcalGoalUsecase(),
        _FakeGetMacroGoalUsecase(),
        _FakeGetTrackedDayUsecase(),
        _FakeProductsRepository(),
        _FakeRemoteSearchCacheDataSource(),
      );

  final Future<bool> Function() outcome;

  @override
  Future<bool> addIntake(
    BuildContext context,
    String unit,
    String amountText,
    IntakeTypeEntity type,
    MealEntity meal,
    DateTime day,
  ) => outcome();
}

final _toast = MealEntity(
  code: 'toast',
  name: 'Toast',
  url: null,
  mealQuantity: null,
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: null,
  nutriments: const MealNutrimentsEntity(
    energyKcal100: 200,
    carbohydrates100: 40,
    fat100: 2,
    proteins100: 6,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: MealSourceEntity.custom,
);

/// Add on the food page says "Added" only for a food that was stored.
void main() {
  setUp(() {
    homeRefreshes = 0;
    GetIt.instance
      ..registerFactory<GetConfigUsecase>(_DefaultConfig.new)
      ..registerFactory<GetIntakeUsecase>(_NothingLoggedGetIntakeUsecase.new)
      ..registerFactory<HomeBloc>(_FakeHomeBloc.new)
      ..registerFactory<DiaryBloc>(_FakeDiaryBloc.new)
      ..registerFactory<CalendarDayBloc>(_FakeCalendarDayBloc.new);
  });

  tearDown(() => GetIt.instance.reset());

  /// Opens the sheet on a page above Home, as the food page is, and taps
  /// Add.
  Future<void> tapAdd(
    WidgetTester tester,
    MealDetailBloc bloc, {
    String amount = '100',
    Locale locale = const Locale('en'),
  }) async {
    addTearDown(bloc.close);
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        localizationsDelegates: const [
          S.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: S.supportedLocales,
        onGenerateInitialRoutes: (_) => [
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('home')),
          ),
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              body: MealDetailBottomSheet(
                product: _toast,
                day: DateTime(2026, 10, 5),
                intakeTypeEntity: IntakeTypeEntity.breakfast,
                quantityTextController: TextEditingController(text: amount),
                mealDetailBloc: bloc,
                selectedUnit: 'g',
                onQuantityOrUnitChanged: (_, _) {},
              ),
            ),
          ),
        ],
        onGenerateRoute: (_) => null,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
  }

  // The snackbar names the meal the food went to.
  final added = l10nEn.quickAddAddedSnack(l10nEn.breakfastLabel);

  testWidgets('a stored food says Added and goes back', (tester) async {
    await tapAdd(tester, _OutcomeMealDetailBloc(() async => true));

    expect(find.text(added), findsOneWidget);
    expect(find.text('home'), findsOneWidget);
    expect(homeRefreshes, 1);
  });

  testWidgets('a failed write says so and stays on the page', (tester) async {
    await tapAdd(
      tester,
      _OutcomeMealDetailBloc(() async => throw StateError('disk full')),
    );

    expect(find.text(l10nEn.infoIntakeNotSavedLabel), findsOneWidget);
    expect(find.text(added), findsNothing);
    expect(find.byType(MealDetailBottomSheet), findsOneWidget);
    expect(homeRefreshes, 0);
    // Add can be tapped again.
    final button = tester.widget<ButtonStyleButton>(
      find.ancestor(
        of: find.byIcon(Icons.add_rounded),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    );
    expect(button.onPressed, isNotNull);
  });

  // The error used to go uncaught, which is how crash reports heard of it.
  testWidgets('a failed write still reaches crash reports', (tester) async {
    final reported = <Object?>[];
    await tester.runAsync(
      () => Sentry.init((options) {
        options
          ..dsn = 'https://key@example.invalid/1'
          // Null drops the event: nothing leaves the test.
          ..beforeSend = (event, hint) {
            reported.add(event.throwable);
            return null;
          };
      }),
    );
    addTearDown(() => tester.runAsync(Sentry.close));
    final error = StateError('disk full');

    await tapAdd(tester, _OutcomeMealDetailBloc(() async => throw error));
    // On Linux the report waits for a process Sentry starts to read the
    // memory size: that needs real time, and then a pump to carry on.
    for (var i = 0; i < 100 && reported.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }

    expect(reported, [error]);
  });

  testWidgets('a write a profile switch dropped says so and stays on the '
      'page', (tester) async {
    await tapAdd(tester, _OutcomeMealDetailBloc(() async => false));

    expect(find.text(l10nEn.infoIntakeProfileChangedLabel), findsOneWidget);
    expect(find.text(added), findsNothing);
    expect(find.byType(MealDetailBottomSheet), findsOneWidget);
    expect(homeRefreshes, 0);
  });

  const tooSmallEn = 'Quantity must be greater than 0';
  const tooSmallDe = 'Menge muss größer als 0 sein';
  const tooLargeEn = 'Quantity must be 10000 or less';
  const tooLargeDe = 'Menge darf höchstens 10000 betragen';

  for (final (language, amount, message) in [
    ('en', '0', tooSmallEn),
    ('de', '0', tooSmallDe),
    ('de', '-1', tooSmallDe),
    ('de', '', tooSmallDe),
    ('en', '10001', tooLargeEn),
    ('de', '10001', tooLargeDe),
    ('de', '10000,5', tooLargeDe),
  ]) {
    testWidgets('the amount "$amount" is refused in $language', (tester) async {
      final semantics = tester.ensureSemantics();
      var writes = 0;
      await tapAdd(
        tester,
        _OutcomeMealDetailBloc(() async {
          writes++;
          return true;
        }),
        amount: amount,
        locale: Locale(language),
      );

      expect(find.text(message), findsOneWidget);
      // A live region is what screen readers read out on their own.
      expect(
        find.semantics.byPredicate(
          (node) =>
              node.label == message &&
              node.getSemanticsData().flagsCollection.isLiveRegion,
        ),
        findsOne,
      );
      expect(writes, 0);
      expect(find.byType(MealDetailBottomSheet), findsOneWidget);
      semantics.dispose();
    });
  }

  for (final amount in ['0,1', '10000']) {
    testWidgets('the amount "$amount" is within the limits', (tester) async {
      await tapAdd(
        tester,
        _OutcomeMealDetailBloc(() async => true),
        amount: amount,
      );

      expect(find.text(added), findsOneWidget);
      expect(find.text('home'), findsOneWidget);
    });
  }
}
