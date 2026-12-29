import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/presentation/main_screen.dart';
import 'package:opennutritracker/core/presentation/widgets/error_dialog.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/demo/demo_seeder.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/locale_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:opennutritracker/core/utils/theme_mode_provider.dart';
import 'package:opennutritracker/features/add_activity/presentation/add_activity_screen.dart';
import 'package:opennutritracker/features/add_activity/presentation/bloc/activities_bloc.dart';
import 'package:opennutritracker/features/add_activity/presentation/bloc/recent_activities_bloc.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/bulk_add_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/food_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/products_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/recent_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/recipe_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/screens/bulk_add_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/no_results_widget.dart';
import 'package:opennutritracker/features/fasting/presentation/fasting_screen.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_title_expanded.dart';
import 'package:opennutritracker/features/settings/settings_screen.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_page.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

// The main screens on small phones with a large system font. They run on the
// app's own locator, boxes and font, filled with the demo data, so a card
// that only overflows with real content is found too.

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.path);

  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;

  @override
  Future<String?> getApplicationSupportPath() async => path;

  @override
  Future<String?> getTemporaryPath() async => path;
}

class _FakeNotifications extends Fake implements NotificationService {
  @override
  Future<void> initialize() async {}

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> scheduleFastingComplete({
    required String sessionId,
    required DateTime when,
    required String title,
    required String body,
    required String channelName,
    required String channelDescription,
  }) async {}

  @override
  Future<void> cancelFastingComplete() async {}

  @override
  Future<void> cancelFastingCompleteOf(Set<String> sessionIds) async {}

  @override
  Future<void> cancelDailyReminder() async {}

  @override
  Future<void> cancelAllScheduled() async {}

  @override
  Future<bool> isDailyReminderPending() async => false;
}

// Blocs that stay in the state a test needs, whatever the screen asks for.

class _FailedRecentMeals extends RecentMealBloc {
  _FailedRecentMeals() : super(locator(), locator()) {
    emit(RecentMealFailedState());
  }

  @override
  void add(RecentMealEvent event) {}
}

class _FailedFavourites extends FavouriteMealBloc {
  _FailedFavourites() : super(locator(), locator()) {
    emit(FavouriteMealFailedState());
  }

  @override
  void add(FavouriteMealEvent event) {}
}

class _FailedRecipes extends RecipeMealBloc {
  _FailedRecipes() : super(locator(), locator()) {
    emit(RecipeMealFailedState());
  }

  @override
  void add(RecipeMealEvent event) {}
}

class _FailedProducts extends ProductsBloc {
  _FailedProducts() : super(locator(), locator()) {
    emit(ProductsFailedState());
  }

  @override
  void add(ProductsEvent event) {}
}

class _FailedFood extends FoodBloc {
  _FailedFood() : super(locator(), locator()) {
    emit(FoodFailedState());
  }

  @override
  void add(FoodEvent event) {}
}

class _FailedActivities extends ActivitiesBloc {
  _FailedActivities() : super(locator()) {
    emit(ActivitiesFailedState());
  }

  @override
  void add(ActivitiesEvent event) {}
}

class _FailedRecentActivities extends RecentActivitiesBloc {
  _FailedRecentActivities() : super(locator()) {
    emit(RecentActivitiesFailedState());
  }

  @override
  void add(RecentActivitiesEvent event) {}
}

/// Reads a text in which nothing can be logged.
class _NothingToLog extends BulkAddBloc {
  _NothingToLog() : super(locator(), locator(), locator()) {
    emit(
      const BulkAddLoadedState(
        rows: [],
        parseErrors: [],
        usesImperialUnits: false,
      ),
    );
  }

  @override
  void add(BulkAddEvent event) {}
}

class _SeededTrends extends TrendsBloc {
  _SeededTrends(TrendsLoaded state)
    : super(locator(), locator(), locator(), locator(), locator()) {
    emit(state);
  }

  @override
  void add(TrendsEvent event) {}
}

const _languages = ['en', 'de', 'ar'];
const _sizes = [Size(320, 568), Size(360, 640)];
const _scales = [1.0, 2.0, 3.2];

