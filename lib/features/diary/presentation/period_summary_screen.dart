import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/day_range.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/diary/domain/entity/period_summary_entity.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/period_summary_bloc.dart';
import 'package:opennutritracker/features/settings/domain/usecase/export_data_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/export_import_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/export_import_error_text.dart';
import 'package:opennutritracker/generated/l10n.dart';

class PeriodSummaryScreenArguments {
  /// The Diary's "today", which is the last day a period can end on.
  final DateTime today;

  /// The day the Diary shows. The first period is the week ending on it, or
  /// on [today] when it is a future day.
  final DateTime selectedDay;

  const PeriodSummaryScreenArguments({
    required this.today,
    required this.selectedDay,
  });
}

/// Calories and macros for each day of a period, with a total, a daily
/// average and an export of those days (#694).
class PeriodSummaryScreen extends StatefulWidget {
  /// A year, leap day included.
  static const maxDays = 366;

  static const initialDays = 7;

  const PeriodSummaryScreen({super.key});

  @override
  State<PeriodSummaryScreen> createState() => _PeriodSummaryScreenState();
}

class _PeriodSummaryScreenState extends State<PeriodSummaryScreen> {
  // As far back as the Diary's calendar goes (#292).
  static const _calendarDays = 365 * 5;

  final _summaryBloc = locator<PeriodSummaryBloc>();
  final _exportBloc = locator<ExportImportBloc>();

