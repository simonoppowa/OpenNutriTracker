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
import 'package:opennutritracker/features/settings/domain/usecase/import_recipes_json_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/export_import_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/import_custom_food_data_dialog.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/recipe_photos_dialog.dart';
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

  @override
  Future<ImportRecipesJsonResult?> importFromPickedFile({
    AskAboutRecipePhotos? askAboutPhotos,
  }) async {
    final answer = await askAboutPhotos!(hosts);
    answers.add(answer);
    return answer == null ? null : result;
  }
}

void main() {
  final l10n = SEn();
  late _RecipesJson usecase;

  Future<void> openQuestion(
    WidgetTester tester, {
    List<String> hosts = const ['photos.example', 'cdn.example'],
    List<MissingRecipePhoto> missingPhotos = const [],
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
      ..registerSingleton<RecipesBloc>(_RecipesBloc())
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
      const MaterialApp(
        localizationsDelegates: [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: [Locale('en')],
        home: Scaffold(body: ImportCustomFoodDataDialog()),
      ),
    );
    await tester.tap(find.text('JSON'));
    await tester.pumpAndSettle();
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
