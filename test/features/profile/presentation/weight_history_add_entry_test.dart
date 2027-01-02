import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/profile/presentation/weight_history_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/fake_reload_blocs.dart';
import '../../../helpers/test_l10n.dart';

/// The weight log. [onAdd] runs before an entry is stored, so a test can let
/// the write fail or wait; [failAfterStoring] fails it once it is stored.
class _FakeLog extends Fake
    implements GetWeightLogUsecase, AddWeightLogUsecase {
  final entries = <WeightLogEntity>[];
  int attempts = 0;
  Future<void> Function()? onAdd;
  bool failAfterStoring = false;

  @override
  Future<List<WeightLogEntity>> getAllEntries() async => List.of(entries);

  @override
  Future<void> addEntry(WeightLogEntity entry) async {
    attempts++;
    await onAdd?.call();
    entries.add(entry);
    if (failAfterStoring) throw Exception('profile not written');
  }
}

class _FakeGetUser extends Fake implements GetUserUsecase {
  _FakeGetUser(this.weightKG);

  final double? weightKG;

  @override
  Future<UserEntity> getUserData() async =>
      UserEntity.withoutBodyData()..weightKG = weightKG;
}

class _FakeDelete extends Fake implements DeleteWeightLogUsecase {}

class _FakeConfigRepository extends Fake implements ConfigRepository {
  _FakeConfigRepository(this.unit);

  final BodyWeightUnit unit;

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    false,
    false,
    false,
    AppThemeEntity.system,
    bodyWeightUnit: unit,
  );
}

final _dialog = find.byType(AlertDialog);
final _ok = find.widgetWithText(TextButton, l10nEn.dialogOKLabel);
final _cancel = find.widgetWithText(TextButton, l10nEn.dialogCancelLabel);
final _weightError = find.text(l10nEn.onboardingWrongWeightLabel);
final _saveError = find.text(l10nEn.infoIntakeNotSavedLabel);
final _note = find.widgetWithText(TextField, l10nEn.weightHistoryNoteLabel);

Finder _field(String name) => find.descendant(
  of: find.bySemanticsIdentifier('weight-history-$name-input'),
  matching: find.byType(TextField),
);

