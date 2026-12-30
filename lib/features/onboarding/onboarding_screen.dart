import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:introduction_screen/introduction_screen.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/calories_profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_other_finished_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_profile_usecase.dart';
import 'package:opennutritracker/core/utils/app_shortcut/app_shortcut_channel.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:opennutritracker/core/utils/quick_action/quick_action.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_switch_coordinator.dart';
import 'package:opennutritracker/features/onboarding/domain/entity/onboarding_targets_entity.dart';
import 'package:opennutritracker/features/onboarding/domain/entity/user_activity_selection_entity.dart';
import 'package:opennutritracker/features/onboarding/domain/entity/user_gender_selection_entity.dart';
import 'package:opennutritracker/features/onboarding/domain/entity/user_goal_selection_entity.dart';
import 'package:opennutritracker/features/onboarding/domain/usecase/restore_backup_usecase.dart';
import 'package:opennutritracker/features/onboarding/presentation/bloc/onboarding_bloc.dart';
import 'package:opennutritracker/features/onboarding/presentation/onboarding_intro_page_body.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_goal_page_body.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/theme_mode_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/run_ai_endpoint_probe_usecase.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_other_options_page_body.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_overview_page_body.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_activity_page_body.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/highlight_button.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_about_you_page_body.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_body_measurements_page_body.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_targets_page_body.dart';
import 'package:opennutritracker/features/settings/domain/export_import_failure.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/export_import_error_text.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

/// The onboarding pages, in the order they are shown.
///
/// The pager addresses pages by index, so inserting one used to silently
/// retarget every jump after it. Declaring the order of each path once means
/// a new page is added here and the jumps keep pointing at the page they
/// name.
enum _OnboardingPage {
  intro,
  aboutYou,
  bodyMeasurements,
  activity,
  goal,
  otherOptions,
  overview,

  /// Follows [aboutYou] in place of the rest for someone who knows their
  /// targets (#1754).
  targets;

  static const _bodyDataPath = [
    intro,
    aboutYou,
    bodyMeasurements,
    activity,
    goal,
    otherOptions,
    overview,
  ];

