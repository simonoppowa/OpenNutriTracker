import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/data_source/body_fat_log_data_source.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_activity_template_data_source.dart';
import 'package:opennutritracker/core/data/data_source/favourite_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/kept_barcode_data_source.dart';
import 'package:opennutritracker/core/data/data_source/health/health_service.dart';
import 'package:opennutritracker/core/data/data_source/health/health_service_factory.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_tracker_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/meal_photo_usage_data_source.dart';
import 'package:opennutritracker/core/data/data_source/physical_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/prepared_food_data_source.dart';
import 'package:opennutritracker/core/data/data_source/profile_data_source.dart';
import 'package:opennutritracker/core/data/data_source/shared_recent_foods_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/data_source/waist_log_data_source.dart';
import 'package:opennutritracker/core/data/data_source/water_intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/weight_log_data_source.dart';
import 'package:opennutritracker/core/data/repository/body_fat_log_repository.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/custom_activity_template_repository.dart';
import 'package:opennutritracker/core/data/repository/custom_tracker_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/kept_barcode_repository.dart';
import 'package:opennutritracker/core/data/repository/health_export_repository.dart';
import 'package:opennutritracker/core/data/repository/health_import_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/physical_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/prepared_food_repository.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/data/repository/waist_log_repository.dart';
import 'package:opennutritracker/core/data/repository/water_intake_repository.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_custom_activity_template_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_intakes_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activities_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activity_usercase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_waist_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_body_fat_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_body_fat_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_body_fat_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/create_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/custom_tracker_event_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_all_user_data_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_custom_activity_template_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_custom_tracker_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intakes_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_recipe_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/merge_custom_meals_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/other_profile_diaries_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_waist_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/export_diary_to_health_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_all_recipes_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_custom_activity_templates_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_custom_trackers_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_favourite_meals_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_recent_ingredients_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/hide_recent_meal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/mix_in_shared_recent_foods_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_breakdown_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_logged_days_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_other_finished_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_physical_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_recipe_by_id_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_waist_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/log_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/move_intake_totals_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/refresh_today_goals_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_custom_tracker_usecase.dart';
import 'package:opennutritracker/features/custom_trackers/presentation/bloc/custom_tracker_day_bloc.dart';
import 'package:opennutritracker/features/custom_trackers/presentation/bloc/manage_custom_trackers_bloc.dart';
import 'package:opennutritracker/core/domain/usecase/send_intake_to_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/set_day_boundary_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/split_recipe_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/step_intake_serving_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/toggle_favourite_meal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_logged_meal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/config_initializer.dart';
import 'package:opennutritracker/core/utils/json_import_unit_repair.dart';
import 'package:opennutritracker/core/utils/off_micronutrient_repair.dart';
import 'package:opennutritracker/core/utils/tracked_day_reconciler.dart';
import 'package:opennutritracker/core/utils/env.dart';
import 'package:http/http.dart' as http;
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/features/add_meal/data/meal_items_api_factory.dart';
import 'package:opennutritracker/features/add_meal/data/model_meal_photo_interpreter.dart';
import 'package:opennutritracker/features/add_meal/data/model_meal_text_interpreter.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/probe_ai_endpoint_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/estimate_missed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/read_meal_photo_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/read_meal_text_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/run_ai_endpoint_probe_usecase.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/schema_org_recipe_parser.dart';
import 'package:opennutritracker/core/utils/daily_reminder_scheduler.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:opennutritracker/core/utils/profile_bootstrap.dart';
import 'package:opennutritracker/core/utils/ont_image_cache_manager.dart';
import 'package:opennutritracker/core/utils/secure_app_storage_provider.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/trends/domain/usecase/get_nutrient_days_usecase.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/add_activity/domain/usecase/log_described_activities_usecase.dart';
import 'package:opennutritracker/features/add_activity/presentation/bloc/activities_bloc.dart';
import 'package:opennutritracker/features/add_activity/presentation/bloc/describe_activity_bloc.dart';
import 'package:opennutritracker/features/add_activity/presentation/bloc/recent_activities_bloc.dart';
import 'package:opennutritracker/features/add_meal/data/data_sources/off_data_source.dart';
import 'package:opennutritracker/features/add_meal/data/data_sources/sp_food_data_source.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/pick_resolved_matches_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/search_products_usecase.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/add_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/bulk_add_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_toggle_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/food_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/products_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/recent_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/recipe_meal_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/domain/usecase/get_period_summary_usecase.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/period_summary_bloc.dart';
import 'package:opennutritracker/features/diary_import/domain/usecase/import_diary_history_usecase.dart';
import 'package:opennutritracker/features/diary_import/presentation/diary_import_cubit.dart';
import 'package:opennutritracker/features/edit_meal/domain/usecase/read_nutrition_label_usecase.dart';
import 'package:opennutritracker/features/edit_meal/presentation/bloc/edit_meal_bloc.dart';
import 'package:opennutritracker/features/fasting/data/data_source/fasting_data_source.dart';
import 'package:opennutritracker/features/fasting/data/repository/fasting_repository.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/acknowledge_fasting_warning_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/cancel_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/complete_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/get_active_fasting_session_usecase.dart';
import 'package:opennutritracker/features/fasting/domain/usecase/start_fasting_usecase.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/kept_barcodes/presentation/bloc/kept_barcodes_bloc.dart';
import 'package:opennutritracker/features/kept_barcodes/util/look_up_pacer.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/onboarding/presentation/bloc/onboarding_bloc.dart';
import 'package:opennutritracker/features/onboarding/domain/usecase/restore_backup_usecase.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_switch_coordinator.dart';
import 'package:opennutritracker/features/recipes/domain/usecase/eat_prepared_food_usecase.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/prepared_food_bloc.dart';
import 'package:opennutritracker/features/quick_snack/domain/usecase/undo_intake_usecase.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_builder_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_detail_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_import_review_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_ingredient_recent_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/scanner/domain/usecase/search_product_by_barcode_usecase.dart';
import 'package:opennutritracker/features/scanner/presentation/scanner_bloc.dart';
import 'package:opennutritracker/features/settings/domain/usecase/download_sample_csv_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/download_sample_json_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_recipes_json_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/export_data_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_data_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_meals_csv_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_meals_json_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_recipes_csv_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/export_import_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/data/auto_export_folder.dart';
import 'package:opennutritracker/features/settings/data/web_dav_connection_storage.dart';
import 'package:opennutritracker/features/settings/data/web_dav_export_folder.dart';
import 'package:opennutritracker/features/settings/data/daily_totals_sender.dart';
import 'package:opennutritracker/features/settings/data/daily_totals_target_storage.dart';
import 'package:opennutritracker/features/settings/data/in_app_purchase_tip_store.dart';
import 'package:opennutritracker/features/settings/data/tip_store.dart';
import 'package:opennutritracker/features/settings/domain/auto_export_service.dart';
import 'package:opennutritracker/features/settings/domain/server_export_service.dart';
import 'package:opennutritracker/features/settings/domain/daily_totals_service.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/tip_jar_cubit.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final locator = GetIt.instance;

