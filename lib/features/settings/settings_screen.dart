import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/energy_equation_entity.dart';
import 'package:opennutritracker/core/l10n/shipped_locales.dart';
import 'package:opennutritracker/core/presentation/sources_screen.dart';
import 'package:opennutritracker/core/presentation/widgets/accent_preset_tooltip.dart';
import 'package:opennutritracker/core/presentation/widgets/app_banner_version.dart';
import 'package:opennutritracker/core/presentation/ai_assist_summary.dart';
import 'package:opennutritracker/core/styles/accent_colors.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/presentation/widgets/blocking_progress.dart';
import 'package:opennutritracker/core/presentation/widgets/disclaimer_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/error_dialog.dart';
import 'package:opennutritracker/core/domain/usecase/delete_all_user_data_usecase.dart';
import 'package:opennutritracker/core/utils/app_const.dart';
import 'package:opennutritracker/core/utils/app_locale_service.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/utils/app_locale_sync.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/compact_layout_provider.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/daily_reminder_scheduler.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:opennutritracker/core/utils/locale_provider.dart';
import 'package:opennutritracker/core/utils/reload_diary_and_trends.dart';
import 'package:opennutritracker/core/utils/theme_mode_provider.dart';
import 'package:opennutritracker/core/utils/url_const.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/diary_import/presentation/diary_import_screen.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_calc.dart';
import 'package:opennutritracker/features/settings/domain/auto_export_service.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/auto_export_screen.dart';
import 'package:opennutritracker/features/settings/domain/daily_totals_service.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/daily_totals_screen.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/export_import_dialog.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/import_custom_food_data_dialog.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/food_sources_screen.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/health_sync_screen.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/nutrient_visibility_screen.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/run_ai_endpoint_probe_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/ai_assist_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:opennutritracker/core/utils/safe_url_launcher.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/diary_day_boundary_dialog.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/energy_equation_dialog.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/kcal_adjustment_dialog.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/kcal_goal_info_screen.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/weekday_kcal_targets_screen.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/macro_split_dialog.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/notifications_blocked_builder.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/nutrient_goals_screen.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/extra_meals_dialog.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/per_meal_kcal_share_dialog.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/settings_rows.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/trends_chart_order_screen.dart';
import 'package:opennutritracker/features/settings/presentation/support/support_screen.dart';

/// What the settings route was opened *for*.
///
/// This screen is long enough that "go to Settings" is not an answer on its
/// own: pushed plain it lands on Units & Energy, four category groups above
/// the AI row, and a Pixel 6 pass (#830) took several attempts to scroll to
/// that row while deliberately looking for it. A caller that already knows
/// which control the user came to change says so here, and the screen opens
/// that control itself rather than leaving them to hunt for it. #852.
///
/// Arguments are optional — every other way in pushes the route without
/// them, and a null or foreign `arguments` is simply the plain screen.
class SettingsScreenArguments {
  /// Open the AI assistance dialog as soon as the screen is up, and close
  /// the screen with it: the route is only there to host the dialog (#1471).
  final bool openAiAssist;

  const SettingsScreenArguments({this.openAiAssist = false});
}

class SettingsScreen extends StatefulWidget {
  /// When true, renders the settings list inline (no Scaffold/AppBar, the list
  /// shrink-wraps) so it can be hosted inside the You tab's scroll. The pushed
  /// route uses the default (full-screen) form.
  final bool embedded;

  const SettingsScreen({super.key, this.embedded = false});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late SettingsBloc _settingsBloc;
  late ProfileBloc _profileBloc;
  late HomeBloc _homeBloc;
  late DiaryBloc _diaryBloc;
  late CalendarDayBloc _calendarDayBloc;
  late TrendsBloc _trendsBloc;
  late AiCredentialStorage _aiCredentials;
  late AiEndpointProbeRunner _aiProbeRunner;

  /// Null until the first read completes; the tile shows no subtitle rather
  /// than briefly claiming the feature is off.
  bool? _aiConfigured;
  String? _aiEndpoint;
  bool _aiEnabled = false;
  /// Null when the stored name is unrecognised — see #753.
  AiProvider? _aiProvider;

  /// Whether the user hid the AI features (#1518). Starts from the value read
  /// at app start, so the AI meal assistance row does not flash.
  late bool _aiHidden = _aiCredentials.hiddenIfKnown ?? false;

  /// Whether the route's arguments have been acted on.
  ///
  /// `didChangeDependencies` runs again for anything this screen depends on —
  /// a theme change, a locale change, the keyboard, and the dialog's own
  /// route going up — so an unguarded read reopens a dialog that is already
  /// open, and closing it leaves a second behind.
  bool _routeRequestHandled = false;

  @override
  void initState() {
    _aiCredentials = locator<AiCredentialStorage>();
    _aiProbeRunner = locator<AiEndpointProbeRunner>();
    _settingsBloc = locator<SettingsBloc>();
    _profileBloc = locator<ProfileBloc>();
    _homeBloc = locator<HomeBloc>();
    _diaryBloc = locator<DiaryBloc>();
    _calendarDayBloc = locator<CalendarDayBloc>();
    _trendsBloc = locator<TrendsBloc>();
    super.initState();
    _refreshAiAssistState();
    // SettingsBloc is registered as a singleton so the previous
    // SettingsLoadedState survives across screen visits. The cache
    // count and on-disk size in particular are written in the
    // background by search and barcode-scan flows, so reading them
    // once at the bloc's first transition out of SettingsInitial
    // leaves stale values on the screen for the rest of the session.
    // Refresh on every entry instead.
    _settingsBloc.add(LoadSettingsEvent());
  }

  /// Whether a route was covering this screen's own the last time we looked.
  bool _wasCovered = false;

  /// Reloads when the user comes back to this screen from a route pushed
  /// over it.
  ///
  /// `initState` covers the pushed form, which is built fresh on every visit,
  /// but the embedded form lives on in the You tab: the search and scan
  /// screens that fill the cache are pushed over it and popped, and nothing
  /// rebuilt it, so the "Clear cached items" count stayed at what it was
  /// when Settings was first expanded (#1368). `isCurrentOf` makes this run
  /// again whenever the route stops or starts being the top one.
  void _reloadOnReturn() {
    final isCurrent = ModalRoute.isCurrentOf(context) ?? true;
    if (isCurrent && _wasCovered) _settingsBloc.add(LoadSettingsEvent());
    _wasCovered = !isCurrent;
  }