/// Opens Add entry on a log without readings, so it starts from [profileKg].
Future<_FakeLog> _open(
  WidgetTester tester, {
  BodyWeightUnit unit = BodyWeightUnit.kg,
  double? profileKg = 70,
}) async {
  final log = _FakeLog();
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: S.supportedLocales,
      home: WeightHistoryScreen(
        getUsecase: log,
        addUsecase: log,
        deleteUsecase: _FakeDelete(),
        getUserUsecase: _FakeGetUser(profileKg),
        configRepository: _FakeConfigRepository(unit),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.bySemanticsIdentifier('weight-history-add'));
  await tester.pumpAndSettle();
  return log;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Picks the first of last month, a day that is never today.
Future<DateTime> _pickDate(WidgetTester tester) async {
  await _tap(tester, find.byIcon(Icons.event_outlined));
  await _tap(tester, find.byIcon(Icons.chevron_left));
  await _tap(tester, find.text('1'));
  await _tap(
    tester,
    find.descendant(
      of: find.byType(DatePickerDialog),
      matching: find.text('OK'),
    ),
  );
  final now = DateTime.now();
  return DateTime(now.year, now.month - 1, 1);
}

void main() {
  setUp(() => ReloadRecorder().register());
  tearDown(locator.reset);

  final invalid = <(String, BodyWeightUnit, Map<String, String>)>[
    ('empty kg', BodyWeightUnit.kg, {'weight': ''}),
    ('zero kg', BodyWeightUnit.kg, {'weight': '0'}),
    ('too low kg', BodyWeightUnit.kg, {'weight': '1.9'}),
    ('too high kg', BodyWeightUnit.kg, {'weight': '640.1'}),
    ('empty lb', BodyWeightUnit.lb, {'weight': ''}),
    ('zero lb', BodyWeightUnit.lb, {'weight': '0'}),
    ('too low lb', BodyWeightUnit.lb, {'weight': '4.3'}),
    ('too high lb', BodyWeightUnit.lb, {'weight': '1411.1'}),
    ('empty st', BodyWeightUnit.st, {'stones': '', 'pounds': ''}),
    ('st without pounds', BodyWeightUnit.st, {'pounds': ''}),
    ('zero st', BodyWeightUnit.st, {'stones': '0', 'pounds': '0'}),
    ('too low st', BodyWeightUnit.st, {'stones': '0', 'pounds': '4.3'}),
    ('too high st', BodyWeightUnit.st, {'stones': '100', 'pounds': '11'}),
  ];
  final corrected = {
    BodyWeightUnit.kg: ({'weight': '72,5'}, 72.5),
    BodyWeightUnit.lb: ({'weight': '150'}, 68.04),
    BodyWeightUnit.st: ({'stones': '11', 'pounds': '5.2'}, 72.21),
  };

  for (final (name, unit, input) in invalid) {
    testWidgets('$name: says so, keeps date and note, and saves once '
        'corrected', (tester) async {
      final log = await _open(tester, unit: unit);
      expect(_weightError, findsNothing);
      final date = await _pickDate(tester);
      await tester.enterText(_note, 'after breakfast');

      for (final MapEntry(:key, :value) in input.entries) {
        await tester.enterText(_field(key), value);
      }
      await tester.pumpAndSettle();
      await _tap(tester, _ok);

      expect(_dialog, findsOneWidget);
      expect(_weightError, findsOneWidget);
      expect(tester.widget<TextButton>(_ok).onPressed, isNull);
      expect(log.attempts, 0);
      for (final MapEntry(:key, :value) in input.entries) {
        expect(tester.widget<TextField>(_field(key)).controller!.text, value);
      }
      expect(find.text('after breakfast'), findsOneWidget);
      expect(
        find.descendant(
          of: _dialog,
          matching: find.text(DateFormat.yMMMd('en').format(date)),
        ),
        findsOneWidget,
      );

      final (texts, kg) = corrected[unit]!;
      for (final MapEntry(:key, :value) in texts.entries) {
        await tester.enterText(_field(key), value);
      }
      await tester.pumpAndSettle();
      expect(_weightError, findsNothing);
      await _tap(tester, _ok);

      expect(_dialog, findsNothing);
      expect(log.entries.single.weightKg, closeTo(kg, 0.01));
      expect(log.entries.single.date, date);
      expect(log.entries.single.note, 'after breakfast');
    });
  }

  for (final unit in BodyWeightUnit.values) {
    testWidgets('${unit.name}: OK saves the suggested weight unchanged', (
      tester,
    ) async {
      final log = await _open(tester, unit: unit);

      await _tap(tester, _ok);

      expect(_dialog, findsNothing);
      expect(log.entries.single.weightKg, 70);
      expect(log.entries.single.note, isNull);
    });
  }

  testWidgets('without a weight anywhere (#1754) none is suggested', (
    tester,
  ) async {
    final log = await _open(tester, profileKg: null);

    expect(
      tester.widget<TextField>(_field('weight')).controller!.text,
      isEmpty,
    );
    expect(_weightError, findsNothing);
    expect(tester.widget<TextButton>(_ok).onPressed, isNull);

    await tester.enterText(_field('weight'), '72.5');
    await tester.pumpAndSettle();
    await _tap(tester, _ok);

    expect(log.entries.single.weightKg, 72.5);
  });

  testWidgets('an invalid weight can be cancelled', (tester) async {
    final log = await _open(tester);
    await tester.enterText(_field('weight'), '');
    await tester.pumpAndSettle();

    await _tap(tester, _cancel);

    expect(_dialog, findsNothing);
    expect(log.attempts, 0);
  });

  testWidgets('a failed write keeps everything typed and can be tried again', (
    tester,
  ) async {
    final log = await _open(tester);
    log.onAdd = () async => throw Exception('disk full');
    final date = await _pickDate(tester);
    await tester.enterText(_field('weight'), '72.5');
    await tester.enterText(_note, 'after breakfast');
    await _tap(tester, _ok);

    expect(_dialog, findsOneWidget);
    expect(_saveError, findsOneWidget);
    expect(find.text('72.5'), findsOneWidget);
    expect(find.text('after breakfast'), findsOneWidget);
    expect(log.entries, isEmpty);

    log.onAdd = null;
    await _tap(tester, _ok);

    expect(_dialog, findsNothing);
    expect(log.attempts, 2);
    expect(log.entries.single.weightKg, 72.5);
    expect(log.entries.single.date, date);
    expect(log.entries.single.note, 'after breakfast');
  });

  testWidgets('a reading stored by a write that then failed is in the list '
      'after Cancel', (tester) async {
    final log = await _open(tester);
    log.failAfterStoring = true;
    await _tap(tester, _ok);
    expect(_saveError, findsOneWidget);

    await _tap(tester, _cancel);

    expect(find.text('70 ${l10nEn.kgLabel}'), findsOneWidget);
  });

  testWidgets('while the write runs, nothing closes the dialog or saves '
      'twice', (tester) async {
    final log = await _open(tester);
    final write = Completer<void>();
    log.onAdd = () => write.future;
    await _tap(tester, _ok);

    await tester.tap(_ok);
    await tester.tap(_cancel);
    await tester.tap(find.byIcon(Icons.event_outlined));
    await tester.tapAt(const Offset(5, 5));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_dialog, findsOneWidget);
    expect(find.byType(DatePickerDialog), findsNothing);

    write.complete();
    await tester.pumpAndSettle();
    expect(_dialog, findsNothing);
    expect(log.attempts, 1);
    expect(find.text('70 ${l10nEn.kgLabel}'), findsOneWidget);
  });
}
