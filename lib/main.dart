import 'dart:async';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/l10n/app_locales.dart';
import 'package:opennutritracker/core/presentation/main_screen.dart';
import 'package:opennutritracker/core/presentation/splash_screen.dart';
import 'package:opennutritracker/core/presentation/storage_recovery_app.dart';
import 'package:opennutritracker/core/presentation/widgets/image_full_screen.dart';
import 'package:opennutritracker/core/presentation/widgets/keyboard_dismisser.dart';
import 'package:opennutritracker/core/styles/accent_colors.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/app_locale_service.dart';
import 'package:opennutritracker/core/utils/app_locale_sync.dart';
import 'package:opennutritracker/core/utils/daily_reminder_scheduler.dart';
import 'package:opennutritracker/core/utils/data_files_copy.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/core/utils/env.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/hive_storage_integrity_exception.dart';
import 'package:opennutritracker/core/utils/profile_bootstrap.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/logger_config.dart';
import 'package:opennutritracker/core/utils/sentry_config.dart';
import 'package:opennutritracker/core/utils/startup_failure.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/compact_layout_provider.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locale_provider.dart';
import 'package:opennutritracker/core/utils/theme_mode_provider.dart';
import 'package:opennutritracker/features/activity_detail/activity_detail_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/screens/bulk_add_screen.dart';
import 'package:opennutritracker/features/add_activity/presentation/add_activity_screen.dart';
import 'package:opennutritracker/features/custom_trackers/presentation/manage_custom_trackers_screen.dart';
import 'package:opennutritracker/features/add_activity/presentation/describe_activity_screen.dart';
import 'package:opennutritracker/features/diary/presentation/period_summary_screen.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/features/onboarding/onboarding_screen.dart';
import 'package:opennutritracker/features/fasting/presentation/fasting_screen.dart';
import 'package:opennutritracker/features/profile/presentation/screens/manage_profiles_screen.dart';
import 'package:opennutritracker/features/profile/presentation/waist_history_screen.dart';
import 'package:opennutritracker/features/profile/presentation/body_fat_history_screen.dart';
import 'package:opennutritracker/features/profile/presentation/weight_history_screen.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_switch_coordinator.dart';
import 'package:opennutritracker/features/recipes/data/mealie_client.dart';
import 'package:opennutritracker/features/recipes/data/mealie_connection_storage.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/import_recipe_scanner_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/mealie_connection_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/mealie_recipes_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_file_import_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_import_review_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_builder_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_detail_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipes_page.dart';
import 'package:opennutritracker/features/home/presentation/screens/import_activity_scanner_screen.dart';
import 'package:opennutritracker/features/home/presentation/screens/import_meal_scanner_screen.dart';
import 'package:opennutritracker/features/scanner/scanner_screen.dart';
import 'package:opennutritracker/features/kept_barcodes/presentation/kept_barcodes_screen.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/settings/domain/auto_export_service.dart';
import 'package:opennutritracker/features/settings/domain/daily_totals_service.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/tip_jar_cubit.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/accent_colour_screen.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/auto_export_screen.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/daily_totals_screen.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/health_sync_screen.dart';
import 'package:opennutritracker/features/settings/settings_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// The locales the app resolves against: gen-l10n's list narrowed to the
/// shipped languages, computed once (WidgetsApp compares the list by
/// identity, so a fresh list per build would re-resolve on every rebuild).
final _appLocales = appLocales(S.supportedLocales);

/// Best-effort: a notification plugin that fails is logged, never allowed to
/// keep the app from opening or to escape a language change.
Future<void> _refreshDailyReminder(Locale? locale) =>
    locator<DailyReminderScheduler>().refresh(locale: locale);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LoggerConfig.intiLogger();
  await _bootstrapApp();
}