/// The bottom navigation, from left to right.
const _tabs = ['nav-home', 'nav-diary', 'nav-trends', 'nav-you'];

/// Places PR #1872 fixes: the fasting timer, and the text in Home's calorie
/// ring. Take them out once it is merged.
const _fixedElsewhere = [
  'fasting_screen.dart',
  'dashboard_widget.dart',
  'animated_flip_counter.dart',
];

final _navigator = GlobalKey<NavigatorState>();

/// Lets the boxes answer, which takes real time, and the screen settle. Not
/// pumpAndSettle: a loading spinner or a running fast never settles.
Future<void> _settle(WidgetTester tester, [int rounds = 12]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Runs [body] on a phone of [size] and returns the overflows it caused, each
/// with the line of the widget that overflowed.
Future<List<String>> _overflows(
  WidgetTester tester,
  Size size,
  double scale,
  Future<void> Function() body,
) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = size * 3;
  tester.view.padding = const FakeViewPadding(top: 24 * 3, bottom: 16 * 3);
  tester.view.viewPadding = tester.view.padding;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);

  final overflows = <String>[];
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    final message = details.exceptionAsString().split('\n').first;
    if (!message.contains('overflowed')) return previous?.call(details);
    final place = RegExp(r'lib/\S+?\.dart:\d+').firstMatch('$details')?[0];
    if (_fixedElsewhere.any((file) => '$place'.contains(file))) return;
    overflows.add('$place: $message');
  };
  // Back before anything is expected: a failure with the handler still
  // replaced hangs the test instead of failing it.
  try {
    await body();
    // Ends the timers of the screens, and the ten seconds after which the
    // image cache tidies up.
    await tester.pumpWidget(const SizedBox());
    await _settle(tester);
    await tester.pump(const Duration(seconds: 10));
  } finally {
    FlutterError.onError = previous;
  }
  return overflows;
}

Future<void> _pumpApp(WidgetTester tester, String language, Widget home) =>
    tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(
            create: (_) => ThemeModeProvider(appTheme: AppThemeEntity.light),
          ),
          ChangeNotifierProvider(
            create: (_) => LocaleProvider(locale: Locale(language)),
          ),
          ChangeNotifierProvider(
            create: (_) => EnergyUnitProvider(usesKilojoules: false),
          ),
        ],
        child: MaterialApp(
          navigatorKey: _navigator,
          theme: buildAppTheme(AppPalette.light),
          locale: Locale(language),
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: S.supportedLocales,
          home: home,
          routes: {
            NavigationOptions.settingsRoute: (_) => const SettingsScreen(),
            NavigationOptions.addMealRoute: (_) => const AddMealScreen(),
            NavigationOptions.bulkAddRoute: (_) => const BulkAddScreen(),
            NavigationOptions.mealDetailRoute: (_) => const MealDetailScreen(),
            NavigationOptions.fastingRoute: (_) => const FastingScreen(),
            NavigationOptions.addActivityRoute: (_) =>
                const AddActivityScreen(),
          },
        ),
      ),
    );

Future<void> _open(
  WidgetTester tester,
  String route,
  Type screen, [
  Object? arguments,
]) async {
  _navigator.currentState!.pushNamed(route, arguments: arguments);
  await _settle(tester, 16);
  expect(find.byType(screen), findsOneWidget);
}

Future<void> _back(WidgetTester tester) async {
  _navigator.currentState!.pop();
  await _settle(tester, 6);
}

