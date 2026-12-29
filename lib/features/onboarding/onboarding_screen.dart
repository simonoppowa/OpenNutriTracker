import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:introduction_screen/introduction_screen.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/calories_profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/utils/app_shortcut/app_shortcut_channel.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_switch_coordinator.dart';
import 'package:opennutritracker/features/onboarding/domain/entity/user_activity_selection_entity.dart';
import 'package:opennutritracker/features/onboarding/domain/entity/user_gender_selection_entity.dart';
import 'package:opennutritracker/features/onboarding/domain/entity/user_goal_selection_entity.dart';
import 'package:opennutritracker/features/onboarding/domain/usecase/restore_backup_usecase.dart';
import 'package:opennutritracker/features/onboarding/presentation/bloc/onboarding_bloc.dart';
import 'package:opennutritracker/features/onboarding/presentation/onboarding_intro_page_body.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_goal_page_body.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/run_ai_endpoint_probe_usecase.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_other_options_page_body.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_overview_page_body.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_activity_page_body.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/highlight_button.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_about_you_page_body.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_body_measurements_page_body.dart';
import 'package:opennutritracker/features/settings/domain/export_import_failure.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/export_import_error_text.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The onboarding pages, in the order they are shown.
///
/// The pager addresses pages by index, so inserting one used to silently
/// retarget every jump after it. Declaring the order once means a new page
/// is added here and the jumps keep pointing at the page they name.
enum _OnboardingPage {
  intro,
  aboutYou,
  bodyMeasurements,
  activity,
  goal,
  otherOptions,
  overview,
}

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  late OnboardingBloc _onboardingBloc;
  final _introKey = GlobalKey<IntroductionScreenState>();

  final _pageDecoration = const PageDecoration(
    safeArea: 0,
    bodyAlignment: Alignment.topCenter,
    bodyFlex: 6,
  );

  final _defaultImageWidget = null;

  bool _introPageButtonActive = false;
  bool _aboutYouPageButtonActive = false;
  bool _bodyMeasurementsPageButtonActive = false;
  bool _activityPageButtonActive = false;
  bool _goalPageButtonActive = false;
  bool _overviewPageButtonActive = false;

  /// Set once a backup was restored from the intro page (#1355). The rest
  /// of the flow then asks only for the body profile the backup leaves out
  /// and finishes on the goal page: the overview would show a goal that
  /// ignores the restored goal settings, and the other options are
  /// preferences with defaults, changeable in Settings.
  bool _restoredFromBackup = false;

  /// Set once a restore wrote anything, also when it stopped partway: the
  /// demo would wipe it, and it is finished after the body profile is saved.
  bool _hasRestoredData = false;

  /// Set while a backup is being written. The first page's Start waits for
  /// it, so no body profile can be saved under a restore still running.
  bool _restoringBackup = false;

  /// Ticked when the height/weight page's Next is tapped while blocked, so
  /// that page reveals the errors for fields the user never left.
  final _bodyMeasurementsShowErrors = ValueNotifier<int>(0);

  /// There is no profile to log to yet, so a shortcut (#1414) only opens the
  /// app. Its values are dropped here, or the main screen would offer them
  /// for the profile that comes out of onboarding.
  late final StreamSubscription<void> _shortcutArrivals;

  @override
  void initState() {
    _shortcutArrivals = AppShortcutChannel.arrivals.listen(
      (_) => AppShortcutChannel.takePendingRequests(),
    );
    AppShortcutChannel.takePendingRequests();
    _onboardingBloc = locator<OnboardingBloc>();
    // The bloc is a singleton and its state persists, so a second trip
    // through onboarding (adding a profile) used to skip loading entirely:
    // the event only fired from the initial state, which meant the unit and
    // food-source seeding never ran and the previous run's answers were
    // still in the selection. Reset and reload on every entry instead.
    _onboardingBloc.resetSelection();
    _onboardingBloc.add(LoadOnboardingEvent());
    super.initState();
    _resumeUnfinishedRestore();
  }

  /// Picks up a restore an earlier launch left before the body profile was
  /// saved: the flag that says so lives only as long as this screen.
  Future<void> _resumeUnfinishedRestore() async {
    final unfinished = await locator<RestoreBackupUsecase>()
        .hasUnfinishedRestore();
    if (unfinished && mounted) setState(() => _hasRestoredData = true);
  }

  @override
  void dispose() {
    _shortcutArrivals.cancel();
    _bodyMeasurementsShowErrors.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // When onboarding is reached by adding a new profile, the route carries
    // the id of the profile to return to if the user backs out. First-run
    // onboarding has no argument, so this stays null and back behaves as
    // before (exits the app).
    final cancelToProfileId =
        ModalRoute.of(context)?.settings.arguments as String?;

    final scaffold = Scaffold(
      body: SafeArea(
        child: BlocBuilder<OnboardingBloc, OnboardingState>(
          bloc: _onboardingBloc,
          builder: (context, state) {
            if (state is OnboardingLoadedState) {
              return _getLoadedContent(context);
            }
            return _getLoadingContent();
          },
        ),
      ),
    );

    if (cancelToProfileId == null) return scaffold;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _runAlone(() => _onCancelAddProfile(cancelToProfileId));
      },
      child: scaffold,
    );
  }

  /// Set while a cancel runs, so a second Back does nothing. One that fails
  /// lets the user try again.
  bool _cancelling = false;

  /// The profile being added, as of the first Back. Deleting it activates
  /// another profile first, so after a deletion that failed the active
  /// profile is a finished one.
  String? _draftId;

  /// Backs out of onboarding for a freshly-added profile: deletes that
  /// half-created profile and its boxes, then returns to the profile the
  /// user came from. Keeps an abandoned add from stranding them on an
  /// empty profile on the next launch.
  Future<void> _onCancelAddProfile(String cancelToProfileId) async {
    if (_cancelling) return;
    _cancelling = true;
    try {
      final getProfiles = locator<GetProfilesUsecase>();
      final draftId = _draftId ??= getProfiles.activeProfileId;
      ProfileEntity? draft;
      ProfileEntity? cancelTo;
      for (final profile in getProfiles.getProfiles()) {
        if (profile.id == cancelToProfileId) {
          cancelTo = profile;
        } else if (profile.id == draftId) {
          draft = profile;
        }
      }

      if (draft != null) {
        await locator<DeleteProfileUsecase>().deleteProfile(draft);
      }
      if (!mounted) return;

      if (cancelTo != null) {
        await locator<ProfileSwitchCoordinator>().switchTo(context, cancelTo);
      } else {
        ProfileSwitchCoordinator.reloadTabBlocs();
        Navigator.pushReplacementNamed(context, NavigationOptions.mainRoute);
      }
    } catch (_) {
      _showCancelFailed();
      rethrow;
    } finally {
      _cancelling = false;
    }
  }

  void _showCancelFailed() {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(S.of(context).onboardingCancelFailedSnack)),
      );
  }

  Widget _getLoadingContent() {
    return const Center(child: CircularProgressIndicator());
  }

  Widget _getLoadedContent(BuildContext context) {
    return IntroductionScreen(
      key: _introKey,
      scrollPhysics: const NeverScrollableScrollPhysics(),
      back: const Icon(Icons.arrow_back_outlined),
      showBackButton: true,
      showNextButton: false,
      showDoneButton: false,
      isProgressTap: false,
      dotsFlex: 0,
      dotsDecorator: DotsDecorator(
        size: const Size(10.0, 10.0),
        activeColor: Theme.of(context).colorScheme.primary,
        activeSize: const Size(22.0, 10.0),
        activeShape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(25.0)),
        ),
      ),
      onChange: onPageChanged,
      // Without this the package's default ("Page X of Y") stays English
      // and shows in the accessibility tree even when the rest of the
      // onboarding is translated (#1446). Everything else on the page uses
      // S.of(context), so a screen-reader user hears a mixed-language
      // description.
      progressSemantic: (current, total) =>
          S.of(context).onboardingPageProgressSemantic(current, total),
      pages: _getPageViewModels(),
    );
  }

  /// Builds the pages in [_OnboardingPage] order. The two have to stay in
  /// step, since every jump resolves through that enum's indices.
  List<PageViewModel> _getPageViewModels() {
    final selection = _onboardingBloc.userSelection;
    final pages = <PageViewModel>[
        PageViewModel(
          title: S.of(context).onboardingWelcomeLabel,
          decoration: _pageDecoration,
          image: _defaultImageWidget,
          bodyWidget: OnboardingIntroPageBody(
            setPageContent: _setIntroPageData,
            runDemoSetup: _saveAlone,
            initialAcceptedPolicy: _introPageButtonActive,
            initialAcceptedDataCollection: selection.acceptDataCollection,
            onRestoreBackup: _onRestoreBackup,
            demoAvailable: !_hasRestoredData,
          ),
          footer: HighlightButton(
            buttonLabel: S.of(context).buttonStartLabel,
            onButtonPressed: () => _scrollToPage(_OnboardingPage.aboutYou),
            buttonActive: _introPageButtonActive && !_restoringBackup,
            // The restore's own spinner says why while it runs.
            inactiveMessage: _restoringBackup
                ? null
                : S.of(context).onboardingBlockedPolicySnack,
          ),
        ),
        PageViewModel(
          titleWidget: const SizedBox(),
          // empty
          decoration: _pageDecoration,
          image: _defaultImageWidget,
          bodyWidget: OnboardingAboutYouPageBody(
            setPageContent: _setAboutYouPageData,
            initialGender: selection.gender,
            initialCaloriesProfile: selection.caloriesProfile,
            initialBirthday: selection.birthday,
          ),
          footer: HighlightButton(
            buttonLabel: S.of(context).buttonNextLabel,
            onButtonPressed: () =>
                _scrollToPage(_OnboardingPage.bodyMeasurements),
            buttonActive: _aboutYouPageButtonActive,
            inactiveMessage: S.of(context).onboardingBlockedAboutYouSnack,
          ),
        ),
        PageViewModel(
          titleWidget: const SizedBox(),
          // empty
          decoration: _pageDecoration,
          image: _defaultImageWidget,
          bodyWidget: OnboardingBodyMeasurementsPageBody(
            setButtonContent: _setBodyMeasurementsPageData,
            initialHeightCm: selection.height,
            initialWeightKg: selection.weight,
            initialTargetWeightKg: selection.targetWeight,
            initialHeightImperial: selection.heightUsesImperial,
            initialBodyWeightUnit: selection.bodyWeightUnit,
            initialFoodImperial: selection.foodUsesImperial,
            showErrorsSignal: _bodyMeasurementsShowErrors,
          ),
          footer: HighlightButton(
            buttonLabel: S.of(context).buttonNextLabel,
            onButtonPressed: () => _scrollToPage(_OnboardingPage.activity),
            buttonActive: _bodyMeasurementsPageButtonActive,
            inactiveMessage: S.of(context).onboardingBlockedBodySnack,
            onBlockedPressed: () => _bodyMeasurementsShowErrors.value++,
          ),
        ),
        PageViewModel(
          titleWidget: const SizedBox(),
          // empty
          decoration: _pageDecoration,
          image: _defaultImageWidget,
          bodyWidget: OnboardingActivityPageBody(
            setButtonContent: _setActivityPageData,
            initialActivity: selection.activity,
          ),
          footer: HighlightButton(
            buttonLabel: S.of(context).buttonNextLabel,
            onButtonPressed: () => _scrollToPage(_OnboardingPage.goal),
            buttonActive: _activityPageButtonActive,
            inactiveMessage: S.of(context).onboardingBlockedActivitySnack,
          ),
        ),
        PageViewModel(
          titleWidget: const SizedBox(),
          // empty
          decoration: _pageDecoration,
          image: _defaultImageWidget,
          bodyWidget: OnboardingGoalPageBody(
            setButtonContent: _setGoalPageData,
            initialGoal: selection.goal,
            heightCm: selection.height,
            weightKg: selection.weight,
            targetWeightKg: selection.targetWeight,
          ),
          footer: HighlightButton(
            buttonLabel: _restoredFromBackup
                ? S.of(context).buttonStartLabel
                : S.of(context).buttonNextLabel,
            onButtonPressed: _restoredFromBackup
                ? () => _onOverviewStartButtonPressed(context)
                : () => _scrollToPage(_OnboardingPage.otherOptions),
            buttonActive: _goalPageButtonActive,
            inactiveMessage: S.of(context).onboardingBlockedGoalSnack,
          ),
        ),
        PageViewModel(
          titleWidget: const SizedBox(),
          // empty
          decoration: _pageDecoration,
          image: _defaultImageWidget,
          bodyWidget: OnboardingOtherOptionsPageBody(
            setPageContent: _setOtherOptionsPageData,
            initialTheme: selection.appTheme,
            initialFoodSourceToggles: selection.foodSourceToggles,
            initialDailyReminderEnabled: selection.dailyReminderEnabled,
            initialUseMaterialYou: selection.useMaterialYou,
            initialAccentColor: selection.accentColor,
            // The one dependency on this page the bloc does not carry: the AI
            // row reads and writes the keystore directly rather than staging
            // through onboarding's save. #728.
            aiCredentials: locator<AiCredentialStorage>(),
            aiProbeRunner: locator<AiEndpointProbeRunner>(),
          ),
          // Everything on this page is optional and pre-filled with
          // defaults, so the button is always active.
          footer: HighlightButton(
            buttonLabel: S.of(context).buttonNextLabel,
            onButtonPressed: () => _scrollToPage(_OnboardingPage.overview),
            buttonActive: true,
          ),
        ),
        PageViewModel(
          titleWidget: const SizedBox(),
          // empty
          decoration: _pageDecoration,
          image: _defaultImageWidget,
          bodyWidget: OnboardingOverviewPageBody(
            calorieGoalDayString:
                _onboardingBloc.getOverviewCalorieGoal()?.round().toString() ??
                    "?",
            carbsGoalString:
                _onboardingBloc.getOverviewCarbsGoal()?.toInt().toString() ??
                    "?",
            fatGoalString:
                _onboardingBloc.getOverviewFatGoal()?.toInt().toString() ?? "?",
            proteinGoalString:
                _onboardingBloc.getOverviewProteinGoal()?.toInt().toString() ??
                    "?",
            setButtonActive: _setOverviewPageContent,
            breakdown: _onboardingBloc.getOverviewBreakdown(),
            showLowKcalWarning:
                _onboardingBloc.isOverviewBelowRecommendedKcalFloor(),
            lowKcalWarningThreshold:
                _onboardingBloc.getOverviewRecommendedKcalFloor(),
          ),
          footer: HighlightButton(
            buttonLabel: S.of(context).buttonStartLabel,
            onButtonPressed: () {
              _onOverviewStartButtonPressed(context);
            },
            buttonActive: _overviewPageButtonActive,
            inactiveMessage: S.of(context).onboardingBlockedOverviewSnack,
          ),
        ),
      ];
    assert(
      pages.length == _OnboardingPage.values.length,
      'a page was added or removed without updating _OnboardingPage',
    );
    return pages;
  }

  void _scrollToPage(_OnboardingPage page) {
    FocusScope.of(context).requestFocus(FocusNode()); // Dismiss Keyboard
    _introKey.currentState?.animateScroll(page.index);
  }

  /// Restores a backup into the profile being set up, then moves on to the
  /// body-profile pages. A cancelled pick stays put without a word; a
  /// failed one says why and also stays.
  ///
  /// Runs as a save, so it never overlaps the final save, the demo or a
  /// cancel, and the first page's Start waits for it.
  Future<void> _onRestoreBackup() => _saveAlone(_restoreBackup);

  Future<void> _restoreBackup() async {
    final l10n = S.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _restoringBackup = true);
    final RestoreBackupResult result;
    try {
      result = await locator<RestoreBackupUsecase>().restore();
    } finally {
      if (mounted) setState(() => _restoringBackup = false);
    }
    if (!mounted) return;

    void say(String message) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));

    switch (result.outcome) {
      case RestoreBackupOutcome.restored:
        setState(() => _restoredFromBackup = _hasRestoredData = true);
        say(l10n.onboardingRestoreSuccessSnack);
        _scrollToPage(_OnboardingPage.aboutYou);
      case RestoreBackupOutcome.cancelled:
        return;
      case RestoreBackupOutcome.failed:
        if (result.failureReason ==
            ExportImportFailureReason.importIncomplete) {
          setState(() => _hasRestoredData = true);
        }
        say(
          exportImportErrorText(
            l10n,
            result.failureReason ?? ExportImportFailureReason.unexpected,
          ),
        );
      case RestoreBackupOutcome.profileHasData:
        say(l10n.onboardingRestoreProfileHasDataSnack);
    }
  }

  void _setIntroPageData(bool active, bool acceptedDataCollection) {
    setState(() {
      _onboardingBloc.userSelection.acceptDataCollection =
          acceptedDataCollection;

      _introPageButtonActive = active;
    });
  }

  void _setAboutYouPageData(
    bool active,
    UserGenderSelectionEntity? selectedGender,
    CaloriesProfileEntity? selectedCaloriesProfile,
    DateTime? selectedBirthday,
  ) {
    setState(() {
      _onboardingBloc.userSelection.gender = selectedGender;
      _onboardingBloc.userSelection.caloriesProfile = selectedCaloriesProfile;
      _onboardingBloc.userSelection.birthday = selectedBirthday;

      _aboutYouPageButtonActive = active;
    });
  }

  void _setBodyMeasurementsPageData(
    bool active,
    double? selectedHeight,
    double? selectedWeight,
    double? selectedTargetWeight,
    bool heightImperial,
    BodyWeightUnit bodyWeightUnit,
    bool foodImperial,
  ) {
    setState(() {
      _onboardingBloc.userSelection.height = selectedHeight;
      _onboardingBloc.userSelection.weight = selectedWeight;
      _onboardingBloc.userSelection.targetWeight = selectedTargetWeight;
      _onboardingBloc.userSelection.heightUsesImperial = heightImperial;
      _onboardingBloc.userSelection.bodyWeightUnit = bodyWeightUnit;
      _onboardingBloc.userSelection.foodUsesImperial = foodImperial;

      _bodyMeasurementsPageButtonActive = active;
    });
  }

  void _setActivityPageData(
    bool active,
    UserActivitySelectionEntity? selectedActivity,
  ) {
    setState(() {
      _onboardingBloc.userSelection.activity = selectedActivity;

      _activityPageButtonActive = active;
    });
  }

  void _setGoalPageData(
    bool active,
    UserGoalSelectionEntity? selectedGoal,
  ) {
    setState(() {
      _onboardingBloc.userSelection.goal = selectedGoal;

      _goalPageButtonActive = active;
    });
  }

  void _setOtherOptionsPageData(
    AppThemeEntity selectedTheme,
    Map<String, bool> foodSourceToggles,
    bool dailyReminderEnabled,
    bool useMaterialYou,
    int? accentColor,
  ) {
    // No setState: nothing on this screen depends on these values and the
    // page's button is always active. The selection is read back when the
    // user finishes onboarding.
    _onboardingBloc.userSelection.appTheme = selectedTheme;
    _onboardingBloc.userSelection.foodSourceToggles = foodSourceToggles;
    _onboardingBloc.userSelection.dailyReminderEnabled = dailyReminderEnabled;
    _onboardingBloc.userSelection.useMaterialYou = useMaterialYou;
    _onboardingBloc.userSelection.accentColor = accentColor;
  }

  void onPageChanged(int page) {
    checkUserDataProvided();
  }

  void checkUserDataProvided() {
    _onboardingBloc.userSelection.checkDataProvided()
        ? _setOverviewPageContent(true)
        : _setOverviewPageContent(false);
  }

  void _setOverviewPageContent(bool active) {
    setState(() {
      _overviewPageButtonActive = active;
    });
  }

  /// Requests the notification permission when the user opted into the
  /// daily reminder on the "Other options" page. Returns whether to turn the
  /// reminder on: false when the user declined the system permission, so
  /// the stored config never claims a reminder that cannot fire. The bloc
  /// then schedules it, through the same scheduler as start-up and Settings.
  ///
  /// A reminder that was already on is left as it is, without asking: all
  /// profiles share it, so adding one must not switch it off, not even when
  /// the permission has been withdrawn since.
  Future<bool> _requestDailyReminderPermission(BuildContext context) async {
    if (!_onboardingBloc.userSelection.dailyReminderEnabled) return false;
    if (_onboardingBloc.dailyReminderWasEnabled) return true;

    final l10n = S.of(context);
    final notificationService = locator<NotificationService>();
    await notificationService.initialize();
    final granted = await notificationService.requestPermission();
    if (!granted) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.notificationsPermissionDeniedSnack)),
        );
      }
      return false;
    }
    return true;
  }

  bool _busy = false;

  /// Runs [action] unless another one is still running. Cancelling activates
  /// another profile, and a save writes to whichever profile is active, so a
  /// save that overlapped it would end up in a finished profile.
  Future<void> _runAlone(Future<void> Function() action) async {
    if (_busy) return;
    _busy = true;
    try {
      await action();
    } finally {
      _busy = false;
    }
  }

  /// [_runAlone] for a [save] into the active profile. Refused after a failed
  /// cancel that left a finished profile active: the user can only go Back
  /// again then.
  Future<void> _saveAlone(Future<void> Function() save) => _runAlone(() async {
    final draftId = _draftId;
    if (draftId != null &&
        locator<GetProfilesUsecase>().activeProfileId != draftId) {
      _showCancelFailed();
      return;
    }
    await save();
  });

  Future<void> _onOverviewStartButtonPressed(BuildContext context) =>
      _saveAlone(() => _saveAndOpenApp(context));

  Future<void> _saveAndOpenApp(BuildContext context) async {
    final userEntity = _onboardingBloc.userSelection.toUserEntity();
    final hasAcceptedDataCollection =
        _onboardingBloc.userSelection.acceptDataCollection;
    final heightImperial = _onboardingBloc.userSelection.heightUsesImperial;
    final bodyWeightUnit = _onboardingBloc.userSelection.bodyWeightUnit;
    final foodImperial = _onboardingBloc.userSelection.foodUsesImperial;
    if (userEntity != null) {
      final reminderLocale = Localizations.localeOf(context);
      final dailyReminderEnabled = await _requestDailyReminderPermission(
        context,
      );
      await _onboardingBloc.saveOnboardingData(
        userEntity,
        hasAcceptedDataCollection,
        heightImperial,
        bodyWeightUnit,
        foodImperial,
        appTheme: _onboardingBloc.userSelection.appTheme,
        foodSourceToggles: _onboardingBloc.userSelection.foodSourceToggles,
        dailyReminderEnabled: dailyReminderEnabled,
        reminderLocale: reminderLocale,
        useMaterialYou: _onboardingBloc.userSelection.useMaterialYou,
        accentColor: _onboardingBloc.userSelection.accentColor,
      );
      if (_hasRestoredData) {
        // The weekly pace and the taper go on the user just saved, and a
        // restored row for today still has the old phone's goals.
        await locator<RestoreBackupUsecase>().finish();
      }
      if (!context.mounted) return;
      // Onboarding can run for a profile added after the app has been in
      // use, so the screen-persistent tab BLoCs may still hold the previous
      // profile's data. Refresh them against the now-populated active
      // profile before landing on the main screen.
      ProfileSwitchCoordinator.reloadTabBlocs();
      Navigator.pushReplacementNamed(context, NavigationOptions.mainRoute);
    } else {
      // Error with user input
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.of(context).onboardingSaveUserError)),
      );
      _scrollToPage(_OnboardingPage.aboutYou);
    }
  }
}
