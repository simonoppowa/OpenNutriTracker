import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/prepared_food_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Owns the ordering of a profile switch so it lives in exactly one place:
/// swap the open box-set first, then refresh the cached tab BLoCs, then
/// route. The screen-persistent tab BLoCs are GetIt singletons that hold
/// the outgoing profile's data, so each must be told to re-read once the
/// new boxes are open.
///
/// Switching to a profile that hasn't finished onboarding (a freshly
/// created one) routes to onboarding instead and skips the reload — those
/// BLoCs would throw reading a user that doesn't exist yet. Onboarding
/// completion calls [reloadTabBlocs] itself before landing on main.
class ProfileSwitchCoordinator {
  static final _log = Logger('ProfileSwitchCoordinator');

  final SwitchProfileUsecase _switchProfileUsecase;
  final UserRepository _userRepository;
  final CalorieWidgetStore _calorieWidgetStore;

  /// How many calls of [switchTo] have not finished.
  int _running = 0;

  ProfileSwitchCoordinator(
    this._switchProfileUsecase,
    this._userRepository, {
    CalorieWidgetStore? calorieWidgetStore,
  }) : _calorieWidgetStore = calorieWidgetStore ?? HomeWidgetCalorieStore();

  static int _switches = 0;

  /// Whether the profile is being changed. It ends with the new profile's
  /// first screen on the navigator, later than the swap of the boxes, and
  /// that screen takes whatever was open with it.
  static bool get isSwitching => _switches > 0;

  /// Runs [change], which ends in a switch, with [isSwitching] set.
  static Future<T> whileSwitching<T>(Future<T> Function() change) async {
    _switches++;
    try {
      return await change();
    } finally {
      _switches--;
    }
  }

  Future<void> switchTo(BuildContext context, ProfileEntity profile) =>
      whileSwitching(() => _switchTo(context, profile));

  /// Shows a message when [profile] cannot be opened. The app then goes on in
  /// the profile that was active, which the use case opened again.
  Future<void> _switchTo(BuildContext context, ProfileEntity profile) async {
    final alone = _running++ == 0;
    final messenger = context.mounted
        ? ScaffoldMessenger.maybeOf(context)
        : null;
    try {
      await _switchAndRoute(context, profile);
    } catch (e, stack) {
      _log.severe('Could not switch profiles (${e.runtimeType})', e, stack);
      // Another switch is running, and does the rest.
      if (!ProfileStamp.now().isCurrent) return;
      final active = locator<GetProfilesUsecase>().getActiveProfile();
      // Without an active profile the app shows its recovery screen.
      if (active == null) return;
      // Then it was not the switch that failed.
      final arrived = active.id == profile.id;
      if (!arrived && !alone && context.mounted) {
        // This one may have overtaken a switch to the now active profile
        // before the screens moved there.
        await _switchAndRoute(context, active);
      } else if (await _userRepository.hasUserData()) {
        reloadShownTabs();
      }
      if (arrived) rethrow;
      if (messenger != null && messenger.mounted) {
        showSwitchFailed(messenger);
      }
    } finally {
      _running--;
    }
  }

  /// Reloads the tabs when a failed switch leaves their pages in place: what
  /// was loading during the attempt could not read the boxes. Trends too,
  /// whose page loads anew only after a switch that worked.
  static void reloadShownTabs() {
    reloadTabBlocs();
    locator<TrendsBloc>().add(const RefreshTrendsEvent());
  }

  static void showSwitchFailed(ScaffoldMessengerState messenger) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(S.of(messenger.context).switchProfileFailedSnackbar),
      ),
    );

  Future<void> _switchAndRoute(
    BuildContext context,
    ProfileEntity profile,
  ) async {
    // Remember where we came from. If we end up routing into onboarding
    // (the target has no user data yet — e.g. a just-added profile), this
    // is the profile to fall back to if the user backs out before
    // finishing, so they're never stranded on an empty profile.
    final previousProfileId = locator<GetProfilesUsecase>().activeProfileId;
    // Not [context] after the switch: the page it belongs to may be gone by
    // then, and the tabs would go on showing the outgoing profile.
    final navigator = context.mounted ? Navigator.of(context) : null;

    await _switchProfileUsecase.switchProfile(profile);
    // When another switch overtakes this one, that one does the rest, for the
    // profile the user ends up on.
    final arrivedOn = ProfileStamp.now();
    if (!arrivedOn.isCurrent) return;
    final hasUserData = await _userRepository.hasUserData();
    // The widget still shows the outgoing profile. For an empty profile
    // nothing republishes it, and for an onboarded one only the Home
    // reload below does, which an unmounted navigator skips. Done before the
    // mounted check: it is about the new active profile, not this screen.
    // A Home load already reading the outgoing profile is dropped by the
    // store's generation check.
    await _clearCalorieWidget();
    if (!arrivedOn.isCurrent) return;
    if (navigator == null || !navigator.mounted) return;

    if (hasUserData) {
      reloadTabBlocs();
      navigator.pushNamedAndRemoveUntil(
        NavigationOptions.mainRoute,
        (route) => false,
      );
    } else {
      navigator.pushNamedAndRemoveUntil(
        NavigationOptions.onboardingRoute,
        (route) => false,
        arguments: previousProfileId == profile.id ? null : previousProfileId,
      );
    }
  }

  Future<void> _clearCalorieWidget() async {
    try {
      await _calorieWidgetStore.clear();
    } catch (_) {
      // A widget plugin failing must not keep the user off the new profile.
    }
  }

  /// Re-reads every screen-persistent tab BLoC against the now-active
  /// profile's boxes. Safe to call only once the active profile has user
  /// data (post-onboarding).
  static void reloadTabBlocs() {
    locator<HomeBloc>().add(const LoadItemsEvent());
    locator<DiaryBloc>().add(const LoadDiaryYearEvent());
    locator<CalendarDayBloc>().add(RefreshCalendarDayEvent());
    locator<ProfileBloc>().add(LoadProfileEvent());
    locator<RecipesBloc>().add(LoadRecipesEvent());
    locator<CustomMealsBloc>().add(LoadCustomMealsEvent());
    locator<PreparedFoodBloc>().add(const LoadPreparedFoodEvent());
    locator<SettingsBloc>().add(LoadSettingsEvent());
  }
}