/// Scrolls everything on [screen] to its end and back, so that the cards
/// further down are built as well.
Future<void> _scrollThrough(WidgetTester tester, Type screen) async {
  final scrollables = find.descendant(
    of: find.byType(screen),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable &&
          axisDirectionToAxis(widget.axisDirection) == Axis.vertical,
    ),
  );
  for (final element in scrollables.evaluate().toList()) {
    final state = (element as StatefulElement).state as ScrollableState;
    if (!state.mounted || !state.position.hasContentDimensions) continue;
    final position = state.position;
    // A long list repeats itself: its first screens are enough.
    for (var i = 0; i < 20 && position.extentAfter > 1; i++) {
      position.jumpTo(
        (position.pixels + 300).clamp(0, position.maxScrollExtent).toDouble(),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    position.jumpTo(0);
    await tester.pump();
  }
}

/// Scrolls the lists inside and around [finder] to their end.
Future<void> _scrollToEnd(WidgetTester tester, Finder finder) async {
  final scrollables = find.byWidgetPredicate(
    (widget) =>
        widget is Scrollable &&
        axisDirectionToAxis(widget.axisDirection) == Axis.vertical,
  );
  for (final element in [
    ...find.descendant(of: finder, matching: scrollables).evaluate(),
    ...find.ancestor(of: finder, matching: scrollables).evaluate(),
  ]) {
    final state = (element as StatefulElement).state as ScrollableState;
    state.position.jumpTo(state.position.maxScrollExtent);
  }
  await tester.pump();
}

/// The text of [paragraph] is all there: on the lines it may use, and inside
/// [area].
void _expectWhole(RenderParagraph paragraph, Rect area) {
  final text = paragraph.text.toPlainText();
  expect(paragraph.didExceedMaxLines, isFalse, reason: '"$text" is cut off');
  final rect = MatrixUtils.transformRect(
    paragraph.getTransformTo(null),
    Offset.zero & paragraph.size,
  );
  expect(
    area.inflate(0.5).intersect(rect),
    rect,
    reason: '"$text" at $rect is not inside $area',
  );
}

Iterable<RenderParagraph> _paragraphsIn(WidgetTester tester, Finder finder) =>
    tester.renderObjectList<RenderParagraph>(
      find.descendant(of: finder, matching: find.byType(RichText)),
    );

DateTime get _today => DateUtils.dateOnly(DateTime.now());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;

  setUpAll(() async {
    await (FontLoader('Nunito')..addFont(
          File('fonts/Nunito.ttf').readAsBytes().then(ByteData.sublistView),
        ))
        .load();
  });

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ont_large_text_test_');
    PathProviderPlatform.instance = _FakePathProvider(dir.path);
    FlutterSecureStorage.setMockInitialValues({});
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    void mock(String channel, Object? Function(MethodCall call) answer) =>
        messenger.setMockMethodCallHandler(
          MethodChannel(channel),
          (call) async => answer(call),
        );
    mock(
      'plugins.flutter.io/shared_preferences',
      (call) => call.method == 'getAll' ? <String, Object>{} : true,
    );
    mock('home_widget', (_) => true);
    mock(
      'dev.fluttercommunity.plus/package_info',
      (_) => {
        'appName': 'OpenNutriTracker',
        'packageName': 'test',
        'version': '1.0.0',
        'buildNumber': '1',
        'buildSignature': '',
      },
    );

    await initLocator();
    locator.allowReassignment = true;
    locator.registerSingleton<NotificationService>(_FakeNotifications());
    await seedDemoData(DemoSeedOptions.onboarding);
    final addConfig = locator<AddConfigUsecase>();
    await addConfig.setConfigDisclaimer(true);
    await addConfig.setConfigIsDemoData(false);
  });

  tearDown(() async {
    locator.allowReassignment = false;
    await locator.reset();
    await Supabase.instance.dispose();
    await Hive.close();
    await dir.delete(recursive: true);
  });

  for (final language in _languages) {
    final s = lookupS(Locale(language));

    for (final size in _sizes) {
      final phone = '$language, ${size.width.toInt()}x${size.height.toInt()}';

      for (final scale in _scales) {
        testWidgets('the main screens fit: $phone at ${scale}x', (
          tester,
        ) async {
          final overflows = await _overflows(tester, size, scale, () async {
            await _pumpApp(tester, language, const MainScreen());
            await _settle(tester, 24);
            for (final tab in _tabs) {
              await tester.tap(find.bySemanticsIdentifier(tab));
              await _settle(tester, 6);
              await _scrollThrough(tester, MainScreen);
            }

            await _open(
              tester,
              NavigationOptions.settingsRoute,
              SettingsScreen,
            );
            await _scrollThrough(tester, SettingsScreen);
            await _back(tester);

            await _open(
              tester,
              NavigationOptions.addMealRoute,
              AddMealScreen,
              AddMealScreenArguments(AddMealType.breakfastType, _today),
            );
            final sources = find.byType(ChoiceChip);
            for (var i = 0; i < 6; i++) {
              tester.widget<ChoiceChip>(sources.at(i)).onSelected!(true);
              await _settle(tester, 4);
              await _scrollThrough(tester, AddMealScreen);
            }
            await _back(tester);

            await _open(
              tester,
              NavigationOptions.mealDetailRoute,
              MealDetailScreen,
              MealDetailScreenArguments(
                MealEntity.fromMealDBO(
                  locator<HiveDBProvider>().intakeBox.values.last.meal,
                ),
                IntakeTypeEntity.breakfast,
                _today,
                false,
              ),
            );
            await _scrollThrough(tester, MealDetailScreen);
            await _back(tester);

            await _open(tester, NavigationOptions.fastingRoute, FastingScreen);
            await _back(tester);
          });
          expect(overflows, isEmpty);
        });

        testWidgets('empty and failed lists fit: $phone at ${scale}x', (
          tester,
        ) async {
          final overflows = await _overflows(tester, size, scale, () async {
            locator.registerFactory<BulkAddBloc>(_NothingToLog.new);
            await tester.runAsync(
              () => locator<HiveDBProvider>().userActivityBox.clear(),
            );
            await _pumpApp(tester, language, const Scaffold());

            // At 3.2x in German the field and both buttons are taller than
            // the small screen, whatever the submit bar does.
            if (!(language == 'de' && size.width == 320 && scale == 3.2)) {
              await _open(
                tester,
                NavigationOptions.bulkAddRoute,
                BulkAddScreen,
                BulkAddScreenArguments(IntakeTypeEntity.lunch, _today, false),
              );
              final submit = find.bySemanticsIdentifier('bulk-add-submit');
              _expectWhole(
                tester.renderObject(find.text(s.bulkAddSubmitLabel(0))),
                tester.getRect(submit),
              );
              await _back(tester);
            }

            Future<void> openActivities({required bool recent}) async {
              await _open(
                tester,
                NavigationOptions.addActivityRoute,
                AddActivityScreen,
                AddActivityScreenArguments(day: _today),
              );
              if (!recent) return;
              await tester.tap(find.text(s.recentlyAddedLabel));
              await _settle(tester, 6);
            }

            await openActivities(recent: true);
            expect(find.byType(NoResultsWidget), findsOneWidget);
            await _back(tester);

            // Every list whose load failed: at the end of it, Retry can be
            // tapped. Next to the bottom edge of its text: at 3.2x the text is
            // taller than what the search controls leave for the list.
            Future<void> expectRetry() async {
              await _scrollToEnd(tester, find.byType(ErrorDialog));
              final retry = find.descendant(
                of: find.byType(ErrorDialog),
                matching: find.text(s.retryLabel),
              );
              expect(
                retry.hitTestable(at: const Alignment(0, 0.9)),
                findsOneWidget,
              );
            }

            locator
              ..registerFactory<ActivitiesBloc>(_FailedActivities.new)
              ..registerFactory<RecentActivitiesBloc>(
                _FailedRecentActivities.new,
              )
              ..registerFactory<RecentMealBloc>(_FailedRecentMeals.new)
              ..registerFactory<FavouriteMealBloc>(_FailedFavourites.new)
              ..registerFactory<RecipeMealBloc>(_FailedRecipes.new)
              ..registerFactory<ProductsBloc>(_FailedProducts.new)
              ..registerFactory<FoodBloc>(_FailedFood.new);
            for (final recent in [false, true]) {
              await openActivities(recent: recent);
              await expectRetry();
              await _back(tester);
            }
            await _open(
              tester,
              NavigationOptions.addMealRoute,
              AddMealScreen,
              AddMealScreenArguments(AddMealType.breakfastType, _today),
            );
            final sources = find.byType(ChoiceChip);
            for (var i = 0; i < 6; i++) {
              tester.widget<ChoiceChip>(sources.at(i)).onSelected!(true);
              await _settle(tester, 4);
              await expectRetry();
            }
          });
          expect(overflows, isEmpty);
        });

        testWidgets('the streak card fits a long streak: $phone at ${scale}x', (
          tester,
        ) async {
          TrackedDayEntity day(int daysAgo) => TrackedDayEntity(
            day: DateTime(_today.year, _today.month, _today.day - daysAgo),
            calorieGoal: 2000,
            caloriesTracked: 1900,
          );
          final overflows = await _overflows(tester, size, scale, () async {
            locator.registerSingleton<TrendsBloc>(
              _SeededTrends(
                TrendsLoaded(
                  rangeDays: 0,
                  windowDays: 1000,
                  days: [for (var i = 0; i < 1000; i++) day(i)],
                  // One day on track last week: +6 for this one.
                  priorWeek: [day(8)],
                  weight: const [],
                  bodyWeightUnit: BodyWeightUnit.kg,
                  targetWeightKg: null,
                  waterByDay: const {},
                  waterGoalMl: 0,
                ),
              ),
            );
            await _pumpApp(
              tester,
              language,
              const Scaffold(body: TrendsPage()),
            );
            await _settle(tester, 4);
            final best = find.text('${s.trendsBestStreakLabel} 1000');
            // As wide as the phone; the page scrolls down to the rest.
            final area = Rect.fromLTRB(0, 0, size.width, double.infinity);
            _expectWhole(tester.renderObject(best), area);
            _expectWhole(
              tester.renderObject(find.text(s.trendsDayStreakLabel)),
              area,
            );
            // Beside the streak at normal size, below it at a large one.
            final label = tester.getRect(find.text(s.trendsDayStreakLabel));
            expect(
              tester.getRect(best).top >= label.bottom,
              scale > 1,
              reason: 'place of the best streak',
            );
          });
          expect(overflows, isEmpty);
        });
      }

      testWidgets('nothing is cut off at 2x: $phone', (tester) async {
        final overflows = await _overflows(tester, size, 2, () async {
          await _pumpApp(tester, language, const MainScreen());
          await _settle(tester, 24);
          final screen = Offset.zero & size;

          // The labels of the bottom bar, all in one size.
          final labels = [
            for (final tab in _tabs)
              ..._paragraphsIn(tester, find.bySemanticsIdentifier(tab)).where(
                (label) => [
                  s.homeLabel,
                  s.diaryLabel,
                  s.trendsLabel,
                  s.youLabel,
                ].contains(label.text.toPlainText()),
              ),
          ];
          expect(labels, hasLength(4));
          final bar = tester.getRect(find.byType(BottomAppBar));
          for (final label in labels) {
            _expectWhole(label, bar);
          }
          expect({for (final label in labels) label.size.height}, hasLength(1));

          for (final chip in ['home-fasting-chip', 'home-water-chip']) {
            for (final text in _paragraphsIn(
              tester,
              find.bySemanticsIdentifier(chip),
            )) {
              _expectWhole(text, screen);
            }
          }

          await _open(
            tester,
            NavigationOptions.mealDetailRoute,
            MealDetailScreen,
            MealDetailScreenArguments(
              MealEntity.fromMealDBO(
                locator<HiveDBProvider>().intakeBox.values.last.meal,
              ),
              IntakeTypeEntity.breakfast,
              _today,
              false,
            ),
          );
          // The name ends above the day's calories, which start with a bar.
          final dayTotal = find.byType(ClipRRect).first;
          for (final text in _paragraphsIn(
            tester,
            find.byType(MealTitleExpanded),
          )) {
            _expectWhole(
              text,
              Rect.fromLTRB(0, 0, size.width, tester.getRect(dayTotal).top),
            );
          }
        });
        expect(overflows, isEmpty);
      });
    }
  }
}
