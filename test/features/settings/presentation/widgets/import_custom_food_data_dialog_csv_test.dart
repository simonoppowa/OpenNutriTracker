import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/csv_meal_importer.dart';
import 'package:opennutritracker/core/utils/csv_recipe_importer.dart';
import 'package:opennutritracker/core/utils/locator.dart';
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
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/test_l10n.dart';

/// Reads [content] with the real parser, as if it were the picked file.
/// Null stands for a file that cannot be read.
class _MealsCsv extends Fake implements ImportMealsCsvUsecase {
  _MealsCsv(this.content);

  final String? content;

  @override
  Future<ImportMealsCsvResult?> importFromPickedFile() async {
    final parsed = CsvMealImporter.parse(
      content ?? (throw const FormatException('Unexpected extension byte')),
    );
    return ImportMealsCsvResult(
      imported: parsed.meals.length,
      skipped: parsed.errors.length,
      errorMessages: parsed.errors,
      anyImportedHadBarcode: parsed.meals.any((m) => m.code != null),
    );
  }
}

/// The recipe counterpart of [_MealsCsv].
class _RecipesCsv extends Fake implements ImportRecipesCsvUsecase {
  _RecipesCsv(this.content);

  final String? content;

  @override
  Future<ImportRecipesCsvResult?> importFromPickedFile() async {
    final parsed = CsvRecipeImporter.parse(
      content ?? (throw const FormatException('Unexpected extension byte')),
    );
    return ImportRecipesCsvResult(
      imported: parsed.recipes.length,
      skippedRows: parsed.errors.length,
      errorMessages: parsed.errors,
    );
  }
}

class _UnusedExport extends Fake implements ExportDataUsecase {}

class _UnusedImport extends Fake implements ImportDataUsecase {}

class _UnusedSampleCsv extends Fake implements DownloadSampleCsvUsecase {}

class _UnusedSampleJson extends Fake implements DownloadSampleJsonUsecase {}

class _UnusedMealsJson extends Fake implements ImportMealsJsonUsecase {}

class _UnusedRecipesJson extends Fake implements ImportRecipesJsonUsecase {}

class _UnusedSettingsBloc extends Fake implements SettingsBloc {}

const _tooManyColumns =
    'too many columns. If a value contains a comma (for example a decimal '
    'like 1,5), wrap that cell in double quotes: "1,5".';

/// What differs between the two CSV imports of the dialog.
class _Import {
  const _Import({
    required this.name,
    required this.header,
    required this.goodRow,
    required this.unquotedDecimalRow,
    required this.namelessRow,
    required this.namelessReason,
    required this.missingColumns,
    required this.action,
  });

  final String name;
  final String header;
  final String goodRow;
  final String unquotedDecimalRow;
  final String namelessRow;
  final String namelessReason;
  final String missingColumns;
  final String Function(S) action;
}

final _imports = [
  _Import(
    name: 'meals',
    header: 'name,kcal_per_100g,fat_per_100g',
    goodRow: 'Banana,89,0.3',
    unquotedDecimalRow: 'Milk,61,1,5',
    namelessRow: ',61,3.3',
    namelessReason: 'name is empty',
    missingColumns: 'name, kcal_per_100g',
    action: (s) => s.importMealsCsvAction,
  ),
  _Import(
    name: 'recipes',
    header:
        'recipe_name,ingredient_name,ingredient_amount,ingredient_unit,'
        'ingredient_kcal_100',
    goodRow: 'Cake,Flour,200,g,340',
    unquotedDecimalRow: 'Bread,Flour,1,5,g,340',
    namelessRow: ',Flour,200,g,340',
    namelessReason: 'recipe_name is empty',
    missingColumns:
        'recipe_name, ingredient_name, ingredient_amount, ingredient_unit, '
        'ingredient_kcal_100',
    action: (s) => s.importRecipesCsvAction,
  ),
];

