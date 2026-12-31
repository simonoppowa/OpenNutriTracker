import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/settings/domain/export_import_failure.dart';
import 'package:opennutritracker/features/settings/domain/usecase/download_sample_csv_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/download_sample_json_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/export_data_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_data_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_meals_csv_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_meals_json_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_recipes_csv_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_recipes_json_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/export_import_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/export_import_dialog.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/import_custom_food_data_dialog.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/test_l10n.dart';

/// Sits in the state a restore or an export ends in.
class _SucceededExportImportBloc extends Fake implements ExportImportBloc {
  _SucceededExportImportBloc([this.savedFileName]);

  final String? savedFileName;

  @override
  ExportImportState get state =>
      ExportImportSuccess(savedFileName: savedFileName);

  @override
  Stream<ExportImportState> get stream =>
      const Stream<ExportImportState>.empty();
}

final _events = <Object>[];

class _HomeBloc extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) => _events.add(event);
}

class _DiaryBloc extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) => _events.add(event);
}

class _CalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) => _events.add(event);
}

class _SettingsBloc extends Fake implements SettingsBloc {
  @override
  void add(SettingsEvent event) => _events.add(event);
}

class _TrendsBloc extends Fake implements TrendsBloc {
  @override
  void add(TrendsEvent event) => _events.add(event);
}

class _RecipesBloc extends Fake implements RecipesBloc {
  @override
  void add(RecipesEvent event) => _events.add(event);
}

class _CustomMealsBloc extends Fake implements CustomMealsBloc {
  @override
  void add(CustomMealsEvent event) => _events.add(event);
}

/// A meals CSV import that ends when, and as, the test says.
class _PendingMealsCsv extends Fake implements ImportMealsCsvUsecase {
  _PendingMealsCsv(this.result);

  final Future<ImportMealsCsvResult?> result;

  @override
  Future<ImportMealsCsvResult?> importFromPickedFile() => result;
}

class _UnusedExport extends Fake implements ExportDataUsecase {}

class _UnusedImport extends Fake implements ImportDataUsecase {}

class _UnusedRecipesCsv extends Fake implements ImportRecipesCsvUsecase {}

class _UnusedSampleCsv extends Fake implements DownloadSampleCsvUsecase {}

class _UnusedSampleJson extends Fake implements DownloadSampleJsonUsecase {}

class _UnusedMealsJson extends Fake implements ImportMealsJsonUsecase {}

class _UnusedRecipesJson extends Fake implements ImportRecipesJsonUsecase {}

ExportImportBloc _blocImportingMeals(Future<ImportMealsCsvResult?> result) =>
    ExportImportBloc(
      _UnusedExport(),
      _UnusedImport(),
      _PendingMealsCsv(result),
      _UnusedRecipesCsv(),
      _UnusedSampleCsv(),
      _UnusedSampleJson(),
      _UnusedMealsJson(),
      _UnusedRecipesJson(),
      _SettingsBloc(),
    );

const _oneMeal = ImportMealsCsvResult(
  imported: 1,
  skipped: 0,
  errorMessages: [],
  anyImportedHadBarcode: false,
);

const _incomplete = ExportImportFailure(
  ExportImportFailureReason.importIncomplete,
  'Could not save an imported meal',
);

Widget _app(Widget body) => MaterialApp(
  localizationsDelegates: const [
    S.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: const [Locale('en')],
  home: Scaffold(body: body),
);

void main() {
  void registerScreens() {
    _events.clear();
    locator
      ..registerSingleton<HomeBloc>(_HomeBloc())
      ..registerSingleton<DiaryBloc>(_DiaryBloc())
      ..registerSingleton<CalendarDayBloc>(_CalendarDayBloc())
      ..registerSingleton<TrendsBloc>(_TrendsBloc())
      ..registerSingleton<RecipesBloc>(_RecipesBloc())
      ..registerSingleton<CustomMealsBloc>(_CustomMealsBloc());
  }

  void register({String? savedFileName}) {
    registerScreens();
    locator.registerSingleton<ExportImportBloc>(
      _SucceededExportImportBloc(savedFileName),
    );
  }

  Future<void> pumpDialog(WidgetTester tester) =>
      tester.pumpWidget(_app(const ExportImportDialog()));

  tearDown(locator.reset);

  testWidgets('a finished import leaves the reload to the bloc', (
    tester,
  ) async {
    register();

    await pumpDialog(tester);

    expect(_events, isEmpty);
  });

  // The dialog can be dismissed while an import runs. Its bloc carries on,
  // and what it stored has to reach the screens all the same.
  for (final fails in [false, true]) {
    testWidgets('an import that ${fails ? 'stops partway' : 'succeeds'} after '
        'the dialog was closed still reloads the screens', (tester) async {
      final import = Completer<ImportMealsCsvResult?>();
      registerScreens();
      locator.registerSingleton<ExportImportBloc>(
        _blocImportingMeals(import.future),
      );
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const ImportCustomFoodDataDialog(),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.importMealsCsvAction));
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      // Not pumpAndSettle: the progress bar never settles.
      await tester.tapAt(const Offset(5, 5));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ImportCustomFoodDataDialog), findsNothing);
      expect(_events, isEmpty);

      if (fails) {
        import.completeError(_incomplete);
      } else {
        import.complete(_oneMeal);
      }
      await tester.pumpAndSettle();

      expect(_events.whereType<LoadItemsEvent>(), hasLength(1));
      expect(_events.whereType<LoadDiaryYearEvent>(), hasLength(1));
      expect(_events.whereType<RefreshCalendarDayEvent>(), hasLength(1));
      expect(_events.whereType<RefreshTrendsEvent>(), hasLength(1));
      expect(_events.whereType<LoadRecipesEvent>(), hasLength(1));
      expect(_events.whereType<LoadCustomMealsEvent>(), hasLength(1));
    });
  }

  testWidgets('an import that stopped partway says some of it may be saved, '
      'not that the file could not be read', (tester) async {
    final import = Completer<ImportMealsCsvResult?>();
    registerScreens();
    locator.registerSingleton<ExportImportBloc>(
      _blocImportingMeals(import.future),
    );
    await tester.pumpWidget(_app(const ImportCustomFoodDataDialog()));
    await tester.tap(find.text(l10nEn.importMealsCsvAction));
    await tester.pump();
    import.completeError(_incomplete);
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.exportImportErrorIncompleteLabel), findsOneWidget);
    expect(find.text(l10nEn.csvImportErrorLabel), findsNothing);
  });

  testWidgets('an export saved under a new name shows that name (#763)', (
    tester,
  ) async {
    register(savedFileName: 'opennutritracker-export (2).zip');

    await pumpDialog(tester);

    expect(
      find.text('Export saved as opennutritracker-export (2).zip'),
      findsOneWidget,
    );
    expect(find.text('Export / Import successful'), findsNothing);
  });

  testWidgets('a success without a saved name keeps the generic message', (
    tester,
  ) async {
    register();

    await pumpDialog(tester);

    expect(find.text('Export / Import successful'), findsOneWidget);
  });
}