  late DateTime _today;
  DayRange? _range;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_range != null) return;
    final args =
        ModalRoute.of(context)!.settings.arguments
            as PeriodSummaryScreenArguments;
    _today = DateUtils.dateOnly(args.today);
    final selected = DateUtils.dateOnly(args.selectedDay);
    _load(
      DayRange.endingOn(
        selected.isAfter(_today) ? _today : selected,
        PeriodSummaryScreen.initialDays,
      ),
    );
  }

  @override
  void dispose() {
    _summaryBloc.close();
    _exportBloc.close();
    super.dispose();
  }

  void _load(DayRange range) {
    _range = range;
    _summaryBloc.add(LoadPeriodSummaryEvent(range));
  }

  Future<void> _pickRange() async {
    final range = _range!;
    final start = DateUtils.dateOnly(range.start);
    final calendarStart = DateUtils.addDaysToDate(_today, -_calendarDays);
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: DateTimeRange(
        start: start,
        end: DateUtils.dateOnly(range.end),
      ),
      // The first period can start a few days before the calendar does.
      firstDate: start.isBefore(calendarStart) ? start : calendarStart,
      lastDate: _today,
      currentDate: _today,
    );
    if (picked == null || !mounted) return;
    var next = DayRange(picked.start, picked.end);
    if (next.length > PeriodSummaryScreen.maxDays) {
      next = DayRange.endingOn(next.end, PeriodSummaryScreen.maxDays);
      _showSnackBar(
        S
            .of(context)
            .periodSummaryShortenedLabel(
              PeriodSummaryScreen.maxDays,
              _fullDate(context, next.start),
            ),
      );
    }
    setState(() => _load(next));
  }

  void _showSnackBar(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  void _onExportState(BuildContext context, ExportImportState state) {
    if (state is ExportImportSuccess) {
      final fileName = state.savedFileName;
      _showSnackBar(
        fileName == null
            ? S.of(context).exportImportSuccessLabel
            : S.of(context).exportSavedAsLabel(fileName),
      );
    } else if (state is ExportImportError) {
      _showSnackBar(exportImportErrorText(S.of(context), state.reason));
    }
  }

  @override
  Widget build(BuildContext context) {
    final range = _range!;
    return Scaffold(
      appBar: AppBar(
        title: AutoSizeText(
          S.of(context).periodSummaryLabel,
          maxLines: 1,
          minFontSize: 12,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: SafeArea(
        child: BlocListener<ExportImportBloc, ExportImportState>(
          bloc: _exportBloc,
          listener: _onExportState,
          child: BlocBuilder<PeriodSummaryBloc, PeriodSummaryState>(
            bloc: _summaryBloc,
            builder: (context, state) {
              final days = state is PeriodSummaryLoaded
                  ? state.summary.days
                  : const <PeriodDayEntity>[];
              return ListView.builder(
                padding: const EdgeInsets.all(Dimens.spacing16),
                itemCount: days.length + 1,
                itemBuilder: (context, index) => index == 0
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _RangeButton(range: range, onPressed: _pickRange),
                          const SizedBox(height: Dimens.spacing16),
                          switch (state) {
                            PeriodSummaryLoaded() => _header(state.summary),
                            PeriodSummaryFailed() => _LoadError(
                              onRetry: () => _load(range),
                            ),
                            _ => const Center(
                              child: CircularProgressIndicator(),
                            ),
                          },
                        ],
                      )
                    : _DayRow(
                        day: days[index - 1],
                        showYear: range.start.year != range.end.year,
                      ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _header(PeriodSummaryEntity summary) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _TotalsCard(summary: summary),
      if (summary.loggedDays > 0) ...[
        const SizedBox(height: Dimens.spacing16),
        _ExportCard(bloc: _exportBloc, range: summary.range),
      ],
      const SizedBox(height: Dimens.spacing8),
    ],
  );
}

String _fullDate(BuildContext context, DateTime day) => DateFormat.yMMMd(
  Localizations.localeOf(context).toLanguageTag(),
).format(day);

TextStyle? _mutedStyle(BuildContext context) {
  final palette = Theme.of(context).brightness == Brightness.dark
      ? AppPalette.dark
      : AppPalette.light;
  return Theme.of(
    context,
  ).textTheme.bodyMedium?.copyWith(color: palette.textMuted);
}

/// Null when none of the three is shown.
String? _macrosText(
  BuildContext context, {
  required int carbs,
  required int fat,
  required int protein,
}) {
  final l10n = S.of(context);
  final unit = l10n.gramUnit;
  final shown = shownNutrients(context);
  if (!shown.showsAnyMacro) return null;
  return [
    if (shown.carbs) '$carbs $unit ${l10n.carbsLabel}',
    if (shown.fat) '$fat $unit ${l10n.fatLabel}',
    if (shown.protein) '$protein $unit ${l10n.proteinLabel}',
  ].join(' · ');
}

String? _figuresMacrosText(BuildContext context, PeriodFiguresEntity figures) =>
    _macrosText(
      context,
      carbs: figures.carbs.round(),
      fat: figures.fat.round(),
      protein: figures.protein.round(),
    );

class _RangeButton extends StatelessWidget {
  final DayRange range;
  final VoidCallback onPressed;

  const _RangeButton({required this.range, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final start = _fullDate(context, range.start);
    return Semantics(
      identifier: 'period-summary-range',
      container: true,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: const Icon(Icons.date_range_rounded),
        label: Text(
          range.length == 1
              ? start
              : '$start – ${_fullDate(context, range.end)}',
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  final VoidCallback onRetry;

  const _LoadError({required this.onRetry});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(
        S.of(context).periodSummaryLoadErrorLabel,
        textAlign: TextAlign.center,
      ),
      Semantics(
        identifier: 'period-summary-retry',
        child: TextButton(
          onPressed: onRetry,
          child: Text(S.of(context).retryLabel),
        ),
      ),
    ],
  );
}

class _TotalsCard extends StatelessWidget {
  final PeriodSummaryEntity summary;

  const _TotalsCard({required this.summary});

  @override
  Widget build(BuildContext context) {
    final l10n = S.of(context);
    final average = summary.dailyAverage;
    // The sum of the figures as the rows below show them, so they add up;
    // see EnergyDisplay.formatSumWithUnit.
    int sumOf(double Function(PeriodFiguresEntity) value) => summary
        .loggedFigures
        .fold(0, (sum, figures) => sum + value(figures).round());

    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (average != null) ...[
            _Figures(
              title: l10n.sharedMealTotalLabel,
              energy: EnergyDisplay.formatSumWithUnit(
                context,
                summary.loggedFigures.map((figures) => figures.kcal),
              ),
              macros: _macrosText(
                context,
                carbs: sumOf((figures) => figures.carbs),
                fat: sumOf((figures) => figures.fat),
                protein: sumOf((figures) => figures.protein),
              ),
            ),
            const SizedBox(height: Dimens.spacing16),
            _Figures(
              title: l10n.trendsDailyAverageLabel,
              energy: EnergyDisplay.formatWithUnit(context, average.kcal),
              macros: _figuresMacrosText(context, average),
            ),
            const SizedBox(height: Dimens.spacing16),
          ],
          Text(
            [
              l10n.periodSummaryLoggedDaysLabel(
                summary.loggedDays,
                summary.days.length,
              ),
              if (average != null) l10n.periodSummaryAverageNote,
            ].join('\n'),
            style: _mutedStyle(context),
          ),
        ],
      ),
    );
  }
}

class _ExportCard extends StatelessWidget {
  final ExportImportBloc bloc;
  final DayRange range;

  const _ExportCard({required this.bloc, required this.range});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            S.of(context).exportAction,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: Dimens.spacing8),
          Text(
            S.of(context).periodSummaryExportDescription,
            style: _mutedStyle(context),
          ),
          const SizedBox(height: Dimens.spacing8),
          BlocBuilder<ExportImportBloc, ExportImportState>(
            bloc: bloc,
            builder: (context, state) {
              final busy = state is ExportImportLoadingState;
              return Wrap(
                spacing: Dimens.spacing8,
                children: [
                  for (final format in const [
                    ExportFormat.csv,
                    ExportFormat.json,
                  ])
                    Semantics(
                      identifier: 'period-summary-export-${format.name}',
                      child: OutlinedButton(
                        onPressed: busy
                            ? null
                            : () => bloc.add(
                                ExportDataEvent(format: format, range: range),
                              ),
                        child: Text(format.name.toUpperCase()),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _DayRow extends StatelessWidget {
  final PeriodDayEntity day;

  /// For a period that spans two years, where a day and month alone can
  /// stand for two days.
  final bool showYear;

  const _DayRow({required this.day, required this.showYear});

  @override
  Widget build(BuildContext context) {
    final eaten = day.eaten;
    final goal = day.kcalGoal;
    String? energy;
    if (eaten != null) {
      // As on the Diary's day card: "eaten/goal unit".
      energy = goal == null
          ? EnergyDisplay.formatWithUnit(context, eaten.kcal)
          : '${EnergyDisplay.formatValue(context, eaten.kcal)}/'
                '${EnergyDisplay.formatWithUnit(context, goal)}';
    }
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Dimens.spacing4,
        vertical: Dimens.spacing12,
      ),
      child: _Figures(
        title: (showYear ? DateFormat.yMMMEd : DateFormat.MMMEd)(
          Localizations.localeOf(context).toLanguageTag(),
        ).format(day.day),
        energy: energy,
        macros: eaten == null ? null : _figuresMacrosText(context, eaten),
      ),
    );
  }
}

/// A title with its energy beside it, and the macros below. Without
/// [energy] it says that nothing is logged. While calories are hidden
/// (#1312), the energy is left out.
class _Figures extends StatelessWidget {
  final String title;
  final String? energy;
  final String? macros;

  const _Figures({
    required this.title,
    required this.energy,
    required this.macros,
  });

  @override
  Widget build(BuildContext context) {
    final titleStyle = Theme.of(context).textTheme.titleMedium;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Wraps the energy onto its own line when both do not fit, which
          // a large font makes likely.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: Dimens.spacing8,
            children: [
              Text(title, style: titleStyle),
              energy == null
                  ? Text(
                      S.of(context).periodSummaryNotLoggedLabel,
                      style: _mutedStyle(context),
                    )
                  : shownNutrients(context).energy
                  ? Text(energy!, style: titleStyle)
                  : const SizedBox.shrink(),
            ],
          ),
          if (macros != null) Text(macros!, style: _mutedStyle(context)),
        ],
      ),
    );
  }
}
