import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_activity_template_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_activity_template_dbo.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/favourite_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/data_source/weight_log_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/favourite_meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/weight_log_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/custom_activity_template_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';
import 'package:opennutritracker/core/utils/day_range.dart';
import 'package:opennutritracker/core/utils/tracked_day_reconciler.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/settings/domain/export_import_failure.dart';
import 'package:opennutritracker/features/settings/domain/tracked_day_boundary_record.dart';
import 'package:opennutritracker/features/settings/domain/usecase/export_data_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_data_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/export_import_bloc.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../fixture/physical_activity_entity_fixtures.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;
}

class _EmptyFavouriteMealRepository extends FavouriteMealRepository {
  _EmptyFavouriteMealRepository()
    : super(
        FavouriteMealDataSource(FakeHiveDBProvider()),
        CustomMealDataSource(FakeHiveDBProvider()),
        RecipeDataSource(FakeHiveDBProvider()),
      );

  @override
  Future<List<FavouriteMealDBO>> getAllFavouritesDBO() async => [];

  @override
  Future<void> addAllFavouriteDBOs(List<FavouriteMealDBO> favourites) async {}
}

final class _PickedFile extends PlatformFile {
  _PickedFile(this.name, this.uri);

  @override
  final String name;

  @override
  final Uri uri;

  @override
  Never get xFile => throw UnimplementedError();

  @override
  int? lengthSync() => null;

  @override
  Future<int> length() => File(path!).length();

  @override
  Future<Uint8List> readAsBytes() => File(path!).readAsBytes();

  @override
  Stream<Uint8List> readAsByteStream() => File(path!).openRead().cast();
}

