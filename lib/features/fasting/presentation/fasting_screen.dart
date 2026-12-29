import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:opennutritracker/features/fasting/data/repository/fasting_repository.dart';
import 'package:opennutritracker/features/fasting/domain/fasting_end_time.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/fasting/presentation/widgets/fasting_warning_dialog.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Preset fasting windows offered in the UI. Kept here rather than in the
/// bloc because they are purely a presentation concern — the data layer only
/// cares about target minutes, not which preset the minutes came from.
const List<int> _presetHours = [13, 16, 18, 20, 36];

/// The whole hours a custom fast can last.
const int _minCustomHours = 1;
const int _maxCustomHours = 96;

class FastingScreen extends StatefulWidget {
  /// The clock the end time is worked out from; replaced in tests.
  final DateTime Function() now;

  const FastingScreen({super.key, this.now = DateTime.now});

  @override
  State<FastingScreen> createState() => _FastingScreenState();
}

class _FastingScreenState extends State<FastingScreen> {
  late FastingBloc _bloc;
  int _selectedHours = 16;
  int? _customHours;

  /// Set when the fast is chosen by the time it ends; the hours above are
  /// ignored until one of their chips is picked again.
  DateTime? _endTime;
  Timer? _clockRefresh;
  late final AppLifecycleListener _resumeListener;
  bool _warningHandled = false;

  /// Set by the Start button, so that only a fast started here, and not one
  /// already running when the screen opens, reports blocked notifications.
  bool _justStarted = false;

  /// Whether the running fast has no alarm because notifications are blocked.
  bool _alarmRefused = false;

