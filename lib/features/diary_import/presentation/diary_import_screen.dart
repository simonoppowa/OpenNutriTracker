import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/reload_diary_and_trends.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/diary/diary_page.dart';
import 'package:opennutritracker/features/diary_import/domain/diary_import_failure.dart';
import 'package:opennutritracker/features/diary_import/domain/mfp_nutrition_file.dart';
import 'package:opennutritracker/features/diary_import/domain/usecase/import_diary_history_usecase.dart';
import 'package:opennutritracker/features/diary_import/presentation/diary_import_cubit.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Settings → Import from MyFitnessPal (#1641): pick the export, look at
/// what it would add, import it.
class DiaryImportScreen extends StatelessWidget {
  const DiaryImportScreen({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => locator<DiaryImportCubit>(),
    child: BlocConsumer<DiaryImportCubit, DiaryImportState>(
      listenWhen: (_, state) => state is DiaryImportEnded,
      listener: (_, _) {
        locator<HomeBloc>().add(const LoadItemsEvent());
        reloadDiaryAndTrends();
      },
      builder: (context, state) => PopScope(
        canPop: state is! DiaryImportRunning,
        child: Scaffold(
          appBar: AppBar(title: Text(S.of(context).diaryImportTitle)),
          body: SafeArea(
            child: switch (state) {
              DiaryImportStart(:final failure) => _StartView(failure: failure),
              DiaryImportReading() => _BusyView(
                label: S.of(context).diaryImportReadingLabel,
              ),
              DiaryImportPreview() => _PreviewView(preview: state),
              DiaryImportRunning(:final progress) => _BusyView(
                label: S.of(context).diaryImportRunningLabel,
                progress: progress,
              ),
              DiaryImportEnded(:final result) => _EndView(result: result),
            },
          ),
        ),
      ),
    ),
  );
}

class _ChooseFileButton extends StatelessWidget {
  const _ChooseFileButton();

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'diary-import-choose-file',
    child: FilledButton(
      onPressed: context.read<DiaryImportCubit>().chooseFile,
      child: Text(S.of(context).diaryImportChooseFileAction),
    ),
  );
}

class _StartView extends StatelessWidget {
  final DiaryImportFailure? failure;

  const _StartView({this.failure});

  @override
  Widget build(BuildContext context) {
    final failure = this.failure;
    return ListView(
      padding: const EdgeInsets.all(Dimens.spacing20),
      children: [
        Text(S.of(context).diaryImportIntro),
        if (failure != null) ...[
          const SizedBox(height: Dimens.spacing16),
          _Note(
            icon: Icons.error_outline,
            color: Theme.of(context).colorScheme.error,
            text: _failureText(S.of(context), failure),
          ),
        ],
        const SizedBox(height: Dimens.spacing20),
        const _ChooseFileButton(),
      ],
    );
  }

  static String _failureText(S s, DiaryImportFailure failure) =>
      switch (failure.reason) {
        DiaryImportFailureReason.unreadable => s.diaryImportErrorUnreadable,
        DiaryImportFailureReason.tooLarge => s.diaryImportErrorTooLarge,
        DiaryImportFailureReason.noNutritionFile =>
          s.diaryImportErrorNoNutritionFile,
        DiaryImportFailureReason.wrongEncoding => s.diaryImportErrorEncoding,
        DiaryImportFailureReason.wrongColumns => s.diaryImportErrorColumns(
          failure.columns.join(', '),
        ),
        DiaryImportFailureReason.damagedQuotes => s.diaryImportErrorQuotes(
          failure.line ?? 0,
        ),
        DiaryImportFailureReason.wrongDateFormat => s.diaryImportErrorDates,
        DiaryImportFailureReason.noEntries => s.diaryImportErrorNoEntries,
      };
}

class _BusyView extends StatelessWidget {
  final String label;
  final double? progress;

  const _BusyView({required this.label, this.progress});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(Dimens.spacing20),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LinearProgressIndicator(value: progress),
        const SizedBox(height: Dimens.spacing16),
        Text(label, textAlign: TextAlign.center),
      ],
    ),
  );
}

class _EndView extends StatelessWidget {
  final DiaryImportResult result;

  const _EndView({required this.result});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final colors = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(Dimens.spacing20),
      children: [
        if (result.finished)
          _Note(
            icon: Icons.check_circle,
            color: colors.primary,
            text: s.diaryImportDoneLabel(result.entries, result.days),
          )
        else ...[
          _Note(
            icon: Icons.error_outline,
            color: colors.error,
            text: s.diaryImportStoppedLabel(result.entries, result.days),
          ),
          const SizedBox(height: Dimens.spacing20),
          const _ChooseFileButton(),
        ],
      ],
    );
  }
}

class _PreviewView extends StatelessWidget {
  static const _shownProblems = 50;

  final DiaryImportPreview preview;

