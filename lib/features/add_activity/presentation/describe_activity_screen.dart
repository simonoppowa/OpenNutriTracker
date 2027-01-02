import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/error_dialog.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/navigation_predicates.dart';
import 'package:opennutritracker/core/utils/reload_diary_and_trends.dart';
import 'package:opennutritracker/features/add_activity/domain/usecase/log_described_activities_usecase.dart';
import 'package:opennutritracker/features/add_activity/domain/usecase/read_activity_text_usecase.dart';
import 'package:opennutritracker/features/add_activity/presentation/activity_ai_consent_screen.dart';
import 'package:opennutritracker/features/add_activity/presentation/bloc/describe_activity_bloc.dart';
import 'package:opennutritracker/features/add_activity/presentation/widgets/activity_ai_panel.dart';
import 'package:opennutritracker/features/add_activity/presentation/widgets/activity_picker_sheet.dart';
import 'package:opennutritracker/features/add_activity/presentation/widgets/described_activity_card.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

class DescribeActivityScreenArguments {
  final String text;
  final DateTime day;

  const DescribeActivityScreenArguments({
    required this.text,
    required this.day,
  });
}

/// Where the activities typed on the add-activity screen are checked,
/// completed and logged (#1757). Nothing is written before that.
class DescribeActivityScreen extends StatefulWidget {
  const DescribeActivityScreen({super.key});

  @override
  State<DescribeActivityScreen> createState() => _DescribeActivityScreenState();
}