/// Ends on the app or on a screen that says why not, never on neither.
/// [locatorReady] is true for a retry after a start that got past the locator:
/// that one holds services which already run, so it is not filled again.
/// [noProfileOpen] is why a failed profile switch left the running app without
/// a profile: it goes straight to the screen, whose Retry opens one again.
/// [profileReady] stays false until that one is open and repaired.
Future<void> _bootstrapApp({
  bool locatorReady = false,
  bool profileReady = true,
  AsyncError? noProfileOpen,
}) async {
  final log = Logger('main');
  try {
    if (noProfileOpen != null) {
      Error.throwWithStackTrace(noProfileOpen.error, noProfileOpen.stackTrace);
    }
    if (!locatorReady) {
      // A start that stopped inside initLocator left registrations behind.
      await locator.reset();
      await initLocator(
        // In this zone, not in that of the switch, which holds a lock.
        onNoProfileOpen: Zone.current.bindBinaryCallbackGuarded(
          (Object error, StackTrace stackTrace) => unawaited(
            _bootstrapApp(
              locatorReady: true,
              profileReady: false,
              noProfileOpen: AsyncError(error, stackTrace),
            ),
          ),
        ),
      );
      locatorReady = true;
    } else if (!profileReady) {
      await bootstrapActiveProfile(locator(), locator());
      // The recovery screen may have dropped damaged entries.
      await prepareActiveProfile();
      profileReady = true;
      if (await locator<UserDataSource>().hasUserData()) {
        ProfileSwitchCoordinator.reloadTabBlocs();
      }
    }
    await _startApp();
  } on HiveStorageIntegrityException catch (error, stackTrace) {
    // Consent (and thus Sentry) lives in the encrypted Config Hive box, so it
    // cannot be read on this path. Keep diagnostics local and preserve the
    // database files while giving the user a safe, retryable recovery screen.
    log.severe(
      'Local database integrity failure during bootstrap '
      '(code=${error.code}). Not reporting to Sentry before consent.',
      error,
      stackTrace,
    );
    final backupFolders = await HiveDBProvider.repairBackupFolders();
    runApp(
      StorageRecoveryApp(
        errorCode: error.code,
        backupFolders: backupFolders,
        onRetry: () => _bootstrapApp(
          locatorReady: locatorReady,
          profileReady: profileReady,
        ),
        onSaveFiles: DataFilesCopy(errorCode: error.code).save,
        damagedBoxes: error.damagedBoxes,
        onRecover: error.recover,
      ),
    );
  } catch (error, stackTrace) {
    final failure = StartupFailure.of(error);
    // Only the type: the text of an error can quote stored values.
    log.severe(
      'Start failed (code=${failure.code}, ${error.runtimeType}). '
      'Not reporting to Sentry.',
      error,
      stackTrace,
    );
    runApp(
      StorageRecoveryApp(
        errorCode: failure.code,
        startupFailure: failure,
        onRetry: () => _bootstrapApp(
          locatorReady: locatorReady,
          profileReady: profileReady,
        ),
      ),
    );
  }
}