/// #1317 review: a restore moves the archive's rows from the boundary they
/// were exported under onto the device's, activity credit included.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late PathProviderPlatform originalPathProvider;
  late List<Box<dynamic>> boxes;
  late Box<TrackedDayDBO> trackedDayBox;
  late Box<UserActivityDBO> activityBox;
  late ConfigDataSource config;
  late UserActivityRepository activities;
  late IntakeRepository intakes;
  late ExportDataUsecase exporter;
  late ImportDataUsecase importer;

  setUpAll(() {
    Hive.init('.');
    registerHiveAdaptersOnce();
  });

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('import_boundary_test');
    originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    final tag = DateTime.now().microsecondsSinceEpoch;
    Future<Box<T>> open<T>(String name) =>
        Hive.openBox<T>('import_boundary_${name}_$tag');
    final appConfigBox = await open<ConfigDBO>('app_config');
    final profileConfigBox = await open<ConfigDBO>('profile_config');
    final intakeBox = await open<IntakeDBO>('intake');
    trackedDayBox = await open<TrackedDayDBO>('tracked');
    activityBox = await open<UserActivityDBO>('activity');
    final recipeBox = await open<RecipeDBO>('recipe');
    final customMealBox = await open<MealDBO>('custom_meal');
    final weightLogBox = await open<WeightLogDBO>('weight');
    final templateBox = await open<CustomActivityTemplateDBO>('template');
    boxes = [
      appConfigBox,
      profileConfigBox,
      intakeBox,
      trackedDayBox,
      activityBox,
      recipeBox,
      customMealBox,
      weightLogBox,
      templateBox,
    ];
    final provider = FakeHiveDBProvider(
      appConfigBox: appConfigBox,
      configBox: profileConfigBox,
      intakeBox: intakeBox,
      trackedDayBox: trackedDayBox,
      userActivityBox: activityBox,
      recipeBox: recipeBox,
      customMealBox: customMealBox,
      weightLogBox: weightLogBox,
      customActivityTemplateBox: templateBox,
    );
    config = ConfigDataSource(provider);
    await config.initializeConfig();

    activities = UserActivityRepository(UserActivityDataSource(provider));
    intakes = IntakeRepository(IntakeDataSource(provider));
    final trackedDays = TrackedDayRepository(TrackedDayDataSource(provider));
    final recipes = RecipeRepository(RecipeDataSource(provider));
    final weightLog = WeightLogRepository(WeightLogDataSource(provider));
    final templates = CustomActivityTemplateRepository(
      CustomActivityTemplateDataSource(provider),
    );
    final configRepository = ConfigRepository(config);
    exporter = ExportDataUsecase(
      activities,
      intakes,
      trackedDays,
      recipes,
      CustomMealDataSource(provider),
      weightLog,
      templates,
      configRepository,
      _EmptyFavouriteMealRepository(),
    );
    importer = ImportDataUsecase(
      activities,
      intakes,
      trackedDays,
      recipes,
      weightLog,
      templates,
      configRepository,
      _EmptyFavouriteMealRepository(),
      pickFile: () async =>
          _PickedFile('backup.zip', File('${tempDir.path}/backup.zip').uri),
      restoreTrackedDays:
          (
            write, {
            required importedDayKeys,
            required importedActivities,
            required keyedByOffsetMinutes,
          }) => restoreTrackedDays(
            provider,
            config,
            write: write,
            importedDayKeys: importedDayKeys,
            importedActivities: importedActivities,
            keyedByOffsetMinutes: keyedByOffsetMinutes,
          ),
    );
  });

  tearDown(() async {
    PathProviderPlatform.instance = originalPathProvider;
    for (final box in boxes) {
      await box.deleteFromDisk();
    }
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  /// Sets the shared boundary and records it as the one this profile's
  /// rows are keyed by, as activation leaves a profile.
  Future<void> boundary(int hours) async {
    await config.setConfigDayStartOffset(hours, 0);
    await config.setConfigTrackedDaysOffsetMinutes(hours * 60);
  }

  UserActivityEntity rideAt(DateTime at) => UserActivityEntity(
    'ride-${at.toIso8601String()}',
    30,
    150,
    at,
    PhysicalActivityFixtures.moderateBicycling,
  );

  /// A row holding only a 150 kcal ride's credit on a 2000 kcal goal.
  TrackedDayDBO rideRow(DateTime day) => TrackedDayDBO(
    day: day,
    calorieGoal: 2150,
    caloriesTracked: 0,
    carbsGoal: 250,
    carbsTracked: 0,
    fatGoal: 70,
    fatTracked: 0,
    proteinGoal: 100,
    proteinTracked: 0,
  );

  /// [rideRow]'s day once the ride moved off it: the row stays for its
  /// goal (#1440), counts nothing, and has handed the ride's 150 kcal
  /// credit, and the macro goals that follow it, to the ride's new day.
  void expectRideMovedOff(String key) {
    final row = trackedDayBox.get(key);
    expect(row, isNotNull, reason: 'the row of $key keeps its goals');
    expect(row!.calorieGoal, 2000, reason: 'the ride is credited once');
    expect(row.carbsGoal, 250 - MacroCalc.getTotalCarbsGoal(150));
    expect(row.fatGoal, 70 - MacroCalc.getTotalFatsGoal(150));
    expect(row.proteinGoal, 100 - MacroCalc.getTotalProteinsGoal(150));
    expect(row.caloriesTracked, 0);
    expect(row.carbsTracked, 0);
    expect(row.fatTracked, 0);
    expect(row.proteinTracked, 0);
    expect(
      TrackedDayEntity.fromTrackedDayDBO(row).hasConsumed,
      isFalse,
      reason: 'no calendar marker on a day with nothing eaten',
    );
  }

  /// 100 g of a 200 kcal-per-100 g toast.
  IntakeEntity toastAt(DateTime at) => IntakeEntity(
    id: 'toast-${at.toIso8601String()}',
    unit: 'g',
    amount: 100,
    type: IntakeTypeEntity.breakfast,
    meal: MealEntity(
      code: null,
      name: 'Toast',
      url: null,
      mealQuantity: '100',
      mealUnit: 'g',
      servingQuantity: 100,
      servingUnit: 'g',
      servingSize: null,
      nutriments: MealNutrimentsEntity(
        energyKcal100: 200,
        carbohydrates100: 40,
        fat100: 2,
        proteins100: 6,
        sugars100: null,
        saturatedFat100: null,
        fiber100: null,
      ),
      source: MealSourceEntity.custom,
    ),
    dateTime: at,
  );

  /// A row holding the toast on a 2000 kcal goal, no activity credited.
  TrackedDayDBO toastRow(DateTime day) => TrackedDayDBO(
    day: day,
    calorieGoal: 2000,
    caloriesTracked: 200,
    carbsGoal: 250,
    carbsTracked: 40,
    fatGoal: 70,
    fatTracked: 2,
    proteinGoal: 100,
    proteinTracked: 6,
  );

  void writeArchive(Archive archive) => File(
    '${tempDir.path}/backup.zip',
  ).writeAsBytesSync(ZipEncoder().encode(archive));

  Future<Archive> export(ExportFormat format, {DayRange? range}) =>
      exporter.assembleArchive(
        format: format,
        range: range,
        userActivityJsonFileName: ExportImportBloc.userActivityJsonFileName,
        userIntakeJsonFileName: ExportImportBloc.userIntakeJsonFileName,
        trackedDayJsonFileName: ExportImportBloc.trackedDayJsonFileName,
        recipeJsonFileName: ExportImportBloc.recipeJsonFileName,
        weightLogJsonFileName: ExportImportBloc.weightLogJsonFileName,
        customActivityTemplateJsonFileName:
            ExportImportBloc.customActivityTemplateJsonFileName,
      );

  Future<bool> import(ExportFormat format) => format == ExportFormat.json
      ? importer.importData(
          ExportImportBloc.userActivityJsonFileName,
          ExportImportBloc.userIntakeJsonFileName,
          ExportImportBloc.trackedDayJsonFileName,
          ExportImportBloc.recipeJsonFileName,
          ExportImportBloc.weightLogJsonFileName,
          ExportImportBloc.customActivityTemplateJsonFileName,
        )
      : importer.importDataCsv();

  for (final format in ExportFormat.values) {
    test('a ${format.name} backup made under 04:00 restored under 00:00 '
        'moves the ride\'s credit to the day it is listed on', () async {
      // At 04:00 the 02:00 ride on the 5th is listed, and credited, on
      // the 4th.
      await boundary(4);
      await activities.addUserActivity(rideAt(DateTime(2026, 10, 5, 2)));
      await trackedDayBox.put('2026-10-04', rideRow(DateTime(2026, 10, 4)));
      final archive = await export(format);
      expect(
        archive.findFile(
          format == ExportFormat.json
              ? TrackedDayBoundaryRecord.jsonFileName
              : TrackedDayBoundaryRecord.csvFileName,
        ),
        isNotNull,
      );
      writeArchive(archive);

      // A fresh install on midnight days.
      await trackedDayBox.clear();
      await activityBox.clear();
      await boundary(0);

      expect(await import(format), isTrue);

      expectRideMovedOff('2026-10-04');
      expect(trackedDayBox.get('2026-10-05')?.calorieGoal, 2150);
    });
  }

  // #1317 review: a row the archive does not replace never credited the
  // archive's activities, even when they are listed on its day now.
  for (final format in ExportFormat.values) {
    test('a ${format.name} backup made under 04:00 restored under 00:00 '
        'credits the ride on the device\'s own row for its day', () async {
      await boundary(4);
      await activities.addUserActivity(rideAt(DateTime(2026, 10, 5, 2)));
      await trackedDayBox.put('2026-10-04', rideRow(DateTime(2026, 10, 4)));
      writeArchive(await export(format));

      // The device runs on midnight days, with its own toast on the 5th.
      await trackedDayBox.clear();
      await activityBox.clear();
      await boundary(0);
      await intakes.addIntake(toastAt(DateTime(2026, 10, 5, 12)));
      await trackedDayBox.put('2026-10-05', toastRow(DateTime(2026, 10, 5)));

      expect(await import(format), isTrue);

      expectRideMovedOff('2026-10-04');
      final row = trackedDayBox.get('2026-10-05');
      expect(row?.calorieGoal, 2150);
      expect(row?.caloriesTracked, 200);
    });
  }

  test('a day whose row the restore has to create does not take the backup\'s '
      'weekday target of its neighbour (#749)', () async {
    // At 04:00 the toast at 02:00 on Tuesday the 6th is Monday's.
    await boundary(4);
    await config.setConfigWeekdayKcalTargets({DateTime.monday: 2600});
    await intakes.addIntake(toastAt(DateTime(2026, 10, 6, 2)));
    await trackedDayBox.put(
      '2026-10-05',
      toastRow(DateTime(2026, 10, 5))..calorieGoal = 2600,
    );
    await trackedDayBox.put('2026-10-07', toastRow(DateTime(2026, 10, 7)));
    writeArchive(await export(ExportFormat.json));

    await trackedDayBox.clear();
    await config.setConfigWeekdayKcalTargets({});
    await boundary(0);

    expect(await import(ExportFormat.json), isTrue);

    expect(trackedDayBox.get('2026-10-06')?.calorieGoal, 2000);
  });

  test('a backup made under 00:00 restored under 04:00 credits the ride on '
      'the device\'s own row for its day', () async {
    await boundary(0);
    await activities.addUserActivity(rideAt(DateTime(2026, 10, 5, 2)));
    await trackedDayBox.put('2026-10-05', rideRow(DateTime(2026, 10, 5)));
    writeArchive(await export(ExportFormat.json));

    // At 04:00 the ride is listed on the 4th, where the device has a row.
    await trackedDayBox.clear();
    await activityBox.clear();
    await boundary(4);
    await intakes.addIntake(toastAt(DateTime(2026, 10, 4, 12)));
    await trackedDayBox.put('2026-10-04', toastRow(DateTime(2026, 10, 4)));

    expect(await import(ExportFormat.json), isTrue);

    expectRideMovedOff('2026-10-05');
    expect(trackedDayBox.get('2026-10-04')?.calorieGoal, 2150);
  });

  for (final format in ExportFormat.values) {
    test('a ${format.name} gram-goal backup made under 00:00 restored onto a '
        'percentage profile under 04:00 moves the ride\'s kcal but leaves its '
        'gram goals alone (#642)', () async {
      await boundary(0);
      await config.setConfigMacroGoalGrams(20, 120, 140);
      await activities.addUserActivity(rideAt(DateTime(2026, 10, 5, 2)));
      // Gram goals don't follow the ride: only the kcal goal holds its 150.
      await trackedDayBox.put(
        '2026-10-05',
        rideRow(DateTime(2026, 10, 5))
          ..carbsGoal = 20
          ..proteinGoal = 120
          ..fatGoal = 140
          ..macroGoalsInGrams = true,
      );
      writeArchive(await export(format));

      await trackedDayBox.clear();
      await activityBox.clear();
      await config.setConfigMacroGoalsInGrams(false);
      await boundary(4);

      expect(await import(format), isTrue);

      // At 04:00 the ride is listed on the 4th.
      final left = trackedDayBox.get('2026-10-05')!;
      final moved = trackedDayBox.get('2026-10-04')!;
      expect(left.calorieGoal, 2000);
      expect(moved.calorieGoal, 2150);
      for (final row in [left, moved]) {
        expect(row.carbsGoal, 20);
        expect(row.proteinGoal, 120);
        expect(row.fatGoal, 140);
        expect(row.macroGoalsInGrams, isTrue);
      }
    });

    test('a ${format.name} percentage backup restored onto a gram-goal '
        'profile still moves the split\'s share of the ride with it '
        '(#642)', () async {
      await boundary(0);
      await activities.addUserActivity(rideAt(DateTime(2026, 10, 5, 2)));
      // No mode, as on a row from before gram goals.
      await trackedDayBox.put('2026-10-05', rideRow(DateTime(2026, 10, 5)));
      writeArchive(await export(format));

      await trackedDayBox.clear();
      await activityBox.clear();
      await config.setConfigMacroGoalGrams(20, 120, 140);
      await boundary(4);

      expect(await import(format), isTrue);

      expectRideMovedOff('2026-10-05');
      expect(trackedDayBox.get('2026-10-04')!.carbsGoal, 250);
    });
  }

  test('a backup of a day set in grams keeps that when the exporting profile '
      'is back on percentages (#642)', () async {
    await boundary(0);
    await activities.addUserActivity(rideAt(DateTime(2026, 10, 5, 2)));
    await trackedDayBox.put(
      '2026-10-05',
      rideRow(DateTime(2026, 10, 5))
        ..carbsGoal = 20
        ..macroGoalsInGrams = true,
    );
    // The archive's goal settings say percentages.
    writeArchive(await export(ExportFormat.json));
    await trackedDayBox.clear();
    await activityBox.clear();
    await boundary(4);

    expect(await import(ExportFormat.json), isTrue);

    expect(trackedDayBox.get('2026-10-05')!.calorieGoal, 2000);
    expect(trackedDayBox.get('2026-10-05')!.carbsGoal, 20);
    expect(trackedDayBox.get('2026-10-04')!.carbsGoal, 20);
  });

  test('a macro goal mode that is no boolean rejects the archive before it '
      'writes anything (#642)', () async {
    final archive = Archive()
      ..addFile(
        ArchiveFile.string(ExportImportBloc.userActivityJsonFileName, '[]'),
      )
      ..addFile(
        ArchiveFile.string(ExportImportBloc.userIntakeJsonFileName, '[]'),
      )
      ..addFile(
        ArchiveFile.string(
          ExportImportBloc.trackedDayJsonFileName,
          jsonEncode([
            {
              ...rideRow(DateTime(2026, 10, 5)).toJson(),
              'macroGoalsInGrams': 'yes',
            },
          ]),
        ),
      );
    writeArchive(archive);

    await expectLater(
      import(ExportFormat.json),
      throwsA(isA<ExportImportFailure>()),
    );
    expect(trackedDayBox.isEmpty, isTrue);
  });

  test('a device ride whose row the archive replaces keeps its credit, '
      'on the same boundary too', () async {
    // The backup holds the 6th with only the toast on it.
    await boundary(0);
    await intakes.addIntake(toastAt(DateTime(2026, 10, 6, 8)));
    await trackedDayBox.put('2026-10-06', toastRow(DateTime(2026, 10, 6)));
    writeArchive(await export(ExportFormat.json));

    // The device logged a ride on the 6th after the backup was made.
    await activities.addUserActivity(rideAt(DateTime(2026, 10, 6, 18)));
    await trackedDayBox.put(
      '2026-10-06',
      toastRow(DateTime(2026, 10, 6))..calorieGoal = 2150,
    );

    expect(await import(ExportFormat.json), isTrue);

    expect(trackedDayBox.get('2026-10-06')?.calorieGoal, 2150);
  });

  /// A bundle from before the boundary record, holding [rides] and [rows].
  void writeLegacyArchive(
    List<UserActivityEntity> rides,
    List<TrackedDayDBO> rows,
  ) {
    final archive = Archive();
    void add(String name, String content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    add(
      ExportImportBloc.userActivityJsonFileName,
      jsonEncode([
        for (final ride in rides)
          UserActivityDBO.fromUserActivityEntity(ride).toJson(),
      ]),
    );
    add(ExportImportBloc.userIntakeJsonFileName, '[]');
    add(
      ExportImportBloc.trackedDayJsonFileName,
      jsonEncode([for (final row in rows) row.toJson()]),
    );
    writeArchive(archive);
  }

  // #1317 review: the import stores one activity per id, so the archive's
  // credit has to count one too.
  test('a ride repeated under one id in a backup is credited once', () async {
    await boundary(0);
    final ride = rideAt(DateTime(2026, 10, 5, 12));
    writeLegacyArchive([ride, ride], [rideRow(DateTime(2026, 10, 5))]);

    expect(await import(ExportFormat.json), isTrue);

    expect(activityBox.length, 1);
    expect(trackedDayBox.get('2026-10-05')?.calorieGoal, 2150);
  });

  test('rides with a blank id in a backup are each credited', () async {
    await boundary(0);
    UserActivityEntity blankRide() => UserActivityEntity(
      '',
      30,
      150,
      DateTime(2026, 10, 5, 12),
      PhysicalActivityFixtures.moderateBicycling,
    );
    writeLegacyArchive(
      [blankRide(), blankRide()],
      [rideRow(DateTime(2026, 10, 5))..calorieGoal = 2300],
    );

    expect(await import(ExportFormat.json), isTrue);

    expect(activityBox.length, 2);
    expect(trackedDayBox.get('2026-10-05')?.calorieGoal, 2300);
  });

  test('an archive from before the record is read as keyed by the '
      'wall-clock date, and the device\'s own rows stay put', () async {
    await boundary(4);
    // The device's own ride, at 02:00 on the 7th, credited on the 6th.
    await activities.addUserActivity(rideAt(DateTime(2026, 10, 7, 2)));
    await trackedDayBox.put('2026-10-06', rideRow(DateTime(2026, 10, 6)));

    // An older build keyed the 02:00 ride on the 5th by its date.
    final archive = Archive();
    void add(String name, String content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    add(
      ExportImportBloc.userActivityJsonFileName,
      jsonEncode([
        UserActivityDBO.fromUserActivityEntity(
          rideAt(DateTime(2026, 10, 5, 2)),
        ).toJson(),
      ]),
    );
    add(ExportImportBloc.userIntakeJsonFileName, '[]');
    add(
      ExportImportBloc.trackedDayJsonFileName,
      jsonEncode([rideRow(DateTime(2026, 10, 5)).toJson()]),
    );
    writeArchive(archive);

    expect(await import(ExportFormat.json), isTrue);

    expectRideMovedOff('2026-10-05');
    expect(trackedDayBox.get('2026-10-04')?.calorieGoal, 2150);
    expect(
      trackedDayBox.get('2026-10-06')?.calorieGoal,
      2150,
      reason: 'the device\'s row was keyed by 04:00 already',
    );
    expect((await config.getConfig()).trackedDaysOffsetMinutes, 240);
  });

  test('a record that is not a boundary rejects the archive before it '
      'writes anything', () async {
    final archive = await export(ExportFormat.json);
    archive.addFile(
      ArchiveFile.string(
        TrackedDayBoundaryRecord.jsonFileName,
        '{"version": 1, "dayStartOffsetMinutes": 1440}',
      ),
    );
    await activities.addUserActivity(rideAt(DateTime(2026, 10, 5, 12)));
    writeArchive(archive);
    await activityBox.clear();

    await expectLater(
      import(ExportFormat.json),
      throwsA(isA<ExportImportFailure>()),
    );
    expect(activityBox.isEmpty, isTrue);
  });

  group('the export of a period (#694)', () {
    // 04:00 days, so a food logged at 02:00 belongs to the day before.
    final range = DayRange(DateTime(2026, 10, 4), DateTime(2026, 10, 6));

    /// Entries on both edges and just outside them; a goal row for each day
    /// from the 2nd to the 7th.
    Future<void> fillDiary() async {
      await boundary(4);
      for (final at in [
        DateTime(2026, 10, 4, 2), // listed on the 3rd
        DateTime(2026, 10, 4, 4), // first moment of the 4th
        DateTime(2026, 10, 7, 3, 59), // last minute of the 6th
        DateTime(2026, 10, 7, 4), // listed on the 7th
      ]) {
        await intakes.addIntake(toastAt(at));
      }
      await activities.addUserActivity(rideAt(DateTime(2026, 10, 4, 3)));
      await activities.addUserActivity(rideAt(DateTime(2026, 10, 6, 18)));
      for (var day = 2; day <= 7; day++) {
        await trackedDayBox.put(
          '2026-10-0$day',
          toastRow(DateTime(2026, 10, day)),
        );
      }
    }

    String text(Archive archive, String name) =>
        utf8.decode(archive.findFile(name)!.content as List<int>);

    test('holds the entries listed on its days and only their rows', () async {
      await fillDiary();

      final json = await export(ExportFormat.json, range: range);

      expect(
        (jsonDecode(text(json, 'user_intake.json')) as List).map(
          (row) => row['dateTime'],
        ),
        ['2026-10-04T04:00:00.000', '2026-10-07T03:59:00.000'],
      );
      expect(
        (jsonDecode(text(json, 'user_activity.json')) as List).map(
          (row) => row['date'],
        ),
        ['2026-10-06T18:00:00.000'],
      );
      // Nothing is listed on the 5th: its row would read as 0 kcal eaten.
      expect(
        (jsonDecode(text(json, 'user_tracked_day.json')) as List).map(
          (row) => row['day'],
        ),
        ['2026-10-04T00:00:00.000', '2026-10-06T00:00:00.000'],
      );
      // Nothing about the profile goes along.
      expect(json.files.map((file) => file.name), [
        'user_activity.json',
        'user_intake.json',
        'user_tracked_day.json',
        'tracked_day_boundary.json',
      ]);
    });

    test('goes by the clock an entry was logged on (#1309)', () async {
      // 23:30 on the 3rd and 22:30 on the 6th in UTC-3, read further east.
      for (final at in [
        DateTime.utc(2026, 10, 4, 2, 30),
        DateTime.utc(2026, 10, 7, 1, 30),
      ]) {
        await intakes.upsertAllIntakeDBOs([
          IntakeDBO.fromIntakeEntity(toastAt(at.toLocal()))
            ..loggedUtcOffsetMinutes = -180,
        ]);
        final ride = UserActivityDBO.fromUserActivityEntity(
          rideAt(at.toLocal()),
        );
        await activityBox.add(
          UserActivityDBO(
            ride.id,
            ride.duration,
            ride.burnedKcal,
            ride.date,
            ride.physicalActivityDBO,
            loggedUtcOffsetMinutes: -180,
          ),
        );
      }

      final json = await export(ExportFormat.json, range: range);

      for (final (name, field) in [
        ('user_intake.json', 'dateTime'),
        ('user_activity.json', 'date'),
      ]) {
        expect(
          (jsonDecode(text(json, name)) as List).map((row) => row[field]),
          ['2026-10-06T22:30:00.000'],
          reason: name,
        );
      }
    });

    test('takes the row stored for a day after a zone change', () async {
      await fillDiary();
      // Midnights written further east read as the evening before here, so
      // only a row's key still names its day (#1309).
      for (var day = 2; day <= 7; day++) {
        await trackedDayBox.put(
          '2026-10-0$day',
          toastRow(DateTime(2026, 10, day - 1, 19))..calorieGoal = 2000.0 + day,
        );
      }

      final json = await export(ExportFormat.json, range: range);
      final csv = await export(ExportFormat.csv, range: range);

      expect(
        (jsonDecode(text(json, 'user_tracked_day.json')) as List).map(
          (row) => (row['day'], row['calorieGoal']),
        ),
        [('2026-10-04T00:00:00.000', 2004), ('2026-10-06T00:00:00.000', 2006)],
      );
      expect(text(csv, 'user_tracked_day.csv').trim().split('\n').skip(1), [
        startsWith('2026-10-04T00:00:00.000,2004,'),
        startsWith('2026-10-06T00:00:00.000,2006,'),
      ]);
    });

    test('as CSV has a header and one line per day with an entry', () async {
      await fillDiary();

      final csv = await export(ExportFormat.csv, range: range);

      expect(text(csv, 'user_tracked_day.csv').trim().split('\n'), [
        'day,calorie_goal,calories_tracked,carbs_goal,carbs_tracked,'
            'fat_goal,fat_tracked,protein_goal,protein_tracked,'
            'macro_goals_in_grams,goal_from_active_energy',
        // Empty: these rows never recorded a macro mode (#642), and their
        // goals are not from active energy (#1756).
        '2026-10-04T00:00:00.000,2000,200,250,40,70,2,100,6,,',
        '2026-10-06T00:00:00.000,2000,200,250,40,70,2,100,6,,',
      ]);
      expect(text(csv, 'user_intake.csv').trim().split('\n'), hasLength(3));
      expect(text(csv, 'user_activity.csv').trim().split('\n'), hasLength(2));
    });

    test('of days without entries has no rows', () async {
      await fillDiary();

      final csv = await export(
        ExportFormat.csv,
        range: DayRange(DateTime(2026, 10, 5), DateTime(2026, 10, 5)),
      );

      for (final name in [
        'user_intake.csv',
        'user_activity.csv',
        'user_tracked_day.csv',
      ]) {
        expect(text(csv, name).trim().split('\n'), hasLength(1), reason: name);
      }
    });

    for (final format in ExportFormat.values) {
      test('as ${format.name} imports without touching other days', () async {
        await fillDiary();
        writeArchive(await export(format, range: range));
        await trackedDayBox.delete('2026-10-04');
        final other = trackedDayBox.get('2026-10-07')!..calorieGoal = 1234;
        await other.save();

        expect(await import(format), isTrue);

        expect(trackedDayBox.get('2026-10-04')?.caloriesTracked, 200);
        expect(trackedDayBox.get('2026-10-07')?.calorieGoal, 1234);
        expect(await intakes.getAllIntakesDBO(), hasLength(4));
      });
    }

    test('names its days in the file name', () {
      expect(
        ExportImportBloc.rangeExportZipFileName(range),
        'opennutritracker-export-2026-10-04-to-2026-10-06.zip',
      );
    });
  });
}