  const _PreviewView({required this.preview});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final cubit = context.read<DiaryImportCubit>();
    final plan = preview.plan;
    final days = preview.daysToWrite;
    final problems = preview.file.problems;
    final mealNames = preview.mealNamesToWrite.toList();
    final allDates = [for (final entry in preview.file.entries) entry.day]
      ..sort();
    final kcal = days
        .expand((day) => day.value)
        .fold(0.0, (sum, entry) => sum + entry.totals.energyKcal100!);
    final date = DateFormat.yMMMd(
      Localizations.localeOf(context).toLanguageTag(),
    );
    final firstCalendarDay = DayBoundaryCalc.currentLogicalDayMinutes(
      null,
    ).subtract(DiaryPage.calendarDuration);
    final oldDays = days
        .where((day) => DateTime.parse(day.key).isBefore(firstCalendarDay))
        .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(Dimens.spacing20),
            children: [
              Text(
                s.diaryImportDateRangeLabel(
                  date.format(allDates.first),
                  date.format(allDates.last),
                ),
                style: textTheme.titleMedium,
              ),
              const SizedBox(height: Dimens.spacing8),
              if (days.isEmpty)
                Text(s.diaryImportNothingLabel)
              else ...[
                Text(
                  s.diaryImportEntriesLabel(
                    days.fold(0, (sum, day) => sum + day.value.length),
                    days.length,
                  ),
                ),
                // The kilojoule warning below asks to check this figure.
                if (showsEnergyAndMacros(context) ||
                    preview.file.looksLikeKilojoules)
                  Text(
                    s.diaryImportAverageLabel(
                      EnergyDisplay.formatWithUnit(context, kcal / days.length),
                    ),
                  ),
              ],
              if (plan.skippedDays > 0)
                Text(s.diaryImportSkippedDaysLabel(plan.skippedDays)),
              if (plan.incompleteDays.isNotEmpty)
                Semantics(
                  identifier: 'diary-import-complete-days',
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.diaryImportIncompleteTitle),
                    subtitle: Text(
                      s.diaryImportIncompleteSubtitle(
                        plan.incompleteDays.length,
                      ),
                    ),
                    value: preview.completeDays,
                    onChanged: cubit.setCompleteDays,
                  ),
                ),
              if (preview.file.looksLikeKilojoules)
                _Note(
                  icon: Icons.warning_amber_rounded,
                  color: colors.error,
                  text: s.diaryImportKilojoulesWarning,
                ),
              if (days.isNotEmpty)
                _Note(
                  icon: Icons.info_outline,
                  color: colors.secondary,
                  text: s.diaryImportNoGoalNote,
                ),
              if (oldDays > 0)
                _Note(
                  icon: Icons.info_outline,
                  color: colors.secondary,
                  text: s.diaryImportOldDaysNote(oldDays),
                ),
              if (problems.isNotEmpty) ...[
                const SizedBox(height: Dimens.spacing12),
                Semantics(
                  identifier: 'diary-import-problems',
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    expandedAlignment: Alignment.centerLeft,
                    childrenPadding: const EdgeInsets.only(
                      bottom: Dimens.spacing12,
                    ),
                    title: Text(s.diaryImportProblemsTitle(problems.length)),
                    children: [
                      for (final problem in problems.take(_shownProblems))
                        Text(
                          s.diaryImportProblemLine(
                            problem.line,
                            _problemText(s, problem),
                          ),
                        ),
                      if (problems.length > _shownProblems)
                        Text(
                          s.diaryImportProblemsMore(
                            problems.length - _shownProblems,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              if (mealNames.isNotEmpty) ...[
                const SizedBox(height: Dimens.spacing16),
                Text(s.diaryImportMealsTitle, style: textTheme.titleMedium),
                if (!preview.canImport) Text(s.diaryImportMealsHint),
                for (final (index, name) in mealNames.indexed)
                  _MealRow(
                    index: index,
                    name: name,
                    type: preview.mealTypes[name],
                    meals: preview.meals,
                  ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(Dimens.spacing16),
          child: Semantics(
            identifier: 'diary-import-start',
            child: FilledButton(
              onPressed: preview.canImport ? cubit.startImport : null,
              child: Text(s.importAction),
            ),
          ),
        ),
      ],
    );
  }

  static String _problemText(S s, MfpProblemLine problem) =>
      switch (problem.problem) {
        MfpLineProblem.noDate => s.diaryImportProblemNoDate,
        MfpLineProblem.ambiguousDate => s.diaryImportProblemAmbiguousDate,
        MfpLineProblem.impossibleDate => s.diaryImportProblemImpossibleDate,
        MfpLineProblem.noMeal => s.diaryImportProblemNoMeal,
        MfpLineProblem.noCalories => s.diaryImportProblemNoCalories,
        MfpLineProblem.unclearNumber => s.diaryImportProblemNumber(
          problem.column ?? '',
        ),
        MfpLineProblem.wrongCellCount => s.diaryImportProblemCells,
      };
}

/// A meal name of the file and the meal it goes to.
class _MealRow extends StatelessWidget {
  final int index;
  final String name;
  final IntakeTypeEntity? type;
  final List<IntakeTypeEntity> meals;

  const _MealRow({
    required this.index,
    required this.name,
    required this.meals,
    this.type,
  });

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        const SizedBox(width: Dimens.spacing16),
        Expanded(
          child: Semantics(
            identifier: 'diary-import-meal-$index',
            container: true,
            child: DropdownButton<IntakeTypeEntity>(
              isExpanded: true,
              value: type,
              hint: Text(
                s.diaryImportChooseMealLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              items: [
                for (final type in meals)
                  DropdownMenuItem(
                    value: type,
                    child: Text(
                      AddMealExtension.fromIntakeTypeEntity(
                        type,
                      ).getTypeName(context),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (type) {
                if (type == null) return;
                context.read<DiaryImportCubit>().setMealType(name, type);
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;

  const _Note({required this.icon, required this.color, required this.text});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Dimens.spacing8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: Dimens.spacing8),
        Expanded(child: Text(text)),
      ],
    ),
  );
}
