import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:introduction_screen/introduction_screen.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/daily_reminder_scheduler.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/theme_mode_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/run_ai_endpoint_probe_usecase.dart';
import 'package:opennutritracker/features/onboarding/domain/entity/user_data_mask_entity.dart';
import 'package:opennutritracker/features/onboarding/domain/usecase/restore_backup_usecase.dart';
import 'package:opennutritracker/features/onboarding/onboarding_screen.dart';
import 'package:opennutritracker/features/onboarding/presentation/bloc/onboarding_bloc.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/highlight_button.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_activity_page_body.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_body_measurements_page_body.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import '../../helpers/recording_add_weight_log_usecase.dart';
import '../../helpers/test_l10n.dart';

class _EmptyConfig extends Fake implements ConfigRepository {
  final _config = ConfigDBO.empty();

  @override
  Future<ConfigDBO> getConfigDBO() async => _config;

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity.fromConfigDBO(_config);
}

class _FakeAddUser extends Fake implements AddUserUsecase {}

class _FakeReminderScheduler extends Fake implements DailyReminderScheduler {}

class _FakeProbeRunner extends Fake implements AiEndpointProbeRunner {}

class _NoRestore extends Fake implements RestoreBackupUsecase {
  @override
  Future<bool> hasUnfinishedRestore() async => false;
}

const _kg = BodyWeightUnit.kg;
const _lb = BodyWeightUnit.lb;
const _st = BodyWeightUnit.st;

const _weight = 'onboarding-weight';
const _target = 'onboarding-target-weight';

