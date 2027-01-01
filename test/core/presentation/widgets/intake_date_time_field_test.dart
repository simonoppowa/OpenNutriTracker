import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/intake_date_time_field.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/test_l10n.dart';

/// A config whose "Day starts at" is 04:00.
class _DayStartsAt4 extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async => const ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    dayStartOffsetHours: 4,
  );
}

/// The field over a value it writes back to, on a 24-hour clock so a time
/// reads the same in the chip and in the picker's fields.
Widget _app(ValueNotifier<DateTime> value, {bool compact = false}) =>
    MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
      home: Scaffold(
        body: Center(
          child: ValueListenableBuilder<DateTime>(
            valueListenable: value,
            builder: (context, eatenAt, _) => IntakeDateTimeField(
              value: eatenAt,
              onChanged: (picked) => value.value = picked,
              identifierPrefix: 'test',
              compact: compact,
            ),
          ),
        ),
      ),
    );

Finder _dateButton() => find.bySemanticsIdentifier('test-date');

Finder _timeButton() => find.bySemanticsIdentifier('test-time');

/// Picks [day] of the month the date picker opened on, and confirms.
Future<void> _pickDay(WidgetTester tester, int day) async {
  await tester.tap(_dateButton());
  await tester.pumpAndSettle();
  await tester.tap(
    find.descendant(
      of: find.byType(CalendarDatePicker),
      matching: find.text('$day'),
    ),
  );
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

/// Types [hour]:[minute] into the time picker, and confirms.
Future<void> _pickTime(WidgetTester tester, int hour, int minute) async {
  await tester.tap(_timeButton());
  await tester.pumpAndSettle();
  // The dial is the default; the keyboard icon swaps it for two fields.
  await tester.tap(find.byIcon(Icons.keyboard_outlined));
  await tester.pumpAndSettle();
  final fields = find.descendant(
    of: find.byType(TimePickerDialog),
    matching: find.byType(TextField),
  );
  await tester.enterText(fields.at(0), '$hour');
  await tester.enterText(fields.at(1), '$minute'.padLeft(2, '0'));
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

/// The control that says when a food was eaten. The case it exists for: a
/// chocolate bar eaten at 20:00 on the 12th, typed in at 01:05 on the 13th.
void main() {
  setUp(() {
    DayBoundaryCalc.clock = () => DateTime(2026, 12, 13, 1, 5);
  });

  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    await GetIt.instance.reset();
  });

  group('what it shows', () {
    testWidgets('an entry logged now reads Today and its time', (tester) async {
      await tester.pumpWidget(
        _app(ValueNotifier(DateTime(2026, 12, 13, 1, 4))),
      );
      await tester.pumpAndSettle();

      expect(find.text(l10nEn.intakeDateTodayLabel), findsOneWidget);
      expect(find.text('01:04'), findsOneWidget);
    });

    testWidgets('the day before reads Yesterday', (tester) async {
      await tester.pumpWidget(_app(ValueNotifier(DateTime(2026, 12, 12, 20))));
      await tester.pumpAndSettle();

      expect(find.text(l10nEn.intakeDateYesterdayLabel), findsOneWidget);
      expect(find.text('20:00'), findsOneWidget);
    });

    testWidgets('an older day reads as its date, with the year when it is '
        'another one', (tester) async {
      final value = ValueNotifier(DateTime(2026, 12, 10, 20));
      await tester.pumpWidget(_app(value));
      await tester.pumpAndSettle();
      expect(find.text('Thu, Dec 10'), findsOneWidget);

      value.value = DateTime(2025, 12, 10, 20);
      await tester.pumpAndSettle();
      expect(find.text('Dec 10, 2025'), findsOneWidget);
    });

    testWidgets('a day without a time of day offers to set one', (
      tester,
    ) async {
      // What adding from the Diary stores: the calendar cell, at midnight.
      await tester.pumpWidget(_app(ValueNotifier(DateTime.utc(2026, 12, 12))));
      await tester.pumpAndSettle();

      expect(find.text(l10nEn.intakeDateYesterdayLabel), findsOneWidget);
      expect(find.text(l10nEn.intakeTimeNotSetLabel), findsOneWidget);
    });

    testWidgets('the compact form shows the same two values', (tester) async {
      await tester.pumpWidget(
        _app(ValueNotifier(DateTime(2026, 12, 12, 20)), compact: true),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ActionChip), findsNothing);
      expect(find.text(l10nEn.intakeDateYesterdayLabel), findsOneWidget);
      expect(find.text('20:00'), findsOneWidget);
      expect(_dateButton(), findsOneWidget);
      expect(_timeButton(), findsOneWidget);
    });
  });

  group('picking', () {
    testWidgets('a new date keeps the time of day', (tester) async {
      final value = ValueNotifier(DateTime(2026, 12, 13, 1, 4));
      await tester.pumpWidget(_app(value));
      await tester.pumpAndSettle();

      await _pickDay(tester, 12);

      expect(value.value, DateTime(2026, 12, 12, 1, 4));
      expect(find.text(l10nEn.intakeDateYesterdayLabel), findsOneWidget);
      expect(find.text('01:04'), findsOneWidget);
    });

    testWidgets('a new time keeps the date', (tester) async {
      final value = ValueNotifier(DateTime(2026, 12, 12, 1, 4));
      await tester.pumpWidget(_app(value));
      await tester.pumpAndSettle();

      await _pickTime(tester, 20, 0);

      expect(value.value, DateTime(2026, 12, 12, 20));
      expect(find.text('20:00'), findsOneWidget);
    });

    testWidgets('the compact form opens the same pickers', (tester) async {
      final value = ValueNotifier(DateTime(2026, 12, 13, 1, 4));
      await tester.pumpWidget(_app(value, compact: true));
      await tester.pumpAndSettle();

      await _pickDay(tester, 12);
      await _pickTime(tester, 20, 0);

      expect(value.value, DateTime(2026, 12, 12, 20));
    });

    testWidgets('a new date on a day without a time stays without one', (
      tester,
    ) async {
      final value = ValueNotifier(DateTime.utc(2026, 12, 13));
      await tester.pumpWidget(_app(value));
      await tester.pumpAndSettle();

      await _pickDay(tester, 11);

      expect(DayBoundaryCalc.isDayLabel(value.value), isTrue);
      expect(
        (value.value.year, value.value.month, value.value.day),
        (2026, 12, 11),
      );
      expect(find.text(l10nEn.intakeTimeNotSetLabel), findsOneWidget);
    });

    testWidgets('a time on a day without one puts it on that day', (
      tester,
    ) async {
      final value = ValueNotifier(DateTime.utc(2026, 12, 12));
      await tester.pumpWidget(_app(value));
      await tester.pumpAndSettle();

      await _pickTime(tester, 20, 0);

      expect(value.value, DateTime(2026, 12, 12, 20));
    });

    testWidgets('midnight is a time like any other', (tester) async {
      // Stored a millisecond late: a bare midnight means "no time".
      final value = ValueNotifier(DateTime(2026, 12, 12, 20));
      await tester.pumpWidget(_app(value));
      await tester.pumpAndSettle();

      await _pickTime(tester, 0, 0);

      expect(DayBoundaryCalc.isDayLabel(value.value), isFalse);
      expect(find.text('00:00'), findsOneWidget);
      expect(find.text(l10nEn.intakeTimeNotSetLabel), findsNothing);
      expect(find.text(l10nEn.intakeDateYesterdayLabel), findsOneWidget);
    });

    testWidgets('cancelling a picker changes nothing', (tester) async {
      final start = DateTime(2026, 12, 13, 1, 4);
      final value = ValueNotifier(start);
      await tester.pumpWidget(_app(value));
      await tester.pumpAndSettle();

      await tester.tap(_dateButton());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(_timeButton());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(value.value, start);
    });
  });

  for (final (what, button) in [('date', _dateButton), ('time', _timeButton)]) {
    testWidgets('a $what picked after the field has gone changes nothing', (
      tester,
    ) async {
      final start = DateTime(2026, 12, 13, 1, 4);
      final picked = <DateTime>[];
      final shown = ValueNotifier(true);
      addTearDown(shown.dispose);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: shown,
              builder: (_, isShown, _) => isShown
                  ? IntakeDateTimeField(
                      value: start,
                      onChanged: picked.add,
                      identifierPrefix: 'test',
                    )
                  : const SizedBox(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(button());
      await tester.pumpAndSettle();
      if (what == 'date') await tester.tap(find.text('10'));
      shown.value = false;
      await tester.pump();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(picked, isEmpty);
    });
  }

  group('with "Day starts at" 04:00', () {
    setUp(() {
      GetIt.instance.registerSingleton<GetConfigUsecase>(_DayStartsAt4());
    });

    testWidgets('the date is the day the Diary lists the entry under', (
      tester,
    ) async {
      // 01:04 on the 13th is still the diary's 12th, and so is "now".
      await tester.pumpWidget(
        _app(ValueNotifier(DateTime(2026, 12, 13, 1, 4))),
      );
      await tester.pumpAndSettle();

      expect(find.text(l10nEn.intakeDateTodayLabel), findsOneWidget);
      expect(find.text('01:04'), findsOneWidget);
    });

    testWidgets('a time after the boundary goes back to the day\'s own date', (
      tester,
    ) async {
      final value = ValueNotifier(DateTime(2026, 12, 13, 1, 4));
      await tester.pumpWidget(_app(value));
      await tester.pumpAndSettle();

      await _pickTime(tester, 20, 0);

      // The diary's 12th at 20:00 is the 12th, not the 13th.
      expect(value.value, DateTime(2026, 12, 12, 20));
      expect(find.text(l10nEn.intakeDateTodayLabel), findsOneWidget);
    });

    testWidgets('a new date keeps a small-hours time in that day\'s night', (
      tester,
    ) async {
      final value = ValueNotifier(DateTime(2026, 12, 13, 1, 4));
      await tester.pumpWidget(_app(value));
      await tester.pumpAndSettle();

      // The picker opens on the diary's 12th; the 10th is two days back.
      await _pickDay(tester, 10);

      expect(value.value, DateTime(2026, 12, 11, 1, 4));
      expect(find.text('Thu, Dec 10'), findsOneWidget);
    });
  });
}
