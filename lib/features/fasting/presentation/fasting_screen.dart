import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:opennutritracker/features/fasting/domain/entity/fasting_plan_entity.dart';
import 'package:opennutritracker/features/fasting/domain/entity/fasting_session_entity.dart';
import 'package:opennutritracker/features/fasting/domain/entity/fasting_stage_entity.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/fasting/presentation/widgets/fasting_body_stages_card.dart';
import 'package:opennutritracker/features/fasting/presentation/widgets/fasting_history_section.dart';
import 'package:opennutritracker/features/fasting/presentation/widgets/fasting_journal_sheet.dart';
import 'package:opennutritracker/features/fasting/presentation/widgets/fasting_plan_picker.dart';
import 'package:opennutritracker/features/fasting/presentation/widgets/fasting_stage_helpers.dart';
import 'package:opennutritracker/features/fasting/presentation/widgets/fasting_warning_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';

class FastingScreen extends StatefulWidget {
  final bool isEmbedded;
  final bool isActiveTab;
  final VoidCallback? onDeclineWarning;

  const FastingScreen({
    super.key,
    this.isEmbedded = false,
    this.isActiveTab = true,
    this.onDeclineWarning,
  });

  @override
  State<FastingScreen> createState() => _FastingScreenState();
}

class _FastingScreenState extends State<FastingScreen> {
  late FastingBloc _bloc;
  String? _selectedPlanId = '16_8';
  int _selectedHours = 16;
  int? _customHours;
  DateTime? _customStartTime;
  bool _warningHandled = false;

  @override
  void initState() {
    super.initState();
    _bloc = locator<FastingBloc>();
    if (widget.isActiveTab) {
      _bloc.add(const FastingLoadRequested());
    }
  }

