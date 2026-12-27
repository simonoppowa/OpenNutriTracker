import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_activity_template_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_activity_template_dbo.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_tracker_data_source.dart';
import 'package:opennutritracker/core/data/data_source/favourite_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/data_source/weight_log_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/custom_tracker_dbo.dart';
import 'package:opennutritracker/core/data/dbo/custom_tracker_event_dbo.dart';
import 'package:opennutritracker/core/data/dbo/favourite_meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/weight_log_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/custom_activity_template_repository.dart';
import 'package:opennutritracker/core/data/repository/custom_tracker_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/features/settings/domain/export_import_failure.dart';
import 'package:opennutritracker/features/settings/domain/usecase/export_data_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_data_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/export_import_bloc.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';
import '../helpers/picked_file.dart';

const _trackersFile = CustomTrackerRepository.trackersFileName;
const _eventsFile = CustomTrackerRepository.eventsFileName;

Map<String, dynamic> _tracker(String id, String name, {String icon = 'cup'}) =>
    {
      'id': id,
      'name': name,
      'icon': icon,
      'createdAt': '2026-06-01T08:00:00.000Z',
    };

Map<String, dynamic> _event(
  String id,
  String trackerId, {
  String at = '2026-06-10T22:30:15.000',
  int? offset = -180,
}) => {
  'id': id,
  'trackerId': trackerId,
  'dateTime': at,
  'loggedUtcOffsetMinutes': offset,
};