class _DescribeActivityScreenState extends State<DescribeActivityScreen> {
  final _bloc = locator<DescribeActivityBloc>();
  final _scroll = ScrollController();
  DescribeActivityScreenArguments? _args;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Once: a later call (rotation, keyboard) must not discard the review.
    if (_args != null) return;
    _args =
        ModalRoute.of(context)!.settings.arguments
            as DescribeActivityScreenArguments;
    _read();
  }

  @override
  void dispose() {
    _bloc.close();
    _scroll.dispose();
    super.dispose();
  }

  void _read() {
    final s = S.of(context);
    _bloc.add(
      ReadDescriptionEvent(
        text: _args!.text,
        nameOf: (activity) => activity.getName(context),
        descriptionOf: (activity) => activity.getDescription(context),
        minuteLabels: [
          s.minuteShortLabel,
          s.settingsDayStartMinutesPickerLabel,
        ],
        hourLabels: [
          s.hourShortLabel,
          s.hoursLabel,
          s.settingsDayStartHoursPickerLabel,
        ],
      ),
    );
  }

  Future<void> _chooseActivity(
    DescribeActivityReviewState state,
    DescribedActivityRow row,
  ) async {
    final chosen = await showModalBottomSheet<PhysicalActivityEntity>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => ActivityPickerSheet(
        activities: state.activities,
        first: row.candidates,
      ),
    );
    if (chosen == null || !mounted) return;
    _bloc.add(ChooseRowActivityEvent(row.id, chosen));
  }

  Future<void> _readWithAi(DescribeActivityReviewState state) async {
    FocusScope.of(context).unfocus();
    final destination = state.ai!.destination;
    // A text too long to send is refused without asking for an agreement.
    if (destination.hasAgreed ||
        state.textForAi.length > maxAiActivityTextLength) {
      _startAi(const ReadWithAiEvent());
      return;
    }
    final hasAgreed = await ActivityAiConsentScreen.show(context, destination);
    if (hasAgreed && mounted) {
      _startAi(const ReadWithAiEvent(hasJustAgreed: true));
    }
  }

  /// The wait, the reason of a failure and Undo all stand above the rows.
  /// With large text the button can be tapped with them scrolled away.
  void _startAi(ReadWithAiEvent event) {
    _bloc.add(event);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _onSaveFinished(DescribeActivityReviewState state) {
    final s = S.of(context);
    final saved = state.rows.where((row) => row.isSaved);
    if (saved.isNotEmpty) {
      locator<HomeBloc>().add(const LoadItemsEvent());
      reloadDiaryAndTrends();
    }

    // The page says what is saved and what is not. A snack bar would lie
    // over the button that retries.
    if (state.unsavedRows.isNotEmpty) return;
    final goalIsOff = saved.any(
      (row) => row.outcome == ActivityLogOutcome.savedWithoutGoal,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          goalIsOff
              ? s.describeActivitySavedWithoutGoalLabel
              : s.quickAddActivityAddedSnack,
        ),
      ),
    );
    Navigator.of(
      context,
    ).popUntil(namedRouteOrFirst(NavigationOptions.mainRoute));
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    return BlocConsumer<DescribeActivityBloc, DescribeActivityState>(
      bloc: _bloc,
      listenWhen: (before, after) =>
          before is DescribeActivityReviewState &&
          after is DescribeActivityReviewState &&
          !after.isSaving &&
          (before.isSaving ||
              // The last row that failed was removed: nothing is left to do.
              (before.unsavedRows.isNotEmpty &&
                  after.unsavedRows.isEmpty &&
                  after.rows.isNotEmpty)),
      listener: (context, state) =>
          _onSaveFinished(state as DescribeActivityReviewState),
      builder: (context, state) => PopScope<Object?>(
        // Leaving mid-save would hide which rows failed, and leaving after a
        // partial save has to tell the add-activity screen about it.
        canPop:
            state is! DescribeActivityReviewState ||
            (!state.isSaving && !state.rows.any((row) => row.isSaved)),
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (state is DescribeActivityReviewState && state.isSaving) return;
          Navigator.of(context).pop(true);
        },
        child: Scaffold(
          backgroundColor: palette.canvas,
          appBar: AppBar(
            backgroundColor: palette.canvas,
            title: Text(
              S.of(context).bulkAddReviewTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          body: SafeArea(
            child: switch (state) {
              DescribeActivityReviewState() => _buildReview(context, state),
              DescribeActivityFailedState() => Center(
                child: ErrorDialog(
                  errorText: S.of(context).errorLoadingActivities,
                  retryIdentifier: 'describe-activity-retry',
                  onRefreshPressed: _read,
                ),
              ),
              _ => const Center(child: CircularProgressIndicator()),
            },
          ),
        ),
      ),
    );
  }

  Widget _buildReview(BuildContext context, DescribeActivityReviewState state) {
    final s = S.of(context);
    final unsaved = state.unsavedRows;
    return Column(
      children: [
        Expanded(
          child: Semantics(
            identifier: 'describe-activity-list',
            container: true,
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.all(Dimens.spacing16),
              itemCount: state.rows.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return ActivityAiPanel(
                    state: state,
                    onRead: () => _readWithAi(state),
                    onCancel: () => _bloc.add(const CancelAiEvent()),
                    onUndo: () => _bloc.add(const UndoAiEvent()),
                  );
                }
                final row = state.rows[index - 1];
                return DescribedActivityCard(
                  key: ValueKey(row.id),
                  row: row,
                  burnedKcal: state.burnedKcal(row),
                  enabled: !state.isBusy,
                  onChooseActivity: () => _chooseActivity(state, row),
                  onMinutesChanged: (text) =>
                      _bloc.add(ChangeRowMinutesEvent(row.id, text)),
                  onRemove: () => _bloc.add(RemoveRowEvent(row.id)),
                );
              },
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(Dimens.spacing16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (unsaved.any((r) => r.outcome == ActivityLogOutcome.failed))
                Padding(
                  padding: const EdgeInsets.only(bottom: Dimens.spacing8),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      s.describeActivityPartlySavedLabel(
                        state.rows.length - unsaved.length,
                        state.rows.length,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              if (unsaved.any((row) => !row.isComplete))
                Padding(
                  padding: const EdgeInsets.only(bottom: Dimens.spacing8),
                  child: Text(
                    s.describeActivityOpenRowsLabel,
                    textAlign: TextAlign.center,
                  ),
                ),
              Semantics(
                identifier: 'describe-activity-submit',
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    shape: Dimens.shapeM,
                    padding: const EdgeInsets.symmetric(
                      vertical: Dimens.spacing16,
                    ),
                  ),
                  onPressed: state.canSave
                      ? () => _bloc.add(SaveRowsEvent(_args!.day))
                      : null,
                  child: state.isSaving
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          unsaved.isEmpty
                              ? s.bulkAddNothingToLogLabel
                              : s.bulkAddSubmitLabel(unsaved.length),
                        ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