/// [onNoProfileOpen] is told when a failed profile switch could not go back
/// either, see [SwitchProfileUsecase.switchProfile].
Future<void> initLocator({
  void Function(Object error, StackTrace stackTrace)? onNoProfileOpen,
}) async {
  // Init secure storage and Hive database;
  final secureAppStorageProvider = SecureAppStorageProvider();
  final hiveDBProvider = HiveDBProvider();
  await hiveDBProvider.initHiveDB(
    await secureAppStorageProvider.getHiveEncryptionKey(),
  );
  // Resolve the active profile and open its box-set (creating the default
  // profile on first run) before anything reads per-profile data.
  await bootstrapActiveProfile(hiveDBProvider, secureAppStorageProvider);
  // Only now, with the boxes open under the copied key, may the pre-bridge
  // copy of the secure-storage entries go, all but the Hive key (#809).
  await secureAppStorageProvider.trimLegacyCopyOnceVerified();
  locator.registerLazySingleton<SecureAppStorageProvider>(
    () => secureAppStorageProvider,
  );
  locator.registerLazySingleton<HiveDBProvider>(() => hiveDBProvider);
  locator.registerLazySingleton<AiCredentialStorage>(
    () => AiCredentialStorage(),
  );
  // One client for the app rather than one per interpret call: a fresh
  // http.Client carries its own connection pool and is never closed here,
  // so building one each time the user taps Search would accumulate
  // sockets for the life of the process.
  locator.registerLazySingleton<http.Client>(() => http.Client());
  registerMealReaders();
  // A singleton because it is the thing that outlives the settings dialog:
  // a check runs for about a minute after the user pressed OK and walked
  // away, and a per-navigation instance would lose both the result and the
  // "one at a time" rule the moment the dialog was disposed.
  locator.registerLazySingleton<AiEndpointProbeRunner>(
    () => AiEndpointProbeRunner(
      locator<AiCredentialStorage>(),
      AiEndpointProber(locator<http.Client>()),
    ),
  );
  // A singleton for the life of the app: `main` starts it so purchases left
  // unfinished by an earlier run are finished at launch (#1536).
  locator.registerLazySingleton<TipStore>(() => InAppPurchaseTipStore());
  locator.registerLazySingleton<TipJarCubit>(
    () => TipJarCubit(locator<TipStore>(), locator<ConfigRepository>()),
  );
  registerDeletionUsecases(locator);

  // Backend
  await Supabase.initialize(
    url: Env.supabaseProjectUrl,
    publishableKey: Env.supabaseProjectAnonKey,
    // In debug builds supabase_flutter attaches its own printer to the
    // shared root log stream (hierarchical logging is off), duplicating
    // every app log line in a second format. LoggerConfig already prints
    // everything — including supabase records — once.
    debug: false,
  );
  locator.registerLazySingleton<SupabaseClient>(() => Supabase.instance.client);

  // Notification service (#312)
  locator.registerLazySingleton<NotificationService>(
    () => NotificationService(),
  );
  locator.registerLazySingleton<DailyReminderScheduler>(
    () => DailyReminderScheduler(
      locator<ConfigRepository>(),
      locator<NotificationService>(),
      hasFoodOn: (day, dayStartMinutes) =>
          locator<IntakeRepository>().hasIntakeOn(day, dayStartMinutes),
    ),
  );

  // The iOS home-screen widget's App Group copy. One instance for Home,
  // the language picker, delete-all and the profile switch, so they share
  // the App Group it resolves once from the bundle id.
  locator.registerLazySingleton<CalorieWidgetStore>(
    HomeWidgetCalorieStore.new,
  );

  // Cache manager
  locator.registerLazySingleton<CacheManager>(
    () => OntImageCacheManager.instance,
  );

  // BLoCs
  locator.registerLazySingleton<OnboardingBloc>(
    () => OnboardingBloc(
      locator(),
      locator(),
      locator(),
      locator(),
      locator<DailyReminderScheduler>(),
      getProfilesUsecase: locator<GetProfilesUsecase>(),
      getWeightLogUsecase: locator<GetWeightLogUsecase>(),
    ),
  );
  locator.registerLazySingleton<HomeBloc>(
    () => HomeBloc(
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      calorieWidgetStore: locator<CalorieWidgetStore>(),
      getTrackedDayUsecase: locator<GetTrackedDayUsecase>(),
      deleteIntakes: locator(),
      moveIntakeTotals: locator<MoveIntakeTotalsUsecase>(),
    ),
  );
  locator.registerLazySingleton(
    () => DiaryBloc(locator(), locator(), locator()),
  );
  locator.registerLazySingleton(
    () => CalendarDayBloc(
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      deleteIntakes: locator(),
      moveIntakeTotals: locator<MoveIntakeTotalsUsecase>(),
    ),
  );
  locator.registerLazySingleton<ProfileBloc>(
    () => ProfileBloc(
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      getWaistLogUsecase: locator(),
    ),
  );
  locator.registerLazySingleton<RecipesBloc>(() => RecipesBloc(locator()));
  locator.registerFactory<PeriodSummaryBloc>(
    () => PeriodSummaryBloc(locator()),
  );
  // Singleton so a unit change in Settings can refresh the live Trends page
  // (it lives in the main IndexedStack and isn't recreated on tab switch).
  locator.registerLazySingleton<TrendsBloc>(
    () => TrendsBloc(
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      getBodyFatLogUsecase: locator(),
      getNutrientDaysUsecase: GetNutrientDaysUsecase(locator()),
      getLoggedDaysUsecase: locator<GetLoggedDaysUsecase>(),
    ),
  );
  locator.registerFactory<RecipeBuilderBloc>(
    () => RecipeBuilderBloc(locator(), locator()),
  );
  locator.registerFactoryParam<RecipeImportReviewBloc, SchemaOrgRecipe, void>(
    (recipe, _) => RecipeImportReviewBloc(
      locator(),
      locator(),
      locator(),
      locator(),
      recipe,
    ),
  );
  locator.registerFactory<RecipeDetailBloc>(
    () => RecipeDetailBloc(locator(), locator()),
  );
  locator.registerLazySingleton(
    () => SettingsBloc(
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(), // #173: GetTrackedDayUsecase for nutrient-goal pre-fill
      locator(),
    ),
  );
  locator.registerFactory(
    () => ExportImportBloc(
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(), // SettingsBloc: today's goals after an import (#1363)
    ),
  );
  // Lazy singleton: shared between RecipesPage's Custom Meals tab and the
  // create-from-popup flow on the same tab — both must mutate / observe the
  // same instance so the list refreshes after a new entry is created.
  locator.registerLazySingleton<CustomMealsBloc>(
    () =>
        CustomMealsBloc(
          locator(),
          locator(),
          locator(),
          locator(),
          locator(),
          locator(),
          locator(),
          preparedFood: locator<PreparedFoodRepository>(),
        ),
  );
  // Lazy singleton: a snackbar's Undo reloads it after the page is gone.
  locator.registerLazySingleton<PreparedFoodBloc>(
    () => PreparedFoodBloc(locator()),
  );

  locator.registerFactory<ActivitiesBloc>(() => ActivitiesBloc(locator()));
  locator.registerFactory<DescribeActivityBloc>(
    () => DescribeActivityBloc(locator(), locator(), locator()),
  );
  locator.registerFactory<RecentActivitiesBloc>(
    () => RecentActivitiesBloc(locator()),
  );
  locator.registerFactory<ActivityDetailBloc>(
    () => ActivityDetailBloc(
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      addUserActivities: locator<AddUserActivitiesUsecase>(),
      getTrackedDay: locator<GetTrackedDayUsecase>(),
      deleteUserActivity: locator<DeleteUserActivityUsecase>(),
    ),
  );
  locator.registerFactory<MealDetailBloc>(
    () => MealDetailBloc(
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      addIntakes: locator<AddIntakesUsecase>(),
      favourites: locator<ToggleFavouriteMealUsecase>(),
      deleteIntake: locator<DeleteIntakeUsecase>(),
      getIntake: locator<GetIntakeUsecase>(),
    ),
  );
  locator.registerFactory<ScannerBloc>(() => ScannerBloc(locator(), locator()));
  // The pacer is shared, so that leaving the list and opening it again does
  // not reset what it counts against Open Food Facts' limit.
  locator.registerLazySingleton<LookUpPacer>(() => LookUpPacer());
  locator.registerFactory<KeptBarcodesBloc>(
    () => KeptBarcodesBloc(locator(), locator(), locator(), locator()),
  );
  locator.registerFactory<EditMealBloc>(
    () => EditMealBloc(
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      updateLoggedMeal: locator(),
    ),
  );
  locator.registerFactory<AddMealBloc>(() => AddMealBloc(locator()));
  locator.registerFactory<BulkAddBloc>(
    () => BulkAddBloc(
      locator(),
      locator(),
      locator(),
      estimateMissedMeals: locator<EstimateMissedMealsUseCase>(),
      matchPicker: PickResolvedMatchesUseCase(
        locator<AiCredentialStorage>(),
        (selection) => mealItemsApiFor(
          locator(),
          selection,
          stillWanted: () => _aiStillWanted(selection),
        ),
      ),
    ),
  );
  locator.registerFactory<ProductsBloc>(
    () => ProductsBloc(
      locator(),
      locator(),
      ownFoodChanges: locator<SearchProductsUseCase>().watchOwnFoods(),
    ),
  );
  locator.registerFactory<FoodBloc>(
    () => FoodBloc(
      locator(),
      locator(),
      ownFoodChanges: locator<SearchProductsUseCase>().watchOwnFoods(),
    ),
  );
  locator.registerFactory(
    () => RecentMealBloc(locator(), locator(), mixInSharedFoods: locator()),
  );
  locator.registerFactory(() => DiaryImportCubit(locator()));
  // #516: the recipe ingredient picker's Recent tab.
  locator.registerFactory(
    () => RecipeIngredientRecentBloc(
      locator(),
      locator(),
      mixInSharedFoods: locator(),
    ),
  );
  // #1307: the add-food Favourites source. Factory, and closed by the screen,
  // because it holds a subscription to the favourites box.
  locator.registerFactory(() => FavouriteMealBloc(locator(), locator()));
  locator.registerFactory<CustomTrackerDayBloc>(
    () => CustomTrackerDayBloc(locator(), locator()),
  );
  locator.registerFactory<ManageCustomTrackersBloc>(
    () => ManageCustomTrackersBloc(locator(), locator(), locator()),
  );
  // #1284: the add-food Recipes source. Factory, and closed by the screen,
  // because it holds a subscription to the recipe box.
  locator.registerFactory(() => RecipeMealBloc(locator(), locator()));
  // One per star, closed by the star's widget.
  locator.registerFactory(() => FavouriteToggleBloc(locator(), locator()));
  // #84: fasting timer. Factory so the screen-scoped timer and dialog
  // state reset cleanly each time the user opens the screen.
  locator.registerFactory<FastingBloc>(
    () => FastingBloc(
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      isOnScreen: FastingBloc.appIsOnScreen,
    ),
  );

  // UseCases
  locator.registerLazySingleton<GetConfigUsecase>(
    () => GetConfigUsecase(locator()),
  );
  locator.registerLazySingleton<AddConfigUsecase>(
    () => AddConfigUsecase(locator()),
  );
  locator.registerLazySingleton<SetDayBoundaryUsecase>(
    () => SetDayBoundaryUsecase(locator(), locator()),
  );
  locator.registerLazySingleton<GetUserUsecase>(
    () => GetUserUsecase(locator()),
  );
  locator.registerLazySingleton<AddUserUsecase>(
    () => AddUserUsecase(locator()),
  );

  locator.registerLazySingleton<MixInSharedRecentFoodsUsecase>(
    () => MixInSharedRecentFoodsUsecase(
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
    ),
  );

  // Profiles (#471)
  locator.registerLazySingleton<GetProfilesUsecase>(
    () => GetProfilesUsecase(locator(), locator()),
  );
  locator.registerLazySingleton<GetOtherFinishedProfileUsecase>(
    () => GetOtherFinishedProfileUsecase(locator(), locator()),
  );
  locator.registerLazySingleton<CreateProfileUsecase>(
    () => CreateProfileUsecase(locator()),
  );
  locator.registerLazySingleton<SwitchProfileUsecase>(
    () => SwitchProfileUsecase(
      locator(),
      locator(),
      locator(),
      currentTrackedDayGoals: _currentTrackedDayGoals,
      onNoProfileOpen: onNoProfileOpen,
      refreshTodayGoalsUsecase: RefreshTodayGoalsUsecase(
        locator(),
        locator(),
        locator(),
        locator(),
      ),
      beforeSwitch: () => Future.wait([
        locator<AutoExportService>().beforeProfileSwitch(),
        locator<ServerExportService>().beforeProfileSwitch(),
        locator<DailyTotalsService>().beforeProfileSwitch(),
      ]),
    ),
  );
  locator.registerLazySingleton<UpdateProfileUsecase>(
    () => UpdateProfileUsecase(locator()),
  );
  locator.registerLazySingleton<SendIntakeToProfilesUsecase>(
    () => SendIntakeToProfilesUsecase(locator()),
  );
  locator.registerLazySingleton<ProfileSwitchCoordinator>(
    () => ProfileSwitchCoordinator(
      locator(),
      locator(),
      calorieWidgetStore: locator<CalorieWidgetStore>(),
    ),
  );
  locator.registerLazySingleton<SearchProductsUseCase>(
    () => SearchProductsUseCase(
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
    ),
  );
  // Per-navigation, matching how the AddMeal / Products / Food blocs that
  // drive the same screens are registered — it holds no state worth reusing
  // between one bulk-add session and the next.
  locator.registerFactory<ResolveParsedMealsUseCase>(
    () => ResolveParsedMealsUseCase(locator()),
  );
  locator.registerLazySingleton<SearchProductByBarcodeUseCase>(
    () => SearchProductByBarcodeUseCase(
      locator(),
      locator(),
      locator(),
      locator<ToggleFavouriteMealUsecase>(),
      locator<GetConfigUsecase>(),
    ),
  );
  locator.registerLazySingleton<GetIntakeUsecase>(
    () => GetIntakeUsecase(locator(), locator(), locator(), locator()),
  );
  locator.registerLazySingleton<HideRecentMealUsecase>(
    () => HideRecentMealUsecase(locator(), locator()),
  );
  locator.registerLazySingleton<GetLoggedDaysUsecase>(
    () => GetLoggedDaysUsecase(locator()),
  );
  locator.registerLazySingleton<AddIntakeUsecase>(
    () => AddIntakeUsecase(locator()),
  );
  locator.registerLazySingleton<AddIntakesUsecase>(
    () => AddIntakesUsecase(locator()),
  );
  locator.registerLazySingleton<DeleteIntakeUsecase>(
    () => DeleteIntakeUsecase(locator()),
  );
  locator.registerLazySingleton<EatPreparedFoodUsecase>(
    () => EatPreparedFoodUsecase(
      locator(),
      (intake) => locator<MealDetailBloc>().storeIntake(intake),
    ),
  );
  locator.registerLazySingleton<SplitRecipeIntakeUsecase>(
    () => SplitRecipeIntakeUsecase(
      locator(),
      locator(),
      locator(),
      locator(),
      preparedFood: locator<PreparedFoodRepository>(),
    ),
  );
  locator.registerLazySingleton<DeleteIntakesUsecase>(
    () => DeleteIntakesUsecase(locator(), locator()),
  );
  locator.registerLazySingleton<UndoIntakeUsecase>(
    () => UndoIntakeUsecase(locator(), locator(), locator()),
  );
  locator.registerLazySingleton<UpdateIntakeUsecase>(
    () => UpdateIntakeUsecase(locator()),
  );
  locator.registerLazySingleton<StepIntakeServingUsecase>(
    () => StepIntakeServingUsecase(locator(), locator()),
  );
  locator.registerLazySingleton<MoveIntakeTotalsUsecase>(
    () => MoveIntakeTotalsUsecase(locator(), locator(), locator(), locator()),
  );
  locator.registerLazySingleton<GetUserActivityUsecase>(
    () => GetUserActivityUsecase(locator()),
  );
  locator.registerLazySingleton<AddUserActivityUsecase>(
    () => AddUserActivityUsecase(locator()),
  );
  locator.registerLazySingleton<AddUserActivitiesUsecase>(
    () => AddUserActivitiesUsecase(locator()),
  );
  locator.registerLazySingleton<LogUserActivityUsecase>(
    () => LogUserActivityUsecase(
      locator(),
      locator(),
      locator(),
      locator(),
      getTrackedDay: locator<GetTrackedDayUsecase>(),
    ),
  );
  locator.registerLazySingleton<LogDescribedActivitiesUsecase>(
    () => LogDescribedActivitiesUsecase(locator(), locator()),
  );
  locator.registerLazySingleton<ImportWorkoutsUsecase>(
    () => ImportWorkoutsUsecase(
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
    ),
  );
  locator.registerLazySingleton<ExportDiaryToHealthUsecase>(
    () => ExportDiaryToHealthUsecase(
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
    ),
  );
  locator.registerLazySingleton<DeleteUserActivityUsecase>(
    () => DeleteUserActivityUsecase(locator(), locator()),
  );
  locator.registerLazySingleton<UpdateUserActivityUsecase>(
    () => UpdateUserActivityUsecase(locator(), locator()),
  );
  // #70 follow-up: saved Custom activity templates.
  locator.registerLazySingleton<AddCustomActivityTemplateUsecase>(
    () => AddCustomActivityTemplateUsecase(locator()),
  );
  locator.registerLazySingleton<GetCustomActivityTemplatesUsecase>(
    () => GetCustomActivityTemplatesUsecase(locator()),
  );
  locator.registerLazySingleton<DeleteCustomActivityTemplateUsecase>(
    () => DeleteCustomActivityTemplateUsecase(locator()),
  );
  locator.registerLazySingleton<GetPhysicalActivityUsecase>(
    () => GetPhysicalActivityUsecase(locator()),
  );
  locator.registerLazySingleton<GetTrackedDayUsecase>(
    () => GetTrackedDayUsecase(locator()),
  );
  locator.registerLazySingleton<AddTrackedDayUsecase>(
    () => AddTrackedDayUsecase(locator()),
  );
  locator.registerLazySingleton<GetWeightLogUsecase>(
    () => GetWeightLogUsecase(locator()),
  );
  locator.registerLazySingleton<AddWeightLogUsecase>(
    () => AddWeightLogUsecase(locator(), locator()),
  );
  locator.registerLazySingleton<DeleteWeightLogUsecase>(
    () => DeleteWeightLogUsecase(locator(), locator()),
  );
  locator.registerLazySingleton<GetWaistLogUsecase>(
    () => GetWaistLogUsecase(locator()),
  );
  locator.registerLazySingleton<AddWaistLogUsecase>(
    () => AddWaistLogUsecase(locator()),
  );
  locator.registerLazySingleton<DeleteWaistLogUsecase>(
    () => DeleteWaistLogUsecase(locator()),
  );
  locator.registerLazySingleton<GetBodyFatLogUsecase>(
    () => GetBodyFatLogUsecase(locator()),
  );
  locator.registerLazySingleton<AddBodyFatLogUsecase>(
    () => AddBodyFatLogUsecase(locator()),
  );
  locator.registerLazySingleton<DeleteBodyFatLogUsecase>(
    () => DeleteBodyFatLogUsecase(locator()),
  );
  locator.registerLazySingleton<GetFavouriteMealsUsecase>(
    () => GetFavouriteMealsUsecase(locator()),
  );
  locator.registerLazySingleton<ToggleFavouriteMealUsecase>(
    () => ToggleFavouriteMealUsecase(locator()),
  );
  locator.registerLazySingleton<GetCustomTrackersUsecase>(
    () => GetCustomTrackersUsecase(locator(), locator()),
  );
  locator.registerLazySingleton<SaveCustomTrackerUsecase>(
    () => SaveCustomTrackerUsecase(locator()),
  );
  locator.registerLazySingleton<DeleteCustomTrackerUsecase>(
    () => DeleteCustomTrackerUsecase(locator()),
  );
  locator.registerLazySingleton<CustomTrackerEventUsecase>(
    () => CustomTrackerEventUsecase(locator(), locator()),
  );
  locator.registerLazySingleton<AddWaterIntakeUsecase>(
    () => AddWaterIntakeUsecase(locator()),
  );
  locator.registerLazySingleton<GetWaterIntakeUsecase>(
    () => GetWaterIntakeUsecase(locator()),
  );
  locator.registerLazySingleton<DeleteWaterIntakeUsecase>(
    () => DeleteWaterIntakeUsecase(locator()),
  );
  locator.registerLazySingleton(
    () => GetKcalGoalUsecase(locator(), locator(), locator()),
  );
  locator.registerLazySingleton(
    () => GetKcalGoalBreakdownUsecase(locator(), locator(), locator()),
  );
  locator.registerLazySingleton(() => GetMacroGoalUsecase(locator()));
  // #585: the same export to a WebDAV server, off until the user enters one.
  locator.registerLazySingleton(() => WebDavConnectionStorage());
  locator.registerLazySingleton<ServerExportService>(
    () => ServerExportService(
      locator(),
      locator(),
      locator(),
      WebDavExportFolder(locator()),
      locator(),
      // Without what was read from Apple Health or Health Connect: the app
      // promises that none of it leaves the device.
      () => locator<ExportDataUsecase>().assembleArchive(
        format: ExportFormat.json,
        withHealthImports: false,
        userActivityJsonFileName: ExportImportBloc.userActivityJsonFileName,
        userIntakeJsonFileName: ExportImportBloc.userIntakeJsonFileName,
        trackedDayJsonFileName: ExportImportBloc.trackedDayJsonFileName,
        recipeJsonFileName: ExportImportBloc.recipeJsonFileName,
        weightLogJsonFileName: ExportImportBloc.weightLogJsonFileName,
        customActivityTemplateJsonFileName:
            ExportImportBloc.customActivityTemplateJsonFileName,
        goalSettingsJsonFileName: ExportImportBloc.goalSettingsJsonFileName,
        favouriteJsonFileName: ExportImportBloc.favouriteJsonFileName,
      ),
    ),
  );
  // #1674: off until the user enters an address of their own.
  locator.registerLazySingleton<DailyTotalsService>(
    () => DailyTotalsService(
      locator(),
      locator(),
      locator(),
      DailyTotalsTargetStorage(),
      DailyTotalsSender(),
      _todaysGoals,
    ),
  );
  locator.registerLazySingleton<GetPeriodSummaryUsecase>(
    () => GetPeriodSummaryUsecase(locator(), locator(), locator()),
  );
  locator.registerLazySingleton(
    () => ExportDataUsecase(
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      userRepository: locator(),
      waistLogRepository: locator(),
      bodyFatLogRepository: locator(),
      customTrackerRepository: locator(),
    ),
  );
  // #1356: the export of Settings → Export in its JSON format, under the
  // same entry names, kept up to date in a folder the user picked.
  locator.registerLazySingleton<AutoExportService>(
    () => AutoExportService(
      locator(),
      locator(),
      locator(),
      const AndroidAutoExportFolder(),
      () => locator<ExportDataUsecase>().assembleArchive(
        format: ExportFormat.json,
        userActivityJsonFileName: ExportImportBloc.userActivityJsonFileName,
        userIntakeJsonFileName: ExportImportBloc.userIntakeJsonFileName,
        trackedDayJsonFileName: ExportImportBloc.trackedDayJsonFileName,
        recipeJsonFileName: ExportImportBloc.recipeJsonFileName,
        weightLogJsonFileName: ExportImportBloc.weightLogJsonFileName,
        customActivityTemplateJsonFileName:
            ExportImportBloc.customActivityTemplateJsonFileName,
        goalSettingsJsonFileName: ExportImportBloc.goalSettingsJsonFileName,
        favouriteJsonFileName: ExportImportBloc.favouriteJsonFileName,
      ),
      ),
    );
  // #1355: restoring a backup from the first onboarding page.
  locator.registerLazySingleton(
    () => RestoreBackupUsecase(
      locator(),
      hasUserData: () => locator<UserDataSource>().hasUserData(),
      hasDiaryData: () async =>
          RestoreBackupUsecase.holdsDiaryData(locator<HiveDBProvider>()),
      settingsBloc: () => locator<SettingsBloc>(),
    ),
  );
  locator.registerLazySingleton(
    () => ImportDataUsecase(
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      userRepository: locator(),
      customMealDataSource: locator(),
      waistLogRepository: locator(),
      customTrackerRepository: locator(),
      restoreTrackedDays:
          (
            write, {
            required importedDayKeys,
            required importedActivities,
            required keyedByOffsetMinutes,
          }) => restoreTrackedDays(
            hiveDBProvider,
            locator(),
            write: write,
            importedDayKeys: importedDayKeys,
            importedActivities: importedActivities,
            keyedByOffsetMinutes: keyedByOffsetMinutes,
          ),
      bodyFatLogRepository: locator(),
    ),
  );
  locator.registerLazySingleton(() => ImportMealsCsvUsecase(locator()));
  locator.registerLazySingleton(
    () => ImportDiaryHistoryUsecase(
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
    ),
  );
  locator.registerLazySingleton(() => ImportRecipesCsvUsecase(locator()));
  locator.registerLazySingleton(() => DownloadSampleCsvUsecase());
  locator.registerLazySingleton(() => DownloadSampleJsonUsecase());
  locator.registerLazySingleton(
    () => ImportMealsJsonUsecase(
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
    ),
  );
  locator.registerLazySingleton(() => ImportRecipesJsonUsecase(locator()));

  // Fasting use cases (#84)
  locator.registerFactory(() => StartFastingUseCase(locator()));
  locator.registerFactory(() => CancelFastingUseCase(locator()));
  locator.registerFactory(() => CompleteFastingUseCase(locator()));
  locator.registerFactory(() => GetActiveFastingSessionUseCase(locator()));
  locator.registerFactory(() => AcknowledgeFastingWarningUseCase(locator()));

  // Recipe use cases
  locator.registerLazySingleton(() => ComputeRecipeNutritionUseCase());
  locator.registerLazySingleton(() => SaveRecipeUseCase(locator(), locator()));
  locator.registerLazySingleton(() => GetAllRecipesUseCase(locator()));
  locator.registerLazySingleton(() => GetRecipeByIdUseCase(locator()));
  locator.registerLazySingleton(
    () => DeleteRecipeUseCase(locator(), locator(), locator()),
  );
  locator.registerLazySingleton(
    () => GetRecentIngredientsUsecase(locator(), locator(), locator()),
  );
  locator.registerLazySingleton(
    () => MergeCustomMealsUseCase(
      locator(),
      locator(),
      locator(),
      locator(),
      locator(),
    ),
  );
  locator.registerLazySingleton<OtherProfileDiariesUsecase>(
    () => OtherProfileDiariesUsecase(locator()),
  );
  locator.registerLazySingleton(
    () => UpdateLoggedMealUsecase(locator(), locator(), locator()),
  );

  // Repositories
  locator.registerLazySingleton(() => ConfigRepository(locator()));
  locator.registerLazySingleton<UserRepository>(
    () => UserRepository(locator()),
  );
  locator.registerLazySingleton<IntakeRepository>(
    () => IntakeRepository(locator()),
  );
  locator.registerLazySingleton<ProductsRepository>(
    () => ProductsRepository(locator(), locator()),
  );
  locator.registerLazySingleton<UserActivityRepository>(
    () => UserActivityRepository(locator()),
  );
  locator.registerLazySingleton<PhysicalActivityRepository>(
    () => PhysicalActivityRepository(locator()),
  );
  locator.registerLazySingleton<TrackedDayRepository>(
    () => TrackedDayRepository(locator()),
  );
  locator.registerLazySingleton<BodyFatLogRepository>(
    () => BodyFatLogRepository(locator()),
  );
  locator.registerLazySingleton<WeightLogRepository>(
    () => WeightLogRepository(locator()),
  );
  locator.registerLazySingleton<WaistLogRepository>(
    () => WaistLogRepository(locator()),
  );
  locator.registerLazySingleton<FavouriteMealRepository>(
    () => FavouriteMealRepository(locator(), locator(), locator()),
  );
  locator.registerLazySingleton<PreparedFoodRepository>(
    () => PreparedFoodRepository(locator(), locator()),
  );
  locator.registerLazySingleton<KeptBarcodeRepository>(
    () => KeptBarcodeRepository(locator()),
  );
  locator.registerLazySingleton<CustomTrackerRepository>(
    () => CustomTrackerRepository(locator()),
  );
  locator.registerLazySingleton<WaterIntakeRepository>(
    () => WaterIntakeRepository(locator()),
  );
  locator.registerLazySingleton<RecipeRepository>(
    () => RecipeRepository(locator()),
  );
  locator.registerLazySingleton<CustomActivityTemplateRepository>(
    () => CustomActivityTemplateRepository(locator()),
  );
  locator.registerLazySingleton<FastingRepository>(
    () => FastingRepository(locator()),
  );
  locator.registerLazySingleton<ProfileRepository>(
    () => ProfileRepository(locator()),
  );
  locator.registerLazySingleton<HealthImportRepository>(
    () => HealthImportRepository(locator()),
  );
  locator.registerLazySingleton<HealthExportRepository>(
    () => HealthExportRepository(locator()),
  );

  // DataSources
  // Per-profile data sources take the provider and resolve the *active*
  // profile's box on each call (see HiveDBProvider). Only the OFF search
  // cache is wired to the fixed global boxes.
  locator.registerLazySingleton(() => ConfigDataSource(hiveDBProvider));
  locator.registerLazySingleton<UserDataSource>(
    () => UserDataSource(hiveDBProvider),
  );
  locator.registerLazySingleton<IntakeDataSource>(
    () => IntakeDataSource(hiveDBProvider),
  );
  // A singleton because it keeps what it read from the other profiles until
  // something in them can have changed (#1250).
  locator.registerLazySingleton<SharedRecentFoodsDataSource>(
    () => SharedRecentFoodsDataSource(hiveDBProvider),
  );
  locator.registerLazySingleton<UserActivityDataSource>(
    () => UserActivityDataSource(hiveDBProvider),
  );
  locator.registerLazySingleton<PhysicalActivityDataSource>(
    () => PhysicalActivityDataSource(),
  );
  locator.registerLazySingleton<OFFDataSource>(() => OFFDataSource());
  locator.registerLazySingleton<SpFoodDataSource>(() => SpFoodDataSource());
  locator.registerLazySingleton(() => TrackedDayDataSource(hiveDBProvider));
  locator.registerLazySingleton<BodyFatLogDataSource>(
    () => BodyFatLogDataSource(hiveDBProvider),
  );
  locator.registerLazySingleton<WeightLogDataSource>(
    () => WeightLogDataSource(hiveDBProvider),
  );
  locator.registerLazySingleton<HiddenRecentDataSource>(
    () => HiddenRecentDataSource(hiveDBProvider),
  );
  locator.registerLazySingleton<MealPhotoUsageDataSource>(
    () => MealPhotoUsageDataSource(hiveDBProvider),
  );
  locator.registerLazySingleton<WaistLogDataSource>(
    () => WaistLogDataSource(hiveDBProvider),
  );
  locator.registerLazySingleton<FavouriteMealDataSource>(
    () => FavouriteMealDataSource(hiveDBProvider),
  );
  locator.registerLazySingleton<PreparedFoodDataSource>(
    () => PreparedFoodDataSource(hiveDBProvider),
  );
  locator.registerLazySingleton<KeptBarcodeDataSource>(
    () => KeptBarcodeDataSource(hiveDBProvider),
  );
  locator.registerLazySingleton<CustomTrackerDataSource>(
    () => CustomTrackerDataSource(hiveDBProvider),
  );
  locator.registerLazySingleton<WaterIntakeDataSource>(
    () => WaterIntakeDataSource(hiveDBProvider),
  );
  locator.registerLazySingleton(() => CustomMealDataSource(hiveDBProvider));
  locator.registerLazySingleton(() => RecipeDataSource(hiveDBProvider));
  locator.registerLazySingleton(
    () => RemoteSearchCacheDataSource(
      hiveDBProvider.cachedOffMealBox,
      hiveDBProvider.cachedOffMealTimestampsBox,
    ),
  );
  locator.registerLazySingleton<CustomActivityTemplateDataSource>(
    () => CustomActivityTemplateDataSource(hiveDBProvider),
  );
  locator.registerLazySingleton<FastingDataSource>(
    () => FastingDataSource(hiveDBProvider),
  );
  locator.registerLazySingleton<ProfileDataSource>(
    () => ProfileDataSource(hiveDBProvider),
  );
  // Probed once here rather than per call: resolving the platform health
  // store needs an await, and a plugin that can't initialise falls back to a
  // service that reports itself unavailable instead of failing startup.
  final healthService = await createHealthService();
  locator.registerLazySingleton<HealthService>(() => healthService);

  await prepareActiveProfile();
}

