import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/export_diary_to_health_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/presentation/main_screen.dart';
import 'package:opennutritracker/core/presentation/widgets/intake_date_time_field.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/read_meal_photo_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/read_meal_text_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/search_products_usecase.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/bulk_add_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/screens/bulk_add_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/quick_add_bottom_sheet.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/onboarding/domain/usecase/restore_backup_usecase.dart';
import 'package:opennutritracker/features/onboarding/onboarding_screen.dart';
import 'package:opennutritracker/features/onboarding/presentation/bloc/onboarding_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/screens/manage_profiles_screen.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_switch_coordinator.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/prepared_food_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/scanner/scanner_screen.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/no_health_export.dart';
import '../../helpers/test_l10n.dart';

/// #1414: an Apple Shortcuts or Siri action opens a filled-in form on top of
/// what the app shows, and stores nothing by itself.

class _IdleHomeBloc extends Cubit<HomeState> implements HomeBloc {
  _IdleHomeBloc() : super(HomeLoadingState());

  @override
  DateTime currentDay = DateTime.now();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _IdleDiaryBloc extends Cubit<DiaryState> implements DiaryBloc {
  _IdleDiaryBloc() : super(DiaryLoadingState());

  @override
  DateTime currentDay = DateTime.now();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _IdleProfileBloc extends Cubit<ProfileState> implements ProfileBloc {
  _IdleProfileBloc() : super(ProfileLoadingState());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _IdleTrendsBloc extends Cubit<TrendsState> implements TrendsBloc {
  _IdleTrendsBloc() : super(TrendsLoading());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _NoRestore extends Fake implements RestoreBackupUsecase {
  @override
  Future<bool> hasUnfinishedRestore() async => false;
}

class _IdleOnboardingBloc extends Cubit<OnboardingState>
    implements OnboardingBloc {
  _IdleOnboardingBloc() : super(OnboardingLoadingState());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  CalendarDayState get state => CalendarDayInitial();

  @override
  void add(CalendarDayEvent event) {}
}

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {
  final writes = <(String?, IntakeTypeEntity)>[];

  /// When set, a write waits on it.
  Completer<void>? gate;

  @override
  Future<bool> addIntake(
    BuildContext context,
    String unit,
    String amountText,
    IntakeTypeEntity intakeTypeEntity,
    MealEntity meal,
    DateTime day,
  ) async {
    await gate?.future;
    writes.add((meal.name, intakeTypeEntity));
    return true;
  }
}

class _FakeActivityDetailBloc extends Fake implements ActivityDetailBloc {}

class _NoWorkouts extends Fake implements ImportWorkoutsUsecase {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future.value(0);
}

class _FakeConfig extends Fake implements GetConfigUsecase {
  /// What reading a box does while the profile is being switched.
  bool switching = false;

  @override
  Future<ConfigEntity> getConfig() async => switching
      ? throw StateError('a profile switch was in progress')
      : const ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _RecordingAddIntakeUsecase extends Fake implements AddIntakeUsecase {
  final stored = <IntakeEntity>[];

  @override
  Future<void> addIntake(IntakeEntity intakeEntity) async =>
      stored.add(intakeEntity);
}

class _ExistingDay extends Fake implements AddTrackedDayUsecase {
  @override
  Future<bool> hasTrackedDay(DateTime day) async => true;

  @override
  Future<void> addDayCaloriesTracked(DateTime day, double kcal) async {}

  @override
  Future<void> addDayMacrosTracked(
    DateTime day, {
    double? carbsTracked,
    double? fatTracked,
    double? proteinTracked,
  }) async {}
}

class _NoDayYet extends Fake implements GetTrackedDayUsecase {
  @override
  Future<TrackedDayEntity?> getTrackedDay(DateTime day) async => null;
}

class _EmptyStorage extends Fake implements FlutterSecureStorage {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<String?>.value();
}

/// Finds one food for every query but "milk", and counts the queries.
class _FakeSearch extends Fake implements SearchProductsUseCase {
  var searches = 0;

  @override
  Future<SearchProductsResult> searchOFFProductsByString(
    String searchString, {
    bool skipRemote = false,
  }) async {
    searches++;
    if (searchString == 'milk') {
      return const SearchProductsResult(meals: [], remoteSourceEmpty: false);
    }
    return SearchProductsResult(
      meals: [
        MealEntity(
          code: searchString,
          name: searchString,
          url: null,
          mealQuantity: null,
          mealUnit: 'g',
          servingQuantity: null,
          servingUnit: null,
          servingSize: null,
          source: MealSourceEntity.off,
          nutriments: const MealNutrimentsEntity(
            energyKcal100: 100,
            carbohydrates100: 0,
            fat100: 0,
            proteins100: 0,
            sugars100: null,
            saturatedFat100: null,
            fiber100: null,
          ),
        ),
      ],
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
  Future<MealEntity?> fetchFullOffRecord(MealEntity meal) async => null;
}

const _bagel = {
  'action': 'quickAdd',
  'name': 'Bagel',
  'energyKcal': 350.0,
  'carbs': 48.25,
  'meal': 'lunch',
};

final _active = ProfileEntity(
  id: 'a',
  name: 'Ann',
  createdAt: DateTime(2026),
  boxSuffix: 'a',
);
final _other = ProfileEntity(
  id: 'b',
  name: 'Ben',
  createdAt: DateTime(2026, 2),
  boxSuffix: 'b',
);

class _TwoProfiles extends Fake implements GetProfilesUsecase {
  ProfileEntity active = _active;

  @override
  String get activeProfileId => active.id;

  @override
  List<ProfileEntity> getProfiles() => [_active, _other];

  @override
  ProfileEntity? getActiveProfile() => active;
}

class _SlowSwitch extends Fake implements SwitchProfileUsecase {
  final Completer<void> repairs;

  _SlowSwitch(this.repairs);

  @override
  Future<void> switchProfile(ProfileEntity profile) => repairs.future;
}

class _SlowDelete extends Fake implements DeleteProfileUsecase {
  final Completer<void> deleted;
  final _TwoProfiles profiles;

  _SlowDelete(this.deleted, this.profiles);

  @override
  Future<bool> deleteProfile(ProfileEntity profile) async {
    await deleted.future;
    profiles.active = _other;
    return true;
  }
}

class _OnboardedUser extends Fake implements UserRepository {
  @override
  Future<bool> hasUserData() async => true;
}

class _NoWidget extends Fake implements CalorieWidgetStore {
  @override
  Future<void> clear() async {}
}

class _IdleRecipesBloc extends Fake implements RecipesBloc {
  @override
  void add(RecipesEvent event) {}
}

class _IdleCustomMealsBloc extends Fake implements CustomMealsBloc {
  @override
  void add(CustomMealsEvent event) {}
}

class _IdlePreparedFoodBloc extends Fake implements PreparedFoodBloc {
  @override
  void add(PreparedFoodEvent event) {}
}

class _IdleSettingsBloc extends Fake implements SettingsBloc {
  @override
  void add(SettingsEvent event) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.opennutritracker/app_shortcuts');
  const rationale = MethodChannel('com.opennutritracker/health_rationale');
  const quickAction = MethodChannel('com.opennutritracker/quick_action');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<Object?> pending;
  late _RecordingAddIntakeUsecase addIntake;
  late _FakeMealDetailBloc mealDetail;
  late _FakeSearch search;
  late _FakeConfig config;

  setUp(() {
    pending = [];
    addIntake = _RecordingAddIntakeUsecase();
    mealDetail = _FakeMealDetailBloc();
    search = _FakeSearch();
    config = _FakeConfig();
    messenger.setMockMethodCallHandler(rationale, (_) async => false);
    messenger.setMockMethodCallHandler(quickAction, (_) async => null);
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'takePendingRequests');
      final was = pending;
      pending = [];
      return was;
    });
    final storage = AiCredentialStorage(_EmptyStorage());
    locator
      ..registerSingleton<GetConfigUsecase>(config)
      ..registerSingleton<HomeBloc>(_IdleHomeBloc())
      ..registerSingleton<DiaryBloc>(_IdleDiaryBloc())
      ..registerSingleton<TrendsBloc>(_IdleTrendsBloc())
      ..registerSingleton<ProfileBloc>(_IdleProfileBloc())
      ..registerSingleton<OnboardingBloc>(_IdleOnboardingBloc())
      ..registerSingleton<RestoreBackupUsecase>(_NoRestore())
      ..registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc())
      ..registerSingleton<MealDetailBloc>(mealDetail)
      ..registerSingleton<ActivityDetailBloc>(_FakeActivityDetailBloc())
      ..registerSingleton<ImportWorkoutsUsecase>(_NoWorkouts())
      ..registerSingleton<ExportDiaryToHealthUsecase>(NoHealthExport())
      ..registerSingleton<AddIntakeUsecase>(addIntake)
      ..registerSingleton<AddTrackedDayUsecase>(_ExistingDay())
      ..registerSingleton<GetTrackedDayUsecase>(_NoDayYet())
      ..registerSingleton<AiCredentialStorage>(storage)
      ..registerFactory<BulkAddBloc>(
        () => BulkAddBloc(
          ResolveParsedMealsUseCase(search),
          ReadMealTextUseCase(storage, (_) => throw StateError('no key')),
          ReadMealPhotoUseCase(storage, (_) => throw StateError('no key')),
        ),
      );
  });

  /// A profile switch whose last steps wait for [repairs].
  late _SlowSwitch switcher;
  ProfileSwitchCoordinator registerSwitch({required Completer<void> repairs}) {
    switcher = _SlowSwitch(repairs);
    final coordinator = ProfileSwitchCoordinator(
      switcher,
      _OnboardedUser(),
      calorieWidgetStore: _NoWidget(),
    );
    locator
      ..registerSingleton<GetProfilesUsecase>(_TwoProfiles())
      ..registerSingleton<ProfileSwitchCoordinator>(coordinator)
      ..registerSingleton<RecipesBloc>(_IdleRecipesBloc())
      ..registerSingleton<CustomMealsBloc>(_IdleCustomMealsBloc())
      ..registerSingleton<PreparedFoodBloc>(_IdlePreparedFoodBloc())
      ..registerSingleton<SettingsBloc>(_IdleSettingsBloc());
    return coordinator;
  }

  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(rationale, null);
    messenger.setMockMethodCallHandler(quickAction, null);
    await locator.reset();
  });

  // The idle tabs show a spinner that never ends, so nothing can settle.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<NavigatorState> pumpApp(
    WidgetTester tester, {
    String route = NavigationOptions.mainRoute,
    EnergyUnit energyUnit = EnergyUnit.kcal,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(energyUnit: energyUnit),
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          initialRoute: route,
          routes: {
            NavigationOptions.mainRoute: (_) => const MainScreen(),
            NavigationOptions.onboardingRoute: (_) => const OnboardingScreen(),
            NavigationOptions.bulkAddRoute: (_) => const BulkAddScreen(),
            NavigationOptions.scannerRoute: (_) =>
                const Scaffold(body: Text('scanner')),
            '/form': (_) => const Scaffold(body: TextField(key: Key('form'))),
          },
        ),
      ),
    );
    await settle(tester);
    return tester.state<NavigatorState>(find.byType(Navigator));
  }

  /// A shortcut that runs while the app is open.
  Future<void> run(WidgetTester tester, List<Object?> requests) async {
    pending = requests;
    unawaited(
      messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('requestArrived')),
        (_) {},
      ),
    );
    await settle(tester);
  }

  /// Of the form on top, when there are several.
  String fieldText(WidgetTester tester, String identifier) => tester
      .widget<TextField>(
        find
            .descendant(
              of: find.bySemanticsIdentifier(identifier),
              matching: find.byType(TextField),
            )
            .last,
      )
      .controller!
      .text;

  testWidgets('a quick add that starts the app is shown, not stored', (
    tester,
  ) async {
    pending = [_bagel];
    await pumpApp(tester);

    expect(find.text('Lunch · Quick add'), findsOneWidget);
    expect(fieldText(tester, 'quick-add-title'), 'Bagel');
    expect(fieldText(tester, 'quick-add-energy'), '350');
    expect(fieldText(tester, 'quick-add-carbs'), '48.25');
    expect(fieldText(tester, 'quick-add-fat'), '');
    expect(find.textContaining("Couldn't use"), findsNothing);
    expect(find.textContaining('add up to'), findsNothing);
    expect(addIntake.stored, isEmpty);
  });

  testWidgets('a Quick Add form with typed text is still there after it', (
    tester,
  ) async {
    final navigator = await pumpApp(tester);
    unawaited(
      showQuickAddBottomSheet(
        navigator.context,
        intakeType: IntakeTypeEntity.dinner,
        day: DateTime.now(),
      ),
    );
    await settle(tester);
    await tester.enterText(
      find.bySemanticsIdentifier('quick-add-title'),
      'Half typed',
    );
    await tester.enterText(
      find.bySemanticsIdentifier('quick-add-energy'),
      '120',
    );
    await run(tester, [_bagel]);
    expect(fieldText(tester, 'quick-add-title'), 'Bagel');

    await tester.tap(find.bySemanticsIdentifier('quick-add-submit').last);
    await settle(tester);

    expect(addIntake.stored.single.meal.name, 'Bagel');
    expect(find.byType(QuickAddBottomSheet), findsOneWidget);
    expect(fieldText(tester, 'quick-add-title'), 'Half typed');
    expect(fieldText(tester, 'quick-add-energy'), '120');
  });

  testWidgets('two runs in a row open one form each, the last on top', (
    tester,
  ) async {
    await pumpApp(tester);
    await run(tester, [_bagel]);
    await run(tester, [
      {'action': 'quickAdd', 'name': 'Milk', 'energyKcal': 90},
    ]);
    expect(find.byType(QuickAddBottomSheet), findsNWidgets(2));
    expect(fieldText(tester, 'quick-add-title'), 'Milk');

    for (var i = 0; i < 2; i++) {
      await tester.tap(find.bySemanticsIdentifier('quick-add-submit').last);
      await settle(tester);
    }
    expect(addIntake.stored.map((intake) => intake.meal.name), [
      'Milk',
      'Bagel',
    ]);
    expect(find.byType(QuickAddBottomSheet), findsNothing);
  });

  testWidgets('each value it cannot use is named', (tester) async {
    pending = [
      {
        'action': 'quickAdd',
        'name': 'a' * 201,
        'energyKcal': 0,
        'carbs': -1,
        'fat': double.nan,
        'protein': 'many',
        'meal': 'brunch',
      },
    ];
    await pumpApp(tester);
    expect(
      find.text(
        "Couldn't use these values from the shortcut as given: Title, Energy, "
        'Carbohydrates, Fat, Protein, Meal. Please check the entry.',
      ),
      findsOneWidget,
    );
    expect(fieldText(tester, 'quick-add-title'), 'a' * 200);
  });

  testWidgets('macros that do not fit the energy are pointed out', (
    tester,
  ) async {
    pending = [
      {
        'action': 'quickAdd',
        'name': 'Bagel',
        'energyKcal': 100,
        'carbs': 50,
        'fat': 10,
        'protein': 10,
      },
    ];
    await pumpApp(tester);
    expect(
      find.text(l10nEn.shortcutMacrosMismatchNotice('330', 'kcal', '100')),
      findsOneWidget,
    );

    // It follows what is typed, and never blocks the entry.
    await tester.enterText(
      find.bySemanticsIdentifier('quick-add-energy'),
      '330',
    );
    await tester.pump();
    expect(find.textContaining('add up to'), findsNothing);
    await tester.enterText(
      find.bySemanticsIdentifier('quick-add-energy'),
      '100',
    );
    await tester.pump();
    expect(find.textContaining('add up to'), findsOneWidget);
    await tester.ensureVisible(find.bySemanticsIdentifier('quick-add-submit'));
    await tester.tap(find.bySemanticsIdentifier('quick-add-submit'));
    await settle(tester);
    expect(addIntake.stored.single.totalKcal, closeTo(100, 0.001));
  });

  testWidgets('the macro notice speaks kJ to someone who uses kJ', (
    tester,
  ) async {
    pending = [
      {'action': 'quickAdd', 'name': 'Oil', 'energyKcal': 100, 'fat': 50},
    ];
    await pumpApp(tester, energyUnit: EnergyUnit.kJ);
    expect(
      find.text(l10nEn.shortcutMacrosMismatchNotice('1883', 'kJ', '418.4')),
      findsOneWidget,
    );
  });

  testWidgets('the macro notice speaks Wh, and follows what is typed in Wh', (
    tester,
  ) async {
    pending = [
      {'action': 'quickAdd', 'name': 'Oil', 'energyKcal': 100, 'fat': 50},
    ];
    await pumpApp(tester, energyUnit: EnergyUnit.wh);
    expect(
      find.text(l10nEn.shortcutMacrosMismatchNotice('523', 'Wh', '116.22')),
      findsOneWidget,
    );

    // 450 kcal, which is what 50 g of fat have. Read as kcal or kJ it would
    // not fit them.
    await tester.enterText(
      find.bySemanticsIdentifier('quick-add-energy'),
      '523',
    );
    await tester.pump();
    expect(find.textContaining('add up to'), findsNothing);
    // 400 Wh are 344 kcal: too little for the fat, though 400 kcal fit.
    await tester.enterText(
      find.bySemanticsIdentifier('quick-add-energy'),
      '400',
    );
    await tester.pump();
    expect(
      find.text(l10nEn.shortcutMacrosMismatchNotice('523', 'Wh', '400')),
      findsOneWidget,
    );
  });

  testWidgets('the limits of the energy are in kcal, whatever unit is shown', (
    tester,
  ) async {
    await pumpApp(tester, energyUnit: EnergyUnit.wh);
    for (final (kcal, shown) in [(20000, '23244.44'), (20001, '')]) {
      await run(tester, [
        {'action': 'quickAdd', 'name': 'Feast', 'energyKcal': kcal},
      ]);
      expect(fieldText(tester, 'quick-add-energy'), shown);
      expect(
        find.text(l10nEn.shortcutUnusedValuesNotice('Energy')),
        shown.isEmpty ? findsOneWidget : findsNothing,
      );
    }
  });

  testWidgets('it is logged with the time the form shows', (tester) async {
    await pumpApp(tester);
    final before = DateTime.now();
    await run(tester, [_bagel]);
    final after = DateTime.now();
    final time = tester.widget<IntakeDateTimeField>(
      find.byType(IntakeDateTimeField),
    );
    expect(time.value.isBefore(before), isFalse);
    expect(time.value.isAfter(after), isFalse);

    final eaten = DateTime(2026, 12, 24, 18, 30);
    time.onChanged(eaten);
    await tester.pump();
    await tester.ensureVisible(find.bySemanticsIdentifier('quick-add-submit'));
    await tester.tap(find.bySemanticsIdentifier('quick-add-submit'));
    await settle(tester);
    expect(addIntake.stored.single.dateTime, eaten);
  });

  testWidgets('a form opened by hand has no macro notice', (tester) async {
    final navigator = await pumpApp(tester);
    unawaited(
      showQuickAddBottomSheet(
        navigator.context,
        intakeType: IntakeTypeEntity.dinner,
        day: DateTime.now(),
      ),
    );
    await settle(tester);
    await tester.enterText(
      find.bySemanticsIdentifier('quick-add-energy'),
      '100',
    );
    await tester.enterText(find.bySemanticsIdentifier('quick-add-fat'), '50');
    await tester.pump();
    expect(find.textContaining('add up to'), findsNothing);
  });

  testWidgets('confirming logs it and keeps the form that was open', (
    tester,
  ) async {
    final navigator = await pumpApp(tester);
    unawaited(navigator.pushNamed('/form'));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('form')), 'half typed');

    await run(tester, [_bagel]);
    await tester.tap(find.bySemanticsIdentifier('quick-add-submit'));
    await settle(tester);

    final intake = addIntake.stored.single;
    expect(intake.meal.name, 'Bagel');
    expect(intake.totalKcal, closeTo(350, 0.001));
    expect(intake.type, IntakeTypeEntity.lunch);
    expect(find.byType(QuickAddBottomSheet), findsNothing);
    expect(find.text('half typed'), findsOneWidget);
    expect(find.text(l10nEn.quickAddAddedSnack('Lunch')), findsOneWidget);
  });

  testWidgets('energy is shown in the unit the user chose', (tester) async {
    pending = [_bagel];
    await pumpApp(tester, energyUnit: EnergyUnit.kJ);

    expect(fieldText(tester, 'quick-add-energy'), '1464.4');
    await tester.tap(find.bySemanticsIdentifier('quick-add-submit'));
    await settle(tester);
    expect(addIntake.stored.single.totalKcal, closeTo(350, 0.01));
  });

  testWidgets('energy shown in Wh is stored exactly unless it is changed', (
    tester,
  ) async {
    pending = [_bagel];
    await pumpApp(tester, energyUnit: EnergyUnit.wh);

    expect(fieldText(tester, 'quick-add-energy'), '406.78');
    await tester.tap(find.bySemanticsIdentifier('quick-add-submit'));
    await settle(tester);
    expect(addIntake.stored.single.totalKcal, closeTo(350, 1e-9));
  });

  testWidgets('energy a shortcut filled in and the user changed in Wh is '
      'stored as typed', (tester) async {
    pending = [_bagel];
    await pumpApp(tester, energyUnit: EnergyUnit.wh);

    await tester.enterText(
      find.descendant(
        of: find.bySemanticsIdentifier('quick-add-energy'),
        matching: find.byType(TextField),
      ),
      '500',
    );
    await tester.pump();
    await tester.tap(find.bySemanticsIdentifier('quick-add-submit'));
    await settle(tester);
    expect(addIntake.stored.single.totalKcal, closeTo(1800 / 4.184, 1e-9));
  });

  testWidgets('values it cannot use are left empty, with a notice', (
    tester,
  ) async {
    pending = [
      {
        'action': 'quickAdd',
        'name': 'Bagel',
        'energyKcal': -350.0,
        'fat': 6000,
        'meal': 'brunch',
      },
    ];
    await pumpApp(tester);

    expect(fieldText(tester, 'quick-add-title'), 'Bagel');
    expect(fieldText(tester, 'quick-add-energy'), '');
    expect(fieldText(tester, 'quick-add-fat'), '');
    expect(
      find.text(l10nEn.shortcutUnusedValuesNotice('Energy, Fat, Meal')),
      findsOneWidget,
    );
    await tester.tap(find.bySemanticsIdentifier('quick-add-submit'));
    await settle(tester);
    expect(addIntake.stored, isEmpty);
  });

  testWidgets('several runs before the app is up all get their form', (
    tester,
  ) async {
    pending = [
      _bagel,
      'rubbish',
      {'action': 'quickAdd', 'name': 'Milk', 'energyKcal': 90},
    ];
    final navigator = await pumpApp(tester);

    expect(find.byType(QuickAddBottomSheet), findsNWidgets(2));
    navigator.pop();
    await settle(tester);
    expect(fieldText(tester, 'quick-add-title'), 'Bagel');
  });

  testWidgets('a description waits for the user before it is searched', (
    tester,
  ) async {
    await pumpApp(tester);
    await run(tester, [
      {'action': 'describeMeal', 'text': '2 eggs', 'meal': 'dinner'},
    ]);

    expect(find.text('Dinner · ${l10nEn.bulkAddTitle}'), findsOneWidget);
    expect(find.text('2 eggs'), findsOneWidget);
    expect(search.searches, 0);
  });

  testWidgets('logging a description closes only its own screen', (
    tester,
  ) async {
    final navigator = await pumpApp(tester);
    unawaited(navigator.pushNamed('/form'));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('form')), 'half typed');
    await run(tester, [
      {'action': 'describeMeal', 'text': '100 g eggs', 'meal': 'dinner'},
    ]);

    await tester.tap(find.bySemanticsIdentifier('bulk-add-parse'));
    await settle(tester);
    expect(find.text('Dinner · ${l10nEn.bulkAddReviewTitle}'), findsOneWidget);
    mealDetail.gate = Completer();
    await tester.tap(find.bySemanticsIdentifier('bulk-add-submit'));
    await tester.pump();
    // Another shortcut runs while the first is still being written.
    await run(tester, [_bagel]);
    mealDetail.gate!.complete();
    await settle(tester);

    expect(mealDetail.writes, [('eggs', IntakeTypeEntity.dinner)]);
    expect(find.byType(BulkAddScreen), findsNothing);
    expect(fieldText(tester, 'quick-add-title'), 'Bagel');
    navigator.pop();
    await settle(tester);
    expect(find.text('half typed'), findsOneWidget);
  });

  testWidgets('a quick add for a food not found comes back to the rows', (
    tester,
  ) async {
    await pumpApp(tester);
    await run(tester, [
      {'action': 'describeMeal', 'text': '100 g milk', 'meal': 'dinner'},
    ]);

    await tester.tap(find.bySemanticsIdentifier('bulk-add-parse'));
    await settle(tester);
    await tester.tap(find.text(l10nEn.quickAddCardLabel));
    await settle(tester);
    await tester.enterText(
      find.bySemanticsIdentifier('quick-add-title'),
      'Milk',
    );
    await tester.enterText(
      find.bySemanticsIdentifier('quick-add-energy'),
      '90',
    );
    await tester.pump();
    await tester.tap(find.bySemanticsIdentifier('quick-add-submit'));
    await settle(tester);

    expect(addIntake.stored.single.meal.name, 'Milk');
    expect(find.byType(QuickAddBottomSheet), findsNothing);
    expect(find.text('Dinner · ${l10nEn.bulkAddReviewTitle}'), findsOneWidget);
  });

  testWidgets('a cut description says so', (tester) async {
    await pumpApp(tester);
    await run(tester, [
      {'action': 'describeMeal', 'text': 'egg ' * 1000},
    ]);
    expect(find.byType(BulkAddScreen), findsOneWidget);
    expect(find.text(l10nEn.shortcutValuesUnusedNotice), findsOneWidget);
  });

  testWidgets('the barcode scanner gives way', (tester) async {
    final navigator = await pumpApp(tester);
    unawaited(navigator.pushNamed(NavigationOptions.scannerRoute));
    await settle(tester);
    await run(tester, [_bagel]);

    expect(find.byType(QuickAddBottomSheet), findsOneWidget);
    expect(find.text('scanner', skipOffstage: false), findsNothing);
  });

  testWidgets('another open camera screen is not covered', (tester) async {
    final navigator = await pumpApp(tester);
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => const _CameraStandIn()),
      ),
    );
    await settle(tester);
    await run(tester, [_bagel]);

    expect(find.byType(QuickAddBottomSheet), findsNothing);
    expect(find.text(l10nEn.shortcutCameraOpenSnack), findsOneWidget);
  });

  testWidgets('during onboarding the values are dropped', (tester) async {
    pending = [_bagel];
    final navigator = await pumpApp(
      tester,
      route: NavigationOptions.onboardingRoute,
    );
    expect(pending, isEmpty);
    await run(tester, [_bagel]);
    expect(pending, isEmpty);

    unawaited(navigator.pushReplacementNamed(NavigationOptions.mainRoute));
    await settle(tester);
    expect(find.byType(MainScreen), findsOneWidget);
    expect(find.byType(QuickAddBottomSheet), findsNothing);
  });

  testWidgets('a main screen that replaced another still answers, once', (
    tester,
  ) async {
    final navigator = await pumpApp(tester);
    // What a profile switch does.
    unawaited(
      navigator.pushNamedAndRemoveUntil(
        NavigationOptions.mainRoute,
        (route) => false,
      ),
    );
    await settle(tester);
    await run(tester, [_bagel]);
    expect(find.byType(QuickAddBottomSheet), findsOneWidget);
  });

  testWidgets('one that runs during a profile switch waits for its end', (
    tester,
  ) async {
    final navigator = await pumpApp(tester);
    config.switching = true;
    await run(tester, [_bagel]);
    expect(find.byType(QuickAddBottomSheet), findsNothing);

    config.switching = false;
    unawaited(
      navigator.pushNamedAndRemoveUntil(
        NavigationOptions.mainRoute,
        (route) => false,
      ),
    );
    await settle(tester);
    expect(fieldText(tester, 'quick-add-title'), 'Bagel');
  });

  // The boxes are open again long before the new profile's main screen, which
  // takes a form opened in between with it.
  testWidgets('one that runs late in a profile switch waits too', (
    tester,
  ) async {
    final navigator = await pumpApp(tester);
    final coordinator = registerSwitch(repairs: Completer());
    unawaited(coordinator.switchTo(navigator.context, _other));
    await run(tester, [_bagel]);
    expect(find.byType(QuickAddBottomSheet), findsNothing);
    expect(pending, hasLength(1));

    switcher.repairs.complete();
    await settle(tester);
    expect(fieldText(tester, 'quick-add-title'), 'Bagel');
  });

  testWidgets('one that runs while the active profile is deleted waits too', (
    tester,
  ) async {
    final navigator = await pumpApp(tester);
    registerSwitch(repairs: Completer()..complete());
    final deleted = Completer<void>();
    locator.registerSingleton<DeleteProfileUsecase>(
      _SlowDelete(deleted, locator<GetProfilesUsecase>() as _TwoProfiles),
    );
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => const ManageProfilesScreen()),
      ),
    );
    await settle(tester);
    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await settle(tester);
    await tester.tap(find.text(l10nEn.dialogDeleteLabel));
    await settle(tester);
    await run(tester, [_bagel]);
    expect(find.byType(QuickAddBottomSheet), findsNothing);
    expect(pending, hasLength(1));

    deleted.complete();
    await settle(tester);
    expect(fieldText(tester, 'quick-add-title'), 'Bagel');
  });

  testWidgets('one that runs after a failed profile switch opens', (
    tester,
  ) async {
    final navigator = await pumpApp(tester);
    final coordinator = registerSwitch(repairs: Completer());
    final switching = coordinator.switchTo(navigator.context, _other);
    switcher.repairs.completeError(StateError('disk full'));
    await switching;
    await run(tester, [_bagel]);
    expect(fieldText(tester, 'quick-add-title'), 'Bagel');
  });

  testWidgets('a platform without the channel opens nothing', (tester) async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) => throw MissingPluginException(),
    );
    await pumpApp(tester);
    expect(find.byType(QuickAddBottomSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

/// A [ScannerScreen] by type, without its camera.
class _CameraStandIn extends ScannerScreen {
  const _CameraStandIn();

  @override
  State<ScannerScreen> createState() => _CameraStandInState();
}

class _CameraStandInState extends State<ScannerScreen> {
  @override
  Widget build(BuildContext context) => const Scaffold(body: Text('import'));
}