/// Everything between a filled locator and the first frame.
Future<void> _startApp() async {
  final log = Logger('main');

  // Finish tip purchases an earlier run left open, and on Google Play
  // consume leftover tips, before anything else can buy one (#1536).
  // Again on every return to the foreground, for a payment that cleared
  // while the app was in the background.
  unawaited(locator<TipJarCubit>().start());
  locator<TipJarCubit>().watchAppResumes();

  // Resumes an automatic export the last run did not get to (#1356).
  if (AutoExportService.isSupported) locator<AutoExportService>().start();
  // Sends daily totals the last run did not get to, if the user set an
  // address for them (#1674).
  locator<DailyTotalsService>().start();

  // Drop cached remote-search results that haven't been touched in 90
  // days. Done once per app start; no need to schedule a recurring task.
  unawaited(
    locator<RemoteSearchCacheDataSource>().pruneStale(const Duration(days: 90)),
  );
  // Read once ahead of the add-food screen, so a user who hid the AI
  // features never sees the Snap meal tile appear for a frame (#1518).
  unawaited(locator<AiCredentialStorage>().isHidden());

  final isUserInitialized = await locator<UserDataSource>().hasUserData();
  final configRepo = locator<ConfigRepository>();

  final config = await configRepo.getConfig();
  // Android's own per-app language picker and ours are two doors into the
  // same setting, so ask the system what it holds before trusting what we
  // saved. See [reconcileAppLocale] for which side wins and why.
  final systemLocale = await AppLocaleService.getApplicationLocale();
  final localeCode = await reconcileAppLocale(
    savedLocaleCode: await configRepo.getSelectedLocale(),
    systemLocaleTag: systemLocale.tag,
    systemTagReadFailed: systemLocale.readFailed,
    localeSyncSeeded: await configRepo.getLocaleSyncSeeded(),
    supportedLocales: _appLocales,
    persistSelectedLocale: configRepo.setSelectedLocale,
    pushToSystem: AppLocaleService.setApplicationLocale,
    readSystemTag: AppLocaleService.getApplicationLocale,
    markLocaleSyncSeeded: configRepo.setLocaleSyncSeeded,
    clearLocaleSyncSeeded: configRepo.clearLocaleSyncSeeded,
  );
  final savedLocale = localeCode != null ? Locale(localeCode) : null;

  // #312: Restore scheduled notifications after app start / device reboot,
  // in the user's language. Android re-applies the channel name/description
  // on every (re)registration, and they surface in the OS settings, so this
  // keeps them from reverting to English on each launch. Runs after
  // [reconcileAppLocale] so it uses the language the app ends up in, not the
  // one saved before the OS was consulted. A language change while the app
  // runs reschedules through [LocaleProvider] (#1366).
  // Not awaited: it queues on the scheduler at once, so Settings still runs
  // after it, but start-up never waits on (or fails with) the plugin.
  unawaited(_refreshDailyReminder(savedLocale));
  // Again after travelling, once the app is back in the foreground.
  locator<DailyReminderScheduler>().watchAppResumes();
  // #538: logging food can leave the next reminder out, and deleting it can
  // bring that reminder back.
  locator<IntakeRepository>().listen(
    locator<DailyReminderScheduler>().foodChanged,
  );
  final hasAcceptedAnonymousData = await configRepo
      .getConfigHasAcceptedAnonymousData();
  final savedAppTheme = await configRepo.getConfigAppTheme();
  final savedEnergyUnit = config.energyUnit;
  final savedUseMaterialYou = config.useMaterialYou;
  final savedAccentColor = config.accentColor;
  final savedShowEnergyAndMacros = config.showEnergyAndMacros;
  final savedCompactLayout = config.compactLayout;

  // If the user has accepted anonymous data collection, run the app with
  // sentry enabled, else run without it
  if (kReleaseMode && hasAcceptedAnonymousData) {
    log.info('Starting App with Sentry enabled ...');
    await _runAppWithSentryReporting(
      isUserInitialized,
      savedAppTheme,
      savedLocale,
      savedEnergyUnit,
      savedUseMaterialYou,
      savedAccentColor,
      showEnergyAndMacros: savedShowEnergyAndMacros,
      compactLayout: savedCompactLayout,
    );
  } else {
    log.info('Starting App ...');
    runAppWithChangeNotifiers(
      isUserInitialized,
      savedAppTheme,
      savedLocale,
      savedEnergyUnit,
      savedUseMaterialYou,
      savedAccentColor,
      showEnergyAndMacros: savedShowEnergyAndMacros,
      compactLayout: savedCompactLayout,
    );
  }
}

