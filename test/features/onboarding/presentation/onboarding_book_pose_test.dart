import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/presentation/adaptive/device_layout.dart';
import 'package:opennutritracker/core/presentation/adaptive/fold_split.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/daily_reminder_scheduler.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/run_ai_endpoint_probe_usecase.dart';
import 'package:opennutritracker/features/onboarding/onboarding_screen.dart';
import 'package:opennutritracker/features/onboarding/presentation/bloc/onboarding_bloc.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_body_measurements_page_body.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../helpers/book_pose_harness.dart';
import '../../../helpers/recording_add_weight_log_usecase.dart';

/// Onboarding on iPhone Duo held like a book: each page in two columns
/// either side of the fold, with Next, Back and the page dots beside the
/// inputs, and nothing typed lost when the device turns.
void main() {
  setUpAll(() {
    PackageInfo.setMockInitialValues(
      appName: 'OpenNutriTracker',
      packageName: 'com.example.opennutritracker',
      version: '1.2.0',
      buildNumber: '46',
      buildSignature: '',
    );
  });

  group('OnboardingScreen', () {
    final getIt = GetIt.instance;

    tearDown(() async {
      await getIt.reset();
      getIt.allowReassignment = false;
    });

    testWidgets('right to left, the trailing column is on the left', (
      tester,
    ) async {
      _registerOnboarding(getIt);
      await pumpInBookPose(
        tester,
        const Directionality(
          textDirection: TextDirection.rtl,
          child: OnboardingScreen(),
        ),
        push: false,
      );

      expect(_right(tester, find.text('Welcome to')), isTrue);
      expect(_left(tester, _byId('onboarding-checkbox-privacy')), isTrue);
      expect(_left(tester, _byId('onboarding-button')), isTrue);
      expect(_left(tester, _dots), isTrue);
      expectClearOfFold(tester, find.byType(OnboardingScreen));
    });

    testWidgets('splits each page along the fold, controls in the trailing '
        'column', (tester) async {
      // Inside the test's fake-async zone, so the bloc's events run.
      _registerOnboarding(getIt);
      final layout = await pumpInBookPose(
        tester,
        const OnboardingScreen(),
        push: false,
      );

      // The welcome and the app on the leading side; the consents, Start
      // and the page dots on the trailing side.
      expect(_left(tester, find.text('Welcome to')), isTrue);
      expect(_right(tester, _byId('onboarding-checkbox-privacy')), isTrue);
      expect(_right(tester, _byId('onboarding-button')), isTrue);
      expect(_right(tester, _dots), isTrue);
      expectClearOfFold(tester, find.byType(OnboardingScreen));

      await tester.tap(_byId('onboarding-checkbox-privacy'));
      await tester.pump();
      await tester.tap(_byId('onboarding-button'));
      await tester.pumpAndSettle();

      // About you: gender on the leading side, age on the trailing side,
      // with Back beside the dots.
      final male = _byId('onboarding-gender-genderMale');
      expect(_left(tester, male), isTrue);
      expect(_right(tester, _byId('onboarding-birthday-field')), isTrue);
      expect(_right(tester, find.byIcon(Icons.arrow_back_outlined)), isTrue);
      expect(_right(tester, _dots), isTrue);
      expectClearOfFold(tester, find.byType(OnboardingScreen));
      await tester.tap(male);
      await tester.pump();

      // Turned to one column: same page, same answer, the phone layout.
      layout.value = const DeviceLayout(
        verticalBarSide: VerticalBarSide.right,
        folds: [],
        occlusions: [Rect.fromLTWH(867, 0, 84, 124)],
      );
      await tester.pumpAndSettle();
      expect(_byId('onboarding-birthday-field'), findsOneWidget);
      expect(_chipSelected(tester, male), isTrue);
      expect(
        tester.getCenter(_dots).dx,
        moreOrLessEquals(bookStripLeft / 2, epsilon: 1),
      );

      layout.value = bookPose;
      await tester.pumpAndSettle();
      expect(_chipSelected(tester, male), isTrue);
      expect(_right(tester, _byId('onboarding-birthday-field')), isTrue);
    });
  });

  group('OnboardingBodyMeasurementsPageBody', () {
    testWidgets('keeps typed text when the device turns', (tester) async {
      final layout = await pumpInBookPose(
        tester,
        FoldColumnsBuilder(
          builder: (context, columns) => SingleChildScrollView(
            child: OnboardingBodyMeasurementsPageBody(
              foldColumns: columns,
              setButtonContent: (_, _, _, _, _, _, _) {},
            ),
          ),
        ),
        push: false,
      );

      // Height and weight on the leading side; the target weight and food
      // units on the trailing side.
      expect(_left(tester, _byId('onboarding-height-field')), isTrue);
      expect(_left(tester, _byId('onboarding-body-weight-unit')), isTrue);
      expect(_right(tester, _byId('onboarding-target-weight-field')), isTrue);
      expect(_right(tester, _byId('onboarding-food-units')), isTrue);
      expectClearOfFold(
        tester,
        find.byType(OnboardingBodyMeasurementsPageBody),
      );

      // Half-typed imperial values, which live in the inputs' own State.
      await tester.tap(
        find.descendant(
          of: _byId('onboarding-body-weight-unit'),
          matching: find.text('st'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('ft'));
      await tester.pumpAndSettle();
      await tester.enterText(_field('onboarding-height-feet-input'), '5');
      await tester.enterText(_field('onboarding-weight-stones-input'), '11');
      await tester.pump();

      void expectTyped() {
        expect(_text(tester, 'onboarding-height-feet-input'), '5');
        expect(_text(tester, 'onboarding-height-inches-input'), '');
        expect(_text(tester, 'onboarding-weight-stones-input'), '11');
        expect(_text(tester, 'onboarding-weight-pounds-input'), '');
      }

      expectTyped();
      layout.value = const DeviceLayout(
        verticalBarSide: VerticalBarSide.right,
        folds: [],
        occlusions: [Rect.fromLTWH(867, 0, 84, 124)],
      );
      await tester.pumpAndSettle();
      expectTyped();
      layout.value = bookPose;
      await tester.pumpAndSettle();
      expectTyped();
    });
  });
}

void _registerOnboarding(GetIt getIt) {
  getIt.allowReassignment = true;
  getIt.registerSingleton<OnboardingBloc>(
    OnboardingBloc(
      _FakeAddUser(),
      _FakeAddConfig(),
      _FakeGetConfig(),
      RecordingAddWeightLogUsecase(),
      _FakeReminderScheduler(),
    ),
  );
  getIt.registerSingleton<AiCredentialStorage>(_FakeAiCredentials());
  getIt.registerSingleton<AiEndpointProbeRunner>(_FakeProbeRunner());
}

Finder _byId(String identifier) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.identifier == identifier,
);

final _dots = find.byWidgetPredicate(
  (widget) => widget.runtimeType.toString() == 'DotsIndicator',
);

Finder _field(String identifier) =>
    find.descendant(of: _byId(identifier), matching: find.byType(EditableText));

String _text(WidgetTester tester, String identifier) =>
    tester.widget<EditableText>(_field(identifier)).controller.text;

bool _left(WidgetTester tester, Finder finder) =>
    tester.getRect(finder).right <= bookFold.left;

bool _right(WidgetTester tester, Finder finder) {
  final rect = tester.getRect(finder);
  return rect.left >= bookFold.right && rect.right <= bookStripLeft;
}

bool _chipSelected(WidgetTester tester, Finder chip) => tester
    .widget<ChoiceChip>(
      find.descendant(of: chip, matching: find.byType(ChoiceChip)),
    )
    .selected;

class _FakeAddUser extends Fake implements AddUserUsecase {}

class _FakeAddConfig extends Fake implements AddConfigUsecase {}

class _FakeGetConfig extends Fake implements GetConfigUsecase {
  @override
  Future<bool> hasExplicitUnitPreferences() async => false;

  @override
  Future<bool> hasExplicitFoodSourceToggles() async => false;
}

class _FakeReminderScheduler extends Fake implements DailyReminderScheduler {}

class _FakeAiCredentials extends Fake implements AiCredentialStorage {}

class _FakeProbeRunner extends Fake implements AiEndpointProbeRunner {}
