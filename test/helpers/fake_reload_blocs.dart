import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/daily_reminder_scheduler.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';

/// Stand-ins for the screen-persistent Diary, CalendarDay and Trends blocs
/// and for the daily reminder that only record what they are sent. Every
/// event lands in one shared [log] (as its runtime type name) so a test can
/// also assert that the reload came after the write it depends on.
class ReloadRecorder {
  final List<String> log;

  ReloadRecorder([List<String>? log]) : log = log ?? <String>[];

  bool get diaryReloaded => log.contains('LoadDiaryYearEvent');

  bool get calendarDayReloaded => log.contains('RefreshCalendarDayEvent');

  bool get trendsReloaded => log.contains('RefreshTrendsEvent');

  bool get reminderChecked => log.contains('foodChanged');

  /// Registers the recording fakes in the locator. Pair with
  /// `locator.reset()` in tearDown.
  void register() {
    locator.registerSingleton<DiaryBloc>(_RecordingDiaryBloc(log));
    locator.registerSingleton<CalendarDayBloc>(_RecordingCalendarDayBloc(log));
    locator.registerSingleton<TrendsBloc>(_RecordingTrendsBloc(log));
    locator.registerSingleton<DailyReminderScheduler>(_RecordingReminder(log));
  }

  /// Registers a recording Home too, for code that reloads it through the
  /// locator rather than through a bloc it was handed.
  void registerHome() =>
      locator.registerSingleton<HomeBloc>(_RecordingHomeBloc(log));
}

class _RecordingHomeBloc extends Fake implements HomeBloc {
  final List<String> _log;

  _RecordingHomeBloc(this._log);

  @override
  void add(HomeEvent event) => _log.add(event.runtimeType.toString());
}

class _RecordingDiaryBloc extends Fake implements DiaryBloc {
  final List<String> _log;

  _RecordingDiaryBloc(this._log);

  @override
  void add(DiaryEvent event) => _log.add(event.runtimeType.toString());
}

class _RecordingCalendarDayBloc extends Fake implements CalendarDayBloc {
  final List<String> _log;

  _RecordingCalendarDayBloc(this._log);

  @override
  void add(CalendarDayEvent event) => _log.add(event.runtimeType.toString());
}

class _RecordingTrendsBloc extends Fake implements TrendsBloc {
  final List<String> _log;

  _RecordingTrendsBloc(this._log);

  @override
  void add(TrendsEvent event) => _log.add(event.runtimeType.toString());
}

class _RecordingReminder extends Fake implements DailyReminderScheduler {
  final List<String> _log;

  _RecordingReminder(this._log);

  @override
  void foodChanged() => _log.add('foodChanged');
}