Future<void> _runAppWithSentryReporting(
  bool isUserInitialized,
  AppThemeEntity savedAppTheme,
  Locale? savedLocale,
  EnergyUnit savedEnergyUnit,
  bool savedUseMaterialYou,
  int? savedAccentColor, {
  required bool showEnergyAndMacros,
  required bool compactLayout,
}) async {
  await SentryFlutter.init(
    (options) => configureSentryOptions(options, dsn: Env.sentryDns),
    appRunner: () => runAppWithChangeNotifiers(
      isUserInitialized,
      savedAppTheme,
      savedLocale,
      savedEnergyUnit,
      savedUseMaterialYou,
      savedAccentColor,
      showEnergyAndMacros: showEnergyAndMacros,
      compactLayout: compactLayout,
    ),
  );
}

void runAppWithChangeNotifiers(
  bool userInitialized,
  AppThemeEntity savedAppTheme,
  Locale? savedLocale,
  EnergyUnit savedEnergyUnit,
  bool savedUseMaterialYou,
  int? savedAccentColor, {
  // Required, so no caller can start the app with hidden figures showing.
  required bool showEnergyAndMacros,
  required bool compactLayout,
}) => runApp(
  MultiProvider(
    providers: [
      ChangeNotifierProvider(
        create: (_) => ThemeModeProvider(
          appTheme: savedAppTheme,
          useMaterialYou: savedUseMaterialYou,
          accentColor: savedAccentColor,
        ),
      ),
      ChangeNotifierProvider(
        create: (_) => LocaleProvider(
          locale: savedLocale,
          onChanged: (locale) => unawaited(_refreshDailyReminder(locale)),
          calorieWidgetStore: locator<CalorieWidgetStore>(),
          relabelCalorieWidget: !userInitialized,
        ),
      ),
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(energyUnit: savedEnergyUnit),
      ),
      ChangeNotifierProvider(
        create: (_) =>
            EnergyMacrosVisibilityProvider(shown: showEnergyAndMacros),
      ),
      ChangeNotifierProvider(
        create: (_) => CompactLayoutProvider(isCompact: compactLayout),
      ),
    ],
    child: OpenNutriTrackerApp(userInitialized: userInitialized),
  ),
);

class OpenNutriTrackerApp extends StatefulWidget {
  final bool userInitialized;

  const OpenNutriTrackerApp({super.key, required this.userInitialized});

  @override
  State<OpenNutriTrackerApp> createState() => _OpenNutriTrackerAppState();
}