/// What the open profile needs before any screen reads it: at a start, and
/// when the recovery screen opened one in the running app.
Future<void> prepareActiveProfile() async {
  final hiveDBProvider = locator<HiveDBProvider>();
  await ensureConfigInitialized(locator());
  // Before any screen reads the intake log: brings Open Food Facts rows a
  // released build wrote in raw grams into the app's units (#1152).
  await ensureOffMicronutrientsRepaired(hiveDBProvider);
  // Same reason: foods the JSON import stored per oz, lb or piece.
  await ensureJsonImportUnitsRepaired(hiveDBProvider);
  // Before Diary and Trends read the day rows: brings each in line with
  // the entries the Diary lists on its day (#1317), then rebuilds any
  // total a NaN intake left NaN (#1254).
  await ensureTrackedDaysRepaired(
    hiveDBProvider,
    locator(),
    currentGoals: _currentTrackedDayGoals,
  );
  // Today can have been planned ahead, with the goals of that time. Home
  // does the same when a day starts while the app is open.
  await RefreshTodayGoalsUsecase(
    locator(),
    locator(),
    locator(),
    locator(),
  ).refreshOnAppStart(locator());
}

/// The requests about a meal to a model, each with its guard on a repeated
/// request. Apart from the rest so a test can run them as the app wires them.
@visibleForTesting
void registerMealReaders() {
  locator.registerLazySingleton<ReadMealTextUseCase>(
    () => ReadMealTextUseCase(
      locator<AiCredentialStorage>(),
      (selection) => ModelMealTextInterpreter(
        mealItemsApiFor(
          locator(),
          selection,
          stillWanted: () => _aiStillWanted(selection),
        ),
      ),
    ),
  );
  locator.registerLazySingleton<EstimateMissedMealsUseCase>(
    () => EstimateMissedMealsUseCase(
      locator<AiCredentialStorage>(),
      (selection) => mealItemsApiFor(
        locator(),
        selection,
        stillWanted: () => _aiStillWanted(selection),
      ),
    ),
  );
  locator.registerLazySingleton<ReadNutritionLabelUseCase>(
    () => ReadNutritionLabelUseCase(
      locator<AiCredentialStorage>(),
      locator<http.Client>(),
      stillWanted: _aiStillWanted,
    ),
  );
  locator.registerLazySingleton<ReadMealPhotoUseCase>(
    () => ReadMealPhotoUseCase(
      locator<AiCredentialStorage>(),
      (selection) => ModelMealPhotoInterpreter(
        mealItemsApiFor(
          locator(),
          selection,
          stillWanted: () => _aiStillWanted(selection),
        ),
        savedDishes: () =>
            locator<RecipeRepository>().getRecipeNamesLatestFirst(),
      ),
    ),
  );
}