void main() {
  tearDown(locator.reset);

  Future<void> import(
    WidgetTester tester,
    _Import import,
    String? content,
  ) async {
    locator.registerSingleton<ExportImportBloc>(
      ExportImportBloc(
        _UnusedExport(),
        _UnusedImport(),
        _MealsCsv(content),
        _RecipesCsv(content),
        _UnusedSampleCsv(),
        _UnusedSampleJson(),
        _UnusedMealsJson(),
        _UnusedRecipesJson(),
        _UnusedSettingsBloc(),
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
    final action = find.text(import.action(l10nEn));
    await tester.ensureVisible(action);
    await tester.pumpAndSettle();
    await tester.tap(action);
    await tester.pumpAndSettle();
  }

  void expectFailed() {
    expect(find.byIcon(Icons.check_circle), findsNothing);
    expect(find.textContaining('Imported'), findsNothing);
  }

  for (final csv in _imports) {
    group('CSV ${csv.name} import', () {
      testWidgets('nothing imported is an error with the reasons', (
        tester,
      ) async {
        await import(
          tester,
          csv,
          '${csv.header}\n${csv.unquotedDecimalRow}\n${csv.namelessRow}\n',
        );

        expectFailed();
        expect(find.byIcon(Icons.error_outline), findsNWidgets(2));
        expect(find.text('Row 2: $_tooManyColumns'), findsOneWidget);
        expect(find.text('Row 3: ${csv.namelessReason}'), findsOneWidget);
      });

      testWidgets('a semicolon-separated file says which columns are missing', (
        tester,
      ) async {
        await import(
          tester,
          csv,
          '${csv.header}\n${csv.goodRow}\n'.replaceAll(',', ';'),
        );

        expectFailed();
        expect(
          find.text(
            'Header is missing required column(s): ${csv.missingColumns}',
          ),
          findsOneWidget,
        );
      });

      testWidgets('partly imported lists the skipped rows under the count', (
        tester,
      ) async {
        await import(
          tester,
          csv,
          '${csv.header}\n${csv.goodRow}\n${csv.unquotedDecimalRow}\n'
          '${csv.namelessRow}\n',
        );

        expect(find.byIcon(Icons.check_circle), findsOneWidget);
        expect(find.text(l10nEn.csvImportPartialLabel(1, 2)), findsOneWidget);
        expect(find.text('Row 3: $_tooManyColumns'), findsOneWidget);
        expect(find.text('Row 4: ${csv.namelessReason}'), findsOneWidget);
      });

      testWidgets('all imported shows only the count', (tester) async {
        await import(tester, csv, '${csv.header}\n${csv.goodRow}\n');

        expect(find.byIcon(Icons.check_circle), findsOneWidget);
        expect(find.text(l10nEn.csvImportSuccessLabel(1)), findsOneWidget);
        expect(find.textContaining('Row '), findsNothing);
      });

      testWidgets('an empty file is an error', (tester) async {
        await import(tester, csv, '');

        expectFailed();
        expect(find.text('CSV file is empty'), findsOneWidget);
      });

      testWidgets('a file with only the header is an error', (tester) async {
        await import(tester, csv, '${csv.header}\n');

        expectFailed();
        expect(find.byIcon(Icons.error), findsOneWidget);
        expect(find.text(l10nEn.csvImportErrorLabel), findsOneWidget);
      });

      testWidgets('an unreadable file keeps its message', (tester) async {
        await import(tester, csv, null);

        expectFailed();
        expect(find.text(l10nEn.csvImportErrorLabel), findsOneWidget);
        expect(find.textContaining('extension byte'), findsNothing);
      });

      for (final partly in [false, true]) {
        testWidgets('many reasons can be scrolled on a small screen with '
            'large text, ${partly ? 'partly' : 'nothing'} imported', (
          tester,
        ) async {
          tester.view
            ..physicalSize = const Size(320, 568)
            ..devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = 2;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearAllTestValues);

          await import(
            tester,
            csv,
            [
              csv.header,
              if (partly) csv.goodRow,
              for (var i = 0; i < 40; i++) csv.namelessRow,
            ].join('\n'),
          );

          expect(tester.takeException(), isNull);
          final last = find.text(
            'Row ${partly ? 42 : 41}: ${csv.namelessReason}',
          );
          expect(last.hitTestable(), findsNothing);
          await tester.dragUntilVisible(
            last.hitTestable(),
            find.byType(SingleChildScrollView).first,
            const Offset(0, -300),
          );
          expect(last.hitTestable(), findsOneWidget);

          final action = find.text(csv.action(l10nEn));
          await tester.ensureVisible(action);
          await tester.pumpAndSettle();
          expect(action.hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    });
  }
}
