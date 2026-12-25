import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/presentation/storage_recovery_app.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/settings/domain/export_import_failure.dart';
import 'package:opennutritracker/features/settings/domain/usecase/export_data_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/export_import_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/opened_file_dialogs.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/test_l10n.dart';

const _channel = MethodChannel('com.opennutritracker/opened_file');

/// What the import dialogs asked for, and what every import answers. Null
/// leaves it running.
class _Imports {
  final events = <ExportImportEvent>[];
  ExportImportState? outcome;
}

class _ExportImportBloc extends Bloc<ExportImportEvent, ExportImportState>
    implements ExportImportBloc {
  _ExportImportBloc(_Imports imports) : super(ExportImportInitial()) {
    on<ExportImportEvent>((event, emit) async {
      imports.events.add(event);
      emit(ExportImportLoadingState());
      final outcome = imports.outcome;
      if (outcome != null) emit(outcome);
    });
  }
}

class _HomeBloc extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) {}
}

class _SettingsBloc extends Fake implements SettingsBloc {
  @override
  void add(SettingsEvent event) {}
}

class _ProfileBloc extends Fake implements ProfileBloc {
  @override
  void add(ProfileEvent event) {}
}

class _TrendsBloc extends Fake implements TrendsBloc {
  @override
  TrendsState get state => const TrendsInitial();
}

class _DiaryBloc extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}
}

class _CalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) {}
}

/// Owns the [OpenedFileDialogs] the way the main screen does.
class _MainScreen extends StatefulWidget {
  const _MainScreen();

  @override
  State<_MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<_MainScreen> {
  late final _dialogs = OpenedFileDialogs(this);

  @override
  void initState() {
    super.initState();
    _dialogs.start();
  }

  @override
  void dispose() {
    _dialogs.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: Text('main'));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late _Imports imports;
  final navigator = GlobalKey<NavigatorState>();

  /// What waits on the Android side.
  Map<String, String?>? waiting;
  var takes = 0;
  var copies = 0;

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  File copyOf(List<int> bytes) =>
      File('${dir.path}/copy${copies++}')..writeAsBytesSync(bytes);

  File backup([String entry = 'user_intake.json']) => copyOf(
    ZipEncoder().encode(Archive()..addFile(ArchiveFile.string(entry, '[]'))),
  );

  void deliver(File copy, {String digest = 'first', String? name}) =>
      waiting = {
        'digest': digest,
        'name': name ?? 'my backup.zip',
        'path': copy.path,
        'problem': null,
      };

  Future<void> announce(WidgetTester tester) async {
    await messenger.handlePlatformMessage(
      _channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('openedFileArrived'),
      ),
      (_) {},
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpApp(WidgetTester tester, {Widget? home}) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en')],
        home: home ?? const _MainScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('opened_file_dialogs');
    waiting = null;
    takes = 0;
    copies = 0;
    imports = _Imports();
    locator
      // A factory as in the app; it also builds the bloc inside the test's
      // own clock.
      ..registerFactory<ExportImportBloc>(() => _ExportImportBloc(imports))
      ..registerSingleton<HomeBloc>(_HomeBloc())
      ..registerSingleton<DiaryBloc>(_DiaryBloc())
      ..registerSingleton<CalendarDayBloc>(_CalendarDayBloc())
      ..registerSingleton<TrendsBloc>(_TrendsBloc())
      ..registerSingleton<SettingsBloc>(_SettingsBloc())
      ..registerSingleton<ProfileBloc>(_ProfileBloc());
    messenger.setMockMethodCallHandler(_channel, (call) async {
      takes++;
      final file = waiting;
      waiting = null;
      return file;
    });
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(_channel, null);
    await locator.reset();
    dir.deleteSync(recursive: true);
  });

  final importButton = find.widgetWithText(TextButton, l10nEn.importAction);
  final cancel = find.widgetWithText(TextButton, l10nEn.dialogCancelLabel);

