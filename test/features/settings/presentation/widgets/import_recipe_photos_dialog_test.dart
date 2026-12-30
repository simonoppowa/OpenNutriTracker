import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/recipe_photo_downloader.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/settings/domain/usecase/download_sample_csv_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/download_sample_json_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/export_data_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_data_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_meals_csv_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_meals_json_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_recipes_csv_usecase.dart';
import 'package:opennutritracker/features/settings/domain/opened_import_file.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_recipes_json_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/export_import_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/import_custom_food_data_dialog.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/recipe_photos_dialog.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:opennutritracker/generated/l10n_en.dart';

class _HomeBloc extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) {}
}

class _DiaryBloc extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}
}

class _CalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) {}
}

class _RecipesBloc extends Fake implements RecipesBloc {
  @override
  void add(RecipesEvent event) {}
}

class _TrendsBloc extends Fake implements TrendsBloc {
  @override
  void add(TrendsEvent event) {}
}

class _CustomMealsBloc extends Fake implements CustomMealsBloc {
  @override
  void add(CustomMealsEvent event) {}
}

class _Export extends Fake implements ExportDataUsecase {}

class _Import extends Fake implements ImportDataUsecase {}

class _MealsCsv extends Fake implements ImportMealsCsvUsecase {}

class _RecipesCsv extends Fake implements ImportRecipesCsvUsecase {}

class _SampleCsv extends Fake implements DownloadSampleCsvUsecase {}

class _SampleJson extends Fake implements DownloadSampleJsonUsecase {}

class _MealsJson extends Fake implements ImportMealsJsonUsecase {}

class _Settings extends Fake implements SettingsBloc {}

/// Asks about [hosts] and records the answer, then reports [result].
class _RecipesJson extends Fake implements ImportRecipesJsonUsecase {
  _RecipesJson(this.hosts, this.result);

  final List<String> hosts;
  final ImportRecipesJsonResult result;
  final answers = <bool?>[];

  /// The downloads, while a test holds them up.
  Completer<void>? downloads;

  @override
  Future<ImportRecipesJsonResult?> importFromFile(
    String path, {
    AskAboutRecipePhotos? askAboutPhotos,
  }) => importFromPickedFile(askAboutPhotos: askAboutPhotos);

  @override
  Future<ImportRecipesJsonResult?> importFromPickedFile({
    AskAboutRecipePhotos? askAboutPhotos,
  }) async {
    final answer = await askAboutPhotos!(hosts);
    answers.add(answer);
    await downloads?.future;
    return answer == null ? null : result;
  }
}

/// Opens the import dialog as Settings does, so that it can be closed.
class _Opener extends StatelessWidget {
  const _Opener({this.openedFile});

  final OpenedImportFile? openedFile;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: TextButton(
      onPressed: () => showDialog<void>(
        context: context,
        builder: (_) => ImportCustomFoodDataDialog(openedFile: openedFile),
      ),
      child: const Text('open'),
    ),
  );
}