/// The body measurements page inside the real [OnboardingScreen]. The screen
/// stores each change and hands it back, which a page pumped alone does not.
void main() {
  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'OpenNutriTracker',
      packageName: 'com.example.opennutritracker',
      version: '1.2.0',
      buildNumber: '46',
      buildSignature: '',
    );
    FlutterSecureStorage.setMockInitialValues({});
  });

  tearDown(() => locator.reset());

  /// The text fields for [prefix]: one for kg and lb, stones and pounds for st.
  List<Finder> fields(BodyWeightUnit unit, String prefix) => [
    for (final id
        in unit == _st
            ? ['$prefix-stones-input', '$prefix-pounds-input']
            : ['$prefix-field'])
      find.descendant(
        of: find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.identifier == id,
        ),
        matching: find.byType(TextField),
      ),
  ];

  final height = find.descendant(
    of: find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          widget.properties.identifier == 'onboarding-height-field',
    ),
    matching: find.byType(TextField),
  );
  final chip = find.byType(ActionChip);
  final wrongWeight = find.text(l10nEn.onboardingWrongWeightLabel);

  UserDataMaskEntity selection() => locator<OnboardingBloc>().userSelection;

  bool nextActive(WidgetTester tester) =>
      tester.widget<HighlightButton>(find.byType(HighlightButton)).buttonActive;

  List<String> texts(WidgetTester tester, BodyWeightUnit unit, String prefix) =>
      [
        for (final field in fields(unit, prefix))
          tester.widget<TextField>(field).controller!.text,
      ];

  Future<void> enter(
    WidgetTester tester,
    BodyWeightUnit unit,
    String prefix,
    List<String> values,
  ) async {
    for (final (index, field) in fields(unit, prefix).indexed) {
      await tester.enterText(field, values[index]);
      await tester.pumpAndSettle();
    }
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> chooseUnit(WidgetTester tester, BodyWeightUnit unit) =>
      tapVisible(
        tester,
        find.descendant(
          of: find.byType(SegmentedButton<BodyWeightUnit>),
          matching: find.text(switch (unit) {
            _kg => l10nEn.kgLabel,
            _lb => l10nEn.lbsLabel,
            _st => l10nEn.stLabel,
          }),
        ),
      );

  /// Opens the page in [unit] with the height filled in.
  Future<void> openPage(WidgetTester tester, BodyWeightUnit unit) async {
    final config = _EmptyConfig();
    locator
      ..registerSingleton<RestoreBackupUsecase>(_NoRestore())
      ..registerSingleton(
        OnboardingBloc(
          _FakeAddUser(),
          AddConfigUsecase(config),
          GetConfigUsecase(config),
          RecordingAddWeightLogUsecase(),
          _FakeReminderScheduler(),
          localeName: 'de_DE',
        ),
        dispose: (bloc) => bloc.close(),
      )
      ..registerSingleton(AiCredentialStorage(const FlutterSecureStorage()))
      ..registerSingleton<AiEndpointProbeRunner>(_FakeProbeRunner());

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => ThemeModeProvider(appTheme: AppThemeEntity.system),
        child: const MaterialApp(
          localizationsDelegates: [S.delegate],
          supportedLocales: [Locale('en')],
          home: OnboardingScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final intro = tester.state<IntroductionScreenState>(
      find.byType(IntroductionScreen),
    );
    unawaited(intro.animateScroll(2));
    await tester.pumpAndSettle();
    await tester.enterText(height, '180');
    await tester.pumpAndSettle();
    if (unit != _kg) await chooseUnit(tester, unit);
  }

  Future<void> nextAndBack(WidgetTester tester) async {
    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingActivityPageBody), findsOneWidget);
    expect(find.byType(OnboardingBodyMeasurementsPageBody), findsNothing);
    await tester.tap(find.byIcon(Icons.arrow_back_outlined));
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingBodyMeasurementsPageBody), findsOneWidget);
  }

  // 80 kg or so, and a target of 70 kg or so.
  const weightIn = {
    _kg: ['80.5'],
    _lb: ['177.5'],
    _st: ['12', '9.5'],
  };
  const targetIn = {
    _kg: ['70.5'],
    _lb: ['155.4'],
    _st: ['11', '1.4'],
  };

  for (final unit in BodyWeightUnit.values) {
    group('in ${unit.name}', () {
      for (final prefix in [_weight, _target]) {
        testWidgets('typing $prefix keeps the focus and the text', (
          tester,
        ) async {
          await openPage(tester, unit);
          if (prefix == _target) {
            await enter(tester, unit, _weight, weightIn[unit]!);
          }

          final values = (prefix == _weight ? weightIn : targetIn)[unit]!;
          for (final (index, field) in fields(unit, prefix).indexed) {
            await tapVisible(tester, field);
            final value = values[index];
            for (var end = 1; end <= value.length; end++) {
              // To whichever field holds the keyboard, as a real key press.
              tester.testTextInput.enterText(value.substring(0, end));
              await tester.pumpAndSettle();
              expect(tester.testTextInput.isVisible, isTrue);
              expect(
                tester
                    .state<EditableTextState>(
                      find.descendant(
                        of: field,
                        matching: find.byType(EditableText),
                      ),
                    )
                    .widget
                    .focusNode
                    .hasFocus,
                isTrue,
              );
              expect(texts(tester, unit, prefix), [
                ...values.take(index),
                value.substring(0, end),
                for (var rest = index + 1; rest < values.length; rest++) '',
              ]);
            }
          }
          expect(nextActive(tester), isTrue);
        });
      }

      testWidgets('an emptied target means no target', (tester) async {
        await openPage(tester, unit);
        await enter(tester, unit, _weight, weightIn[unit]!);
        await enter(tester, unit, _target, targetIn[unit]!);
        expect(selection().targetWeight, closeTo(70.5, 0.05));

        await enter(tester, unit, _target, ['', '']);

        expect(nextActive(tester), isTrue);
        expect(selection().weight, closeTo(80.5, 0.05));
        expect(selection().targetWeight, isNull);
        await nextAndBack(tester);
        expect(texts(tester, unit, _target), everyElement(isEmpty));
        expect(nextActive(tester), isTrue);
      });

      testWidgets('an emptied weight blocks Next and stays empty', (
        tester,
      ) async {
        await openPage(tester, unit);
        await enter(tester, unit, _weight, weightIn[unit]!);
        await nextAndBack(tester);

        await enter(tester, unit, _weight, ['', '']);

        expect(nextActive(tester), isFalse);
        expect(texts(tester, unit, _weight), everyElement(isEmpty));
        expect(chip, findsNothing);
      });

      testWidgets('the suggestion fills the target, also a second time', (
        tester,
      ) async {
        await openPage(tester, unit);
        await enter(
          tester,
          unit,
          _weight,
          {
            _kg: ['90'],
            _lb: ['198'],
            _st: ['14', '2'],
          }[unit]!,
        );
        final suggested = {
          _kg: ['70.3'],
          _lb: ['155'],
          _st: ['11', '1'],
        }[unit]!;

        await tapVisible(tester, chip);
        expect(texts(tester, unit, _target), suggested);
        expect(nextActive(tester), isTrue);
        final target = selection().targetWeight;
        expect(target, closeTo(70.3, 0.05));

        await enter(tester, unit, _target, ['', '']);
        expect(selection().targetWeight, isNull);
        await tapVisible(tester, chip);
        expect(texts(tester, unit, _target), suggested);
        expect(selection().targetWeight, target);

        // The number it filled in can be edited like any other.
        final last = fields(unit, _target).last;
        await tapVisible(tester, last);
        tester.testTextInput.enterText('');
        await tester.pumpAndSettle();
        expect(tester.testTextInput.isVisible, isTrue);
        expect(texts(tester, unit, _target).last, isEmpty);
        if (unit == _st) expect(texts(tester, unit, _target).first, '11');
        expect(nextActive(tester), unit != _st);
      });

      testWidgets('Next then Back restores the page, twice', (tester) async {
        await openPage(tester, unit);
        await enter(tester, unit, _weight, weightIn[unit]!);
        await enter(tester, unit, _target, targetIn[unit]!);
        final weight = selection().weight;
        final target = selection().targetWeight;

        for (var trip = 0; trip < 2; trip++) {
          await nextAndBack(tester);

          expect(texts(tester, unit, _weight), weightIn[unit]);
          expect(texts(tester, unit, _target), targetIn[unit]);
          expect(chip, findsOneWidget);

          await tester.enterText(height, '18$trip');
          await tester.pumpAndSettle();
          expect(nextActive(tester), isTrue);
          expect(selection().height, 180 + trip);
          expect(selection().weight, weight);
          expect(selection().targetWeight, target);
        }
      });

      testWidgets('after Back, the food units leave the weights alone', (
        tester,
      ) async {
        await openPage(tester, unit);
        await enter(tester, unit, _weight, weightIn[unit]!);
        await enter(tester, unit, _target, targetIn[unit]!);
        await nextAndBack(tester);

        await tapVisible(tester, find.text(l10nEn.settingsFoodUnitsImperial));

        expect(selection().foodUsesImperial, isTrue);
        expect(nextActive(tester), isTrue);
        expect(selection().weight, closeTo(80.5, 0.05));
        expect(selection().targetWeight, closeTo(70.5, 0.05));
      });

      testWidgets('switching units over and over does not move the values', (
        tester,
      ) async {
        await openPage(tester, unit);
        await enter(tester, unit, _weight, weightIn[unit]!);
        await enter(tester, unit, _target, targetIn[unit]!);
        final weight = selection().weight;
        final target = selection().targetWeight;

        for (var round = 0; round < 3; round++) {
          for (final other in [_kg, _st, _lb, _kg, _lb, _st]) {
            await chooseUnit(tester, other);
            expect(texts(tester, other, _weight), weightIn[other]);
            expect(texts(tester, other, _target), targetIn[other]);
            expect(nextActive(tester), isTrue);
            expect(selection().bodyWeightUnit, other);
            expect(selection().weight, weight);
            expect(selection().targetWeight, target);
          }
          // Back opens the page from the stored values, in stones here.
          await nextAndBack(tester);
        }
      });

      testWidgets('an invalid target blocks Next and says so', (tester) async {
        await openPage(tester, unit);
        await enter(tester, unit, _weight, weightIn[unit]!);
        await enter(tester, unit, _target, ['1', '0']);
        if (unit == _st) await enter(tester, unit, _target, ['0', '1']);

        expect(nextActive(tester), isFalse);
        await tester.tap(find.byType(ElevatedButton));
        await tester.pumpAndSettle();
        expect(find.byType(OnboardingActivityPageBody), findsNothing);
        expect(wrongWeight, findsOneWidget);

        await enter(tester, unit, _target, targetIn[unit]!);
        expect(wrongWeight, findsNothing);
        expect(nextActive(tester), isTrue);
      });

      testWidgets('an invalid weight blocks Next and says so', (tester) async {
        await openPage(tester, unit);
        await enter(tester, unit, _weight, ['9999', '0']);

        expect(nextActive(tester), isFalse);
        await tester.tap(find.byType(ElevatedButton));
        await tester.pumpAndSettle();
        expect(find.byType(OnboardingActivityPageBody), findsNothing);
        expect(wrongWeight, findsOneWidget);

        await enter(tester, unit, _weight, weightIn[unit]!);
        expect(wrongWeight, findsNothing);
        expect(nextActive(tester), isTrue);
      });
    });
  }

  for (final other in [_kg, _lb]) {
    testWidgets('a target emptied in stones is gone in ${other.name}', (
      tester,
    ) async {
      await openPage(tester, other);
      await enter(tester, other, _weight, weightIn[other]!);
      await enter(tester, other, _target, targetIn[other]!);
      await chooseUnit(tester, _st);
      await enter(tester, _st, _target, ['', '']);

      await chooseUnit(tester, other);

      expect(texts(tester, other, _weight), weightIn[other]);
      expect(texts(tester, other, _target), ['']);
      expect(nextActive(tester), isTrue);
    });

    testWidgets('an unfinished stones entry is empty in ${other.name}', (
      tester,
    ) async {
      await openPage(tester, other);
      await enter(tester, other, _weight, weightIn[other]!);
      await enter(tester, other, _target, targetIn[other]!);
      await chooseUnit(tester, _st);
      await tester.enterText(fields(_st, _weight).last, '');
      await tester.enterText(fields(_st, _target).last, '');
      await tester.pumpAndSettle();
      expect(nextActive(tester), isFalse);

      await chooseUnit(tester, other);

      expect(texts(tester, other, _weight), ['']);
      expect(texts(tester, other, _target), ['']);
      expect(nextActive(tester), isFalse);
      // The target is optional, so only the weight is still missing.
      await enter(tester, other, _weight, weightIn[other]!);
      expect(nextActive(tester), isTrue);
      expect(selection().targetWeight, isNull);
    });

    testWidgets('an invalid ${other.name} target is empty in stones', (
      tester,
    ) async {
      await openPage(tester, other);
      await enter(tester, other, _weight, weightIn[other]!);
      await enter(tester, other, _target, targetIn[other]!);
      await nextAndBack(tester);
      await enter(tester, other, _target, ['1']);
      expect(nextActive(tester), isFalse);

      await chooseUnit(tester, _st);

      expect(texts(tester, _st, _weight), weightIn[_st]);
      expect(texts(tester, _st, _target), ['', '']);
      expect(wrongWeight, findsNothing);
      expect(nextActive(tester), isTrue);
      expect(selection().targetWeight, isNull);
    });
  }
}