class _OpenNutriTrackerAppState extends State<OpenNutriTrackerApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Android delivers this when someone changes the app's language from
  /// Settings -> Apps -> OpenNutriTracker -> Language while the app is alive.
  /// `MaterialApp.locale` is pinned to our own saved choice, so without
  /// adopting the new value here that picker would appear to do nothing.
  @override
  void didChangeLocales(List<Locale>? locales) {
    super.didChangeLocales(locales);
    unawaited(_adoptSystemLocale());
  }

  /// True while [_adoptSystemLocale] is between its awaits; a second entry
  /// then only queues a re-run instead of racing the first.
  bool _adoptingSystemLocale = false;
  bool _adoptSystemLocaleQueued = false;

  /// The same [reconcileAppLocale] the launch path runs, deliberately: this
  /// fires for any locale change — the per-app picker, but also a plain
  /// system-language change on platforms with no per-app override — and a
  /// second hand-rolled copy of the decision table here could disagree with
  /// the launch one about the same OS state within one session. Only the
  /// screen update is local; every persistence decision stays in one place.
  ///
  /// Serialized against itself: reconciling can change the locale (the
  /// migration push), which re-fires [didChangeLocales] while the first run
  /// is still mid-flight. Overlapping runs would read the same pre-write
  /// config snapshot and double-apply it, so a run arriving early is queued
  /// and replayed once the current one finishes — dropped instead of
  /// queued, it could miss a clear that arrived mid-run.
  Future<void> _adoptSystemLocale() async {
    if (_adoptingSystemLocale) {
      _adoptSystemLocaleQueued = true;
      return;
    }
    _adoptingSystemLocale = true;
    try {
      do {
        _adoptSystemLocaleQueued = false;
        // Shared with the in-app picker: see [LocaleSyncLock].
        await localeSyncLock.run(_reconcileAndAdoptLocale);
      } while (_adoptSystemLocaleQueued);
    } finally {
      _adoptingSystemLocale = false;
    }
  }

  Future<void> _reconcileAndAdoptLocale() async {
    final configRepo = locator<ConfigRepository>();
    final systemLocale = await AppLocaleService.getApplicationLocale();
    final localeCode = await reconcileAppLocale(
      savedLocaleCode: await configRepo.getSelectedLocale(),
      systemLocaleTag: systemLocale.tag,
      systemTagReadFailed: systemLocale.readFailed,
      localeSyncSeeded: await configRepo.getLocaleSyncSeeded(),
      supportedLocales: _appLocales,
      persistSelectedLocale: configRepo.setSelectedLocale,
      pushToSystem: AppLocaleService.setApplicationLocale,
      readSystemTag: AppLocaleService.getApplicationLocale,
      markLocaleSyncSeeded: configRepo.setLocaleSyncSeeded,
      clearLocaleSyncSeeded: configRepo.clearLocaleSyncSeeded,
    );
    // Persistence above deliberately ran to completion regardless of widget
    // lifetime — what is saved must not depend on whether this State is
    // still mounted. Only the on-screen update needs the live context.
    if (!mounted) return;

    final localeProvider = Provider.of<LocaleProvider>(context, listen: false);
    if (localeProvider.locale?.languageCode == localeCode) {
      // Reconciliation kept the in-app language. While that is "System
      // default", this event may be a device language change: MaterialApp
      // follows it by itself; the reminder the OS holds does not (#1366).
      localeProvider.systemLocalesChanged();
      return;
    }

    localeProvider.updateLocale(localeCode != null ? Locale(localeCode) : null);
    // The config was rewritten above, and the singleton SettingsBloc only
    // reloads on LoadSettingsEvent: without this the Language tile and the
    // picker's preselection keep the pre-reconcile value, and confirming the
    // picker would push back the override the user just cleared in the OS.
    locator<SettingsBloc>().add(LoadSettingsEvent());
  }

  @override
  Widget build(BuildContext context) {
    // #415: DynamicColorBuilder hands back null on platforms that don't
    // support wallpaper-derived colours (iOS, older Android, desktop test
    // builds), so the static palette always remains as a graceful fallback.
    final themeProvider = Provider.of<ThemeModeProvider>(context);
    final useMaterialYou = themeProvider.useMaterialYou;
    final accentColor = themeProvider.accentColor;
    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) {
        // The friendly-flat canvas, surfaces and macro colours are fixed; only
        // the single vivid accent follows the user. Material You (when enabled)
        // or a picked accent drives that one role, otherwise the brand green.
        AppPalette light = AppPalette.light;
        AppPalette dark = AppPalette.dark;
        if (useMaterialYou && lightDynamic != null && darkDynamic != null) {
          light = light.withAccent(lightDynamic.harmonized().primary);
          dark = dark.withAccent(darkDynamic.harmonized().primary);
        } else if (accentColor != null) {
          light = light.withAccent(
            resolveAccentColor(accentColor, Brightness.light),
          );
          dark = dark.withAccent(
            resolveAccentColor(accentColor, Brightness.dark),
          );
        }
        return _buildMaterialApp(context, light, dark);
      },
    );
  }

  Widget _buildMaterialApp(
    BuildContext context,
    AppPalette lightPalette,
    AppPalette darkPalette,
  ) {
    return MaterialApp(
      onGenerateTitle: (context) => S.of(context).appTitle,
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(lightPalette),
      darkTheme: buildAppTheme(darkPalette),
      themeMode: Provider.of<ThemeModeProvider>(context).themeMode,
      locale: Provider.of<LocaleProvider>(context).locale,
      localizationsDelegates: const [
        S.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: _appLocales,
      // Above the Navigator, so dialogs and sheets are covered too.
      builder: (context, child) =>
          KeyboardDismisser(child: child ?? const SizedBox.shrink()),
      initialRoute: NavigationOptions.splashRoute,
      routes: {
        NavigationOptions.splashRoute: (context) =>
            SplashScreen(userInitialized: widget.userInitialized),
        NavigationOptions.mainRoute: (context) => const MainScreen(),
        NavigationOptions.onboardingRoute: (context) =>
            const OnboardingScreen(),
        NavigationOptions.settingsRoute: (context) => const SettingsScreen(),
        NavigationOptions.accentColourRoute: (context) =>
            const AccentColourScreen(),
        NavigationOptions.healthSyncRoute: (context) => const HealthSyncScreen(),
        NavigationOptions.autoExportRoute: (context) =>
            AutoExportScreen(service: locator<AutoExportService>()),
        NavigationOptions.dailyTotalsRoute: (context) =>
            DailyTotalsScreen(service: locator<DailyTotalsService>()),
        NavigationOptions.addMealRoute: (context) => const AddMealScreen(),
        NavigationOptions.bulkAddRoute: (context) => const BulkAddScreen(),
        NavigationOptions.scannerRoute: (context) => const ScannerScreen(),
        NavigationOptions.mealDetailRoute: (context) =>
            const MealDetailScreen(),
        NavigationOptions.editMealRoute: (context) => const EditMealScreen(),
        NavigationOptions.addActivityRoute: (context) =>
            const AddActivityScreen(),
        NavigationOptions.describeActivityRoute: (context) =>
            const DescribeActivityScreen(),
        NavigationOptions.activityDetailRoute: (context) =>
            const ActivityDetailScreen(),
        NavigationOptions.imageFullScreenRoute: (context) =>
            const ImageFullScreen(),
        NavigationOptions.importMealScannerRoute: (context) =>
            const ImportMealScannerScreen(),
        NavigationOptions.importActivityScannerRoute: (context) =>
            const ImportActivityScannerScreen(),
        NavigationOptions.recipesRoute: (context) => const RecipesPage(),
        NavigationOptions.recipeBuilderRoute: (context) =>
            const RecipeBuilderScreen(),
        NavigationOptions.recipeDetailRoute: (context) =>
            const RecipeDetailScreen(),
        NavigationOptions.importRecipeScannerRoute: (context) =>
            const ImportRecipeScannerScreen(),
        NavigationOptions.recipeFileImportRoute: (context) =>
            const RecipeFileImportScreen(),
        NavigationOptions.recipeImportReviewRoute: (context) =>
            const RecipeImportReviewScreen(),
        NavigationOptions.mealieRecipesRoute: (context) =>
            const MealieRecipesScreen(),
        NavigationOptions.mealieConnectionRoute: (context) =>
            MealieConnectionScreen(
              storage: locator<MealieConnectionStorage>(),
              client: locator<MealieClient>(),
              profileId: locator<HiveDBProvider>().activeProfileId,
            ),
        NavigationOptions.weightHistoryRoute: (context) =>
            const WeightHistoryScreen(),
        NavigationOptions.waistHistoryRoute: (context) =>
            const WaistHistoryScreen(),
        NavigationOptions.bodyFatHistoryRoute: (context) =>
            const BodyFatHistoryScreen(),
        NavigationOptions.fastingRoute: (context) => const FastingScreen(),
        NavigationOptions.keptBarcodesRoute: (context) =>
            const KeptBarcodesScreen(),
        NavigationOptions.manageCustomTrackersRoute: (context) =>
            const ManageCustomTrackersScreen(),
        NavigationOptions.manageProfilesRoute: (context) =>
            const ManageProfilesScreen(),
        NavigationOptions.periodSummaryRoute: (context) =>
            const PeriodSummaryScreen(),
      },
    );
  }
}