/// Whether a read that started with [selection] may still send. False once the
/// user hid or paused the AI features, so that a read already under way sends
/// nothing more (#1518), and once the provider, the address or the key is
/// another one: the request still carries the old ones.
Future<bool> _aiStillWanted(AiSelection selection) async {
  final now = await locator<AiCredentialStorage>().readSelection();
  return now != null &&
      now.provider == selection.provider &&
      now.endpoint == selection.endpoint &&
      now.apiKey == selection.apiKey;
}

/// The goals a tracked day starts from today, before activities — what
/// `LogUserActivityUsecase` creates a row with. Only asked for when a
/// profile lists entries without a single row (#1317). They then start every
/// one of those days, so today's weekday target must not enter (#749).
Future<TrackedDayGoals> _currentTrackedDayGoals() =>
    _goalsBeforeActivities(applySchedule: false);

/// The goals of today alone, with its weekday target, for the daily totals of
/// a day nothing is logged on yet (#1674).
Future<TrackedDayGoals> _todaysGoals() =>
    _goalsBeforeActivities(applySchedule: true);

Future<TrackedDayGoals> _goalsBeforeActivities({
  required bool applySchedule,
}) async {
  final kcal = await locator<GetKcalGoalUsecase>().getKcalGoal(
    totalKcalActivitiesParam: 0,
    applySchedule: applySchedule,
  );
  final macroGoals = locator<GetMacroGoalUsecase>();
  return (
    kcal: kcal,
    carbs: await macroGoals.getCarbsGoal(kcal),
    fat: await macroGoals.getFatsGoal(kcal),
    protein: await macroGoals.getProteinsGoal(kcal),
    weightGoal: locator<UserDataSource>().userDataOrNull?.effectiveGoal,
  );
}