  static const _targetsPath = [intro, aboutYou, targets];
}

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  static final _log = Logger('OnboardingScreen');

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

  /// The pages shown, in order.
  List<_OnboardingPage> _path = _OnboardingPage._bodyDataPath;

  /// What the targets page holds, null while that can't be saved.
  OnboardingTargetsEntity? _targets;

  /// What was typed on that page, kept apart from [_targets]: going back must
  /// not lose what isn't complete yet.
  OnboardingTargetsInput? _targetsInput;

  /// The settings from before the first try to save [_targets]. A try that
  /// failed can have stored them already, and they must not outlast a change
  /// to the other path or a restore.
  ConfigEntity? _configBeforeTargets;

  /// Ticked when the targets page's Start is tapped while blocked.
  final _targetsShowErrors = ValueNotifier<int>(0);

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

  /// There is no profile to log for yet, so a tap on a widget button (#832)
  /// only opens the app. Forgotten here, or the main screen would answer it
  /// once onboarding is done.
  late final AppLifecycleListener _quickActionListener;

  /// There is no profile to log to yet, so a shortcut (#1414) only opens the
  /// app. Its values are dropped here, or the main screen would offer them
  /// for the profile that comes out of onboarding.
  late final StreamSubscription<void> _shortcutArrivals;

  @override
  void initState() {
    QuickAction.consumePendingRequest();
    _quickActionListener = AppLifecycleListener(
      onResume: QuickAction.consumePendingRequest,
    );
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
    _quickActionListener.dispose();
    _shortcutArrivals.cancel();
    _bodyMeasurementsShowErrors.dispose();
    _targetsShowErrors.dispose();
    super.dispose();
  }

  /// The finished profile that cancelling returns to. Null when there is none,
  /// as on a first run: there is nothing to cancel then, and Back leaves the
  /// app.
  String? _cancelToProfileId;

  /// Whether nothing had been saved to the profile being set up when this
  /// screen opened. Only then does cancelling delete it: one that was emptied
  /// (all data deleted, demo left) keeps its place among the profiles.
  bool _draftIsNew = false;

  bool _cancelPrepared = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_cancelPrepared) return;
    _cancelPrepared = true;
    // Switching to an unfinished profile passes the one it came from.
    _cancelToProfileId = ModalRoute.of(context)?.settings.arguments as String?;
    unawaited(_prepareCancel());
  }

  /// Looks for a profile to return to when the route names none, as after a
  /// restart in the middle of the setup.
  Future<void> _prepareCancel() async {
    try {
      _draftIsNew =
          locator<GetProfilesUsecase>().getActiveProfile()?.neverUsed ?? false;
      if (_cancelToProfileId != null) return;
      final finished = await locator<GetOtherFinishedProfileUsecase>()
          .getOtherFinishedProfile();
      if (finished == null || !mounted) return;
      setState(() => _cancelToProfileId = finished.id);
    } catch (error, stackTrace) {
      // Setting the profile up still works without a way to cancel.
      _log.warning('Could not prepare cancelling', error, stackTrace);
    }
  }

  void _cancel() {
    final cancelToProfileId = _cancelToProfileId;
    if (cancelToProfileId == null) return;
    _runAlone(() => _onCancelAddProfile(cancelToProfileId));
  }

  @override
  Widget build(BuildContext context) {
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

    return PopScope(
      canPop: _cancelToProfileId == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _cancel();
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

  /// Backs out of onboarding: deletes the half-created profile and its boxes
  /// if it is new (see [_draftIsNew]), then returns to the profile the user
  /// came from. Keeps an abandoned add from stranding them on an
  /// empty profile on the next launch.
  Future<void> _onCancelAddProfile(String cancelToProfileId) async {
    if (_cancelling) return;
    _cancelling = true;
    final theme = Provider.of<ThemeModeProvider>(context, listen: false);
    try {
      final getProfiles = locator<GetProfilesUsecase>();
      final draftId = _draftId ??= getProfiles.activeProfileId;
      ProfileEntity? draft;
      ProfileEntity? cancelTo;
      for (final profile in getProfiles.getProfiles()) {
        if (profile.id == cancelToProfileId) {
          cancelTo = profile;
        } else if (profile.id == draftId && _draftIsNew) {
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
      // Last, so a cancel that fails leaves the choice as the page shows it.
      await _onboardingBloc.showStoredAppearance(theme);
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

  /// Builds the pages in [_path] order. The two have to stay in step, since
  /// every jump resolves through that list's indices.
  List<PageViewModel> _getPageViewModels() {
    final selection = _onboardingBloc.userSelection;
    var pages = <PageViewModel>[
      PageViewModel(
        title: _cancelToProfileId == null
            ? S.of(context).onboardingWelcomeLabel
            : null,
        titleWidget: _cancelToProfileId == null ? null : _cancellableTitle(),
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
          onKnowTargets: _onKnowTargets,
          initialGender: selection.gender,
          initialCaloriesProfile: selection.caloriesProfile,
          initialBirthday: selection.birthday,
        ),
        footer: HighlightButton(
          buttonLabel: S.of(context).buttonNextLabel,
          onButtonPressed: () {
            setState(() => _path = _OnboardingPage._bodyDataPath);
            _scrollToPage(_OnboardingPage.bodyMeasurements);
          },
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
              _onboardingBloc.getOverviewCarbsGoal()?.toInt().toString() ?? "?",
          fatGoalString:
              _onboardingBloc.getOverviewFatGoal()?.toInt().toString() ?? "?",
          proteinGoalString:
              _onboardingBloc.getOverviewProteinGoal()?.toInt().toString() ??
              "?",
          setButtonActive: _setOverviewPageContent,
          breakdown: _onboardingBloc.getOverviewBreakdown(),
          showLowKcalWarning: _onboardingBloc
              .isOverviewBelowRecommendedKcalFloor(),
          lowKcalWarningThreshold: _onboardingBloc
              .getOverviewRecommendedKcalFloor(),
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
    if (_path == _OnboardingPage._targetsPath) {
      pages = [...pages.take(2), _getTargetsPage()];
    }
    assert(
      pages.length == _path.length,
      'a page was added or removed without updating _OnboardingPage',
    );
    return pages;
  }

  PageViewModel _getTargetsPage() {
    return PageViewModel(
      titleWidget: const SizedBox(),
      // empty
      decoration: _pageDecoration,
      image: _defaultImageWidget,
      bodyWidget: OnboardingTargetsPageBody(
        setPageContent: (targets) => setState(() => _targets = targets),
        onInputChanged: (input) => _targetsInput = input,
        initialTargets: _targets,
        initialInput: _targetsInput,
        showErrorsSignal: _targetsShowErrors,
      ),
      footer: HighlightButton(
        buttonLabel: S.of(context).buttonStartLabel,
        onButtonPressed: () => _onTargetsStartButtonPressed(context),
        buttonActive: _targets != null,
        inactiveMessage: S.of(context).onboardingBlockedTargetsSnack,
        onBlockedPressed: () => _targetsShowErrors.value++,
      ),
    );
  }

  /// Leaves the questions about the body out. Next on the same page takes
  /// them up again.
  Future<void> _onKnowTargets() async {
    // Those of a restored backup, unless the user has typed here before.
    final targets = _targetsInput == null
        ? await _onboardingBloc.getStoredTargets()
        : _targets;
    if (!mounted) return;
    setState(() {
      _targets = targets;
      _path = _OnboardingPage._targetsPath;
    });
    _scrollToPage(_OnboardingPage.targets);
  }

  /// The first page's title below a button that cancels the setup.
  Widget _cancellableTitle() {
    return Column(
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Semantics(
            identifier: 'onboarding-cancel',
            child: TextButton.icon(
              onPressed: _cancel,
              icon: const Icon(Icons.close_outlined),
              label: Text(S.of(context).dialogCancelLabel),
            ),
          ),
        ),
        Text(
          S.of(context).onboardingWelcomeLabel,
          style: _pageDecoration.titleTextStyle,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  void _scrollToPage(_OnboardingPage page) {
    FocusScope.of(context).requestFocus(FocusNode()); // Dismiss Keyboard
    _introKey.currentState?.animateScroll(_path.indexOf(page));
  }

  /// Restores a backup into the profile being set up, then moves on to the
  /// body-profile pages. A cancelled pick stays put without a word; a
  /// failed one says why and also stays.
  ///
  /// Runs as a save, so it never overlaps the final save, the demo or a
  /// cancel, and the first page's Start waits for it.
  Future<void> _onRestoreBackup() async {
    final draft = _draftIsNew
        ? locator<GetProfilesUsecase>().getActiveProfile()
        : null;
    await _saveAlone(() async {
      final outcome = await _restoreBackup();
      // No file, so nothing was written: the profile counts as new again if it
      // did before, and can still be cancelled after a restart.
      if (outcome == RestoreBackupOutcome.cancelled &&
          draft != null &&
          draft.neverUsed) {
        await locator<UpdateProfileUsecase>().updateProfile(draft);
      }
    });
  }

  Future<RestoreBackupOutcome> _restoreBackup() async {
    final l10n = S.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _restoringBackup = true);
    final RestoreBackupResult result;
    try {
      final before = _configBeforeTargets;
      if (before != null) {
        await _onboardingBloc.clearStoredTargets(before: before);
        _configBeforeTargets = null;
      }
      result = await locator<RestoreBackupUsecase>().restore();
    } finally {
      if (mounted) setState(() => _restoringBackup = false);
    }
    if (!mounted) return result.outcome;

    void say(String message) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));

    switch (result.outcome) {
      case RestoreBackupOutcome.restored:
        setState(() {
          _restoredFromBackup = _hasRestoredData = true;
          _targets = null;
          _targetsInput = null;
        });
        say(l10n.onboardingRestoreSuccessSnack);
        _scrollToPage(_OnboardingPage.aboutYou);
      case RestoreBackupOutcome.cancelled:
        break;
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
    return result.outcome;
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

  void _setGoalPageData(bool active, UserGoalSelectionEntity? selectedGoal) {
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
    if (_draftIsNew) await _markActiveProfileUsed();
    await save();
  });

  /// Before the save, so that no profile with data in it, or emptied of it
  /// later, still counts as new. Cancelling right here still deletes it.
  Future<void> _markActiveProfileUsed() async {
    final profile = locator<GetProfilesUsecase>().getActiveProfile();
    if (profile == null || !profile.neverUsed) return;
    await locator<UpdateProfileUsecase>().updateProfile(
      ProfileEntity(
        id: profile.id,
        name: profile.name,
        createdAt: profile.createdAt,
        boxSuffix: profile.boxSuffix,
        imagePath: profile.imagePath,
      ),
    );
  }

  Future<void> _onOverviewStartButtonPressed(BuildContext context) =>
      _saveAlone(() => _saveAndOpenApp(context));

  Future<void> _onTargetsStartButtonPressed(BuildContext context) =>
      _saveAlone(() => _saveAndOpenApp(context, targets: _targets));

  /// Saves the answers, or only [targets] for someone who entered those: body
  /// data they gave before they changed over is left out.
  Future<void> _saveAndOpenApp(
    BuildContext context, {
    OnboardingTargetsEntity? targets,
  }) async {
    final userEntity = targets == null
        ? _onboardingBloc.userSelection.toUserEntity()
        : UserEntity.withoutBodyData();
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
      final before = _configBeforeTargets;
      if (targets != null) {
        _configBeforeTargets ??= await _onboardingBloc.getStoredConfig();
      } else if (!_hasRestoredData || before != null) {
        await _onboardingBloc.clearStoredTargets(
          before: _hasRestoredData ? before : null,
        );
      }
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
        targets: targets,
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