  @override
  void initState() {
    super.initState();
    _bloc = locator<FastingBloc>();
    _bloc.add(const FastingLoadRequested());
    // The end time and duration on the idle view move with the clock.
    _clockRefresh = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _refreshIdleView(),
    );
    _resumeListener = AppLifecycleListener(
      onResume: () {
        _refreshIdleView();
        _retryRefusedAlarm();
      },
    );
  }

  void _refreshIdleView() {
    if (_bloc.state is FastingIdle) setState(() {});
  }

  @override
  void dispose() {
    _clockRefresh?.cancel();
    _resumeListener.dispose();
    _bloc.close();
    // Home's fasting chip reloads with Home, so it drops or picks up the
    // session started or ended here (#1636).
    if (locator.isRegistered<HomeBloc>()) {
      locator<HomeBloc>().add(const LoadItemsEvent());
    }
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
    } else {
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = S.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: AppBar(
        backgroundColor: palette.canvas,
        title: Text(l10n.fastingTitle),
      ),
      body: BlocConsumer<FastingBloc, FastingState>(
        bloc: _bloc,
        listenWhen: (prev, curr) {
          // Schedule on enter-Active; cancel on enter-Idle (user ended the
          // fast). FastingCompleted intentionally not listened for here —
          // the OS-scheduled alarm is firing at exactly that moment.
          if (curr is FastingWarningRequired) return true;
          if (curr is FastingActive && prev is! FastingActive) return true;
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
            return _buildIdle(context, l10n);
          }
          if (state is FastingActive) {
            return _buildActive(context, l10n, state);
          }
          if (state is FastingCompleted) {
            // Centred while it fits, scrolling once a large font needs more.
            return LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: _buildCompleted(context, l10n),
                ),
              ),
            );
          }
          return const SizedBox.shrink();
        },
      ),
    );
  }

  int _selectedMinutes(DateTime now) {
    final endTime = _endTime;
    return endTime == null
        ? (_customHours ?? _selectedHours) * 60
        : FastingEndTime.minutesUntil(endTime, now: now);
  }

  Widget _buildIdle(BuildContext context, S l10n) {
    final now = widget.now();
    final minutes = _selectedMinutes(now);
    final endTime = _endTime ?? now.add(Duration(minutes: minutes));
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final textTheme = Theme.of(context).textTheme;
    return SingleChildScrollView(
      key: const ValueKey('fasting-idle'),
      padding: EdgeInsets.fromLTRB(
        Dimens.spacing20,
        Dimens.spacing20,
        Dimens.spacing20,
        Dimens.spacing20 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.fastingSubtitle,
            style: textTheme.bodyMedium?.copyWith(color: palette.textMuted),
          ),
          const SizedBox(height: Dimens.spacing24),
          AppCard(
            width: double.infinity,
            padding: const EdgeInsets.all(Dimens.spacing20),
            child: Wrap(
              spacing: Dimens.spacing8,
              runSpacing: Dimens.spacing8,
              children: [
                for (final h in _presetHours)
                  Semantics(
                    identifier: 'fasting-preset-${h}h',
                    child: ChoiceChip(
                      label: Text('${h}h'),
                      selected:
                          _selectedHours == h &&
                          _customHours == null &&
                          _endTime == null,
                      onSelected: (_) {
                        setState(() {
                          _selectedHours = h;
                          _customHours = null;
                          _endTime = null;
                        });
                      },
                    ),
                  ),
                Semantics(
                  identifier: 'fasting-preset-custom',
                  child: ChoiceChip(
                    label: Text(
                      _customHours == null
                          ? l10n.fastingPresetCustom
                          : '${_customHours}h',
                    ),
                    selected: _customHours != null && _endTime == null,
                    onSelected: (_) => _pickCustomHours(context),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Dimens.spacing12),
          AppCard(
            child: Semantics(
              identifier: 'fasting-end-time',
              child: ListTile(
                leading: const Icon(Icons.schedule_rounded),
                title: Text(
                  l10n.fastingEndTimeLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  minutes > 0
                      ? '${_formatEndTime(context, endTime)} · '
                            '${_formatHoursMinutes(minutes)}'
                      : l10n.fastingEndTimePassed,
                ),
                trailing: const Icon(Icons.edit_rounded, size: 18),
                selected: _endTime != null,
                onTap: () => _pickEndTime(context, endTime),
              ),
            ),
          ),
          const SizedBox(height: Dimens.spacing32),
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
                onPressed: minutes > 0 ? _start : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _start() {
    // Read the clock again: the view can be up to one refresh old.
    final minutes = _selectedMinutes(widget.now());
    if (minutes > 0) {
      _justStarted = true;
      _bloc.add(FastingStartRequested(minutes));
    } else {
      setState(() {});
    }
  }

  Future<void> _pickEndTime(BuildContext context, DateTime current) async {
    // The time is meant as seen when the picker opened. One that passes before
    // it is confirmed has passed, and does not become a fast of a day.
    final now = widget.now();
    final shown = TimeOfDay.fromDateTime(current);
    final picked = await showTimePicker(context: context, initialTime: shown);
    if (picked == null || !mounted) return;
    // The minute the row shows; subtracting keeps it exact in an hour that a
    // daylight-saving change repeats.
    final shownEnd = current.subtract(
      Duration(
        seconds: current.second,
        milliseconds: current.millisecond,
        microseconds: current.microsecond,
      ),
    );
    setState(() {
      // The picker knows no day. Confirming the time as shown keeps its day,
      // so a 36h fast does not turn into a 12h one.
      _endTime = picked == shown && shownEnd.isAfter(now)
          ? shownEnd
          : FastingEndTime.next(now, picked.hour, picked.minute);
    });
  }

  /// Names the weekday too, since a fast can end up to four days ahead.
  String _formatEndTime(BuildContext context, DateTime endTime) {
    final weekday = DateFormat.EEEE(
      Localizations.localeOf(context).toString(),
    ).format(endTime);
    final time = TimeOfDay.fromDateTime(endTime).format(context);
    return '$weekday, $time';
  }

  /// Same form as the preset chips: "16h", not "16h 0m".
  String _formatHoursMinutes(int minutes) {
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (h == 0) return '${m}m';
    if (m == 0) return '${h}h';
    return '${h}h ${m}m';
  }

  Future<void> _pickCustomHours(BuildContext context) async {
    final controller = TextEditingController(
      text: (_customHours ?? _selectedHours).toString(),
    );
    final refused = ValueNotifier(false);
    final fieldKey = GlobalKey();
    final result = await showDialog<int>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          shape: Dimens.shapeL,
          scrollable: true,
          title: Text(S.of(ctx).fastingPresetCustom),
          content: ValueListenableBuilder(
            valueListenable: refused,
            builder: (ctx, isRefused, _) => TextField(
              key: fieldKey,
              controller: controller,
              keyboardType: TextInputType.number,
              autofocus: true,
              onChanged: (_) => refused.value = false,
              decoration: InputDecoration(
                suffixText: S.of(ctx).hoursLabel,
                errorText: isRefused
                    ? S
                          .of(ctx)
                          .fastingCustomHoursInvalid(
                            _minCustomHours,
                            _maxCustomHours,
                          )
                    : null,
                errorMaxLines: 5,
              ),
            ),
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
                  if (v != null &&
                      v >= _minCustomHours &&
                      v <= _maxCustomHours) {
                    Navigator.of(ctx).pop(v);
                  } else {
                    refused.value = true;
                    // On a small phone with a large font, the message can lie
                    // below the visible part of the dialog.
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      final field = fieldKey.currentContext;
                      if (field == null) return;
                      Scrollable.ensureVisible(
                        field,
                        alignmentPolicy:
                            ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
                      );
                    });
                  }
                },
                child: Text(S.of(ctx).dialogOKLabel),
              ),
            ),
          ],
        );
      },
    );
    if (result != null) {
      setState(() {
        _customHours = result;
        _endTime = null;
      });
    }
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
    return SingleChildScrollView(
      // Its own key, so that a started fast does not open scrolled down.
      key: const ValueKey('fasting-active'),
      padding: EdgeInsets.fromLTRB(
        Dimens.spacing24,
        Dimens.spacing24,
        Dimens.spacing24,
        Dimens.spacing24 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: Dimens.spacing24),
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
                      color: accent,
                      backgroundColor: palette.surfaceMuted,
                    ),
                  ),
                  // The ring is a fixed 220px, but the time text scales with
                  // the user's font setting. Scale the centre content down to
                  // fit so a large font never overflows the ring.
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
                            l10n.fastingElapsedLabel,
                            style: textTheme.bodySmall?.copyWith(
                              color: palette.textMuted,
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
            padding: const EdgeInsets.all(Dimens.spacing20),
            child: Column(
              children: [
                Text(
                  l10n.fastingRemainingValue(remaining),
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: Dimens.spacing4),
                Text(
                  l10n.fastingTargetValue(_formatDuration(state.target)),
                  style: textTheme.bodyMedium?.copyWith(
                    color: palette.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Dimens.spacing32),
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

  Widget _buildCompleted(BuildContext context, S l10n) {
    final textTheme = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final accent = Theme.of(context).colorScheme.primary;
    return Padding(
      // The navigation bar's height above as well as below: the content can
      // scroll clear of the bar, and its centre stays where it was.
      padding: EdgeInsets.symmetric(
        horizontal: Dimens.spacing24,
        vertical: Dimens.spacing24 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(Dimens.spacing24),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.check_rounded, size: 64, color: accent),
          ),
          // Full width, so that the column is centred on the screen.
          const SizedBox(width: double.infinity, height: Dimens.spacing24),
          Text(
            l10n.fastingComplete,
            style: textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: palette.textStrong,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: Dimens.spacing32),
          Semantics(
            identifier: 'fasting-complete-close',
            child: FilledButton(
              style: FilledButton.styleFrom(
                shape: Dimens.shapeM,
                padding: const EdgeInsets.symmetric(
                  horizontal: Dimens.spacing32,
                  vertical: Dimens.spacing16,
                ),
              ),
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.dialogCloseLabel),
            ),
          ),
        ],
      ),
    );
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
    final justStarted = _justStarted;
    _justStarted = false;
    final permitted = await notificationService.requestPermission();
    // Only a refusal that can be read counts, so that coming back never asks
    // for the permission again.
    _alarmRefused =
        !permitted && await notificationService.areNotificationsBlocked();
    if (!permitted) {
      if (justStarted && _alarmRefused && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(S.of(context).notificationsPermissionDeniedSnack),
          ),
        );
      }
      return;
    }
    final when = state.session.startedAt.add(state.session.targetDuration);
    if (!when.isAfter(DateTime.now())) return;
    if (!context.mounted) return;
    final l10n = S.of(context);
    await notificationService.scheduleFastingComplete(
      sessionId: state.session.id,
      when: when,
      title: l10n.fastingNotificationCompleteTitle,
      body: l10n.fastingNotificationCompleteBody,
      channelName: l10n.fastingNotificationChannelName,
      channelDescription: l10n.fastingNotificationChannelDescription,
    );
  }

  /// Sets the alarm once the user has allowed notifications in the phone
  /// settings and comes back.
  Future<void> _retryRefusedAlarm() async {
    if (!_alarmRefused) return;
    if (await locator<NotificationService>().areNotificationsBlocked()) return;
    final state = _bloc.state;
    if (!mounted || state is! FastingActive) return;
    await _scheduleCompleteNotification(context, state);
  }

  /// Runs whenever the active profile has no fast, so also when the screen is
  /// merely opened. The app has a single fasting alarm: one set for another
  /// profile's fast is left alone.
  Future<void> _cancelCompleteNotification() async {
    try {
      final sessions = await locator<FastingRepository>().allSessions();
      await locator<NotificationService>().cancelFastingCompleteOf({
        for (final session in sessions) session.id,
      });
    } catch (error, stackTrace) {
      Logger(
        'FastingScreen',
      ).warning('Could not cancel the fasting alarm', error, stackTrace);
    }
  }
}