/// The custom trackers in the JSON backup (#1304).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late PathProviderPlatform originalPathProvider;
  late _Device phone;

  setUpAll(() {
    Hive.init('.');
    registerHiveAdaptersOnce();
  });

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('ont_tracker_backup_');
    originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    phone = await _Device.open();
  });

  tearDown(() async {
    PathProviderPlatform.instance = originalPathProvider;
    await phone.wipe();
    tempDir.deleteSync(recursive: true);
  });

  File zip() => File('${tempDir.path}/backup.zip');

  void writeZip(Map<String, String> extra) {
    final archive = Archive();
    for (final MapEntry(key: name, value: content) in {
      ExportImportBloc.userActivityJsonFileName: '[]',
      ExportImportBloc.userIntakeJsonFileName: '[]',
      ExportImportBloc.trackedDayJsonFileName: '[]',
      ...extra,
    }.entries) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }
    zip().writeAsBytesSync(ZipEncoder().encode(archive));
  }

  void writeTrackers(
    List<Map<String, dynamic>> trackers, [
    List<Map<String, dynamic>> events = const [],
  ]) => writeZip({
    _trackersFile: jsonEncode(trackers),
    _eventsFile: jsonEncode(events),
  });

  Future<Archive> export([ExportFormat format = ExportFormat.json]) =>
      phone.exporter.assembleArchive(
        format: format,
        userActivityJsonFileName: ExportImportBloc.userActivityJsonFileName,
        userIntakeJsonFileName: ExportImportBloc.userIntakeJsonFileName,
        trackedDayJsonFileName: ExportImportBloc.trackedDayJsonFileName,
        recipeJsonFileName: ExportImportBloc.recipeJsonFileName,
        weightLogJsonFileName: ExportImportBloc.weightLogJsonFileName,
        customActivityTemplateJsonFileName:
            ExportImportBloc.customActivityTemplateJsonFileName,
      );

  Future<bool> import() => phone
      .importer(zip())
      .importData(
        ExportImportBloc.userActivityJsonFileName,
        ExportImportBloc.userIntakeJsonFileName,
        ExportImportBloc.trackedDayJsonFileName,
        ExportImportBloc.recipeJsonFileName,
        ExportImportBloc.weightLogJsonFileName,
        ExportImportBloc.customActivityTemplateJsonFileName,
      );

  List<dynamic> rowsOf(Archive archive, String name) =>
      jsonDecode(utf8.decode(archive.findFile(name)!.content as List<int>))
          as List<dynamic>;

  test('a backup restores the trackers and their entries on the days they '
      'were logged on, once, and exports the same again', () async {
    final trackers = [_tracker('t1', 'Tea'), _tracker('t2', 'Ärger 😤')];
    final events = [
      _event('e1', 't1'),
      _event('e2', 't1', at: '2026-06-11T00:00:00.000', offset: 840),
    ];
    writeTrackers(trackers, events);

    expect(await import(), isTrue);
    expect(await import(), isTrue);

    expect(
      [
        for (final entry in phone.trackers.getDay(DateTime(2026, 6, 10), 0))
          (entry.tracker.name, entry.events.length),
      ],
      [('Tea', 1), ('Ärger 😤', 0)],
    );
    final archive = await export();
    expect(rowsOf(archive, _trackersFile), unorderedEquals(trackers));
    expect(rowsOf(archive, _eventsFile), unorderedEquals(events));
    expect(
      (await phone.config.getConfig()).customTrackersEnabled,
      isFalse,
      reason: 'a restore leaves the switch alone',
    );
  });

  test('a backup from before the trackers leaves the stored ones', () async {
    await phone.put(_tracker('t1', 'Tea'), [_event('e1', 't1')]);
    writeZip({});

    expect(await import(), isTrue);

    expect(phone.names, ['Tea']);
    expect(phone.events, {'e1': 't1'});
  });

  test('a phone without trackers exports two empty lists', () async {
    final archive = await export();
    expect(rowsOf(archive, _trackersFile), isEmpty);
    expect(rowsOf(archive, _eventsFile), isEmpty);
  });

  test('a CSV export has no trackers', () async {
    await phone.put(_tracker('t1', 'Tea'), [_event('e1', 't1')]);
    final archive = await export(ExportFormat.csv);
    expect(archive.files.where((f) => f.name.contains('tracker')), isEmpty);
  });

  group('merging', () {
    test('a row replaces the one with its id and the others stay', () async {
      await phone.put(_tracker('t1', 'Tea'), [_event('e1', 't1')]);
      await phone.put(_tracker('t2', 'Coffee'), [_event('e2', 't2')]);
      writeTrackers(
        [_tracker('t1', 'Green tea', icon: 'moon')],
        [_event('e1', 't1', at: '2026-06-09T08:00:00.000')],
      );

      await import();

      expect(phone.names, unorderedEquals(['Green tea', 'Coffee']));
      expect(phone.events, {'e1': 't1', 'e2': 't2'});
      expect(
        (phone.trackers.getDay(
          DateTime(2026, 6, 9),
          0,
        )).expand((entry) => entry.events).single.loggedAt,
        DateTime(2026, 6, 9, 8),
      );
    });

    test('entries join the stored tracker of the same name, however often '
        'it is imported', () async {
      await phone.put(_tracker('new', 'tea '), [_event('e1', 'new')]);
      writeTrackers([_tracker('old', 'Tea')], [_event('e2', 'old')]);

      await import();
      await import();

      expect(phone.names, ['tea ']);
      expect(phone.events, {'e1': 'new', 'e2': 'new'});
    });
  });

  test('a file that cannot be used rejects the zip before anything is '
      'written', () async {
    await phone.put(_tracker('t1', 'Tea'), [_event('e1', 't1')]);
    final good = _tracker('t1', 'Changed');
    final goodEvent = _event('e2', 't1');

    final bad = <String, Map<String, String>>{
      'trackers are not JSON': {_trackersFile: 'not json'},
      'trackers are no list': {_trackersFile: '{}'},
      'a tracker without a field': {
        _trackersFile: jsonEncode([
          good,
          {'id': 't2'},
        ]),
      },
      'a blank name': {
        _trackersFile: jsonEncode([good, _tracker('t2', '  ')]),
      },
      'a blank id': {
        _trackersFile: jsonEncode([good, _tracker('', 'Coffee')]),
      },
      'events without the trackers file': {
        _eventsFile: jsonEncode([goodEvent]),
      },
      for (final (reason, row) in [
        ('an unknown tracker', _event('e3', 't9')),
        ('a blank event id', _event(' ', 't1')),
        ('a date without a time', _event('e3', 't1', at: '2026-06-10')),
        ('no such day', _event('e3', 't1', at: '2026-02-31T10:00:00.000')),
        ('no such time', _event('e3', 't1', at: '2026-06-10T25:00:00.000')),
        ('a UTC time', _event('e3', 't1', at: '2026-06-10T10:00:00.000Z')),
        ('no time at all', {'id': 'e3', 'trackerId': 't1'}),
      ])
        reason: {
          _trackersFile: jsonEncode([good]),
          _eventsFile: jsonEncode([goodEvent, row]),
        },
    };

    for (final MapEntry(key: reason, value: files) in bad.entries) {
      writeZip({
        // Written before the trackers, so a late check would leave it behind.
        ExportImportBloc.weightLogJsonFileName: jsonEncode([
          WeightLogDBO(date: DateTime.utc(2026, 12, 1), weightKg: 70).toJson(),
        ]),
        ...files,
      });
      await expectLater(
        import(),
        throwsA(
          isA<ExportImportFailure>().having(
            (f) => f.reason,
            'reason',
            ExportImportFailureReason.unreadableOrWrongFormat,
          ),
        ),
        reason: reason,
      );
      expect(phone.names, ['Tea'], reason: reason);
      expect(phone.events, {'e1': 't1'}, reason: reason);
      expect(phone.weightCount, 0, reason: reason);
    }
  });
}