  /// Acts on what the caller asked the settings route for — see
  /// [SettingsScreenArguments].
  ///
  /// The embedded form is skipped: it has no route of its own, so what it
  /// would read is the host route's arguments, which are not addressed to it.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reloadOnReturn();
    if (_routeRequestHandled || widget.embedded) return;
    _routeRequestHandled = true;
    final arguments = ModalRoute.of(context)?.settings.arguments;
    if (arguments is! SettingsScreenArguments || !arguments.openAiAssist) {
      return;
    }
    // After the frame, not during it: this runs inside a build, and
    // `showDialog` pushes a route.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_hostAiAssistDialog());
    });
  }

  /// The dialog a caller asked for, and the route closed behind it.
  ///
  /// A caller that asks for the AI dialog wanted the dialog, not Settings:
  /// every one of them is the bulk-add screen, sending the user here to set
  /// up a provider and expecting them back. Closing the dialog used to leave
  /// the full Settings list in between, one Back away from where they came
  /// from (#1471). The caller re-reads the keystore on the pop, so leaving
  /// with Cancel or OK both answer it.
  ///
  /// Only while this route is still the top one: anything pushed over it in
  /// the meantime is not this method's to close.
  Future<void> _hostAiAssistDialog() async {
    await _openAiAssistDialog(context);
    if (!mounted || !(ModalRoute.isCurrentOf(context) ?? false)) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final Widget body = BlocBuilder<SettingsBloc, SettingsState>(
      bloc: _settingsBloc,
      // Every save and toggle reloads, and the reload starts with a loading
      // state. Swapping the list for a spinner then threw its scroll position
      // away and put the user back at the top, out of sight of the row they
      // just changed (#1368). Only the first load shows the spinner; a reload
      // keeps the list until the fresh values arrive.
      buildWhen: (previous, current) =>
          !(previous is SettingsLoadedState && current is SettingsLoadingState),
      builder: (context, state) {
        // Initial: initState has asked for the first load already.
        if (state is SettingsInitial || state is SettingsLoadingState) {
          return const Center(child: CircularProgressIndicator());
        } else if (state is SettingsFailedState) {
          return _getFailedContent(context);
        } else if (state is SettingsLoadedState) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final palette = isDark ? AppPalette.dark : AppPalette.light;
          final error = Theme.of(context).colorScheme.error;
          // Built once, then wrapped in one of two shapes — because the
          // embedded form is not a scrollable and should not pretend to be.
          //
          // It used to be a `ListView` either way, `shrinkWrap` with
          // `NeverScrollableScrollPhysics` when embedded: a viewport that
          // cannot scroll, nested inside the You tab's viewport that can.
          // Rows outside the outer viewport are marked `isHidden`, and which
          // of them cleared was decided by that outer list's offset — flung,
          // it moves in large non-overlapping jumps, and a band in the middle
          // was never uncovered. Four rows (the food databases, Health
          // Connect, AI Assist, custom food import) could not be reached by a
          // screen reader at all. #974.
          //
          // A `Column` has no viewport, so nothing here hides anything and
          // the outer list alone decides what is on screen, exactly as it
          // does for every other row of the You tab. It renders the same: a
          // shrink-wrapped, unscrollable list of fixed children *is* a
          // Column, with a viewport in the way.
          final children = <Widget>[
              SettingsCategoryHeader(
                palette: palette,
                label: S.of(context).settingsCategoryUnits,
              ),
              SettingsGroup(
                palette: palette,
                tiles: [
                  SettingsTile(
                    identifier: 'settings-food-units',
                    palette: palette,
                    icon: Icons.kitchen_rounded,
                    title: S.of(context).settingsFoodUnitsLabel,
                    subtitle: state.usesImperialFoodUnits
                        ? S.of(context).settingsFoodUnitsImperial
                        : S.of(context).settingsFoodUnitsMetric,
                    onTap: () => _showFoodUnitsDialog(
                      context,
                      state.usesImperialFoodUnits,
                    ),
                  ),
                  SettingsTile(
                    identifier: 'settings-height-units',
                    palette: palette,
                    icon: Icons.height_rounded,
                    title: S.of(context).settingsHeightUnitsLabel,
                    subtitle: state.usesImperialHeightUnits
                        ? S.of(context).settingsHeightUnitsImperial
                        : S.of(context).settingsHeightUnitsMetric,
                    onTap: () => _showHeightUnitsDialog(
                      context,
                      state.usesImperialHeightUnits,
                    ),
                  ),
                  SettingsTile(
                    identifier: 'settings-body-weight-unit',
                    palette: palette,
                    icon: Icons.monitor_weight_rounded,
                    title: S.of(context).settingsBodyWeightUnitLabel,
                    subtitle: state.bodyWeightUnit.getLabel(context),
                    onTap: () => _showBodyWeightUnitDialog(
                      context,
                      state.bodyWeightUnit,
                    ),
                  ),
                  SettingsTile(
                    identifier: 'settings-energy-unit',
                    palette: palette,
                    icon: Icons.local_fire_department_rounded,
                    title: S.of(context).settingsEnergyUnitLabel,
                    subtitle: switch (state.energyUnit) {
                      EnergyUnit.kcal => S.of(context).energyUnitKcalLabel,
                      EnergyUnit.kJ => S.of(context).energyUnitKjLabel,
                      EnergyUnit.wh => S.of(context).energyUnitWhLabel,
                    },
                    onTap: () =>
                        _showEnergyUnitDialog(context, state.energyUnit),
                  ),
                  // #1126: opt out of the serving-first default so the
                  // meal-detail dropdown lands on the food unit (g, oz,
                  // ml, fl oz) straight away. Sits after Energy unit in
                  // the Units & Energy group since it steers the same
                  // meal-detail dropdown. Off preserves the pre-existing
                  // behaviour — serving wins whenever the food has one.
                  _SettingsSwitchTile(
                    identifier: 'settings-default-raw-food-units',
                    palette: palette,
                    icon: Icons.straighten_rounded,
                    title: S.of(context).settingsDefaultToRawFoodUnitsLabel,
                    subtitle: S
                        .of(context)
                        .settingsDefaultToRawFoodUnitsSubtitle,
                    value: state.defaultToRawFoodUnits,
                    onChanged: (bool value) async {
                      await _settingsBloc.setDefaultToRawFoodUnits(value);
                      _settingsBloc.add(LoadSettingsEvent());
                    },
                  ),
                ],
              ),
              const SizedBox(height: Dimens.spacing20),
              SettingsCategoryHeader(
                palette: palette,
                label: S.of(context).settingsCategoryGoals,
              ),
              SettingsGroup(
                palette: palette,
                tiles: [
                  // The old Calculations dialog had grown into a wall of
                  // sliders covering daily kcal, macros, per-meal split,
                  // ten nutrient goals, and the diary day boundary. Each
                  // is now its own focused entry so people can find the
                  // setting they want and only see the controls for it.
                  SettingsTile(
                    identifier: 'settings-kcal-goal-info',
                    palette: palette,
                    icon: Icons.functions_rounded,
                    title: S.of(context).settingsKcalGoalInfoLabel,
                    showChevron: true,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const KcalGoalInfoScreen(),
                      ),
                    ),
                  ),
                  SettingsTile(
                    identifier: 'settings-kcal-adjustment',
                    palette: palette,
                    icon: Icons.calculate_rounded,
                    title: switch (state.energyUnit) {
                      EnergyUnit.kcal => S.of(context).settingsKcalGoalLabel,
                      EnergyUnit.kJ => S.of(context).settingsKjGoalLabel,
                      EnergyUnit.wh => S.of(context).settingsWhGoalLabel,
                    },
                    onTap: () => _showKcalAdjustmentDialog(
                      context,
                      state.energyEquation,
                    ),
                  ),
                  SettingsTile(
                    identifier: 'settings-energy-equation',
                    palette: palette,
                    icon: Icons.science_rounded,
                    title: S.of(context).calculationsTDEELabel,
                    subtitle: state.energyEquation.getName(context),
                    onTap: () =>
                        _showEnergyEquationDialog(context, state.energyEquation),
                  ),
                  SettingsTile(
                    identifier: 'settings-weekday-kcal-targets',
                    palette: palette,
                    icon: Icons.calendar_view_week_rounded,
                    title: S.of(context).settingsWeekdayKcalTargetsLabel,
                    showChevron: true,
                    onTap: () => _openWeekdayKcalTargetsScreen(context),
                  ),
                  SettingsTile(
                    identifier: 'settings-macro-split',
                    palette: palette,
                    icon: Icons.pie_chart_rounded,
                    title: S.of(context).settingsMacroSplitLabel,
                    onTap: () => _showMacroSplitDialog(context),
                  ),
                  SettingsTile(
                    identifier: 'settings-per-meal-share',
                    palette: palette,
                    icon: Icons.restaurant_menu_rounded,
                    title: S.of(context).settingsPerMealKcalShareLabel,
                    onTap: () => _showPerMealKcalShareDialog(context),
                  ),
                  SettingsTile(
                    identifier: 'settings-extra-meals',
                    palette: palette,
                    icon: Icons.playlist_add_rounded,
                    title: S.of(context).settingsExtraMealsLabel,
                    onTap: () => _showExtraMealsDialog(context),
                  ),
                  SettingsTile(
                    identifier: 'settings-nutrient-goals',
                    palette: palette,
                    icon: Icons.spa_rounded,
                    title: S.of(context).settingsNutrientGoalsLabel,
                    showChevron: true,
                    onTap: () => _openNutrientGoalsScreen(context),
                  ),
                  SettingsTile(
                    identifier: 'settings-day-boundary',
                    palette: palette,
                    icon: Icons.schedule_rounded,
                    title: S.of(context).settingsDayStartLabel,
                    onTap: () => _showDayBoundaryDialog(context),
                  ),
                ],
              ),
              const SizedBox(height: Dimens.spacing20),
              SettingsCategoryHeader(
                palette: palette,
                label: S.of(context).settingsCategoryDisplay,
              ),
              SettingsGroup(
                palette: palette,
                tiles: [
                  _SettingsSwitchTile(
                    identifier: 'settings-show-energy-and-macros',
                    palette: palette,
                    icon: Icons.visibility_rounded,
                    title: S.of(context).settingsShowEnergyAndMacrosLabel,
                    subtitle: S.of(context).settingsShowEnergyAndMacrosSubtitle,
                    value: state.showEnergyAndMacros,
                    onChanged: (bool value) async {
                      final visibility =
                          context.read<EnergyMacrosVisibilityProvider>();
                      // Stored first: Home reads it back for the widget.
                      await _settingsBloc.setShowEnergyAndMacros(value);
                      visibility.update(value);
                      _settingsBloc.add(LoadSettingsEvent());
                      _homeBloc.add(LoadItemsEvent());
                    },
                  ),
                  _SettingsSwitchTile(
                    palette: palette,
                    icon: Icons.directions_run_rounded,
                    title: S.of(context).settingsShowActivityTracking,
                    value: state.showActivityTracking,
                    onChanged: (bool value) async {
                      await _settingsBloc.setShowActivityTracking(value);
                      _settingsBloc.add(LoadSettingsEvent());
                      _homeBloc.add(LoadItemsEvent());
                      // DiaryBloc is a lazy singleton so its loaded state
                      // survives navigation. Without an explicit reload here
                      // the diary keeps the stale flag and the per-day
                      // Activity section stays visible after toggling off.
                      _diaryBloc.add(const LoadDiaryYearEvent());
                    },
                  ),
                  // #1304: off by default. Off again hides the trackers and
                  // keeps what was logged on them.
                  _SettingsSwitchTile(
                    identifier: 'settings-custom-trackers',
                    palette: palette,
                    icon: Icons.add_task_rounded,
                    title: S.of(context).customTrackersLabel,
                    subtitle: S.of(context).settingsCustomTrackersSubtitle,
                    value: state.customTrackersEnabled,
                    onChanged: (bool value) async {
                      // Both reloads below read the flag back.
                      await _settingsBloc.setCustomTrackersEnabled(value);
                      _settingsBloc.add(LoadSettingsEvent());
                      _diaryBloc.add(const LoadDiaryYearEvent());
                    },
                  ),
                  if (state.customTrackersEnabled)
                    SettingsTile(
                      identifier: 'settings-manage-custom-trackers',
                      palette: palette,
                      icon: Icons.checklist_rounded,
                      title: S.of(context).manageCustomTrackersLabel,
                      showChevron: true,
                      onTap: () async {
                        await Navigator.of(context).pushNamed(
                          NavigationOptions.manageCustomTrackersRoute,
                        );
                        _calendarDayBloc.add(const RefreshCalendarDayEvent());
                      },
                    ),
                  _SettingsSwitchTile(
                    palette: palette,
                    icon: Icons.bar_chart_rounded,
                    title: S.of(context).settingsShowMealMacros,
                    value: state.showMealMacros,
                    onChanged: (bool value) async {
                      // Every reload below reads the flag back, so it must
                      // be stored first.
                      await _settingsBloc.setShowMealMacros(value);
                      _settingsBloc.add(LoadSettingsEvent());
                      _homeBloc.add(LoadItemsEvent());
                      // The Diary's meal headers read the flag from
                      // DiaryBloc, which keeps it until reloaded.
                      reloadDiaryAndTrends();
                    },
                  ),
                  // #1642: off, the meal headers show only what was eaten.
                  // The shares under Goals stay as they are.
                  _SettingsSwitchTile(
                    identifier: 'settings-show-meal-kcal-targets',
                    palette: palette,
                    icon: Icons.track_changes_rounded,
                    title: S.of(context).settingsShowMealKcalTargetsLabel,
                    value: state.showMealKcalTargets,
                    onChanged: (bool value) async {
                      // Stored first: Home and the open Diary day read it
                      // back when they reload.
                      await _settingsBloc.setShowMealKcalTargets(value);
                      _settingsBloc.add(LoadSettingsEvent());
                      _homeBloc.add(LoadItemsEvent());
                      reloadDiaryAndTrends();
                    },
                  ),
                  // #1758: Home and the Diary follow the provider, so they
                  // change without a reload.
                  _SettingsSwitchTile(
                    identifier: 'settings-compact-layout',
                    palette: palette,
                    icon: Icons.density_small_rounded,
                    title: S.of(context).settingsCompactLayoutLabel,
                    subtitle: S.of(context).settingsCompactLayoutSubtitle,
                    value: isCompactLayout(context),
                    onChanged: (bool value) async {
                      final layout = context.read<CompactLayoutProvider>();
                      await _settingsBloc.setCompactLayout(value);
                      layout.updateIsCompact(value);
                    },
                  ),
                  _SettingsSwitchTile(
                    palette: palette,
                    icon: Icons.science_rounded,
                    title: S.of(context).settingsShowMicronutrientsLabel,
                    value: state.showMicronutrients,
                    onChanged: (bool value) async {
                      await _settingsBloc.setShowMicronutrients(value);
                      _settingsBloc.add(LoadSettingsEvent());
                      // The Trends nutrient chart offers more with it (#1507).
                      _trendsBloc.add(const RefreshTrendsEvent());
                    },
                  ),
                  _SettingsSwitchTile(
                    identifier: 'settings-show-bmi-card',
                    palette: palette,
                    icon: Icons.speed_rounded,
                    title: S.of(context).settingsShowBmiCardLabel,
                    subtitle: S.of(context).settingsShowBmiCardSubtitle,
                    value: state.showBmiCard,
                    onChanged: (bool value) async {
                      // Both reloads read the flag back, so it must be
                      // stored first.
                      await _settingsBloc.setShowBmiCard(value);
                      _settingsBloc.add(LoadSettingsEvent());
                      _profileBloc.add(LoadProfileEvent());
                    },
                  ),
                  // #1518: one switch for every AI surface — the Snap meal tile,
                  // the AI badges, the set-up offer and the AI meal
                  // assistance row — and, while off, nothing is sent to a
                  // model. Device-wide, like the keys it sits beside.
                  _SettingsSwitchTile(
                    identifier: 'settings-show-ai',
                    palette: palette,
                    icon: Icons.auto_awesome_rounded,
                    title: S.of(context).settingsShowAiFeaturesLabel,
                    subtitle: S.of(context).settingsShowAiFeaturesSubtitle,
                    value: !_aiHidden,
                    onChanged: (bool value) async {
                      setState(() => _aiHidden = !value);
                      await _aiCredentials.setHidden(!value);
                      await _refreshAiAssistState();
                    },
                  ),
                  // #160 follow-up: lets the user pick which nutrients show
                  // on the diary's daily nutrient panel. Lives next to the
                  // meal-detail micronutrient toggle above; both shape what
                  // the user sees from the same underlying nutrient data.
                  SettingsTile(
                    identifier: 'settings-nutrient-visibility',
                    palette: palette,
                    icon: Icons.tune_rounded,
                    title: S.of(context).settingsNutrientsLabel,
                    subtitle: S.of(context).settingsNutrientsSubtitle,
                    onTap: () => _openNutrientVisibilityScreen(context),
                  ),
                  SettingsTile(
                    identifier: 'settings-trends-chart-order',
                    palette: palette,
                    icon: Icons.swap_vert_rounded,
                    title: S.of(context).settingsTrendsChartOrderLabel,
                    subtitle: S.of(context).settingsTrendsChartOrderSubtitle,
                    onTap: () => _openTrendsChartOrderScreen(context),
                  ),
                  // #533: the streak on Trends and in the Android widget. Off
                  // again, both count as they did before.
                  _SettingsSwitchTile(
                    identifier: 'settings-streak-rest-days',
                    palette: palette,
                    icon: Icons.local_fire_department_rounded,
                    title: S.of(context).settingsStreakRestDaysLabel,
                    subtitle: S
                        .of(context)
                        .settingsStreakRestDaysSubtitle(
                          streakDaysPerRestDay,
                          maxSavedRestDays,
                        ),
                    value: state.streakRestDays,
                    onChanged: (bool value) async {
                      // Stored first: every reload below reads it back.
                      await _settingsBloc.setStreakRestDays(value);
                      _settingsBloc.add(LoadSettingsEvent());
                      // Home writes the widget.
                      _homeBloc.add(LoadItemsEvent());
                      _trendsBloc.add(const RefreshTrendsEvent());
                    },
                  ),
                ],
              ),
              const SizedBox(height: Dimens.spacing20),
              SettingsCategoryHeader(
                palette: palette,
                label: S.of(context).settingsCategoryAppearance,
              ),
              SettingsGroup(
                palette: palette,
                tiles: [
                  SettingsTile(
                    palette: palette,
                    icon: Icons.brightness_medium_rounded,
                    title: S.of(context).settingsThemeLabel,
                    onTap: () => _showThemeDialog(context, state.appTheme),
                  ),
                  SettingsTile(
                    identifier: 'settings-accent-colour',
                    palette: palette,
                    icon: Icons.palette_rounded,
                    title: S.of(context).settingsAccentColourTitle,
                    subtitle: _accentSubtitle(
                      context,
                      useMaterialYou: state.useMaterialYou,
                      accentColor: state.accentColor,
                    ),
                    trailing: _AccentTrailingSwatch(
                      useMaterialYou: state.useMaterialYou,
                      accentColor: state.accentColor,
                    ),
                    onTap: () => Navigator.of(
                      context,
                    ).pushNamed(NavigationOptions.accentColourRoute),
                  ),
                  SettingsTile(
                    palette: palette,
                    icon: Icons.language_rounded,
                    title: S.of(context).settingsLanguageLabel,
                    subtitle:
                        _localeDisplayName(state.selectedLocale) ??
                        S.of(context).settingsThemeSystemDefaultLabel,
                    onTap: () =>
                        _showLanguageDialog(context, state.selectedLocale),
                  ),
                ],
              ),
              const SizedBox(height: Dimens.spacing20),
              SettingsCategoryHeader(
                palette: palette,
                label: S.of(context).settingsNotificationsLabel,
              ),
              SettingsGroup(
                palette: palette,
                tiles: [
                  // The saved setting stays on while the phone blocks the
                  // reminder; the row below still shows its time.
                  NotificationsBlockedBuilder(
                    enabled: state.notificationsEnabled,
                    builder: (context, blocked) => _SettingsSwitchTile(
                      palette: palette,
                      icon: Icons.notifications_rounded,
                      title: S.of(context).settingsNotificationsLabel,
                      subtitle: blocked
                          ? S.of(context).notificationsPermissionDeniedSnack
                          : state.notificationsEnabled
                          ? S
                                .of(context)
                                .settingsNotificationsTimeLabel(
                                  _formatNotificationTime(
                                    state.notificationHour,
                                    state.notificationMinute,
                                  ),
                                )
                          : null,
                      value: state.notificationsEnabled,
                      onChanged: (bool value) =>
                          _onNotificationToggled(context, value, state),
                    ),
                  ),
                  if (state.notificationsEnabled)
                    SettingsTile(
                      palette: palette,
                      icon: Icons.access_time_rounded,
                      title: S
                          .of(context)
                          .settingsNotificationsTimeLabel(
                            _formatNotificationTime(
                              state.notificationHour,
                              state.notificationMinute,
                            ),
                          ),
                      onTap: () => _pickNotificationTime(
                        context,
                        TimeOfDay(
                          hour: state.notificationHour,
                          minute: state.notificationMinute,
                        ),
                      ),
                    ),
                  if (state.notificationsEnabled)
                    _SettingsSwitchTile(
                      identifier: 'settings-reminder-skip-logged',
                      palette: palette,
                      icon: Icons.notifications_paused_rounded,
                      title: S.of(context).settingsReminderSkipsLoggedDaysLabel,
                      subtitle: S
                          .of(context)
                          .settingsReminderSkipsLoggedDaysSubtitle,
                      value: state.reminderSkipsLoggedDays,
                      onChanged: (value) =>
                          _onReminderSkipToggled(context, value),
                    ),
                ],
              ),
              const SizedBox(height: Dimens.spacing20),
              SettingsCategoryHeader(
                palette: palette,
                label: S.of(context).settingsCategoryData,
              ),
              SettingsGroup(
                palette: palette,
                tiles: [
                  SettingsTile(
                    identifier: 'settings-food-sources',
                    palette: palette,
                    icon: Icons.travel_explore_rounded,
                    title: S.of(context).settingsFoodSourcesLabel,
                    subtitle: S.of(context).settingsFoodSourcesSubtitle,
                    onTap: () => _openFoodSourcesScreen(context),
                  ),
                  SettingsTile(
                    identifier: 'settings-health-sync',
                    palette: palette,
                    icon: Icons.favorite_rounded,
                    // The platform's own product name, so the row reads as
                    // the thing users already know ("Health Connect"), not
                    // as a generic feature label.
                    title: healthPlatformName,
                    subtitle: S.of(context).settingsHealthSyncImportExportSubtitle,
                    showChevron: true,
                    onTap: () => _openHealthSyncScreen(context),
                  ),
                  // Hidden with the rest of the AI features (#1518); the Show AI
                  // features switch under Display brings it back.
                  if (!_aiHidden)
                    SettingsTile(
                      identifier: 'settings-ai-assist',
                      palette: palette,
                      icon: Icons.auto_awesome_rounded,
                      title: S.of(context).settingsAiAssistLabel,
                      subtitle: _aiAssistSubtitle(context),
                      badge: S.of(context).aiAssistExperimentalLabel,
                      onTap: () => _openAiAssistDialog(context),
                    ),
                  SettingsTile(
                    identifier: 'settings-import-custom-food',
                    palette: palette,
                    icon: Icons.restaurant_menu_rounded,
                    title: S.of(context).importCustomFoodDataLabel,
                    onTap: () => _showImportCustomFoodDataDialog(context),
                  ),
                  SettingsTile(
                    palette: palette,
                    icon: Icons.import_export_rounded,
                    title: S.of(context).exportImportAppDataLabel,
                    onTap: () => _showExportImportDialog(context),
                  ),
                  if (AutoExportService.isSupported)
                    AutoExportTile(
                      service: locator<AutoExportService>(),
                      palette: palette,
                    ),
                  DailyTotalsTile(
                    service: locator<DailyTotalsService>(),
                    palette: palette,
                  ),
                  SettingsTile(
                    identifier: 'settings-diary-import',
                    palette: palette,
                    icon: Icons.history_rounded,
                    title: S.of(context).diaryImportTitle,
                    showChevron: true,
                    onTap: () => _openDiaryImportScreen(context),
                  ),
                  SettingsTile(
                    palette: palette,
                    icon: Icons.cached_rounded,
                    title: S.of(context).clearOffCacheLabel,
                    subtitle: S
                        .of(context)
                        .clearOffCacheSubtitle(
                          state.offCacheCount,
                          _formatBytes(state.offCacheSizeBytes),
                        ),
                    enabled: state.offCacheCount > 0,
                    onTap: () => _confirmClearOffCache(context),
                  ),
                  SettingsTile(
                    identifier: 'settings-delete-all-data',
                    palette: palette,
                    icon: Icons.delete_forever_rounded,
                    iconColor: error,
                    titleColor: error,
                    title: S.of(context).settingsDeleteAllDataLabel,
                    subtitle: S.of(context).settingsDeleteAllDataSubtitle,
                    onTap: () => _confirmDeleteAllData(context),
                  ),
                ],
              ),
              const SizedBox(height: Dimens.spacing20),
              SettingsCategoryHeader(
                palette: palette,
                label: S.of(context).settingsCategoryAbout,
              ),
              SettingsGroup(
                palette: palette,
                tiles: [
                  SettingsTile(
                    identifier: 'settings-support',
                    palette: palette,
                    icon: Icons.favorite_rounded,
                    title: S.of(context).settingsSupportLabel,
                    subtitle: S.of(context).settingsSupportSubtitle,
                    showChevron: true,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const SupportScreen()),
                    ),
                  ),
                  SettingsTile(
                    palette: palette,
                    icon: Icons.policy_rounded,
                    title: S.of(context).settingsPrivacySettings,
                    onTap: () => _showPrivacyDialog(
                      context,
                      state.sendAnonymousData,
                      isDemoData: state.isDemoData,
                    ),
                  ),
                  SettingsTile(
                    palette: palette,
                    icon: Icons.description_rounded,
                    title: S.of(context).settingsDisclaimerLabel,
                    onTap: () => _showDisclaimerDialog(context),
                  ),
                  SettingsTile(
                    palette: palette,
                    icon: Icons.menu_book_rounded,
                    title: S.of(context).settingsSourcesLabel,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const SourcesScreen()),
                    ),
                  ),
                  SettingsTile(
                    palette: palette,
                    icon: Icons.bug_report_rounded,
                    title: S.of(context).settingsReportErrorLabel,
                    onTap: () => _showReportErrorDialog(context),
                  ),
                  SettingsTile(
                    palette: palette,
                    icon: Icons.error_outline_rounded,
                    title: S.of(context).settingAboutLabel,
                    onTap: () => _showAboutDialog(context),
                  ),
                ],
              ),
              const SizedBox(height: Dimens.spacing24),
              AppBannerVersion(versionNumber: state.versionNumber),
          ];

          if (widget.embedded) {
            return Column(mainAxisSize: MainAxisSize.min, children: children);
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(
              Dimens.spacing16,
              Dimens.spacing16,
              Dimens.spacing16,
              Dimens.spacing32,
            ),
            children: children,
          );
        }
        return const SizedBox();
      },
    );
    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(title: Text(S.of(context).settingsLabel)),
      body: body,
    );
  }

  Widget _getFailedContent(BuildContext context) {
    final error = Padding(
      padding: const EdgeInsets.all(Dimens.spacing16),
      child: Center(
        child: ErrorDialog(
          errorText: S.of(context).errorLoadingData,
          onRefreshPressed: () => _settingsBloc.add(LoadSettingsEvent()),
          retryIdentifier: 'settings-retry',
        ),
      ),
    );
    // The You tab scrolls the embedded form.
    return widget.embedded ? error : SingleChildScrollView(child: error);
  }

  String _formatNotificationTime(int hour, int minute) {
    final h = hour.toString().padLeft(2, '0');
    final m = minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  Future<void> _onNotificationToggled(
    BuildContext context,
    bool enabled,
    SettingsLoadedState state,
  ) async {
    final l10n = S.of(context);
    final locale = Localizations.localeOf(context);
    final notificationService = locator<NotificationService>();
    await notificationService.initialize();
    if (enabled) {
      final granted = await notificationService.requestPermission();
      if (!granted) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.notificationsPermissionDeniedSnack)),
          );
        }
        return;
      }
    }
    // Saves the choice and schedules or cancels in one step, in turn with
    // any language-change refresh still running.
    await locator<DailyReminderScheduler>().setEnabled(
      enabled,
      locale: locale,
    );
    _settingsBloc.add(LoadSettingsEvent());
  }

  Future<void> _onReminderSkipToggled(BuildContext context, bool skips) async {
    try {
      await locator<DailyReminderScheduler>().setSkipsLoggedDays(
        skips,
        locale: Localizations.localeOf(context),
      );
    } finally {
      // Also after a failure: the switch shows what is saved.
      _settingsBloc.add(LoadSettingsEvent());
    }
  }

  Future<void> _pickNotificationTime(
    BuildContext context,
    TimeOfDay current,
  ) async {
    final locale = Localizations.localeOf(context);
    final picked = await showTimePicker(context: context, initialTime: current);
    if (picked == null) return;
    await locator<DailyReminderScheduler>().setTime(
      picked.hour,
      picked.minute,
      locale: locale,
    );
    _settingsBloc.add(LoadSettingsEvent());
  }

  /// Waits for a choice made in a dialog to be stored, then reloads.
  ///
  /// Also when it could not be stored: the closing dialog has already set
  /// off a reload ([_reloadOnReturn]), which reads the new value while it is
  /// still being written and would leave it on the screen.
  Future<void> _storeAndReload(Future<void> write) async {
    try {
      await write;
    } finally {
      _settingsBloc.add(LoadSettingsEvent());
    }
  }

  void _showFoodUnitsDialog(
    BuildContext context,
    bool currentUsesImperial,
  ) async {
    bool selectedUsesImperial = currentUsesImperial;
    final shouldUpdate = await showDialog<bool?>(
      context: context,
      builder: (context) {
        return AlertDialog(
          contentPadding: EdgeInsets.zero,
          title: Text(S.of(context).settingsFoodUnitsLabel),
          content: StatefulBuilder(
            builder:
                (
                  BuildContext context,
                  void Function(void Function()) setState,
                ) {
                  return RadioGroup<bool>(
                    groupValue: selectedUsesImperial,
                    onChanged: (value) {
                      setState(() {
                        selectedUsesImperial = value ?? false;
                      });
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        RadioListTile<bool>(
                          title: Text(S.of(context).settingsFoodUnitsMetric),
                          value: false,
                        ),
                        RadioListTile<bool>(
                          title: Text(S.of(context).settingsFoodUnitsImperial),
                          value: true,
                        ),
                      ],
                    ),
                  );
                },
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(S.of(context).dialogCancelLabel),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(S.of(context).dialogOKLabel),
            ),
          ],
        );
      },
    );
    if (shouldUpdate == true) {
      await _storeAndReload(
        _settingsBloc.setUsesImperialFoodUnits(selectedUsesImperial),
      );
      _homeBloc.add(LoadItemsEvent());
      // Profile's water goal and the Trends water card follow the food
      // unit too, and both keep their loaded state (#1306).
      _profileBloc.add(LoadProfileEvent());
      reloadDiaryAndTrends();
    }
  }

  void _showHeightUnitsDialog(
    BuildContext context,
    bool currentUsesImperial,
  ) async {
    bool selectedUsesImperial = currentUsesImperial;
    final shouldUpdate = await showDialog<bool?>(
      context: context,
      builder: (context) {
        return AlertDialog(
          contentPadding: EdgeInsets.zero,
          title: Text(S.of(context).settingsHeightUnitsLabel),
          content: StatefulBuilder(
            builder:
                (
                  BuildContext context,
                  void Function(void Function()) setState,
                ) {
                  return RadioGroup<bool>(
                    groupValue: selectedUsesImperial,
                    onChanged: (value) {
                      setState(() {
                        selectedUsesImperial = value ?? false;
                      });
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        RadioListTile<bool>(
                          title: Text(S.of(context).settingsHeightUnitsMetric),
                          value: false,
                        ),
                        RadioListTile<bool>(
                          title: Text(
                            S.of(context).settingsHeightUnitsImperial,
                          ),
                          value: true,
                        ),
                      ],
                    ),
                  );
                },
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(S.of(context).dialogCancelLabel),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(S.of(context).dialogOKLabel),
            ),
          ],
        );
      },
    );
    if (shouldUpdate == true) {
      await _storeAndReload(
        _settingsBloc.setUsesImperialHeightUnits(selectedUsesImperial),
      );
      _profileBloc.add(LoadProfileEvent());
    }
  }

  void _showBodyWeightUnitDialog(
    BuildContext context,
    BodyWeightUnit currentUnit,
  ) async {
    BodyWeightUnit selectedUnit = currentUnit;
    final shouldUpdate = await showDialog<bool?>(
      context: context,
      builder: (context) {
        return AlertDialog(
          contentPadding: EdgeInsets.zero,
          title: Text(S.of(context).settingsBodyWeightUnitLabel),
          content: StatefulBuilder(
            builder:
                (
                  BuildContext context,
                  void Function(void Function()) setState,
                ) {
                  return RadioGroup<BodyWeightUnit>(
                    groupValue: selectedUnit,
                    onChanged: (value) {
                      setState(() {
                        selectedUnit = value ?? BodyWeightUnit.kg;
                      });
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        RadioListTile<BodyWeightUnit>(
                          title: Text(S.of(context).kgLabel),
                          value: BodyWeightUnit.kg,
                        ),
                        RadioListTile<BodyWeightUnit>(
                          title: Text(S.of(context).lbsLabel),
                          value: BodyWeightUnit.lb,
                        ),
                        RadioListTile<BodyWeightUnit>(
                          title: Text(S.of(context).stLabel),
                          value: BodyWeightUnit.st,
                        ),
                      ],
                    ),
                  );
                },
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(S.of(context).dialogCancelLabel),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(S.of(context).dialogOKLabel),
            ),
          ],
        );
      },
    );
    if (shouldUpdate == true) {
      await _storeAndReload(
        _settingsBloc.setBodyWeightUnit(selectedUnit),
      );
      // Body weight shows on the profile card, the home weight chip, and the
      // Trends weight chart, so all three need to re-read the new unit. Keep
      // the Trends range the user had picked rather than snapping back to the
      // default.
      _profileBloc.add(LoadProfileEvent());
      _homeBloc.add(const LoadItemsEvent());
      final trendsState = _trendsBloc.state;
      _trendsBloc.add(
        LoadTrendsEvent(
          rangeDays: trendsState is TrendsLoaded ? trendsState.rangeDays : 7,
        ),
      );
    }
  }

  // #177, #1716: Pick between kilocalories (default), kilojoules and
  // watt-hours for the energy display unit. Internal storage stays in kcal; this only
  // toggles how energy is rendered everywhere it appears.
  void _showEnergyUnitDialog(
    BuildContext context,
    EnergyUnit currentEnergyUnit,
  ) async {
    // Looked up now: Settings may be gone once the choice is stored, and the
    // rest of the app still has to follow it.
    final energyUnitProvider = Provider.of<EnergyUnitProvider>(
      context,
      listen: false,
    );
    EnergyUnit selectedEnergyUnit = currentEnergyUnit;
    final shouldUpdate = await showDialog<bool?>(
      context: context,
      builder: (context) {
        return AlertDialog(
          contentPadding: EdgeInsets.zero,
          title: Text(S.of(context).settingsEnergyUnitLabel),
          content: StatefulBuilder(
            builder:
                (
                  BuildContext context,
                  void Function(void Function()) setState,
                ) {
                  return RadioGroup<EnergyUnit>(
                    groupValue: selectedEnergyUnit,
                    onChanged: (value) {
                      setState(() {
                        selectedEnergyUnit = value ?? EnergyUnit.kcal;
                      });
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        RadioListTile<EnergyUnit>(
                          title: Text(S.of(context).energyUnitKcalLabel),
                          value: EnergyUnit.kcal,
                        ),
                        RadioListTile<EnergyUnit>(
                          title: Text(S.of(context).energyUnitKjLabel),
                          value: EnergyUnit.kJ,
                        ),
                        RadioListTile<EnergyUnit>(
                          title: Text(S.of(context).energyUnitWhLabel),
                          value: EnergyUnit.wh,
                        ),
                      ],
                    ),
                  );
                },
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(S.of(context).dialogCancelLabel),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(S.of(context).dialogOKLabel),
            ),
          ],
        );
      },
    );
    if (shouldUpdate == true) {
      await _storeAndReload(_settingsBloc.setEnergyUnit(selectedEnergyUnit));
      energyUnitProvider.updateEnergyUnit(selectedEnergyUnit);
    }
  }

  void _showEnergyEquationDialog(
    BuildContext context,
    EnergyEquationEntity equation,
  ) {
    showDialog(
      context: context,
      builder: (context) => EnergyEquationDialog(
        initialEquation: equation,
        settingsBloc: _settingsBloc,
        profileBloc: _profileBloc,
        homeBloc: _homeBloc,
      ),
    );
  }

  void _showKcalAdjustmentDialog(
    BuildContext context,
    EnergyEquationEntity equation,
  ) {
    showDialog(
      context: context,
      builder: (context) => KcalAdjustmentDialog(
        settingsBloc: _settingsBloc,
        profileBloc: _profileBloc,
        homeBloc: _homeBloc,
        energyEquation: equation,
      ),
    );
  }

  void _openWeekdayKcalTargetsScreen(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WeekdayKcalTargetsScreen(
          settingsBloc: _settingsBloc,
          profileBloc: _profileBloc,
          homeBloc: _homeBloc,
        ),
      ),
    );
  }

  void _showMacroSplitDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) =>
          MacroSplitDialog(settingsBloc: _settingsBloc, homeBloc: _homeBloc),
    );
  }

  void _showPerMealKcalShareDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => PerMealKcalShareDialog(
        settingsBloc: _settingsBloc,
        homeBloc: _homeBloc,
        calendarDayBloc: _calendarDayBloc,
      ),
    );
  }

  void _showExtraMealsDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => ExtraMealsDialog(
        settingsBloc: _settingsBloc,
        homeBloc: _homeBloc,
        calendarDayBloc: _calendarDayBloc,
      ),
    );
  }

  void _openNutrientGoalsScreen(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NutrientGoalsScreen(
          settingsBloc: _settingsBloc,
          profileBloc: _profileBloc,
          diaryBloc: _diaryBloc,
          calendarDayBloc: _calendarDayBloc,
          homeBloc: _homeBloc,
        ),
      ),
    );
  }

  void _showDayBoundaryDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => DiaryDayBoundaryDialog(
        settingsBloc: _settingsBloc,
        homeBloc: _homeBloc,
        diaryBloc: _diaryBloc,
        calendarDayBloc: _calendarDayBloc,
      ),
    );
  }

  void _showExportImportDialog(BuildContext context) {
    showDialog(context: context, builder: (context) => ExportImportDialog());
  }

  void _showImportCustomFoodDataDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => ImportCustomFoodDataDialog(),
    );
  }

  void _openNutrientVisibilityScreen(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const NutrientVisibilityScreen()),
    );
  }

  void _openTrendsChartOrderScreen(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const TrendsChartOrderScreen()),
    );
  }

  Future<void> _refreshAiAssistState() async {
    final summary = await _aiCredentials.readSummary();
    final hidden = await _aiCredentials.isHidden();
    if (!mounted) return;
    setState(() {
      _aiHidden = hidden;
      _aiConfigured = summary.configured;
      _aiEnabled = summary.enabled;
      _aiEndpoint = summary.endpoint;
      _aiProvider = summary.provider;
    });
  }

  /// The tile is the only place the destination is visible without opening
  /// the dialog, so the "on" state names it.
  ///
  /// The switch itself lives in [aiAssistSubtitle], shared with onboarding's
  /// Other options page since #728 — one exhaustive site rather than two that
  /// can disagree about who is being sent to.
  String? _aiAssistSubtitle(BuildContext context) => aiAssistSubtitle(
    S.of(context),
    configured: _aiConfigured,
    endpoint: _aiEndpoint,
    enabled: _aiEnabled,
    provider: _aiProvider,
  );

  Future<void> _openAiAssistDialog(BuildContext context) async {
    await AiAssistDialog.show(
      context,
      _aiCredentials,
      probeRunner: _aiProbeRunner,
    );
    // Unconditionally, not only when the dialog reports a change: the
    // subtitle is cheap to recompute and a stale one misdescribes what
    // leaves the device.
    await _refreshAiAssistState();
  }

  void _openFoodSourcesScreen(BuildContext context) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const FoodSourcesScreen()));
  }

  void _openDiaryImportScreen(BuildContext context) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const DiaryImportScreen()));
  }

  void _openHealthSyncScreen(BuildContext context) {
    // The named route rather than a direct push: Health Connect can ask for
    // this same screen from outside the app (#927), and one registration is
    // easier to keep honest than two ways in.
    Navigator.of(context).pushNamed(NavigationOptions.healthSyncRoute);
  }

  Future<void> _confirmClearOffCache(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(S.of(context).clearOffCacheConfirmTitle),
        content: Text(S.of(context).clearOffCacheConfirmContent),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(S.of(context).dialogCancelLabel),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(S.of(context).dialogOKLabel),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _settingsBloc.clearOffCache();
    }
  }

  Future<void> _confirmDeleteAllData(BuildContext context) async {
    final l10n = S.of(context);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.settingsDeleteAllDataConfirmTitle),
        content: Text(l10n.settingsDeleteAllDataConfirmContent),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.dialogCancelLabel),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.settingsDeleteAllDataConfirmAction),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final provider = locator<HiveDBProvider>();
    final wiped = provider.activeProfileId;
    final exportCleared = await runBehindProgress(
      navigator,
      locator<DeleteAllUserDataUsecase>().deleteAll,
    );
    // Not "if mounted": the wiped profile must not stay on screen, whether
    // or not Settings still is. A profile switched to meanwhile has its data.
    if (navigator.mounted && provider.activeProfileId == wiped) {
      navigator.pushNamedAndRemoveUntil(
        NavigationOptions.onboardingRoute,
        (_) => false,
      );
    }
    if (!exportCleared) showHealthEntriesRemain(messenger, l10n);
  }

  /// Format a byte count for display in the cache-clear tile subtitle.
  /// Uses KB up to 1 MB, then MB with one decimal place above that.
  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  void _showThemeDialog(BuildContext context, AppThemeEntity currentAppTheme) {
    AppThemeEntity selectedTheme = currentAppTheme;
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          contentPadding: EdgeInsets.zero,
          title: Text(S.of(context).settingsThemeLabel),
          content: StatefulBuilder(
            builder:
                (
                  BuildContext context,
                  void Function(void Function()) setState,
                ) {
                  return RadioGroup(
                    groupValue: selectedTheme,
                    onChanged: (value) {
                      setState(() {
                        selectedTheme = value as AppThemeEntity;
                      });
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        RadioListTile(
                          title: Text(
                            S.of(context).settingsThemeSystemDefaultLabel,
                          ),
                          value: AppThemeEntity.system,
                        ),
                        RadioListTile(
                          title: Text(S.of(context).settingsThemeLightLabel),
                          value: AppThemeEntity.light,
                        ),
                        RadioListTile(
                          title: Text(S.of(context).settingsThemeDarkLabel),
                          value: AppThemeEntity.dark,
                        ),
                      ],
                    ),
                  );
                },
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
              },
              child: Text(S.of(context).dialogCancelLabel),
            ),
            TextButton(
              onPressed: () async {
                final themeModeProvider = Provider.of<ThemeModeProvider>(
                  context,
                  listen: false,
                );
                Navigator.of(context).pop();
                await _storeAndReload(_settingsBloc.setAppTheme(selectedTheme));
                themeModeProvider.updateTheme(selectedTheme);
              },
              child: Text(S.of(context).dialogOKLabel),
            ),
          ],
        );
      },
    );
  }

  String? _localeDisplayName(String? code) => shippedLocales[code];

  // Sentinel value meaning "follow system locale"
  static const _systemLocale = '';

  void _showLanguageDialog(BuildContext context, String? currentLocale) {
    String selectedCode = currentLocale ?? _systemLocale;
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          contentPadding: EdgeInsets.zero,
          title: Text(S.of(context).settingsLanguageLabel),
          content: StatefulBuilder(
            builder:
                (
                  BuildContext context,
                  void Function(void Function()) setState,
                ) {
                  return RadioGroup<String>(
                    groupValue: selectedCode,
                    onChanged: (v) =>
                        setState(() => selectedCode = v as String),
                    // The list outgrows a short phone, so it scrolls
                    // between the title and the buttons (#1331).
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          RadioListTile<String>(
                            title: Text(
                              S.of(context).settingsThemeSystemDefaultLabel,
                            ),
                            value: _systemLocale,
                          ),
                          ...shippedLocales.entries.map(
                            (e) => RadioListTile<String>(
                              title: Text(e.value),
                              value: e.key,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(S.of(context).dialogCancelLabel),
            ),
            TextButton(
              onPressed: () {
                final locale = selectedCode.isEmpty ? null : selectedCode;
                final localeProvider = Provider.of<LocaleProvider>(
                  context,
                  listen: false,
                );
                final configRepo = locator<ConfigRepository>();
                // Keep Android's per-app language picker in step, so someone
                // who later looks there finds the language they chose here
                // rather than a stale one. A no-op off Android and below
                // API 33. The pushed value is read back and recorded, so a
                // later clear in Android's picker is honoured even if this
                // pick never fires a locale-change callback. The whole write
                // shares the lock runtime reconciliation runs under, so an
                // OS clear being reconciled cannot undo it halfway.
                unawaited(
                  applyInAppLocaleChoice(
                    lock: localeSyncLock,
                    localeCode: locale,
                    persistSelectedLocale: _settingsBloc.setSelectedLocale,
                    applyToApp: () {
                      _settingsBloc.add(LoadSettingsEvent());
                      localeProvider.updateLocale(
                        locale != null ? Locale(locale) : null,
                      );
                    },
                    pushToSystem: AppLocaleService.setApplicationLocale,
                    readSystemTag: AppLocaleService.getApplicationLocale,
                    markLocaleSyncSeeded: configRepo.setLocaleSyncSeeded,
                    clearLocaleSyncSeeded: configRepo.clearLocaleSyncSeeded,
                  ),
                );
                Navigator.of(context).pop();
              },
              child: Text(S.of(context).dialogOKLabel),
            ),
          ],
        );
      },
    );
  }

  void _showDisclaimerDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) {
        return const DisclaimerDialog();
      },
    );
  }

  void _showReportErrorDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(S.of(context).settingsReportErrorLabel),
          content: Text(S.of(context).reportErrorDialogText),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
              },
              child: Text(S.of(context).dialogCancelLabel),
            ),
            TextButton(
              onPressed: () async {
                _reportError(context);
                Navigator.of(context).pop();
              },
              child: Text(S.of(context).dialogOKLabel),
            ),
          ],
        );
      },
    );
  }

  Future<void> _reportError(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final errorText = S.of(context).errorOpeningEmail;

    // Cannot open email app: show error snackbar.
    if (await tryLaunchExternalUrl(
      "mailto:${AppConst.reportErrorEmail}?subject=Report_Error",
      mode: LaunchMode.platformDefault,
    )) {
      return;
    }
    messenger.showSnackBar(SnackBar(content: Text(errorText)));
  }

  void _showPrivacyDialog(
    BuildContext context,
    bool hasAcceptedAnonymousData, {
    required bool isDemoData,
  }) async {
    // Crash reporting is not meaningful on synthetic demo data, so a demo
    // profile can't turn it on. The choice is shared by every profile,
    // though, and another one may have turned it on: show it as it is, and
    // lock the control only while it is off, so it can still be turned off.
    final locked = isDemoData && !hasAcceptedAnonymousData;
    bool switchActive = hasAcceptedAnonymousData;
    // Set while a save runs, so a second tap on OK does nothing. A save that
    // fails lets the user try again.
    bool saving = false;
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(S.of(context).settingsPrivacySettings),
          content: StatefulBuilder(
            builder:
                (
                  BuildContext context,
                  void Function(void Function()) setState,
                ) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(S.of(context).sendCrashReports),
                        value: switchActive,
                        onChanged: locked
                            ? null
                            : (bool value) {
                                setState(() {
                                  switchActive = value;
                                });
                              },
                      ),
                      if (locked) ...[
                        const SizedBox(height: Dimens.spacing8),
                        Text(
                          S.of(context).settingsDemoPrivacyNote,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ],
                  );
                },
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
              },
              child: Text(S.of(context).dialogCancelLabel),
            ),
            TextButton(
              onPressed: () async {
                if (saving) return;
                saving = true;
                try {
                  await _settingsBloc.setHasAcceptedAnonymousData(switchActive);
                } finally {
                  saving = false;
                }
                if (!switchActive) Sentry.close();
                _settingsBloc.add(LoadSettingsEvent());
                // Back, Cancel or a tap outside during the save has closed
                // the dialog already, and it stays mounted while it fades
                // out: another pop would close Settings below it.
                if (!context.mounted ||
                    ModalRoute.of(context)?.isCurrent == false) {
                  return;
                }
                Navigator.of(context).pop();
              },
              child: Text(S.of(context).dialogOKLabel),
            ),
          ],
        );
      },
    );
  }

  void _showAboutDialog(BuildContext context) async {
    PackageInfo packageInfo = await PackageInfo.fromPlatform();
    if (context.mounted) {
      showAboutDialog(
        context: context,
        applicationName: S.of(context).appTitle,
        applicationIcon: SizedBox(
          width: 40,
          child: Image.asset(
            Theme.of(context).brightness == Brightness.dark
                ? 'assets/icon/ont_logo_square_color_white_1024x1024.png'
                : 'assets/icon/ont_logo_square_color_back_1024x1024.png',
          ),
        ),
        applicationVersion: packageInfo.version,
        applicationLegalese: S.of(context).appLicenseLabel,
        children: [
          TextButton(
            onPressed: () {
              _launchSourceCodeUrl(context);
            },
            child: Row(
              children: [
                const Icon(Icons.code_outlined),
                const SizedBox(width: Dimens.spacing8),
                Text(S.of(context).settingsSourceCodeLabel),
              ],
            ),
          ),
          TextButton(
            onPressed: () {
              _launchPrivacyPolicyUrl(context);
            },
            child: Row(
              children: [
                const Icon(Icons.policy_outlined),
                const SizedBox(width: Dimens.spacing8),
                Text(S.of(context).privacyPolicyLabel),
              ],
            ),
          ),
        ],
      );
    }
  }

  void _launchSourceCodeUrl(BuildContext context) async {
    openUrlOrShowError(context, AppConst.sourceCodeUrl);
  }

  void _launchPrivacyPolicyUrl(BuildContext context) async {
    openUrlOrShowError(
      context,
      URLConst.privacyPolicyFor(Localizations.localeOf(context).languageCode),
    );
  }
}