/// The two use cases that remove a profile's data, each of which also has to
/// remove what the profile exported to the health store. Apart from
/// [initLocator], so that a test can see that both do.
void registerDeletionUsecases(GetIt locator) {
  Future<bool> clearHealthExport(String profileId) =>
      locator<ExportDiaryToHealthUsecase>().clearProfile(profileId);

  locator.registerLazySingleton<DeleteAllUserDataUsecase>(
    () => DeleteAllUserDataUsecase(
      locator(),
      locator<DailyReminderScheduler>(),
      locator<AiCredentialStorage>(),
      calorieWidgetStore: locator<CalorieWidgetStore>(),
      forgetTipRecord: () => locator<TipJarCubit>().forgetTip(),
      stopAutoExport: () => Future.wait([
        locator<AutoExportService>().forgetActiveProfile(),
        locator<ServerExportService>().forgetActiveProfile(),
      ]),
      forgetExportServer: (profileId) =>
          locator<WebDavConnectionStorage>().delete(profileId),
      forgetDailyTotals: () => locator<DailyTotalsService>().turnOff(),
      clearHealthExport: clearHealthExport,
    ),
  );
  locator.registerLazySingleton<DeleteProfileUsecase>(
    () => DeleteProfileUsecase(
      locator(),
      locator(),
      locator(),
      calorieWidgetStore: locator<CalorieWidgetStore>(),
      notificationService: locator(),
      stopAutoExport: (profile) => Future.wait([
        locator<AutoExportService>().forgetProfile(profile),
        locator<ServerExportService>().forgetProfile(profile),
      ]),
      forgetExportServer: (profile) =>
          locator<WebDavConnectionStorage>().delete(profile.id),
      forgetDailyTotals: (profile) =>
          locator<DailyTotalsService>().forgetProfile(profile),
      clearHealthExport: clearHealthExport,
    ),
  );
}