  @override
  void didUpdateWidget(covariant FastingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActiveTab && widget.isActiveTab) {
      _bloc.add(const FastingLoadRequested());
    }
  }

  @override
  void dispose() {
    _bloc.close();
    super.dispose();
  }

  Future<void> _handleWarning(BuildContext context) async {
    if (_warningHandled) return;
    _warningHandled = true;
    final navigator = Navigator.of(context);
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const FastingWarningDialog(),
    );
    if (!mounted) return;
    if (accepted == true) {
      _bloc.add(const FastingWarningAcknowledged());
    } else if (widget.onDeclineWarning != null) {
      _warningHandled = false;
      widget.onDeclineWarning!();
    } else {
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = S.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final body = BlocConsumer<FastingBloc, FastingState>(
      bloc: _bloc,
      listenWhen: (prev, curr) {
        if (curr is FastingWarningRequired) return true;
        if (curr is FastingActive && prev is! FastingActive) return true;
        if (curr is FastingActive &&
            prev is FastingActive &&
            (curr.session.startedAt != prev.session.startedAt ||
                curr.session.targetDurationMinutes !=
                    prev.session.targetDurationMinutes)) {
          return true;
        }
        if (curr is FastingIdle && prev is! FastingIdle) return true;
        return false;
      },
      listener: (context, state) {
        if (state is FastingWarningRequired) {
          _handleWarning(context);
        }
        if (state is FastingActive) {
          _scheduleCompleteNotification(context, state);
        }
        if (state is FastingIdle) {
          _cancelCompleteNotification();
        }
      },
      builder: (context, state) {
        if (state is FastingInitial || state is FastingWarningRequired) {
          return const Center(child: CircularProgressIndicator());
        }
        if (state is FastingIdle) {
          return _buildIdle(context, l10n, state);
        }
        if (state is FastingActive) {
          return _buildActive(context, l10n, state);
        }
        if (state is FastingCompleted) {
          return _buildCompleted(context, l10n, state);
        }
        return const SizedBox.shrink();
      },
    );
    if (widget.isEmbedded) {
      return body;
    }
    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: AppBar(
        backgroundColor: palette.canvas,
        title: Text(l10n.fastingTitle),
      ),
      body: body,
    );
  }

  Widget _buildIdle(BuildContext context, S l10n, FastingIdle state) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final textTheme = Theme.of(context).textTheme;
    final effectiveHours = _customHours ?? _selectedHours;
    final previewStart = _customStartTime ?? DateTime.now();
    final previewEnd = previewStart.add(Duration(hours: effectiveHours));
    final formattedStart = _customStartTime == null
        ? l10n.fastingStartNow
        : DateFormat.MMMd().add_jm().format(previewStart);
    final formattedEnd = DateFormat.MMMd().add_jm().format(previewEnd);

    final bottomPad = widget.isEmbedded ? 96.0 : Dimens.spacing20;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        Dimens.spacing20,
        Dimens.spacing20,
        Dimens.spacing20,
        bottomPad,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.fastingSubtitle,
            style: textTheme.bodyMedium?.copyWith(color: palette.textMuted),
          ),
          const SizedBox(height: Dimens.spacing20),
          FastingPlanPicker(
            selectedPlanId: _selectedPlanId,
            customHours: _customHours,
            onSelectPlan: (plan) {
              setState(() {
                _selectedPlanId = plan.id;
                _selectedHours = plan.fastHours;
                _customHours = null;
              });
            },
            onSelectCustom: () => _pickCustomHours(context),
          ),
          const SizedBox(height: Dimens.spacing16),
          AppCard(
            padding: const EdgeInsets.symmetric(
              horizontal: Dimens.spacing16,
              vertical: Dimens.spacing12,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${l10n.fastingStartTimeLabel}: $formattedStart',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: palette.textStrong,
                        ),
                      ),
                      const SizedBox(height: Dimens.spacing4),
                      Text(
                        l10n.fastingEndsAtPreview(formattedEnd),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: palette.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Dimens.spacing8),
                Semantics(
                  identifier: 'fasting-idle-edit-start',
                  child: TextButton(
                    onPressed: () async {
                      final picked = await _pickPastDateTime(
                        context,
                        initial: _customStartTime ?? DateTime.now(),
                      );
                      if (picked != null) {
                        setState(() {
                          _customStartTime = picked;
                        });
                      }
                    },
                    child: Text(l10n.fastingEditStartTime),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Dimens.spacing20),
          Center(
            child: Semantics(
              identifier: 'fasting-start',
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  shape: Dimens.shapeM,
                  padding: const EdgeInsets.symmetric(
                    horizontal: Dimens.spacing32,
                    vertical: Dimens.spacing16,
                  ),
                ),
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(l10n.fastingStart),
                onPressed: () {
                  _bloc.add(
                    FastingStartRequested(
                      effectiveHours * 60,
                      startedAt: _customStartTime,
                      planId: _customHours != null ? 'custom' : _selectedPlanId,
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: Dimens.spacing32),
          FastingHistorySection(
            history: state.history,
            totalFasted: state.totalFastedDuration,
            onTapSession: (session) => _editSessionJournal(context, session),
          ),
        ],
      ),
    );
  }

  Widget _buildActive(BuildContext context, S l10n, FastingActive state) {
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final accent = Theme.of(context).colorScheme.primary;
    final elapsed = _formatDuration(state.elapsed);
    final remaining = _formatDuration(state.remaining);
    final progress = state.target.inSeconds == 0
        ? 0.0
        : (state.elapsed.inSeconds / state.target.inSeconds).clamp(0.0, 1.0);
    final stage = state.currentStage;
    final stageColor = FastingUiHelpers.stageColor(stage.type, palette, accent);
    final startStr = DateFormat.MMMd().add_jm().format(state.session.startedAt);
    final endStr = DateFormat.MMMd().add_jm().format(state.targetEndAt);
    final plan = FastingPlanEntity.byId(state.session.planId);

    final bottomPad = widget.isEmbedded ? 96.0 : Dimens.spacing20;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        Dimens.spacing20,
        Dimens.spacing20,
        Dimens.spacing20,
        bottomPad,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: Dimens.spacing16,
                vertical: Dimens.spacing8,
              ),
              decoration: BoxDecoration(
                color: stageColor.withValues(alpha: 0.14),
                borderRadius: Dimens.borderRadiusL,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    FastingUiHelpers.stageIcon(stage.type),
                    size: 16,
                    color: stageColor,
                  ),
                  const SizedBox(width: Dimens.spacing8),
                  Text(
                    FastingUiHelpers.stageTitle(l10n, stage.type),
                    style: textTheme.labelMedium?.copyWith(
                      color: stageColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (plan != null) ...[
                    Text(
                      ' · ${plan.ratioLabel}',
                      style: textTheme.labelMedium?.copyWith(
                        color: palette.textMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: Dimens.spacing20),
          Center(
            child: SizedBox(
              width: 220,
              height: 220,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox.expand(
                    child: CircularProgressIndicator(
                      value: progress,
                      strokeWidth: 12,
                      strokeCap: StrokeCap.round,
                      color: stageColor,
                      backgroundColor: palette.surfaceMuted,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Dimens.spacing24,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            elapsed,
                            style: textTheme.headlineMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: palette.textStrong,
                            ),
                          ),
                          const SizedBox(height: Dimens.spacing4),
                          Text(
                            '${l10n.fastingElapsedLabel} · ${(progress * 100).round()}%',
                            style: textTheme.bodySmall?.copyWith(
                              color: palette.textMuted,
                            ),
                          ),
                          const SizedBox(height: Dimens.spacing4),
                          Text(
                            l10n.fastingRemainingValue(remaining),
                            style: textTheme.labelMedium?.copyWith(
                              color: stageColor,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: Dimens.spacing24),
          AppCard(
            padding: const EdgeInsets.all(Dimens.spacing16),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    identifier: 'fasting-active-edit-start',
                    container: true,
                    child: InkWell(
                      borderRadius: Dimens.borderRadiusS,
                      onTap: () async {
                        final picked = await _pickPastDateTime(
                          context,
                          initial: state.session.startedAt,
                        );
                        if (picked != null) {
                          _bloc.add(FastingStartTimeUpdated(picked));
                        }
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(Dimens.spacing8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    l10n.fastingStartTimeLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.labelSmall?.copyWith(
                                      color: palette.textMuted,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.edit_outlined,
                                  size: 14,
                                  color: palette.textMuted,
                                ),
                              ],
                            ),
                            const SizedBox(height: Dimens.spacing4),
                            AutoSizeText(
                              startStr,
                              maxLines: 1,
                              minFontSize: 11,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: palette.textStrong,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Container(
                  width: Dimens.hairline,
                  height: 36,
                  color: palette.border,
                ),
                Expanded(
                  child: Semantics(
                    identifier: 'fasting-active-edit-target',
                    container: true,
                    child: InkWell(
                      borderRadius: Dimens.borderRadiusS,
                      onTap: () => _editActiveTarget(
                        context,
                        state.session.targetDurationMinutes,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(Dimens.spacing8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    l10n.fastingTargetEndLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.labelSmall?.copyWith(
                                      color: palette.textMuted,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.edit_outlined,
                                  size: 14,
                                  color: palette.textMuted,
                                ),
                              ],
                            ),
                            const SizedBox(height: Dimens.spacing4),
                            AutoSizeText(
                              endStr,
                              maxLines: 1,
                              minFontSize: 11,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: palette.textStrong,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Dimens.spacing16),
          FastingBodyStagesCard(elapsed: state.elapsed),
          const SizedBox(height: Dimens.spacing16),
          FastingMoodCard(
            selectedMood: state.session.mood,
            note: state.session.note,
            onMoodChanged: (mood) {
              _bloc.add(
                FastingJournalUpdated(
                  sessionId: state.session.id,
                  mood: mood,
                  note: state.session.note,
                ),
              );
            },
            onEditNote: () => _editSessionJournal(context, state.session),
          ),
          const SizedBox(height: Dimens.spacing24),
          Semantics(
            identifier: 'fasting-cancel',
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                shape: Dimens.shapeM,
                side: BorderSide(color: palette.border, width: Dimens.hairline),
                padding: const EdgeInsets.symmetric(vertical: Dimens.spacing16),
              ),
              icon: const Icon(Icons.stop_circle_outlined),
              label: Text(l10n.fastingCancel),
              onPressed: () => _confirmCancel(context, l10n),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompleted(BuildContext context, S l10n, FastingCompleted state) {
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final accent = Theme.of(context).colorScheme.primary;
    final duration = state.session.actualDuration.isNegative
        ? state.session.targetDuration
        : state.session.actualDuration;
    final stage = FastingStageEntity.stageForElapsed(duration);

    final bottomPad = widget.isEmbedded ? 96.0 : Dimens.spacing24;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        Dimens.spacing24,
        Dimens.spacing24,
        Dimens.spacing24,
        bottomPad,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: Dimens.spacing16),
          Center(
            child: Container(
              padding: const EdgeInsets.all(Dimens.spacing24),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.check_rounded, size: 64, color: accent),
            ),
          ),
          const SizedBox(height: Dimens.spacing20),
          Text(
            l10n.fastingComplete,
            style: textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: palette.textStrong,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: Dimens.spacing8),
          Text(
            '${FastingUiHelpers.formatShortDuration(l10n, duration)} · ${l10n.fastingStageReached(FastingUiHelpers.stageTitle(l10n, stage.type))}',
            style: textTheme.bodyMedium?.copyWith(color: palette.textMuted),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: Dimens.spacing24),
          FastingMoodCard(
            selectedMood: state.session.mood,
            note: state.session.note,
            onMoodChanged: (mood) {
              _bloc.add(
                FastingJournalUpdated(
                  sessionId: state.session.id,
                  mood: mood,
                  note: state.session.note,
                ),
              );
            },
            onEditNote: () => _editSessionJournal(context, state.session),
          ),
          const SizedBox(height: Dimens.spacing24),
          Center(
            child: Semantics(
              identifier: 'fasting-complete-close',
              child: FilledButton(
                style: FilledButton.styleFrom(
                  shape: Dimens.shapeM,
                  padding: const EdgeInsets.symmetric(
                    horizontal: Dimens.spacing32,
                    vertical: Dimens.spacing16,
                  ),
                ),
                onPressed: () {
                  if (widget.isEmbedded) {
                    _bloc.add(const FastingLoadRequested());
                  } else {
                    Navigator.of(context).pop();
                  }
                },
                child: Text(l10n.dialogCloseLabel),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickCustomHours(BuildContext context) async {
    final result = await _showHoursDialog(
      context,
      initialHours: _customHours ?? _selectedHours,
      title: S.of(context).fastingPresetCustom,
    );
    if (result != null) {
      setState(() {
        _customHours = result;
      });
    }
  }

  Future<void> _editActiveTarget(
    BuildContext context,
    int currentMinutes,
  ) async {
    final result = await _showHoursDialog(
      context,
      initialHours: (currentMinutes / 60).round().clamp(1, 96),
      title: S.of(context).fastingEditTarget,
    );
    if (result != null) {
      _bloc.add(FastingTargetUpdated(result * 60));
    }
  }

  Future<int?> _showHoursDialog(
    BuildContext context, {
    required int initialHours,
    required String title,
  }) async {
    final controller = TextEditingController(text: initialHours.toString());
    return showDialog<int>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          shape: Dimens.shapeL,
          title: Text(title),
          content: TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            autofocus: true,
            decoration: InputDecoration(suffixText: S.of(ctx).hoursLabel),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(S.of(ctx).dialogCancelLabel),
            ),
            Semantics(
              identifier: 'fasting-custom-confirm',
              child: TextButton(
                onPressed: () {
                  final v = int.tryParse(controller.text.trim());
                  if (v != null && v > 0 && v <= 96) {
                    Navigator.of(ctx).pop(v);
                  }
                },
                child: Text(S.of(ctx).dialogOKLabel),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<DateTime?> _pickPastDateTime(
    BuildContext context, {
    required DateTime initial,
  }) async {
    final now = DateTime.now();
    final safeInitial = initial.isAfter(now) ? now : initial;
    final date = await showDatePicker(
      context: context,
      initialDate: safeInitial,
      firstDate: now.subtract(const Duration(days: 7)),
      lastDate: now,
    );
    if (date == null || !context.mounted) return null;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(safeInitial),
    );
    if (time == null) return null;
    final combined = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    return combined.isAfter(now) ? now : combined;
  }

  Future<void> _editSessionJournal(
    BuildContext context,
    FastingSessionEntity session,
  ) async {
    final result = await showFastingJournalDialog(
      context,
      initialMood: session.mood,
      initialNote: session.note,
    );
    if (result != null) {
      _bloc.add(
        FastingJournalUpdated(
          sessionId: session.id,
          mood: result.mood,
          note: result.note,
        ),
      );
    }
  }

  Future<void> _confirmCancel(BuildContext context, S l10n) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: Dimens.shapeL,
        title: Text(l10n.fastingCancelConfirmTitle),
        content: Text(l10n.fastingCancelConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.dialogCancelLabel),
          ),
          Semantics(
            identifier: 'fasting-cancel-confirm',
            child: TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.fastingCancel),
            ),
          ),
        ],
      ),
    );
    if (confirm == true) {
      _bloc.add(const FastingCancelRequested());
    }
  }

  String _formatDuration(Duration d) {
    final h = d.inHours.toString().padLeft(2, '0');
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  Future<void> _scheduleCompleteNotification(
    BuildContext context,
    FastingActive state,
  ) async {
    final notificationService = locator<NotificationService>();
    final permitted = await notificationService.requestPermission();
    if (!permitted) return;
    final when = state.session.startedAt.add(state.session.targetDuration);
    if (!when.isAfter(DateTime.now())) return;
    if (!context.mounted) return;
    final l10n = S.of(context);
    await notificationService.scheduleFastingComplete(
      when: when,
      title: l10n.fastingNotificationCompleteTitle,
      body: l10n.fastingNotificationCompleteBody,
      channelName: l10n.fastingNotificationChannelName,
      channelDescription: l10n.fastingNotificationChannelDescription,
    );
  }

  Future<void> _cancelCompleteNotification() async {
    await locator<NotificationService>().cancelFastingComplete();
  }
}