  testWidgets('an ordinary start shows no dialog', (tester) async {
    await pumpApp(tester);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('app closed: a backup is shown by name and not imported', (
    tester,
  ) async {
    final copy = backup();
    deliver(copy);
    await pumpApp(tester);

    expect(find.text(l10nEn.exportImportAppDataLabel), findsOneWidget);
    expect(find.textContaining('my backup.zip'), findsOneWidget);
    expect(find.text(l10nEn.exportAction), findsNothing);
    expect(imports.events, isEmpty);

    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(imports.events, isEmpty);
    expect(copy.existsSync(), isFalse);
  });

  testWidgets('importing uses the opened file once, then only closes', (
    tester,
  ) async {
    final copy = backup();
    deliver(copy);
    imports.outcome = ExportImportSuccess();
    await pumpApp(tester);

    // Two taps before a frame: the second must not import again.
    await tester.tap(importButton);
    await tester.tap(importButton);
    await tester.pumpAndSettle();

    expect(imports.events, [ImportDataEvent(filePath: copy.path)]);
    expect(importButton, findsNothing);
    expect(copy.existsSync(), isTrue);

    await tester.tap(find.text(l10nEn.dialogCloseLabel));
    await tester.pumpAndSettle();
    expect(copy.existsSync(), isFalse);
  });

  testWidgets('a CSV backup is imported as CSV', (tester) async {
    final copy = backup('user_intake.csv');
    deliver(copy);
    imports.outcome = ExportImportSuccess();
    await pumpApp(tester);

    await tester.tap(importButton);
    await tester.pumpAndSettle();
    expect(imports.events, [
      ImportDataEvent(format: ExportFormat.csv, filePath: copy.path),
    ]);
  });

  testWidgets('a running import cannot be started again', (tester) async {
    deliver(backup());
    await pumpApp(tester);

    await tester.tap(importButton);
    await tester.pump();
    await tester.pump();
    expect(tester.widget<TextButton>(importButton).onPressed, isNull);
    expect(imports.events, hasLength(1));
  });

  testWidgets('a running import keeps its dialog open', (tester) async {
    deliver(backup());
    await pumpApp(tester);
    await tester.tap(importButton);
    await tester.pump();
    await tester.pump();

    // Cancel would not stop it, nor would a tap outside or going back.
    expect(tester.widget<TextButton>(cancel).onPressed, isNull);
    await tester.tapAt(const Offset(5, 5));
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('a refused backup says why and can be tried again', (
    tester,
  ) async {
    deliver(backup('holiday.jpg'));
    imports.outcome = const ExportImportError(
      ExportImportFailureReason.unreadableOrWrongFormat,
    );
    await pumpApp(tester);

    await tester.tap(importButton);
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.exportImportErrorUnreadableLabel), findsOneWidget);
    expect(tester.widget<TextButton>(importButton).onPressed, isNotNull);
  });

  testWidgets('a JSON file is offered as meals or recipes', (tester) async {
    final copy = copyOf('[{"name":"Apple"}]'.codeUnits);
    deliver(copy, name: 'meals.json');
    imports.outcome = const JsonImportErrorState(['Entry 1: no kcal']);
    await pumpApp(tester);

    expect(find.text(l10nEn.importCustomFoodDataLabel), findsOneWidget);
    expect(find.textContaining('meals.json'), findsOneWidget);
    expect(find.text(l10nEn.importMealsCsvAction), findsNothing);
    expect(find.text(l10nEn.downloadSampleJsonAction), findsNothing);
    expect(imports.events, isEmpty);

    // The wrong choice writes nothing, so the other one stays available.
    await tester.tap(find.text(l10nEn.importMealsJsonAction));
    await tester.pumpAndSettle();
    expect(find.text('Entry 1: no kcal'), findsOneWidget);

    imports.outcome = const JsonImportResultState(
      imported: 1,
      savedAsCustomMeals: 0,
      errorMessages: [],
    );
    await tester.tap(find.text(l10nEn.importRecipesJsonAction));
    await tester.pumpAndSettle();
    expect(imports.events, [
      ImportMealsJsonEvent(filePath: copy.path),
      ImportRecipesJsonEvent(filePath: copy.path),
    ]);
    expect(find.text(l10nEn.importMealsJsonAction), findsNothing);
    expect(find.text(l10nEn.importRecipesJsonAction), findsNothing);
  });

  testWidgets('app open: the text of an open form survives', (tester) async {
    await pumpApp(tester);
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: TextField()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'half a recipe');

    deliver(backup());
    await announce(tester);
    expect(find.textContaining('my backup.zip'), findsOneWidget);

    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(find.text('half a recipe'), findsOneWidget);
  });

  testWidgets('the same file delivered twice shows one dialog', (tester) async {
    deliver(backup());
    await pumpApp(tester);

    final again = backup();
    deliver(again);
    await announce(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(again.existsSync(), isFalse);

    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);

    // Opening it again later is a new request.
    deliver(backup());
    await announce(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('another file waits until the open dialog is closed', (
    tester,
  ) async {
    deliver(backup());
    await pumpApp(tester);

    final skipped = backup();
    deliver(skipped, digest: 'second', name: 'second.zip');
    await announce(tester);
    final last = backup();
    deliver(last, digest: 'third', name: 'third.zip');
    await announce(tester);
    expect(find.textContaining('my backup.zip'), findsOneWidget);
    expect(skipped.existsSync(), isFalse);

    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(find.textContaining('third.zip'), findsOneWidget);
    expect(last.existsSync(), isTrue);
  });

  testWidgets('a file that could be read at last follows its error', (
    tester,
  ) async {
    waiting = {'problem': 'unreadable'};
    await pumpApp(tester);
    deliver(backup());
    await announce(tester);

    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
    expect(find.textContaining('my backup.zip'), findsOneWidget);
  });

  testWidgets('storage not opened: the file waits for the recovery', (
    tester,
  ) async {
    deliver(backup());
    await tester.pumpWidget(
      StorageRecoveryApp(errorCode: 'x', onRetry: () async {}),
    );
    await announce(tester);
    expect(takes, 0);

    await pumpApp(tester);
    expect(find.textContaining('my backup.zip'), findsOneWidget);
  });

  testWidgets('a changed screen size shows no second dialog', (tester) async {
    addTearDown(tester.view.reset);
    deliver(backup());
    await pumpApp(tester);
    tester.view.physicalSize = const Size(2400, 1080);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(takes, 1);
  });

  testWidgets('before the main screen exists the file stays untouched', (
    tester,
  ) async {
    final copy = backup();
    deliver(copy);
    await pumpApp(tester, home: const Scaffold(body: Text('onboarding')));
    await announce(tester);
    expect(takes, 0);
    expect(copy.existsSync(), isTrue);

    navigator.currentState!.pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const _MainScreen()),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('my backup.zip'), findsOneWidget);
  });

  testWidgets('a replaced main screen leaves the file to the new one', (
    tester,
  ) async {
    final first = backup();
    deliver(first);
    await pumpApp(tester);
    navigator.currentState!.pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const _MainScreen()),
      (_) => false,
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(first.existsSync(), isFalse);

    deliver(backup());
    await announce(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('permission gone or broken file: an error, no import', (
    tester,
  ) async {
    waiting = {'problem': 'unreadable'};
    await pumpApp(tester);
    expect(find.text(l10nEn.exportImportErrorUnreadableLabel), findsOneWidget);
    expect(importButton, findsNothing);
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();

    final empty = copyOf([]);
    deliver(empty);
    await announce(tester);
    expect(find.text(l10nEn.exportImportErrorUnreadableLabel), findsOneWidget);
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
    expect(empty.existsSync(), isFalse);

    waiting = {'problem': 'too_large'};
    await announce(tester);
    expect(find.text(l10nEn.openedFileTooLargeLabel), findsOneWidget);
    expect(imports.events, isEmpty);
  });

  testWidgets('a long name and large text do not overflow', (tester) async {
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    deliver(copyOf('[]'.codeUnits), name: '${'long name ' * 20}.json');
    await pumpApp(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