void main() {
  final l10n = SEn();
  late _RecipesJson usecase;

  Future<void> openQuestion(
    WidgetTester tester, {
    List<String> hosts = const ['photos.example', 'cdn.example'],
    List<MissingRecipePhoto> missingPhotos = const [],
    OpenedImportFile? openedFile,
  }) async {
    usecase = _RecipesJson(
      hosts,
      ImportRecipesJsonResult(
        imported: 2,
        skippedRecipes: 0,
        errorMessages: const [],
        missingPhotos: missingPhotos,
      ),
    );
    locator
      ..registerSingleton<HomeBloc>(_HomeBloc())
      ..registerSingleton<DiaryBloc>(_DiaryBloc())
      ..registerSingleton<CalendarDayBloc>(_CalendarDayBloc())
      ..registerSingleton<TrendsBloc>(_TrendsBloc())
      ..registerSingleton<RecipesBloc>(_RecipesBloc())
      ..registerSingleton<CustomMealsBloc>(_CustomMealsBloc())
      ..registerSingleton<ExportImportBloc>(
        ExportImportBloc(
          _Export(),
          _Import(),
          _MealsCsv(),
          _RecipesCsv(),
          _SampleCsv(),
          _SampleJson(),
          _MealsJson(),
          usecase,
          _Settings(),
        ),
      );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en')],
        home: _Opener(openedFile: openedFile),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    if (openedFile == null) {
      await tester.tap(find.text('JSON'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text(l10n.importRecipesJsonAction));
    // Not pumpAndSettle: the progress bar behind the question never settles.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pumpAndSettle();
  }

  tearDown(locator.reset);

  testWidgets('names the servers and that they see the IP address', (
    tester,
  ) async {
    await openQuestion(tester);

    expect(find.text(l10n.importRecipePhotosTitle), findsOneWidget);
    expect(find.textContaining('IP address'), findsOneWidget);
    expect(find.text('photos.example\ncdn.example'), findsOneWidget);
    expect(usecase.answers, isEmpty);
  });

  testWidgets('download, skip and cancel give their answers', (tester) async {
    for (final (label, answer) in [
      (l10n.importRecipePhotosDownloadAction, true),
      (l10n.importRecipePhotosSkipAction, false),
      (l10n.dialogCancelLabel, null),
    ]) {
      await openQuestion(tester);
      await tester.tap(find.text(label));
      await settle(tester);

      expect(usecase.answers, [answer]);
      expect(find.text(l10n.importRecipePhotosTitle), findsNothing);
      expect(
        find.text(l10n.csvImportSuccessLabel(2)),
        answer == null ? findsNothing : findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      await locator.reset();
    }
  });

  testWidgets('asks for a file opened from another app too', (tester) async {
    const openedFile = OpenedImportFile(
      path: '/opened/recipes.json',
      displayName: 'recipes.json',
      kind: OpenedImportKind.foodDataJson,
    );
    await openQuestion(tester, openedFile: openedFile);
    await tester.tap(find.text(l10n.dialogCancelLabel).last);
    await settle(tester);

    // Cancelled, so the file can be imported after all.
    expect(usecase.answers, [null]);
    await tester.tap(find.text(l10n.importRecipesJsonAction));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text(l10n.importRecipePhotosDownloadAction));
    await settle(tester);
    expect(usecase.answers, [null, true]);
    expect(find.text(l10n.csvImportSuccessLabel(2)), findsOneWidget);
    expect(find.text(l10n.importRecipesJsonAction), findsNothing);
  });

  testWidgets('tapping outside the question cancels', (tester) async {
    await openQuestion(tester);
    await tester.tapAt(const Offset(2, 2));
    await settle(tester);
    expect(usecase.answers, [null]);
    expect(find.text(l10n.importCustomFoodDataDescription), findsOneWidget);
  });

  testWidgets('says which recipes have no photo, and why', (tester) async {
    await openQuestion(
      tester,
      missingPhotos: [
        for (final problem in RecipePhotoProblem.values)
          (recipeName: 'Recipe ${problem.name}', problem: problem),
      ],
    );
    await tester.tap(find.text(l10n.importRecipePhotosDownloadAction));
    await settle(tester);

    // Still a success: every recipe was imported.
    expect(find.text(l10n.csvImportSuccessLabel(2)), findsOneWidget);
    expect(find.text(l10n.importRecipePhotosMissingLabel), findsOneWidget);
    expect(
      find.text('Recipe tooLarge: ${l10n.importRecipePhotoTooLargeReason}'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Recipe '),
      findsNWidgets(RecipePhotoProblem.values.length),
    );
  });

  group('while photos are downloading', () {
    final dialog = find.byType(ImportCustomFoodDataDialog);

    Future<void> startDownload(
      WidgetTester tester, {
      List<MissingRecipePhoto> missingPhotos = const [],
    }) async {
      await openQuestion(tester, missingPhotos: missingPhotos);
      usecase.downloads = Completer();
      await tester.tap(find.text(l10n.importRecipePhotosDownloadAction));
      // The progress bar never settles.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> tryToClose(WidgetTester tester) async {
      await tester.tapAt(const Offset(2, 2));
      await tester.pump(const Duration(seconds: 1));
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('the dialog stays open to report what failed', (tester) async {
      await startDownload(
        tester,
        missingPhotos: [
          (recipeName: 'Soup', problem: RecipePhotoProblem.timedOut),
        ],
      );
      await tryToClose(tester);
      expect(dialog, findsOneWidget);

      usecase.downloads!.complete();
      await settle(tester);
      expect(
        find.text('Soup: ${l10n.importRecipePhotoTimedOutReason}'),
        findsOneWidget,
      );

      await tester.tapAt(const Offset(2, 2));
      await settle(tester);
      expect(dialog, findsNothing);
    });

    testWidgets('nothing else can replace the report', (tester) async {
      await startDownload(tester);
      for (final label in [
        l10n.downloadSampleJsonAction,
        l10n.importMealsJsonAction,
        l10n.downloadSampleRecipesJsonAction,
        l10n.importRecipesJsonAction,
      ]) {
        final button = find.widgetWithText(TextButton, label);
        expect(tester.widget<TextButton>(button).enabled, isFalse);
      }
      await tester.tap(find.text('CSV'), warnIfMissed: false);
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.text(l10n.importRecipesJsonAction), findsOneWidget);

      usecase.downloads!.complete();
      await settle(tester);
      expect(find.text(l10n.csvImportSuccessLabel(2)), findsOneWidget);
      final again = find.widgetWithText(
        TextButton,
        l10n.importRecipesJsonAction,
      );
      expect(tester.widget<TextButton>(again).enabled, isTrue);
    });

    testWidgets('an import that fails can be closed', (tester) async {
      await startDownload(tester);
      usecase.downloads!.completeError(StateError('box is full'));
      await settle(tester);
      expect(find.textContaining('box is full'), findsOneWidget);

      await tester.tapAt(const Offset(2, 2));
      await settle(tester);
      expect(dialog, findsNothing);
    });
  });

  testWidgets('a long result scrolls on a phone', (tester) async {
    tester.view
      ..physicalSize = const Size(360, 740)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await openQuestion(
      tester,
      missingPhotos: [
        for (var i = 0; i < 60; i++)
          (recipeName: 'Recipe $i', problem: RecipePhotoProblem.failed),
      ],
    );
    await tester.tap(find.text(l10n.importRecipePhotosDownloadAction));
    await settle(tester);

    final last = find.textContaining('Recipe 59: ');
    await tester.scrollUntilVisible(
      last,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(last.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the question fits a small screen with large text', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 568)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        home: RecipePhotosDialog(
          hosts: [for (var i = 0; i < 60; i++) 'server-$i.photos.example'],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.text(l10n.importRecipePhotosDownloadAction).hitTestable(),
      findsOneWidget,
    );
  });
}