String _accentSubtitle(
  BuildContext context, {
  required bool useMaterialYou,
  required int? accentColor,
}) {
  final isAndroid = Theme.of(context).platform == TargetPlatform.android;
  if (isAndroid && useMaterialYou) {
    return S.of(context).settingsAccentSubtitleMaterialYou;
  }
  if (accentColor != null) {
    return accentName(context, accentColor) ??
        S.of(context).settingsAccentSubtitleCustom;
  }
  return S.of(context).settingsAccentSubtitleDefault;
}

class _AccentTrailingSwatch extends StatelessWidget {
  final bool useMaterialYou;
  final int? accentColor;

  const _AccentTrailingSwatch({
    required this.useMaterialYou,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final isAndroid = Theme.of(context).platform == TargetPlatform.android;
    if (isAndroid && useMaterialYou) {
      return Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const SweepGradient(
            colors: <Color>[
              Color(0xFFFF5252),
              Color(0xFFFFD740),
              Color(0xFF69F0AE),
              Color(0xFF40C4FF),
              Color(0xFFB388FF),
              Color(0xFFFF5252),
            ],
          ),
        ),
      );
    }
    final color = accentColor != null
        ? resolveAccentColor(accentColor!, Theme.of(context).brightness)
        : const Color(0xFF43A047); // default green disc preview
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

/// Switch variant of [SettingsTile] for the boolean toggles.
class _SettingsSwitchTile extends StatelessWidget {
  final String? identifier;
  final AppPalette palette;
  final IconData icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SettingsSwitchTile({
    this.identifier,
    required this.palette,
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final text = Theme.of(context).textTheme;
    final tile = SwitchListTile(
      secondary: SettingsIconChip(palette: palette, icon: icon, color: accent),
      title: Text(
        title,
        style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      ),
      subtitle: subtitle != null
          ? Text(
              subtitle!,
              style: text.bodyMedium?.copyWith(color: palette.textMuted),
            )
          : null,
      value: value,
      onChanged: onChanged,
    );
    if (identifier == null) return tile;
    return Semantics(identifier: identifier!, child: tile);
  }
}