/// One install: its boxes, and the export and import over them.
class _Device {
  _Device._(this._boxes, this._db);

  final List<Box<dynamic>> _boxes;
  final FakeHiveDBProvider _db;

  late final trackers = CustomTrackerRepository(CustomTrackerDataSource(_db));
  late final config = ConfigRepository(ConfigDataSource(_db));

  static Future<_Device> open() async {
    final tag = DateTime.now().microsecondsSinceEpoch;
    final boxes = <Box<dynamic>>[];
    Future<Box<T>> box<T>(String name) async {
      final opened = await Hive.openBox<T>('tracker_backup_${name}_$tag');
      boxes.add(opened);
      return opened;
    }

    final db = FakeHiveDBProvider(
      configBox: await box<ConfigDBO>('config'),
      intakeBox: await box<IntakeDBO>('intakes'),
      userActivityBox: await box<UserActivityDBO>('activities'),
      trackedDayBox: await box<TrackedDayDBO>('days'),
      customMealBox: await box<MealDBO>('meals'),
      recipeBox: await box<RecipeDBO>('recipes'),
      weightLogBox: await box<WeightLogDBO>('weights'),
      customActivityTemplateBox: await box<CustomActivityTemplateDBO>(
        'templates',
      ),
      favouriteMealBox: await box<FavouriteMealDBO>('favourites'),
      customTrackerBox: await box<CustomTrackerDBO>('trackers'),
      customTrackerEventBox: await box<CustomTrackerEventDBO>('events'),
    );
    await ConfigDataSource(db).initializeConfig();
    return _Device._(boxes, db);
  }

  List<String> get names => [
    for (final tracker in _db.customTrackerBox.values) tracker.name,
  ];

  /// Every stored event's id, with the tracker it is under.
  Map<String, String> get events => {
    for (final event in _db.customTrackerEventBox.values)
      event.id: event.trackerId,
  };

  int get weightCount => _db.weightLogBox.length;

  Future<void> put(
    Map<String, dynamic> tracker,
    List<Map<String, dynamic>> events,
  ) async {
    final source = CustomTrackerDataSource(_db);
    await source.putTrackers([CustomTrackerDBO.fromJson(tracker)]);
    await source.putEvents(events.map(CustomTrackerEventDBO.fromJson));
  }

  late final _favourites = FavouriteMealRepository(
    FavouriteMealDataSource(_db),
    CustomMealDataSource(_db),
    RecipeDataSource(_db),
  );

  late final exporter = ExportDataUsecase(
    UserActivityRepository(UserActivityDataSource(_db)),
    IntakeRepository(IntakeDataSource(_db)),
    TrackedDayRepository(TrackedDayDataSource(_db)),
    RecipeRepository(RecipeDataSource(_db)),
    CustomMealDataSource(_db),
    WeightLogRepository(WeightLogDataSource(_db)),
    CustomActivityTemplateRepository(CustomActivityTemplateDataSource(_db)),
    config,
    _favourites,
    customTrackerRepository: trackers,
  );

  ImportDataUsecase importer(File zip) => ImportDataUsecase(
    UserActivityRepository(UserActivityDataSource(_db)),
    IntakeRepository(IntakeDataSource(_db)),
    TrackedDayRepository(TrackedDayDataSource(_db)),
    RecipeRepository(RecipeDataSource(_db)),
    WeightLogRepository(WeightLogDataSource(_db)),
    CustomActivityTemplateRepository(CustomActivityTemplateDataSource(_db)),
    config,
    _favourites,
    customMealDataSource: CustomMealDataSource(_db),
    customTrackerRepository: trackers,
    pickFile: () async => PickedFile('backup.zip', zip.uri),
  );

  Future<void> wipe() async {
    for (final box in _boxes) {
      await box.deleteFromDisk();
    }
  }
}

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;
}
