import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/shown_nutrients.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_time.dart';
import 'package:opennutritracker/features/add_meal/presentation/voice/voice_input_button.dart';
import 'dart:async';
import 'package:opennutritracker/features/add_meal/domain/usecase/probe_ai_endpoint_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/run_ai_endpoint_probe_usecase.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/ai_model_catalogue.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_photo_interpreter.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/read_meal_photo_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_text_interpreter.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/read_meal_text_usecase.dart';
import 'package:get_it/get_it.dart';
import 'package:provider/provider.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_portion_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/search_products_usecase.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/bulk_add_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/quick_add_bottom_sheet.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';
import 'package:opennutritracker/features/add_meal/presentation/screens/bulk_add_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/own_server_wait_indicator.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/settings/domain/daily_totals_service.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/ai_assist_dialog.dart';
import 'package:opennutritracker/features/settings/settings_screen.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/amount_field_check.dart';
import '../../../helpers/fake_daily_totals_service.dart';
import '../../../helpers/fake_dictation_service.dart';
import '../../../helpers/shown_text.dart';
import '../../../helpers/test_l10n.dart';

/// One recorded `addIntake` call: what the screen actually asked to be
/// written. The row UI can be right on screen and still hand the wrong
/// number to the write, which is exactly what happened when the raw amount
/// was passed instead of the converted one (4 oz stored as 4 g).
class _Write {
  final String unit;
  final String amount;
  final String? mealName;

  const _Write(this.unit, this.amount, this.mealName);

  @override
  String toString() => '$mealName $amount $unit';
}

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {
  final writes = <_Write>[];
  final days = <DateTime>[];
  bool failOnSecondWrite;

  /// Set to make every write wait for it.
  Completer<void>? gate;

  _FakeMealDetailBloc({this.failOnSecondWrite = false});

  @override
  Future<bool> addIntake(
    BuildContext context,
    String unit,
    String amountText,
    IntakeTypeEntity intakeTypeEntity,
    MealEntity meal,
    DateTime day,
  ) async {
    if (failOnSecondWrite && writes.length == 1) {
      throw StateError('write failed');
    }
    // Under the lock, as the real bloc writes: a profile switch can drop it.
    final written = await withTrackedDayLockOnProfile(() async {
      writes.add(_Write(unit, amountText, meal.name));
      days.add(day);
      await gate?.future;
      return true;
    });
    return written ?? false;
  }
}

class _FakeHomeBloc extends Fake implements HomeBloc {
  var refreshed = false;

  @override
  void add(HomeEvent event) => refreshed = true;
}

class _FakeDiaryBloc extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) {}
}

/// What the real settings screen needs beyond the blocs [_register] already
/// provides. A fixed loaded state renders the list without Hive behind it.
class _FakeSettingsBloc extends Fake implements SettingsBloc {
  @override
  SettingsState get state =>
      const SettingsLoadedState('1.0.0', false, AppThemeEntity.system, false);

  @override
  Stream<SettingsState> get stream => const Stream<SettingsState>.empty();

  @override
  void add(SettingsEvent event) {}
}

class _FakeProfileBloc extends Fake implements ProfileBloc {}

class _FakeTrendsBloc extends Fake implements TrendsBloc {
  @override
  void add(TrendsEvent event) {}
}

/// Never asked: only an own-server save starts a probe.
class _FakeProber extends Fake implements AiEndpointProber {}

class _FakeSearch implements SearchProductsUseCase {
  final Map<String, List<MealEntity>> results;

  _FakeSearch(this.results);

  @override
  Future<SearchProductsResult> searchOFFProductsByString(
    String searchString, {
    bool skipRemote = false,
  }) async => SearchProductsResult(
    meals: results[searchString] ?? const [],
    remoteSourceEmpty: false,
  );

  @override
  Future<SearchProductsResult> searchFDCFoodByString(
    String searchString, {
    bool skipRemote = false,
    bool forResolution = false,
  }) async => const SearchProductsResult(meals: [], remoteSourceEmpty: false);

  // No full record behind any hit: these tests are about the screen.
  @override
  Future<MealEntity?> fetchFullOffRecord(MealEntity meal) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MealEntity _meal(
  String name, {
  double? servingQuantity,
  String? servingSize,
  String? mealUnit,
  String? brands,
  List<MealPortionEntity> portions = const [],
  MealNutrimentsEntity? nutriments,
}) => MealEntity(
  code: name,
  name: name,
  brands: brands,
  url: null,
  mealQuantity: null,
  mealUnit: mealUnit,
  servingQuantity: servingQuantity,
  servingUnit: null,
  servingSize: servingSize,
  portions: portions,
  source: MealSourceEntity.off,
  nutriments:
      nutriments ??
      const MealNutrimentsEntity(
        energyKcal100: 100,
        carbohydrates100: 0,
        fat100: 0,
        proteins100: 0,
        sugars100: null,
        saturatedFat100: null,
        fiber100: null,
      ),
);

final getIt = GetIt.instance;

late _FakeMealDetailBloc _mealDetailBloc;
late _FakeHomeBloc _homeBloc;

/// Registers the graph the screen reaches for through the locator. The
/// BulkAddBloc is the *real* one over a stubbed search, so the parse ->
/// resolve -> row pipeline under test is the shipping one; only the data
/// source and the write target are faked.
Future<void> _register(
  Map<String, List<MealEntity>> results, {
  bool failOnSecondWrite = false,
}) async {
  await getIt.reset();
  _mealDetailBloc = _FakeMealDetailBloc(failOnSecondWrite: failOnSecondWrite);
  _homeBloc = _FakeHomeBloc();
  // The screen asks this directly, to decide whether to offer the camera at
  // all. Empty storage means no key, so the action stays hidden.
  getIt.registerLazySingleton<AiCredentialStorage>(
    () => AiCredentialStorage(_EmptyStorage()),
  );
  getIt.registerFactory<BulkAddBloc>(
    () => BulkAddBloc(
      ResolveParsedMealsUseCase(_FakeSearch(results)),
      ReadMealTextUseCase(
        AiCredentialStorage(_EmptyStorage()),
        (_) => throw StateError('must not be built without a key'),
      ),
      ReadMealPhotoUseCase(
        AiCredentialStorage(_EmptyStorage()),
        (_) => throw StateError('must not be built without a key'),
      ),
    ),
  );
  getIt.registerFactory<MealDetailBloc>(() => _mealDetailBloc);
  getIt.registerFactory<HomeBloc>(() => _homeBloc);
  getIt.registerFactory<DiaryBloc>(() => _FakeDiaryBloc());
  getIt.registerFactory<CalendarDayBloc>(() => _FakeCalendarDayBloc());
}

/// Same graph, but the bloc is a singleton over a stubbed photo reader so a
/// test can hold the instance the screen holds and drive a photo read
/// without a picker. Returns that bloc.
Future<BulkAddBloc> _registerWithPhotoReading(
  MealPhotoReadResult reading,
) async {
  await _register(const {});
  final bloc = BulkAddBloc(
    ResolveParsedMealsUseCase(_FakeSearch(const {})),
    ReadMealTextUseCase(
      AiCredentialStorage(_EmptyStorage()),
      (_) => throw StateError('must not be built without a key'),
    ),
    _StubPhotoReader(reading),
  );
  getIt.unregister<BulkAddBloc>();
  getIt.registerSingleton<BulkAddBloc>(bloc);
  return bloc;
}

/// Same graph, but the text reader always fails the given way and a key *is*
/// present, so the screen renders the "the model was skipped" notice.
Future<BulkAddBloc> _registerWithFailingReader(
  Map<String, List<MealEntity>> results,
  MealInterpreterException failure,
) async {
  await _register(results);
  final bloc = BulkAddBloc(
    ResolveParsedMealsUseCase(_FakeSearch(results)),
    ReadMealTextUseCase(
      AiCredentialStorage(
        _MapStorage({
          'AiApiKeyTag.anthropic': 'sk-test',
          'AiAssistEnabledTag': 'true',
        }),
      ),
      (_) => _AlwaysFailsInterpreter(failure),
    ),
    ReadMealPhotoUseCase(
      AiCredentialStorage(_EmptyStorage()),
      (_) => throw StateError('must not be built without a key'),
    ),
  );
  getIt.unregister<BulkAddBloc>();
  getIt.registerSingleton<BulkAddBloc>(bloc);
  return bloc;
}

/// What an interpreter has to throw for the screen to draw [kind]'s notice.
///
/// A switch over the notice's own enum rather than a lookup by name: a seventh
/// failure that offers the Settings action cannot then be added without this
/// answering for it, which is how the "every failure kind behaves the same"
/// promise of #852 stays true rather than staying written down.
MealInterpreterFailure _throwsFor(MealTextModelFailure kind) => switch (kind) {
  MealTextModelFailure.auth => MealInterpreterFailure.auth,
  MealTextModelFailure.unsupported => MealInterpreterFailure.unsupported,
  MealTextModelFailure.billing => MealInterpreterFailure.billing,
  MealTextModelFailure.timeout => MealInterpreterFailure.timeout,
  MealTextModelFailure.cutOff => MealInterpreterFailure.cutOff,
  MealTextModelFailure.insecureDestination =>
    MealInterpreterFailure.insecureDestination,
};

/// Whether the photo failure [error] is one the AI settings dialog answers.
///
/// A switch over the enum for the same reason [_throwsFor] is one: a tenth
/// photo failure cannot be added without saying here whether Settings is
/// where its user should be sent, rather than inheriting an answer from a
/// default it was never weighed against.
///
/// The five that say `false` are answered somewhere this app does not own —
/// the camera or photo permission, a different photograph, the connection, and the
/// provider's own billing page.
bool _offersSettings(BulkAddPhotoError error) => switch (error) {
  BulkAddPhotoError.unavailable ||
  BulkAddPhotoError.auth ||
  BulkAddPhotoError.forbidden ||
  BulkAddPhotoError.unsupported ||
  BulkAddPhotoError.cutOff ||
  BulkAddPhotoError.insecureDestination => true,
  BulkAddPhotoError.transient ||
  BulkAddPhotoError.camera ||
  BulkAddPhotoError.gallery ||
  BulkAddPhotoError.unreadable ||
  BulkAddPhotoError.billing => false,
};

/// Puts the screen in front of the photo failure [error], without a picker
/// and without a model: the bloc takes the failure as an event, which is how
/// the camera path reports one anyway.
Future<void> _photoFailure(
  WidgetTester tester,
  BulkAddPhotoError error, {
  List<RouteSettings>? pushed,
  Locale? locale,
  Widget Function(Widget app)? wrap,
}) async {
  final bloc = await _registerWithPhotoReading(
    const MealPhotoFailed(MealPhotoFailure.transient),
  );
  final app = _app(pushed: pushed, locale: locale);
  await tester.pumpWidget(wrap == null ? app : wrap(app));
  tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('/bulk');
  await tester.pumpAndSettle();

  bloc.add(ReadMealPhotoFailedEvent(error));
  await tester.pumpAndSettle();
}

/// Opens the photo sheet, taps [source] in it ('camera' or 'gallery') and has
/// the system picker answer with [answer].
Future<void> _pickPhoto(
  WidgetTester tester,
  String source,
  String? Function() answer,
) async {
  const picker = MethodChannel('plugins.flutter.io/image_picker');
  final messenger = tester.binding.defaultBinaryMessenger;
  var asked = 0;
  messenger.setMockMethodCallHandler(picker, (_) async {
    asked++;
    return answer();
  });
  addTearDown(() => messenger.setMockMethodCallHandler(picker, null));

  await _register(const {});
  getIt.unregister<AiCredentialStorage>();
  getIt.registerLazySingleton<AiCredentialStorage>(
    () => AiCredentialStorage(
      _MapStorage({
        'AiApiKeyTag.openrouter': 'sk-or-test',
        'AiAssistEnabledTag': 'true',
        'AiProviderTag': 'openrouter',
      }),
    ),
  );
  await tester.pumpWidget(_app());
  await tester.pumpAndSettle();
  tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('/bulk');
  await tester.pumpAndSettle();
  await tester.tap(find.byIcon(Icons.photo_camera_rounded).first);
  await tester.pumpAndSettle();
  final option = find.bySemanticsIdentifier('bulk-add-photo-$source');
  await tester.ensureVisible(option);
  await tester.tap(option);
  await tester.pumpAndSettle();
  expect(asked, 1, reason: 'the picker was never opened');
}

/// An interpreter held open, so a read can be left in flight for as long as
/// a test needs and answered on demand. #1148.
class _GatedInterpreter implements MealTextInterpreter {
  final gate = Completer<MealTextParseResult>();

  @override
  Future<MealTextParseResult> interpret(String input, {String? localeCode}) =>
      gate.future;
}

/// Same graph, but the text reader waits on [_GatedInterpreter.gate] and the
/// keystore — the one the screen reads *and* the one the use case reads —
/// holds [stored]. Returns the interpreter so a test can land the answer.
///
/// Two storages seeded from one map, because the two questions are asked of
/// two objects: the use case decides whether to call the model at all, and
/// the screen decides which loading state to draw for it. A test that seeds
/// only one would either never wait or never see the wait it drew.
Future<_GatedInterpreter> _registerWithGatedReader(
  Map<String, List<MealEntity>> results,
  Map<String, String> stored,
) async {
  await _register(results);
  final interpreter = _GatedInterpreter();
  getIt.unregister<AiCredentialStorage>();
  getIt.registerLazySingleton<AiCredentialStorage>(
    () => AiCredentialStorage(_MapStorage(stored)),
  );
  final bloc = BulkAddBloc(
    ResolveParsedMealsUseCase(_FakeSearch(results)),
    ReadMealTextUseCase(
      AiCredentialStorage(_MapStorage(stored)),
      (_) => interpreter,
    ),
    ReadMealPhotoUseCase(
      AiCredentialStorage(_EmptyStorage()),
      (_) => throw StateError('must not be built without a key'),
    ),
  );
  getIt.unregister<BulkAddBloc>();
  getIt.registerSingleton<BulkAddBloc>(bloc);
  return interpreter;
}

/// A server the user runs, configured and enabled.
const _ownServerStored = {
  'AiProviderTag': 'ownServer',
  'AiEndpointTag.ownServer': 'http://192.168.1.5:11434',
  'AiModelTag.ownServer': 'gemma3:4b',
};

/// A hosted provider, configured and enabled.
const _hostedStored = {
  'AiProviderTag': 'anthropic',
  'AiApiKeyTag.anthropic': 'sk-test',
};

/// Pushes the screen, types [text] and taps Search, then pumps **one frame**
/// rather than settling: the read under test is held open, and a wait that
/// ticks once a second never settles.
Future<void> _startWaiting(WidgetTester tester, String text) async {
  await tester.pumpWidget(_app());
  await tester.pumpAndSettle();
  final navigator = tester.state<NavigatorState>(find.byType(Navigator));
  navigator.pushNamed('/bulk');
  await tester.pumpAndSettle();

  await tester.enterText(find.byType(TextField).first, text);
  await tester.tap(find.widgetWithIcon(FilledButton, Icons.search));
  await tester.pump();
  // The screen decides which loading state to draw from a keystore read
  // that lands a microtask or two after the loading state does.
  await tester.pump();
}

/// The model-loading sentence, or its absence.
Finder _modelLoadingHint() => find.text(l10nEn.bulkAddWaitModelLoadingLabel);

Finder _waitCancel() => find.bySemanticsIdentifier('bulk-add-wait-cancel');

class _AlwaysFailsInterpreter implements MealTextInterpreter {
  final MealInterpreterException failure;

  _AlwaysFailsInterpreter(this.failure);

  @override
  Future<MealTextParseResult> interpret(String input, {String? localeCode}) =>
      throw failure;
}

/// A prober held open, so a probe can be started, left in flight while the
/// user comes back, and landed on demand. #1089.
class _GatedProber implements AiEndpointProber {
  _GatedProber(this.result);

  AiEndpointProbe result;
  final gate = Completer<void>();

  @override
  Future<AiEndpointProbe> probe(
    AiSelection selection, {
    String? localeCode,
    Future<bool> Function()? stillWanted,
  }) async {
    await gate.future;
    return result;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MapStorage implements FlutterSecureStorage {
  final Map<String, String> values;

  /// Seeds the agreement unless a test says otherwise.
  ///
  /// A stored credential is only usable once the user has agreed to what
  /// leaves the device (#836), so a map holding a key and no agreement is a
  /// state the app cannot reach. Every test here arranging a working feature
  /// means "configured and agreed to"; the ones about the agreement itself
  /// pass their own value.
  _MapStorage(Map<String, String> values)
    : values = {'AiTermsAcceptedTag': 'true', ...values};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => values[key];

  /// Writes land, rather than vanishing into [noSuchMethod].
  ///
  /// They used to: only `read` was implemented, so anything the app stored
  /// during a test was silently dropped and read back as absent. Nothing
  /// noticed while every test seeded the map and only read from it — but a
  /// probe verdict written by the runner disappeared, and the symptom was a
  /// capability that stayed `unknown` with no failure pointing here.
  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => values.remove(key);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The screen reads its arguments off the route and pops back to
/// `mainRoute`, so it needs a real navigator with that route named. The
/// rows render kcal through `EnergyDisplay`, which reads the provider.
/// Records the routes pushed, so "the button goes somewhere" is an assertion
/// rather than a hope.
///
/// Settings rather than names: #852 made *where inside* Settings the action
/// lands the point of it, and that travels as the route's arguments. A
/// recorder that kept only names would pass just as happily on the bug.
class _PushRecorder extends NavigatorObserver {
  _PushRecorder(this.routes);
  final List<RouteSettings> routes;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    routes.add(route.settings);
    super.didPush(route, previousRoute);
  }
}

Widget _app({
  bool imperial = false,
  Locale? locale,
  List<RouteSettings>? pushed,
  String? initialText,
  bool startWithPhoto = false,
  LogTray? logTray,
  LogTime? logTime,
  bool realSettings = false,
  bool kilojoules = false,
  bool showEnergyAndMacros = true,
  ShownNutrients? nutrients,
}) => MultiProvider(
  providers: [
    ChangeNotifierProvider<EnergyUnitProvider>(
      create: (_) => EnergyUnitProvider(usesKilojoules: kilojoules),
    ),
    ChangeNotifierProvider<EnergyMacrosVisibilityProvider>(
      create: (_) => EnergyMacrosVisibilityProvider.of(
        nutrients ?? ShownNutrients.ofSwitch(showEnergyAndMacros),
      ),
    ),
  ],
  child: MaterialApp(
    localizationsDelegates: const [
      S.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: S.supportedLocales,
    locale: locale,
    navigatorObservers: [if (pushed != null) _PushRecorder(pushed)],
    initialRoute: NavigationOptions.mainRoute,
    onGenerateRoute: (settings) {
      if (settings.name == NavigationOptions.mainRoute) {
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const Scaffold(body: SizedBox()),
        );
      }
      // A stand-in for the settings screen, which needs a locator graph
      // of its own. It keeps the arguments the caller passed — those are
      // what carries the request to open the AI dialog (#852), and
      // rewriting them here, as the branch below has to for the screen
      // under test, would hide the thing being asserted.
      if (settings.name == NavigationOptions.settingsRoute) {
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => realSettings
              ? const SettingsScreen()
              : const Scaffold(key: Key('settings-stub'), body: SizedBox()),
        );
      }
      if (settings.name == NavigationOptions.mealDetailRoute) {
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) =>
              Scaffold(key: const Key('meal-detail-stub'), appBar: AppBar()),
        );
      }
      return MaterialPageRoute<void>(
        settings: RouteSettings(
          name: settings.name,
          arguments: BulkAddScreenArguments(
            IntakeTypeEntity.breakfast,
            DateTime(2026, 8, 10),
            imperial,
            initialText: initialText,
            startWithPhoto: startWithPhoto,
            logTray: logTray,
            logTime: logTime,
          ),
        ),
        builder: (_) => const BulkAddScreen(),
      );
    },
  ),
);

/// Pushes the screen, types [text] and taps Search, then settles.
Future<void> _parse(WidgetTester tester, String text) async {
  final navigator = tester.state<NavigatorState>(find.byType(Navigator));
  navigator.pushNamed('/bulk');
  await tester.pumpAndSettle();

  await tester.enterText(find.byType(TextField).first, text);
  // By icon, not label: these tests also pump a German locale, where the
  // button reads something else entirely.
  await tester.tap(find.widgetWithIcon(FilledButton, Icons.search));
  await tester.pumpAndSettle();
}

/// The snackbar lies over the submit button until it times out.
Future<void> _waitOutSnackBar(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

Finder _submitButton() => find.widgetWithIcon(FilledButton, Icons.add_rounded);

void main() {
  tearDown(() async => getIt.reset());

  testWidgets('Search mid-dictation ends dictation, so its pause timeout '
      'does not match the text a second time', (tester) async {
    final service = FakeDictationService();
    VoiceInputButton.debugServiceOverride = service;
    addTearDown(() => VoiceInputButton.debugServiceOverride = null);
    await _register(const {});
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('/bulk');
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '2 eggs');
    await tester.tap(find.byIcon(Icons.mic_rounded));
    await tester.pump();
    service.hear('and toast');
    await tester.pump();

    await tester.tap(find.widgetWithIcon(FilledButton, Icons.search));
    await tester.pump();
    expect(service.cancels, 1);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
  });

  for (final shown in [true, false]) {
    testWidgets('review rows and the total ${shown ? 'say' : 'leave out'} '
        'energy, carbs and fat with the setting ${shown ? 'on' : 'off'} '
        '(#1312)', (tester) async {
      await _register({
        'toast': [_meal('Toast', servingQuantity: 30)],
      });
      await tester.pumpWidget(_app(showEnergyAndMacros: shown));
      await _parse(tester, '100g toast');

      expect(find.text('Toast'), findsWidgets);
      expect(_submitButton(), findsOneWidget);
      if (shown) {
        expectEnergyOrMacros(tester);
      } else {
        expectNoEnergyOrMacros(tester);
      }
    });
  }

  testWidgets('a review row without its protein still says the rest (#1312)', (
    tester,
  ) async {
    await _register({
      'toast': [_meal('Toast', servingQuantity: 30)],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, '100g toast');
    final protein = find.textContaining(
      RegExp('\\b${l10nEn.proteinLabelShort.toUpperCase()} \\d'),
    );
    final carbs = find.textContaining(
      RegExp('\\b${l10nEn.carbsLabelShort.toUpperCase()} \\d'),
    );
    expect(protein, findsWidgets);
    expect(carbs, findsWidgets);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      _app(nutrients: const ShownNutrients(protein: false)),
    );
    await _parse(tester, '100g toast');
    expect(protein, findsNothing);
    expect(carbs, findsWidgets);
  });

  testWidgets('a rejected key is stated, and fits a phone in German', (
    tester,
  ) async {
    // The German string is 139 characters against a three-line cap. The two
    // layout bugs already found on this feature were both "fits the test
    // viewport, not the handset", so this pins the real one.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    await _registerWithFailingReader(
      {
        'toast': [_meal('Toast')],
      },
      const MealInterpreterException(
        'unauthorized',
        failure: MealInterpreterFailure.auth,
        statusCode: 401,
      ),
    );

    await tester.pumpWidget(_app(locale: const Locale('de')));
    await tester.pumpAndSettle();
    // Through the real navigator: a widget test that asserts against a
    // screen it never pushed is the failure this project has already had
    // once, and it passes for the wrong reason rather than failing.
    await _parse(tester, '100g toast');

    final de = lookupS(const Locale('de'));
    expect(find.text(de.bulkAddModelKeyRejectedLabel), findsOneWidget);
    // The rows survive: reporting the failure must not cost the entry.
    expect(find.textContaining('Toast'), findsWidgets);
    expect(
      tester.takeException(),
      isNull,
      reason: 'the notice must not overflow its row',
    );
  });

  testWidgets('an out-of-credit notice does not wear a broken-key icon', (
    tester,
  ) async {
    // The icon was hardcoded to key_off for every model failure, so the
    // billing notice read "you are out of credit" beside a glyph saying the
    // key is broken. Telling these failures apart is worth nothing if the
    // icon still sends the user to the one thing that is not wrong.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    await _registerWithFailingReader(
      {
        'toast': [_meal('Toast')],
      },
      const MealInterpreterException(
        'no credit',
        failure: MealInterpreterFailure.billing,
        statusCode: 402,
      ),
    );

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _parse(tester, '100g toast');

    final s = lookupS(const Locale('en'));
    expect(find.text(s.bulkAddModelNoCreditLabel), findsOneWidget);
    expect(find.byIcon(Icons.credit_card_off_rounded), findsOneWidget);
    expect(find.byIcon(Icons.key_off_rounded), findsNothing);
    // The parser rows still stand: saying why the model did not run must
    // not cost the user their entry.
    expect(find.textContaining('Toast'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a timed-out server is not dressed up as a network problem', (
    tester,
  ) async {
    // #774. Measured against a real Ollama: two of three requests failed on
    // a cold model load, and every one of them was reported as `transient`,
    // whose advice is to check the connection. The connection was fine — the
    // model was loading — so the user was sent to debug a network problem
    // that did not exist, about a server on their own desk.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    await _registerWithFailingReader(
      {
        'toast': [_meal('Toast')],
      },
      const MealInterpreterException(
        'request timed out',
        failure: MealInterpreterFailure.timeout,
      ),
    );

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _parse(tester, '100g toast');

    expect(find.text(l10nEn.bulkAddModelTimedOutLabel), findsOneWidget);
    // The sentence must not send the user to their router, and neither must
    // the glyph beside it.
    expect(find.byIcon(Icons.timer_off_rounded), findsOneWidget);
    expect(find.byIcon(Icons.wifi_off_rounded), findsNothing);
    // Reporting it must not cost the entry: the parser rows still stand.
    expect(find.textContaining('Toast'), findsWidgets);
  });

  testWidgets('a cut-off reply says so, and not that the server is slow', (
    tester,
  ) async {
    // #1723. The server answered in time; its answer was too long.
    await _registerWithFailingReader(
      {
        'toast': [_meal('Toast')],
      },
      const MealInterpreterException(
        'reply cut off before the tool call',
        failure: MealInterpreterFailure.cutOff,
      ),
    );

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _parse(tester, '100g toast');

    expect(find.text(l10nEn.bulkAddModelCutOffLabel), findsOneWidget);
    expect(find.text(l10nEn.bulkAddModelTimedOutLabel), findsNothing);
    expect(find.byIcon(Icons.wifi_off_rounded), findsNothing);
    expect(find.textContaining('Toast'), findsWidgets);
  });

  testWidgets('a photo reply cut off does not blame the connection', (
    tester,
  ) async {
    await _photoFailure(tester, BulkAddPhotoError.cutOff);

    expect(find.text(l10nEn.bulkAddPhotoCutOffLabel), findsOneWidget);
    expect(find.text(l10nEn.bulkAddPhotoFailedLabel), findsNothing);
    expect(find.text(l10nEn.bulkAddPhotoUnsupportedLabel), findsNothing);
  });

  testWidgets('the whole notice is readable at 2x on a narrow screen', (
    tester,
  ) async {
    // #777. The notice was capped at three lines on the reasoning that these
    // strings run long in German. Measured through the widget's own style
    // and width, every one of them overran it — in English too — and the
    // half that vanished was the advice, because the advice came last.
    //
    // No cap survives the combination that matters: German at 2x on a 320dp
    // screen needed twenty lines, which is exactly when a reader needs the
    // words. So the advice became a control, the sentence became the cause
    // alone, and the cap went. This pins the worst case measured.
    tester.view.physicalSize = const Size(320 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await _registerWithFailingReader(
      {
        'toast': [_meal('Toast')],
      },
      const MealInterpreterException(
        'request timed out',
        failure: MealInterpreterFailure.timeout,
      ),
    );

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
        child: _app(locale: const Locale('de')),
      ),
    );
    await tester.pumpAndSettle();
    await _parse(tester, '100g toast');

    final de = lookupS(const Locale('de'));
    final notice = tester.renderObject<RenderParagraph>(
      find.text(de.bulkAddModelTimedOutLabel),
    );

    expect(
      notice.didExceedMaxLines,
      isFalse,
      reason: 'the sentence saying why the model was skipped is cut off',
    );
    // The cap being gone is the fix, not an implementation detail: any
    // maxLines put back here truncates German at this size.
    expect(notice.maxLines, isNull);
    // Clean now: #820 removed the vertical overflow, #824 the horizontal ones
    // in the rows that it uncovered.
    expect(tester.takeException(), isNull);
  });

  testWidgets('a row fits at 2x on an ordinary phone, unit and all', (
    tester,
  ) async {
    // #824. 320dp is the bound; 411dp at 2x is the combination people
    // actually meet, being a Pixel at the accessibility size they actually
    // choose. The food carries a serving, so the unit dropdown has to hold a
    // word rather than "g" — and a unit clipped to "Por" is not a narrower
    // reading of the amount, it is a different one.
    tester.view.physicalSize = const Size(411 * 3, 891 * 3);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await _register({
      'toast': [_meal('Toast', servingQuantity: 30)],
    });

    final errors = <String>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (details) => errors.add(details.toString());
    addTearDown(() => FlutterError.onError = previous);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
        child: _app(locale: const Locale('de')),
      ),
    );
    await tester.pumpAndSettle();
    await _parse(tester, '100g toast');

    // Put the handler back before asserting. While it is still installed a
    // failed `expect` is an error the framework cannot reconcile, so the test
    // hangs to its ten-minute timeout instead of failing.
    FlutterError.onError = previous;
    expect(
      errors.where((e) => e.contains('overflowed')),
      isEmpty,
      reason: 'something on this row does not fit the space it is given',
    );

    // The dropdown shows one unit but sizes itself to its widest, so this is
    // the width the row has to find even while "g" is the one on screen. Its
    // other items are not in the tree to be found, only measured against.
    final de = lookupS(const Locale('de'));
    final dropdown = find.byType(DropdownButton<String>);
    final needed = (TextPainter(
      text: TextSpan(
        text: de.servingLabel,
        style: Theme.of(tester.element(dropdown)).textTheme.titleMedium,
      ),
      textDirection: TextDirection.ltr,
      textScaler: const TextScaler.linear(2.0),
    )..layout()).width;
    expect(
      tester.getSize(dropdown).width,
      greaterThanOrEqualTo(needed),
      reason:
          'the unit dropdown is narrower than the unit it has to show, '
          'and a clipped unit reads as a different one',
    );
  });

  testWidgets('a row says the word the food uses, not "serving"', (
    tester,
  ) async {
    // #864. Three slices of bread already logs 3 x 38 g correctly; the row
    // just called it "3 serving". The word is in the record and was never
    // read back out.
    await _register({
      'bread': [
        _meal('Bread', servingQuantity: 38, servingSize: '1 slice (38 g)'),
      ],
    });

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _parse(tester, '3 bread');

    expect(find.text('slice'), findsOneWidget);
    expect(find.text(lookupS(const Locale('en')).servingLabel), findsNothing);
  });

  testWidgets('a serving nobody weighed shows no grams (#1751)', (
    tester,
  ) async {
    final bread = _meal('Bread', servingQuantity: 38);
    for (final (meal, hint) in [
      (bread, findsOneWidget),
      (bread.asCountedInServings(), findsNothing),
    ]) {
      await _register({
        'bread': [meal],
      });
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      await _parse(tester, '3 bread');
      expect(find.text(l10nEn.servingLabel), findsOneWidget);
      expect(find.textContaining('≈'), hint);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('and never in a locale that word is not written in', (
    tester,
  ) async {
    // #864. The description is English on every path — `food_summary`
    // builds it straight from `food_portion.portion_description`, and
    // `food_portion_translation` is empty. #865 put that English word in
    // front of all nine locales; a German row read "3 slice".
    await _register({
      'bread': [
        _meal('Bread', servingQuantity: 38, servingSize: '1 slice (38 g)'),
      ],
    });

    await tester.pumpWidget(_app(locale: const Locale('de')));
    await tester.pumpAndSettle();
    await _parse(tester, '3 bread');

    expect(find.text('slice'), findsNothing);
    expect(find.text(lookupS(const Locale('de')).servingLabel), findsOneWidget);
  });

  testWidgets('and keeps "serving" when the record names no measure', (
    tester,
  ) async {
    // OFF's ordinary shape: a weight in the text and no household word in
    // it. Reducing "30 g" to "g" would put a wrong unit on a right number,
    // so the fallback has to hold.
    await _register({
      'yoghurt': [_meal('Yoghurt', servingQuantity: 125, servingSize: '30 g')],
    });

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _parse(tester, '2 yoghurt');

    expect(find.text(lookupS(const Locale('en')).servingLabel), findsOneWidget);
  });

  testWidgets('a defaulted amount is marked, quietly', (tester) async {
    // #864. Nobody stated an amount and the record carries none, so the row
    // shows 100 g that came from the app. `amountNeedsCheck` cannot speak
    // about this case at all, so before this the row said nothing.
    await _register({
      'toast': [_meal('Toast')],
    });

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _parse(tester, 'toast');

    final en = lookupS(const Locale('en'));
    expect(find.text(en.bulkAddDefaultAmountLabel), findsOneWidget);
    // Quieter than its siblings: the muted surface colour, not an accent.
    final marker = tester.widget<Text>(find.text(en.bulkAddDefaultAmountLabel));
    final scheme = Theme.of(
      tester.element(find.text(en.bulkAddDefaultAmountLabel)),
    ).colorScheme;
    expect(marker.style?.color, scheme.onSurfaceVariant);
    expect(marker.style?.color, isNot(scheme.tertiary));
    expect(marker.style?.color, isNot(scheme.error));
  });

  testWidgets('and stays quiet when the amount came from the record', (
    tester,
  ) async {
    await _register({
      'bread': [_meal('Bread', servingQuantity: 38)],
    });

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _parse(tester, 'bread');

    expect(
      find.text(lookupS(const Locale('en')).bulkAddDefaultAmountLabel),
      findsNothing,
    );
  });

  testWidgets('a chosen portion is written as a plain serving', (tester) async {
    // #864 decision 3. The dropdown offers "serving#1" so the row can name
    // the slice, but `IntakeDBO.unit` is published in docs/export-format.md
    // and rides in a positional QR array other builds parse, so what gets
    // written has to stay inside the closed set.
    await _register({
      'bread': [
        _meal(
          'Bread',
          servingQuantity: 244,
          portions: const [
            MealPortionEntity(
              label: '1 cup',
              gramWeight: 244,
              localized: false,
            ),
            MealPortionEntity(
              label: '1 slice',
              gramWeight: 38,
              localized: false,
            ),
          ],
        ),
      ],
    });

    await tester.pumpWidget(_app());
    await _parse(tester, '3 bread');

    // Pick the second portion, then log.
    await tester.tap(find.byType(DropdownButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('slice').last);
    await tester.pumpAndSettle();

    await tester.tap(_submitButton());
    await tester.pumpAndSettle();

    final write = _mealDetailBloc.writes.single;
    expect(
      write.unit,
      'serving',
      reason: 'the portion suffix must never be written down',
    );
    expect(
      double.parse(write.amount),
      114,
      reason: '3 slices at 38 g, not 3 cups at 244 g',
    );
  });

  testWidgets('the quantity box holds the largest amount at 2x', (
    tester,
  ) async {
    // #824. Where the screen is wide enough to keep the controls on one line
    // the box is a fixed width, and the fixed width was the original bug: at
    // 2x, 10000 — the largest amount this screen accepts — no longer fits the
    // 110px the box used to get, so the number the user typed scrolled out of
    // its own field.
    tester.view.physicalSize = const Size(800 * 3, 900 * 3);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await _register({
      'toast': [_meal('Toast')],
    });

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
        child: _app(locale: const Locale('de')),
      ),
    );
    await tester.pumpAndSettle();
    await _parse(tester, '10000g toast');

    final field = find.byType(TextField).last;
    final needed = (TextPainter(
      text: TextSpan(
        text: '10000',
        style: Theme.of(tester.element(field)).textTheme.bodyLarge,
      ),
      textDirection: TextDirection.ltr,
      textScaler: const TextScaler.linear(2.0),
    )..layout()).width;

    expect(
      tester.getSize(field).width,
      greaterThan(needed),
      reason: 'the amount box cannot show the largest amount it accepts',
    );
  });

  testWidgets('the screen fits at 2x on a narrow phone, in German', (
    tester,
  ) async {
    // #820. Only the row list could give ground: the entry block and the
    // submit bar were both fixed, and at 2x they measured 388 and 192 against
    // about 595 of body — so the rows got nothing and the column overflowed
    // by 14px. German, because the buttons carry the longest labels.
    tester.view.physicalSize = const Size(320 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await _registerWithFailingReader(
      {
        'toast': [_meal('Toast')],
      },
      const MealInterpreterException(
        'request timed out',
        failure: MealInterpreterFailure.timeout,
      ),
    );

    // Collected rather than asserted away, so the assertion can name what it
    // covers. It began downwards-only: fixing the vertical overflow (#820)
    // uncovered horizontal ones in the rows — 65 and 244 pixels — masked
    // until then because layout aborted before reaching them. #824 fixed
    // those, so it now covers both directions. A blanket `takeException`
    // would pass while the screen overflowed again, which is the regression
    // this exists to catch.
    final errors = <String>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (details) => errors.add(details.toString());
    addTearDown(() => FlutterError.onError = previous);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
        child: _app(locale: const Locale('de')),
      ),
    );
    await tester.pumpAndSettle();
    await _parse(tester, '100g toast');

    // Put the handler back before asserting. While it is still installed a
    // failed `expect` is an error the framework cannot reconcile, so the test
    // hangs to its ten-minute timeout instead of failing.
    FlutterError.onError = previous;
    expect(
      errors.where((e) => e.contains('overflowed')),
      isEmpty,
      reason: 'something on this screen does not fit the space it is given',
    );

    final input = tester
        .getSize(find.bySemanticsIdentifier('bulk-add-input'))
        .height;
    final submit = tester
        .getSize(find.bySemanticsIdentifier('bulk-add-submit'))
        .height;
    final parse = tester
        .getSize(find.bySemanticsIdentifier('bulk-add-parse'))
        .height;

    expect(
      input,
      lessThanOrEqualTo(640 * 0.3),
      reason: 'the field is what gives ground, so the rows do not have to',
    );
    // The rows are what was being squeezed to nothing. 32 of padding above
    // and 32 below the two buttons, and a 1px divider.
    expect(
      input + parse + submit + 65,
      lessThan(640),
      reason: 'the fixed children have to leave the list some height',
    );
  });

  testWidgets('the advice is a control, so nothing can truncate it', (
    tester,
  ) async {
    // The other half of #777. Every one of these failures is answered in the
    // same place, and a button cannot be ellipsised at any text scale — which
    // is what the tail of a sentence could not promise.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    await _registerWithFailingReader(
      {
        'toast': [_meal('Toast')],
      },
      const MealInterpreterException(
        'no credit',
        failure: MealInterpreterFailure.billing,
      ),
    );

    final pushed = <RouteSettings>[];
    await tester.pumpWidget(_app(pushed: pushed));
    await tester.pumpAndSettle();
    await _parse(tester, '100g toast');

    final action = find.bySemanticsIdentifier('bulk-add-notice-action');
    expect(action, findsOneWidget);

    await tester.tap(action);
    await tester.pumpAndSettle();

    expect(
      pushed.map((route) => route.name),
      contains(NavigationOptions.settingsRoute),
      reason: 'the advice has to go somewhere the user can act',
    );
    expect(tester.takeException(), isNull);
  });

  // #852. Somewhere the user can act was not enough: the route landed on
  // Units & Energy, and the AI row is four category groups below it — far
  // enough down that the #830 device pass took several attempts to reach it
  // while looking for it. The action now names the control it is talking
  // about, and it does so identically for every failure that offers it,
  // because all six are fixed in that one dialog.
  for (final kind in MealTextModelFailure.values) {
    testWidgets('the ${kind.name} notice asks for the AI settings by name', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);

      await _registerWithFailingReader({
        'toast': [_meal('Toast')],
      }, MealInterpreterException('failed', failure: _throwsFor(kind)));

      final pushed = <RouteSettings>[];
      await tester.pumpWidget(_app(pushed: pushed));
      await tester.pumpAndSettle();
      await _parse(tester, '100g toast');

      final action = find.bySemanticsIdentifier('bulk-add-notice-action');
      expect(action, findsOneWidget, reason: '${kind.name} offers the action');

      await tester.tap(action);
      await tester.pumpAndSettle();

      final settings = pushed
          .where((route) => route.name == NavigationOptions.settingsRoute)
          .toList();
      expect(settings, hasLength(1));
      expect(
        settings.single.arguments,
        isA<SettingsScreenArguments>().having(
          (arguments) => arguments.openAiAssist,
          'openAiAssist',
          isTrue,
        ),
        reason:
            'a notice about the model that drops the user at the top of '
            'Settings has sent them hunting for the fix',
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('and coming back from it, the rows are still there', (
    tester,
  ) async {
    // The parser rows survive a failed model read — they are the reason the
    // user is still on this screen at all. Sending them to Settings and
    // handing back an empty screen would be a worse bug than the one #852
    // fixes, so the route is pushed over this screen rather than replacing
    // it.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    await _registerWithFailingReader(
      {
        'toast': [_meal('Toast')],
      },
      const MealInterpreterException(
        'request timed out',
        failure: MealInterpreterFailure.timeout,
      ),
    );

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _parse(tester, '100g toast');
    expect(find.textContaining('Toast'), findsWidgets);

    await tester.tap(find.bySemanticsIdentifier('bulk-add-notice-action'));
    await tester.pumpAndSettle();

    // Actually left: the rows are behind the pushed route, not still in
    // front of the user.
    expect(find.byKey(const Key('settings-stub')), findsOneWidget);
    expect(find.textContaining('Toast'), findsNothing);

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Toast'),
      findsWidgets,
      reason: 'the rows are what the user came back to finish',
    );
    expect(
      find.bySemanticsIdentifier('bulk-add-notice-action'),
      findsOneWidget,
      reason: 'and the notice is still there if the fix did not take',
    );
    expect(find.bySemanticsIdentifier('bulk-add-submit'), findsOneWidget);
  });

  testWidgets('a refused destination is not dressed as a network fault', (
    tester,
  ) async {
    // #758. The app declined to send; nothing failed to connect. A wifi
    // glyph or "try again later" here would send the user to fix the one
    // thing that is working.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    await _registerWithFailingReader(
      {
        'toast': [_meal('Toast')],
      },
      const MealInterpreterException(
        'plaintext to a public address',
        failure: MealInterpreterFailure.insecureDestination,
      ),
    );

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _parse(tester, '100g toast');

    expect(find.text(l10nEn.bulkAddModelInsecureServerLabel), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    expect(find.byIcon(Icons.wifi_off_rounded), findsNothing);
    // The rows survive: refusing to send must not cost the entry.
    expect(find.textContaining('Toast'), findsWidgets);
  });

  testWidgets('and it fits the notice in German, unlike its siblings', (
    tester,
  ) async {
    // #777 found every string in this family is ellipsised at three lines on
    // a handset — `bulkAddModelNoCreditLabel` is 181 German characters
    // against a budget of roughly 80. This one was written to the measured
    // budget instead of to the family's length, so it is the first that can
    // actually be read to the end.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    await _registerWithFailingReader(
      {
        'toast': [_meal('Toast')],
      },
      const MealInterpreterException(
        'plaintext to a public address',
        failure: MealInterpreterFailure.insecureDestination,
      ),
    );

    await tester.pumpWidget(_app(locale: const Locale('de')));
    await tester.pumpAndSettle();
    await _parse(tester, '100g toast');

    final de = lookupS(const Locale('de'));
    final notice = tester.renderObject<RenderParagraph>(
      find.text(de.bulkAddModelInsecureServerLabel),
    );

    expect(
      notice.didExceedMaxLines,
      isFalse,
      reason:
          'the German string is ellipsised — it must stay inside the '
          'three-line cap, which is about 80 characters at this size',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the photo sheet names the destination that is actually used', (
    tester,
  ) async {
    // The sheet is the last moment a user can decline sending a photograph.
    // It named Anthropic unconditionally until a Pixel 6 showed it doing so
    // while OpenRouter was selected — a false statement at exactly the
    // moment the statement matters.
    await _register(const {});
    getIt.unregister<AiCredentialStorage>();
    getIt.registerLazySingleton<AiCredentialStorage>(
      () => AiCredentialStorage(
        _MapStorage({
          'AiApiKeyTag.openrouter': 'sk-or-test',
          'AiAssistEnabledTag': 'true',
          'AiProviderTag': 'openrouter',
        }),
      ),
    );

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed('/bulk');
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.photo_camera_rounded).first);
    await tester.pumpAndSettle();

    final vendor = AiModelCatalogue.defaultFor(AiProvider.openrouter)!.servedBy;
    expect(
      find.textContaining(l10nEn.bulkAddPhotoDisclosureOpenRouter(vendor)),
      findsOneWidget,
    );
    // A broker hop has two ends and the sheet has to name both.
    expect(find.textContaining('OpenRouter'), findsWidgets);
    expect(find.textContaining(vendor), findsWidgets);
    // The sentence true either way is still there, once.
    expect(
      find.textContaining(l10nEn.bulkAddPhotoDisclosureCommon),
      findsOneWidget,
    );
    // The photo prompt carries the saved recipe names, so the sheet says so.
    expect(
      find.textContaining(l10nEn.bulkAddPhotoDisclosureRecipeNames),
      findsOneWidget,
    );
    // Nothing was typed, so nothing typed goes with it.
    expect(
      find.textContaining(l10nEn.bulkAddPhotoDisclosureNote),
      findsNothing,
    );
    navigator.pop();
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'the cheese is brie');
    await tester.tap(find.byIcon(Icons.photo_camera_rounded).first);
    await tester.pumpAndSettle();
    expect(
      find.textContaining(l10nEn.bulkAddPhotoDisclosureNote),
      findsOneWidget,
    );
  });

  // The picker's own failures, with the codes image_picker sends. None of them
  // has to do with the network, so none may ask the user to check it.
  for (final (source, code, label) in [
    ('gallery', 'photo_access_denied', l10nEn.bulkAddPhotoGalleryFailedLabel),
    (
      'gallery',
      'photo_access_restricted',
      l10nEn.bulkAddPhotoGalleryFailedLabel,
    ),
    ('gallery', 'no_activity', l10nEn.bulkAddPhotoGalleryFailedLabel),
    // The gallery opened, but the picked picture could not be read.
    ('gallery', 'invalid_image', l10nEn.bulkAddPhotoUnreadableLabel),
    ('gallery', 'no_valid_image_uri', l10nEn.bulkAddPhotoUnreadableLabel),
    ('camera', 'camera_access_denied', l10nEn.bulkAddPhotoCameraFailedLabel),
  ]) {
    testWidgets('a $source that fails with $code says what to do', (
      tester,
    ) async {
      await _pickPhoto(
        tester,
        source,
        () => throw PlatformException(code: code),
      );

      expect(find.text(label), findsOneWidget);
      expect(find.text(l10nEn.bulkAddPhotoFailedLabel), findsNothing);
    });
  }

  testWidgets('leaving the gallery without a photo says nothing', (
    tester,
  ) async {
    await _pickPhoto(tester, 'gallery', () => null);

    expect(find.text(l10nEn.bulkAddPhotoGalleryFailedLabel), findsNothing);
    expect(find.text(l10nEn.bulkAddPhotoUnreadableLabel), findsNothing);
    expect(find.text(l10nEn.bulkAddPhotoFailedLabel), findsNothing);
  });

  testWidgets('a photo with no food says so, not "nothing to log yet"', (
    tester,
  ) async {
    // Driving this on a Pixel 6, a photo the model found no food in landed
    // on the same line an untouched screen shows. The user had just handed
    // the app a photograph and got back a message that reads as though
    // nothing happened — and the notice saying a model answered is not
    // drawn on the empty branch, so nothing on screen mentioned the photo.
    final bloc = await _registerWithPhotoReading(
      const MealPhotoRead(MealTextParseResult(items: [], errors: [])),
    );
    await tester.pumpWidget(_app());
    tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('/bulk');
    await tester.pumpAndSettle();

    bloc.add(
      ReadMealPhotoEvent(
        photo: MealPhoto(
          bytes: Uint8List.fromList([1, 2, 3]),
          mediaType: 'image/webp',
        ),
        usesImperialUnits: false,
      ),
    );
    await tester.pumpAndSettle();

    final l10n = await S.delegate.load(const Locale('en'));
    expect(find.text(l10n.bulkAddPhotoNoFoodLabel), findsOneWidget);
    expect(find.text(l10n.bulkAddNothingToLogLabel), findsNothing);
  });

  testWidgets(
    'a refused photo destination points at the address, not the model',
    (tester) async {
      final bloc = await _registerWithPhotoReading(
        const MealPhotoFailed(MealPhotoFailure.insecureDestination),
      );
      await tester.pumpWidget(_app());
      tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('/bulk');
      await tester.pumpAndSettle();

      bloc.add(
        ReadMealPhotoEvent(
          photo: MealPhoto(
            bytes: Uint8List.fromList([1, 2, 3]),
            mediaType: 'image/webp',
          ),
          usesImperialUnits: false,
        ),
      );
      await tester.pumpAndSettle();

      final l10n = await S.delegate.load(const Locale('en'));
      expect(find.text(l10n.bulkAddModelInsecureServerLabel), findsOneWidget);
      expect(find.text(l10n.bulkAddPhotoUnsupportedLabel), findsNothing);
    },
  );

  // #992. "Your API key was rejected. Check it in Settings." was the whole of
  // the photo path's recovery: it named the place and then left the user to
  // find it, four category groups down a list — the same hunt #852 fixed for
  // the text path, on failures answered in the same dialog. The destination
  // is asserted the way the text path's is, arguments and all, because
  // landing at the top of Settings is the bug rather than a detail of it.
  for (final error in BulkAddPhotoError.values) {
    testWidgets(
      _offersSettings(error)
          ? 'the photo ${error.name} failure opens the AI settings'
          : 'the photo ${error.name} failure offers no settings button',
      (tester) async {
        final pushed = <RouteSettings>[];
        await _photoFailure(tester, error, pushed: pushed);

        final action = find.bySemanticsIdentifier('bulk-add-message-action');
        if (!_offersSettings(error)) {
          expect(
            action,
            findsNothing,
            reason:
                '${error.name} is not fixed in Settings, and a button that '
                'sends the user there is a wrong instruction, not a spare one',
          );
          return;
        }

        expect(action, findsOneWidget, reason: '${error.name} names Settings');
        // The same word the text path's control carries, from the same key:
        // one action, one label, however the read was started.
        expect(
          find.descendant(
            of: action,
            matching: find.text(l10nEn.settingsLabel),
          ),
          findsOneWidget,
        );

        await tester.tap(action);
        await tester.pumpAndSettle();

        final settings = pushed
            .where((route) => route.name == NavigationOptions.settingsRoute)
            .toList();
        expect(settings, hasLength(1));
        expect(
          settings.single.arguments,
          isA<SettingsScreenArguments>().having(
            (arguments) => arguments.openAiAssist,
            'openAiAssist',
            isTrue,
          ),
          reason:
              'the photo path has to land where the text path lands: on the '
              'AI dialog, not at the top of Settings',
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a request the provider refused does not blame the photo', (
    tester,
  ) async {
    await _photoFailure(tester, BulkAddPhotoError.forbidden, pushed: []);

    expect(find.text(l10nEn.bulkAddPhotoForbiddenLabel), findsOneWidget);
    expect(find.text(l10nEn.bulkAddPhotoUnreadableLabel), findsNothing);
    expect(
      l10nEn.bulkAddPhotoForbiddenLabel,
      isNot(contains('nother photo')),
      reason: 'a region block refuses every photo',
    );
  });

  testWidgets('the settings button is reachable at 2x in German', (
    tester,
  ) async {
    // The size #777 measured this screen against. The button sits under a
    // sentence that wants many lines here, and the region is 484px short of
    // holding both — so "offers the action" is only true if it scrolls. A
    // plain `Center` paints the control off the bottom of the screen, where
    // it is findable and untappable.
    tester.view.physicalSize = const Size(320 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final pushed = <RouteSettings>[];
    await _photoFailure(
      tester,
      BulkAddPhotoError.unsupported,
      pushed: pushed,
      locale: const Locale('de'),
      wrap: (app) => MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
        child: app,
      ),
    );

    expect(
      tester.takeException(),
      isNull,
      reason: 'the message and its control must not overflow the body',
    );

    final action = find.bySemanticsIdentifier('bulk-add-message-action');
    await tester.ensureVisible(action);
    await tester.pumpAndSettle();
    await tester.tap(action);
    await tester.pumpAndSettle();

    expect(
      pushed.map((route) => route.name),
      contains(NavigationOptions.settingsRoute),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a message with nowhere to go stays a sentence', (tester) async {
    // The centred message's other callers were not given a button by this
    // change. An empty parse is not fixed in Settings, and sending someone
    // there for it is the mis-direction #992 fixes, pointed the other way.
    await _register(const {});
    await tester.pumpWidget(_app());
    await _parse(tester, '');

    expect(find.text(l10nEn.bulkAddNothingToLogLabel), findsOneWidget);
    expect(find.bySemanticsIdentifier('bulk-add-message-action'), findsNothing);
  });

  // Copilot on #1087 read the new `SingleChildScrollView` as breaking the
  // vertical centring every other caller of `_centeredMessage` relies on.
  // `Center` passes loose constraints, so the scroll view shrink-wraps its
  // child rather than filling the viewport — but nothing pinned that, so a
  // later change could make the claim true without a test noticing.
  testWidgets('a short message is still vertically centred', (tester) async {
    await _register(const {});
    await tester.pumpWidget(_app());
    await _parse(tester, '');

    final message = find.text(l10nEn.bulkAddNothingToLogLabel);
    expect(message, findsOneWidget);

    // Compared against the region `_centeredMessage` is given, not the
    // screen: the input block and divider sit above it, so "centred" means
    // centred in what is left. The scroll view shrink-wraps the message, so
    // its box is the message's box — top-aligning it moves this by half the
    // region, which is what the assertion has to be able to see.
    final scroller = find.ancestor(
      of: message,
      matching: find.byType(SingleChildScrollView),
    );
    final region = find.ancestor(of: scroller, matching: find.byType(Padding));
    final scrollBox = tester.getRect(scroller.first);
    final regionBox = tester.getRect(region.first);

    expect(
      (scrollBox.center.dy - regionBox.center.dy).abs(),
      lessThan(1.0),
      reason:
          'a short message stays centred in its region, not pinned to '
          'the top of the scroll viewport',
    );
  });

  testWidgets('an empty text parse still shows the generic line', (
    tester,
  ) async {
    // The photo wording must not leak onto the path it was not written for.
    await _register(const {});
    await tester.pumpWidget(_app());
    await _parse(tester, '');

    final l10n = await S.delegate.load(const Locale('en'));
    expect(find.text(l10n.bulkAddNothingToLogLabel), findsOneWidget);
    expect(find.text(l10n.bulkAddPhotoNoFoodLabel), findsNothing);
  });

  testWidgets('writes one intake per loggable row, in order', (tester) async {
    await _register({
      'toast': [_meal('Toast')],
      // Countable, so the row stays in the batch: a bare count against a
      // serving-less record is held back now (#973), which would quietly
      // drop a row this test needs.
      'eggs': [_meal('Egg', servingQuantity: 50)],
      'milk': [_meal('Milk')],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, '100g toast, 2 eggs, 200g milk');

    await tester.tap(_submitButton());
    await tester.pumpAndSettle();

    expect(_mealDetailBloc.writes.map((w) => w.mealName).toList(), [
      'Toast',
      'Egg',
      'Milk',
    ]);
    expect(_homeBloc.refreshed, isTrue);
  });

  testWidgets('a second tap before the button is disabled writes nothing '
      'more', (tester) async {
    await _register({
      'toast': [_meal('Toast')],
      'milk': [_meal('Milk')],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, '100g toast, 200g milk');

    final gate = _mealDetailBloc.gate = Completer<void>();
    await tester.tap(_submitButton());
    await tester.tap(_submitButton());
    gate.complete();
    await tester.pumpAndSettle();

    expect(_mealDetailBloc.writes.map((w) => w.mealName), ['Toast', 'Milk']);
  });

  testWidgets('converts the amount before writing it', (tester) async {
    // The row shows "4 oz"; the intake must be stored in grams, because
    // IntakeEntity.totalKcal multiplies by a per-gram value and does no
    // conversion of its own. Writing "4" here is a ~28x under-count.
    await _register({
      'steak': [_meal('Steak', mealUnit: 'g')],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, '4oz steak');

    await tester.tap(_submitButton());
    await tester.pumpAndSettle();

    final write = _mealDetailBloc.writes.single;
    expect(write.unit, 'oz');
    expect(double.parse(write.amount), closeTo(113.4, 0.1));
  });

  testWidgets('converts a serving into its base quantity', (tester) async {
    await _register({
      'eggs': [_meal('Egg', servingQuantity: 50)],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, '2 eggs');

    await tester.tap(_submitButton());
    await tester.pumpAndSettle();

    final write = _mealDetailBloc.writes.single;
    expect(write.unit, 'serving');
    expect(double.parse(write.amount), 100); // 2 servings x 50 g
  });

  testWidgets('a key the amount cannot take leaves the text before it', (
    tester,
  ) async {
    await _register({
      'toast': [_meal('Toast')],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, '100g toast');

    await checkAmountField(tester, find.byType(TextField).at(1));

    await tester.enterText(find.byType(TextField).at(1), '12,34');
    await tester.pumpAndSettle();
    await tester.tap(_submitButton());
    await tester.pumpAndSettle();
    expect(double.parse(_mealDetailBloc.writes.single.amount), 12.34);
  });

  testWidgets('an invalid amount blocks the whole batch', (tester) async {
    // All-or-nothing: addIntake parses the amount with no guard, so one bad
    // row must stop the write before anything lands rather than throwing
    // partway and leaving earlier rows already in the diary.
    await _register({
      'toast': [_meal('Toast')],
      'eggs': [_meal('Egg')],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, '100g toast, 2 eggs');

    await tester.enterText(find.byType(TextField).at(1), '0');
    await tester.pumpAndSettle();
    await tester.tap(_submitButton());
    await tester.pumpAndSettle();

    expect(_mealDetailBloc.writes, isEmpty);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  group('a refused batch shows every bad row, and why (#1013)', () {
    /// Three rows the resolver is happy with, so anything held back is held
    /// back by its amount and nothing else.
    Future<void> threeRows(WidgetTester tester) async {
      // A handset rather than the default viewport: all three rows have to
      // be built for their marks to be findable, and the point of the
      // change is that they are visible together.
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);

      await _register({
        'toast': [_meal('Toast')],
        'milk': [_meal('Milk')],
        'rice': [_meal('Rice')],
      });
      await tester.pumpWidget(_app());
      await _parse(tester, '100g toast, 200g milk, 50g rice');
    }

    /// The amount field on row [row] — field 0 is the text box the batch was
    /// typed into.
    Finder amountField(int row) => find.byType(TextField).at(row + 1);

    Future<void> typeAmount(WidgetTester tester, int row, String amount) async {
      await tester.enterText(amountField(row), amount);
      await tester.pumpAndSettle();
    }

    testWidgets('two bad rows are both reported, not just the first', (
      tester,
    ) async {
      // The old check returned on the first failure, so the second was
      // discovered only by fixing the first and submitting again.
      await threeRows(tester);
      await typeAmount(tester, 0, '0');
      await typeAmount(tester, 2, '99999');

      await tester.tap(_submitButton());
      await tester.pumpAndSettle();

      expect(_mealDetailBloc.writes, isEmpty);
      expect(find.text(l10nEn.bulkAddRowQuantityTooSmall), findsOneWidget);
      expect(
        find.text(l10nEn.bulkAddRowQuantityTooLarge(bulkAddMaxQuantity)),
        findsOneWidget,
      );
    });

    testWidgets('the three refusals do not read alike', (tester) async {
      // "at most two decimals", "greater than 0" and "too large" all
      // arrived as the word `Quantity`, so the message the user got was the
      // same whichever mistake they had made.
      await threeRows(tester);
      await typeAmount(tester, 0, '0');
      await typeAmount(tester, 1, '');
      await typeAmount(tester, 2, '99999');

      await tester.tap(_submitButton());
      await tester.pumpAndSettle();

      expect(find.text(l10nEn.bulkAddRowQuantityTooSmall), findsOneWidget);
      // The decimal rule is stated nowhere else in the UI; an emptied field
      // is where it gets said.
      expect(find.text(l10nEn.bulkAddRowQuantityInvalid), findsOneWidget);
      expect(
        find.text(l10nEn.bulkAddRowQuantityTooLarge(bulkAddMaxQuantity)),
        findsOneWidget,
      );
    });

    testWidgets('the snackbar names each row and its reason', (tester) async {
      // A marked row can be off screen, so the summary has to carry the
      // same information the marks do — it used to name one row and one
      // word.
      await threeRows(tester);
      await typeAmount(tester, 0, '0');
      await typeAmount(tester, 2, '99999');

      await tester.tap(_submitButton());
      await tester.pumpAndSettle();

      final snack = tester.widget<Text>(
        find.descendant(of: find.byType(SnackBar), matching: find.byType(Text)),
      );
      expect(snack.data, contains('Toast'));
      expect(snack.data, contains(l10nEn.bulkAddRowQuantityTooSmall));
      expect(snack.data, contains('Rice'));
      expect(
        snack.data,
        contains(l10nEn.bulkAddRowQuantityTooLarge(bulkAddMaxQuantity)),
      );
    });

    testWidgets('correcting a row clears its mark and logs the batch', (
      tester,
    ) async {
      await threeRows(tester);
      await typeAmount(tester, 0, '0');
      await tester.tap(_submitButton());
      await tester.pumpAndSettle();

      expect(find.text(l10nEn.bulkAddRowQuantityTooSmall), findsOneWidget);

      await typeAmount(tester, 0, '150');

      // Gone as soon as the text it described is gone, rather than sitting
      // under a field that now reads correctly.
      expect(find.text(l10nEn.bulkAddRowQuantityTooSmall), findsNothing);

      // The refusal's snackbar sits over the submit bar, so a second tap
      // lands on the snackbar rather than the button. Let it go before
      // submitting again — a real user waits it out or dismisses it too.
      ScaffoldMessenger.of(tester.element(_submitButton())).clearSnackBars();
      await tester.pumpAndSettle();

      await tester.tap(_submitButton());
      await tester.pumpAndSettle();

      expect(_mealDetailBloc.writes.map((w) => w.mealName), [
        'Toast',
        'Milk',
        'Rice',
      ]);
    });

    testWidgets('a marked row is refused, never quietly dropped', (
      tester,
    ) async {
      // The batch stays all-or-nothing: logging the two good rows and
      // leaving the third behind is the one outcome worse than refusing.
      await threeRows(tester);
      await typeAmount(tester, 1, '0');

      await tester.tap(_submitButton());
      await tester.pumpAndSettle();

      expect(_mealDetailBloc.writes, isEmpty);
      // And the button still offers all three, so nothing has silently left
      // the batch.
      expect(find.text(l10nEn.bulkAddSubmitLabel(3)), findsOneWidget);
    });
  });

  testWidgets('a skipped row is not written', (tester) async {
    await _register({
      'toast': [_meal('Toast')],
      // Countable, so the row stays in the batch: a bare count against a
      // serving-less record is held back now (#973), which would quietly
      // drop a row this test needs.
      'eggs': [_meal('Egg', servingQuantity: 50)],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, '100g toast, 2 eggs');

    await tester.tap(find.text(l10nEn.bulkAddSkipLabel).first);
    await tester.pumpAndSettle();
    await tester.tap(_submitButton());
    await tester.pumpAndSettle();

    expect(_mealDetailBloc.writes.map((w) => w.mealName), ['Egg']);
  });

  testWidgets('an unmatched row is flagged and never written', (tester) async {
    await _register({
      'toast': [_meal('Toast')],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, '100g toast, unicorn steak');

    expect(find.text(l10nEn.bulkAddNoMatchLabel), findsOneWidget);

    await tester.tap(_submitButton());
    await tester.pumpAndSettle();

    expect(_mealDetailBloc.writes.map((w) => w.mealName), ['Toast']);
  });

  testWidgets('a bare count with nothing to count is flagged', (tester) async {
    // #622. Device-verified, but it belongs in CI: the label is the only
    // signal that the row's number does not mean what the user typed.
    await _register({
      'eggs': [_meal('Egg')],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, '2 eggs');

    expect(find.text(l10nEn.bulkAddLeftOutLabel), findsOneWidget);
  });

  testWidgets('a weight the line does not confirm is flagged', (tester) async {
    // #1759. The potatoes have a serving, so the 2 of `two kg` was logged as
    // two of them, with nothing on the row.
    const line = 'two kg potatoes, 100g toast';
    final interpreter = await _registerWithGatedReader({
      'potatoes': [_meal('Potatoes', servingQuantity: 200)],
      'toast': [_meal('Toast')],
    }, _hostedStored);
    await _startWaiting(tester, line);
    interpreter.gate.complete(
      validateParsedMealItems(const [
        ParsedMealItem(query: 'potatoes', quantity: 2, unit: 'kg'),
        ParsedMealItem(query: 'toast', quantity: 100, unit: 'g'),
      ], statedIn: line),
    );
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.bulkAddLeftOutLabel), findsOneWidget);
    expect(find.text(l10nEn.bulkAddSubmitLabel(1)), findsOneWidget);

    await tester.tap(_submitButton());
    await tester.pumpAndSettle();

    expect(_mealDetailBloc.writes.map((w) => w.mealName), ['Toast']);
  });

  testWidgets('a weight the line does not confirm asks for the unit on a '
      'recipe too', (tester) async {
    // 200 is more servings than the recipe makes, but it counts none, and no
    // other amount would include the row.
    const line = 'two hundred g pelmeni';
    final interpreter = await _registerWithGatedReader({
      'pelmeni': [
        MealEntity(
          code: 'pelmeni',
          name: 'Pelmeni',
          url: null,
          mealQuantity: '1200.0',
          mealUnit: 'g',
          servingQuantity: 200,
          servingUnit: 'g',
          servingSize: '6 servings',
          source: MealSourceEntity.recipe,
          nutriments: _meal('Pelmeni').nutriments,
        ),
      ],
    }, _hostedStored);
    await _startWaiting(tester, line);
    interpreter.gate.complete(
      validateParsedMealItems(const [
        ParsedMealItem(query: 'pelmeni', quantity: 200, unit: 'g'),
      ], statedIn: line),
    );
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.bulkAddLeftOutLabel), findsOneWidget);
    expect(find.text(l10nEn.bulkAddLeftOutRecipeLabel), findsNothing);
  });

  testWidgets('a flagged row is not written by Save all', (tester) async {
    // #973. The flag existed and the batch wrote the row anyway. A device
    // pass typed two eggs and three slices of bread against records with no
    // portion, and logged 11 kcal for a breakfast — both rows warned, both
    // rows written. Warning and writing are the same decision here.
    await _register({
      'toast': [_meal('Toast')],
      'eggs': [_meal('Egg')],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, '100g toast, 2 eggs');

    expect(find.text(l10nEn.bulkAddLeftOutLabel), findsOneWidget);
    expect(find.text(l10nEn.bulkAddCheckAmountLabel), findsNothing);

    await tester.tap(_submitButton());
    await tester.pumpAndSettle();

    expect(_mealDetailBloc.writes.map((w) => w.mealName), ['Toast']);
  });

  testWidgets('a row that is left out says so, a counted one does not', (
    tester,
  ) async {
    // Both carried the same words, so nothing on the screen told which row
    // the button would write. Found on a Pixel 6.
    await _register({
      'käse': [_meal('Käse', servingQuantity: 100, servingSize: '100 g')],
      'eggs': [_meal('Egg')],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, '2 käse, 2 eggs');

    expect(find.text(l10nEn.bulkAddCheckAmountLabel), findsOneWidget);
    expect(find.text(l10nEn.bulkAddLeftOutLabel), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(l10nEn.bulkAddLeftOutLabel)).dy,
      greaterThan(tester.getTopLeft(find.text('Egg')).dy),
    );
    expect(find.text(l10nEn.bulkAddSubmitLabel(1)), findsOneWidget);
  });

  testWidgets('a doubtful match that is left out says both', (tester) async {
    // "Check this match" alone reads as if agreeing with the food were
    // enough, and the row would still be missing from the batch.
    await _register({
      'käse': [_meal('Käse Sahne Torte Backmischung Zitrone Extra')],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, '2 käse');

    expect(find.text(l10nEn.bulkAddUncertainLabel), findsOneWidget);
    expect(find.text(l10nEn.bulkAddLeftOutLabel), findsOneWidget);
    expect(find.text(l10nEn.bulkAddCheckAmountLabel), findsNothing);
  });

  testWidgets('a left-out row asks for the unit, which is what includes it', (
    tester,
  ) async {
    // It asked for the amount too, but 120 typed over the 2 changed nothing.
    await _register({
      'eggs': [_meal('Egg')],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, '2 eggs');

    await tester.enterText(find.widgetWithText(TextField, '2').last, '120');
    await tester.pumpAndSettle();
    expect(
      find.text('Not included yet: choose the unit for this amount'),
      findsOneWidget,
    );
    expect(find.text(l10nEn.bulkAddSubmitLabel(1)), findsNothing);

    await tester.tap(find.byType(DropdownButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('g').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Not included yet'), findsNothing);
    expect(find.text(l10nEn.bulkAddSubmitLabel(1)), findsOneWidget);
  });

  testWidgets('a count past the recipe asks for the amount instead', (
    tester,
  ) async {
    // Here a lower amount does include the row.
    await _register({
      'pelmeni': [
        MealEntity(
          code: 'pelmeni',
          name: 'Pelmeni',
          url: null,
          mealQuantity: '1200.0',
          mealUnit: 'g',
          servingQuantity: 200,
          servingUnit: 'g',
          servingSize: '6 servings',
          source: MealSourceEntity.recipe,
          nutriments: _meal('Pelmeni').nutriments,
        ),
      ],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, '14 pelmeni');
    final label = find.text(
      'Not included yet: check the amount, it is more than the recipe makes',
    );

    for (final (amount, leftOut) in [('9', true), ('5', false)]) {
      expect(label, findsOneWidget);
      expect(find.textContaining('Not included yet'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, amount);
      await tester.pumpAndSettle();
      expect(label, leftOut ? findsOneWidget : findsNothing);
      expect(
        find.text(l10nEn.bulkAddSubmitLabel(1)),
        leftOut ? findsNothing : findsOneWidget,
      );
    }
  });

  testWidgets('a skipped row does not ask for a unit', (tester) async {
    // Its unit is hidden, and the skip is why it is not included.
    await _register({
      'eggs': [_meal('Egg')],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, '2 eggs');

    await tester.tap(find.text(l10nEn.bulkAddSkipLabel));
    await tester.pumpAndSettle();
    expect(find.textContaining('Not included yet'), findsNothing);
    expect(find.text(l10nEn.bulkAddCheckAmountLabel), findsNothing);

    await tester.tap(find.text(l10nEn.bulkAddIncludeLabel));
    await tester.pumpAndSettle();
    expect(find.textContaining('Not included yet'), findsOneWidget);
  });

  testWidgets('a substituted unit that changes nothing is still counted', (
    tester,
  ) async {
    // 200 ml on a record measured in grams is 200 g/ml: marked, and written.
    await _register({
      'milch': [_meal('Milch', mealUnit: 'g')],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, '200ml milch');

    expect(find.text(l10nEn.bulkAddCheckAmountLabel), findsOneWidget);
    expect(find.text(l10nEn.bulkAddLeftOutLabel), findsNothing);
    expect(find.text(l10nEn.bulkAddSubmitLabel(1)), findsOneWidget);
  });

  testWidgets('choosing a unit lets a flagged row be written', (tester) async {
    // Excluding the row is only defensible because the way back is one tap
    // on the control the warning already points at.
    await _register({
      'eggs': [_meal('Egg')],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, '2 eggs');

    await tester.tap(find.byType(DropdownButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('g').last);
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.bulkAddLeftOutLabel), findsNothing);
    expect(find.text(l10nEn.bulkAddCheckAmountLabel), findsNothing);

    await tester.tap(_submitButton());
    await tester.pumpAndSettle();

    expect(_mealDetailBloc.writes.map((w) => w.mealName), ['Egg']);
  });

  testWidgets('a countable food shows no warning', (tester) async {
    await _register({
      'eggs': [_meal('Egg', servingQuantity: 50, servingSize: '1 egg (50 g)')],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, '2 eggs');

    expect(find.text(l10nEn.bulkAddCheckAmountLabel), findsNothing);
  });

  group('a count on a serving that is only a weight (#1596)', () {
    testWidgets('is marked, still logged, and settled by a unit', (
      tester,
    ) async {
      await _register({
        'käse': [_meal('Käse', servingQuantity: 100, servingSize: '100 g')],
      });
      await tester.pumpWidget(_app());
      await _parse(tester, '2 käse');

      final warning = find.text(l10nEn.bulkAddCheckAmountLabel);
      expect(warning, findsOneWidget);
      expect(find.text(l10nEn.bulkAddSubmitLabel(1)), findsOneWidget);

      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.gramUnit).last);
      await tester.pumpAndSettle();
      expect(warning, findsNothing);
    });

    testWidgets('is settled by an amount', (tester) async {
      await _register({
        'käse': [_meal('Käse', servingQuantity: 100, servingSize: '100 g')],
      });
      await tester.pumpWidget(_app());
      await _parse(tester, '2 käse');

      await tester.enterText(find.widgetWithText(TextField, '2'), '0.4');
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.bulkAddCheckAmountLabel), findsNothing);
    });

    testWidgets('is marked beside a doubtful match, not behind it', (
      tester,
    ) async {
      // Agreeing with the match would otherwise leave 200 g unmentioned.
      await _register({
        'käse': [
          _meal(
            'Käse Sahne Torte Backmischung Zitrone Extra',
            servingQuantity: 100,
            servingSize: '100 g',
          ),
        ],
      });
      await tester.pumpWidget(_app());
      await _parse(tester, '2 käse');

      expect(find.text(l10nEn.bulkAddUncertainLabel), findsOneWidget);
      expect(find.text(l10nEn.bulkAddCheckAmountLabel), findsOneWidget);
    });
  });

  group('the name says it can be changed (#1596)', () {
    // The unit dropdown draws the same icon.
    final arrow = find.byElementPredicate((element) {
      final widget = element.widget;
      return widget is Icon &&
          widget.icon == Icons.arrow_drop_down &&
          element.findAncestorWidgetOfExactType<DropdownButton<String>>() ==
              null;
    });

    testWidgets('with an arrow that opens the other foods', (tester) async {
      await _register({
        'kaffee': [_meal('Kaffee'), _meal('Kaffee, gebrüht')],
      });
      await tester.pumpWidget(_app());
      await _parse(tester, '200ml kaffee');

      expect(arrow, findsOneWidget);
      await tester.tap(arrow);
      await tester.pumpAndSettle();
      expect(find.text('Kaffee, gebrüht'), findsOneWidget);
    });

    testWidgets('and without one when there is no other food', (tester) async {
      await _register({
        'kaffee': [_meal('Kaffee')],
      });
      await tester.pumpWidget(_app());
      await _parse(tester, '200ml kaffee, 1 xyzzy');

      expect(find.text(l10nEn.bulkAddNoMatchLabel), findsOneWidget);
      expect(arrow, findsNothing);
    });

    testWidgets('and a screen reader hears it after what the row is', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _register({
        'käse': [
          _meal(
            'Käse',
            brands: 'Hofgut',
            servingQuantity: 100,
            servingSize: '100 g',
          ),
          _meal('Käse, gerieben'),
        ],
        'butter': [_meal('Butter')],
      });
      await tester.pumpWidget(_app());
      await _parse(tester, '2 käse, 20g butter');

      final row = tester.getSemantics(find.text('Käse'));
      expect(
        row.label,
        startsWith('Käse\nHofgut\n${l10nEn.bulkAddCheckAmountLabel}'),
      );
      expect(row.hint, l10nEn.bulkAddChooseFoodLabel);
      expect(tester.getSemantics(find.text('Butter')).hint, isEmpty);

      // A skipped row still opens the other foods, so it reads the same.
      await tester.tap(find.text(l10nEn.bulkAddSkipLabel).first);
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.bulkAddIncludeLabel), findsOneWidget);
      final skipped = tester.getSemantics(find.text('Käse'));
      expect(skipped.label, startsWith('Käse\nHofgut'));
      expect(skipped.hint, l10nEn.bulkAddChooseFoodLabel);
      semantics.dispose();
    });

    testWidgets('and a long name still fits at 2x on a narrow phone', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _register({
        'käse': [
          for (final kind in ['Bergkäse', 'Schnittkäse'])
            _meal(
              'Käse $kind in Scheiben aus der Käserei am Berg',
              servingQuantity: 100,
              servingSize: '100 g',
            ),
        ],
      });
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
          child: _app(locale: const Locale('de')),
        ),
      );
      await tester.pumpAndSettle();
      await _parse(tester, '2 käse');

      expect(tester.takeException(), isNull);
      expect(arrow, findsOneWidget);
    });
  });

  testWidgets('a brand stays visible behind a unit warning', (tester) async {
    // #847. Found on a Pixel 6: "Spiegeleier" resolved to Haribo's gummy
    // sweets — 340 kcal/100 g of sugar where the user meant fried eggs. The
    // row also carried the bare-count warning, and because the brand was an
    // *alternative* to that warning rather than a companion, the word
    // "Haribo" never reached the screen. The warning is about the amount;
    // the brand is the thing that tells you the food itself is wrong, so a
    // doubtful row is exactly when it must not disappear.
    await _register({
      'spiegeleier': [_meal('Spiegeleier', brands: 'Haribo')],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, '2 spiegeleier');

    expect(find.text(l10nEn.bulkAddLeftOutLabel), findsOneWidget);
    expect(find.text('Haribo'), findsOneWidget);
  });

  testWidgets('a brand still shows on a row with no warning', (tester) async {
    await _register({
      'butter': [
        _meal(
          'Butter',
          brands: 'Gut Bio',
          servingQuantity: 10,
          servingSize: '1 piece (10 g)',
        ),
      ],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, '2 butter');

    expect(find.text(l10nEn.bulkAddCheckAmountLabel), findsNothing);
    expect(find.text('Gut Bio'), findsOneWidget);
  });

  testWidgets('a brand and a warning together still fit at 2x', (tester) async {
    // The brand is a new *third* line on a row that already carried a title
    // and a warning, and this screen has run out of room twice before (#820
    // vertically, #824 horizontally). German at 2x is the worst case the
    // suite has: every glyph is one em wide in the test font, so
    // "Einheit fuer diese Menge pruefen" is far wider here than on a device.
    await _register({
      'spiegeleier': [_meal('Spiegeleier', brands: 'Haribo')],
    });

    final errors = <String>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (details) => errors.add(details.toString());
    addTearDown(() => FlutterError.onError = previous);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
        child: _app(locale: const Locale('de')),
      ),
    );
    await tester.pumpAndSettle();
    await _parse(tester, '2 spiegeleier');

    // Restored before asserting: a failed `expect` while this is installed is
    // an error the framework cannot reconcile, and the test hangs instead.
    FlutterError.onError = previous;
    expect(
      errors.where((e) => e.contains('overflowed')),
      isEmpty,
      reason: 'the brand line does not fit beside the warning it accompanies',
    );
    expect(find.text('Haribo'), findsOneWidget);
  });

  testWidgets('parse errors are shown alongside the rows that parsed', (
    tester,
  ) async {
    await _register({
      'toast': [_meal('Toast')],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, '100g toast, 123');

    // The good row survives and the bad one is named by its position, so a
    // rejected item is never a silent drop. Asserted through the ARB string
    // rather than a literal, so the localized text is what is checked.
    expect(find.text('Toast'), findsOneWidget);
    expect(find.text(l10nEn.bulkAddErrorInvalidName(2)), findsOneWidget);

    await tester.tap(_submitButton());
    await tester.pumpAndSettle();

    expect(_mealDetailBloc.writes.map((w) => w.mealName), ['Toast']);
  });

  testWidgets('a failed write surfaces and does not navigate away', (
    tester,
  ) async {
    await _register({
      'toast': [_meal('Toast')],
      // Countable, so the row stays in the batch: a bare count against a
      // serving-less record is held back now (#973), which would quietly
      // drop a row this test needs.
      'eggs': [_meal('Egg', servingQuantity: 50)],
    }, failOnSecondWrite: true);
    await tester.pumpWidget(_app());
    await _parse(tester, '100g toast, 2 eggs');

    await tester.tap(_submitButton());
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.infoIntakeNotSavedLabel), findsOneWidget);
    // Still on the bulk screen rather than popped to Home, so the user is
    // not told the meal was logged when it was not.
    expect(find.byType(BulkAddScreen), findsOneWidget);
    // Documenting the limit of the up-front validation: it stops a *bad
    // row* from starting the batch, but a store that fails mid-loop still
    // leaves earlier rows written, and there is no rollback. The user is
    // shown the error and left on the screen to sort it out.
    expect(_mealDetailBloc.writes, hasLength(1));
    expect(_homeBloc.refreshed, isTrue, reason: 'the toast was stored');

    // Only the row that was not stored is left, so trying again cannot log
    // the toast twice.
    expect(find.text('Toast'), findsNothing);
    _mealDetailBloc.failOnSecondWrite = false;
    await _waitOutSnackBar(tester);
    await tester.tap(_submitButton());
    await tester.pumpAndSettle();
    expect(_mealDetailBloc.writes.map((w) => w.mealName), ['Toast', 'Egg']);
    expect(_mealDetailBloc.writes.last.amount, '100.0');
    expect(find.byType(BulkAddScreen), findsNothing);
  });

  group('a profile switch while the batch is logged', () {
    Future<void> matchToastAndEggs(WidgetTester tester) async {
      await _register({
        'toast': [_meal('Toast')],
        'eggs': [_meal('Egg', servingQuantity: 50)],
      });
      await tester.pumpWidget(_app());
      await _parse(tester, '100g toast, 2 eggs');
    }

    testWidgets('before the first row logs nothing and keeps both', (
      tester,
    ) async {
      await matchToastAndEggs(tester);
      final otherWrite = Completer<void>();
      final writing = withTrackedDayLock(() => otherWrite.future);
      final switching = withProfileSwitchLock(() async {});

      await tester.tap(_submitButton());
      await tester.pump();
      otherWrite.complete();
      await tester.pumpAndSettle();
      await writing;
      await switching;

      // The eggs used to be written to the profile switched to.
      expect(_mealDetailBloc.writes, isEmpty);
      expect(find.text(l10nEn.infoIntakeProfileChangedLabel), findsOneWidget);
      expect(find.text(l10nEn.infoAddedIntakeLabel), findsNothing);
      expect(find.text('Toast'), findsOneWidget);
      expect(find.text('Egg'), findsOneWidget);
      expect(_homeBloc.refreshed, isFalse);

      await _waitOutSnackBar(tester);
      await tester.tap(_submitButton());
      await tester.pumpAndSettle();
      expect(_mealDetailBloc.writes.map((w) => w.mealName), ['Toast', 'Egg']);
    });

    testWidgets('between two rows keeps the second one', (tester) async {
      await matchToastAndEggs(tester);
      final gate = _mealDetailBloc.gate = Completer<void>();

      await tester.tap(_submitButton());
      await tester.pump();
      final switching = withProfileSwitchLock(() async {});
      gate.complete();
      await tester.pumpAndSettle();
      await switching;

      expect(_mealDetailBloc.writes.map((w) => w.mealName), ['Toast']);
      expect(find.text(l10nEn.infoIntakeProfileChangedLabel), findsOneWidget);
      expect(find.text('Toast'), findsNothing);
      expect(find.text('Egg'), findsOneWidget);
      expect(_homeBloc.refreshed, isTrue, reason: 'the toast was stored');

      await _waitOutSnackBar(tester);
      await tester.tap(_submitButton());
      await tester.pumpAndSettle();
      expect(_mealDetailBloc.writes.map((w) => w.mealName), ['Toast', 'Egg']);
    });
  });

  testWidgets('picking a different candidate updates the row', (tester) async {
    await _register({
      'eggs': [
        _meal('Egg'),
        _meal('Egg, boxed', servingQuantity: 60, servingSize: '1 egg (60 g)'),
      ],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, '2 eggs');

    await tester.tap(find.text('Egg'));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.bulkAddChooseFoodLabel), findsOneWidget);

    await tester.tap(find.text('Egg, boxed').last);
    await tester.pumpAndSettle();

    expect(find.text('Egg, boxed'), findsOneWidget);
    expect(find.text(l10nEn.bulkAddLeftOutLabel), findsNothing);
    expect(find.text(l10nEn.bulkAddCheckAmountLabel), findsNothing);
  });

  testWidgets('a portion the new food lacks is not swapped for another', (
    tester,
  ) async {
    const portions = [
      MealPortionEntity(label: '1 medium', gramWeight: 44, localized: false),
      MealPortionEntity(label: '1 large', gramWeight: 50, localized: false),
    ];
    const others = [
      MealPortionEntity(label: '1 cup', gramWeight: 240, localized: false),
      MealPortionEntity(label: '1 carton', gramWeight: 300, localized: false),
    ];
    await _register({
      'egg': [
        _meal('Egg', servingQuantity: 44, portions: portions),
        _meal('Egg, liquid', servingQuantity: 240, portions: others),
      ],
    });
    await tester.pumpWidget(_app());
    await _parse(tester, 'egg');
    await tester.tap(find.byType(DropdownButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('large').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '3');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Egg'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Egg, liquid').last);
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.bulkAddLeftOutLabel), findsOneWidget);
    expect(find.text(l10nEn.bulkAddSubmitLabel(1)), findsNothing);
    expect(find.text('3'), findsOneWidget);

    await tester.tap(find.byType(DropdownButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('cup').last);
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.bulkAddLeftOutLabel), findsNothing);
    await tester.tap(_submitButton());
    await tester.pumpAndSettle();

    expect(_mealDetailBloc.writes.single.amount, '720.0');
    expect(_mealDetailBloc.writes.single.unit, 'serving');
  });

  group('a food that lacks a value it needs', () {
    const noEnergyNoFat = MealNutrimentsEntity(
      energyKcal100: null,
      carbohydrates100: 10,
      fat100: null,
      proteins100: 5,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    );
    final reason = find.textContaining(l10nEn.missingProductInfoPer100g);
    final openFood = find.widgetWithText(TextButton, l10nEn.nutritionInfoLabel);

    testWidgets('is not logged and names what is missing', (tester) async {
      await _register({
        'toast': [_meal('Toast')],
        'stew': [_meal('Stew', nutriments: noEnergyNoFat)],
      });
      await tester.pumpWidget(_app());
      await _parse(tester, '100g toast, 200g stew');

      expect(reason, findsOneWidget);
      expect(
        find.textContaining(
          l10nEn.missingProductInfoFields(
            '${l10nEn.energyInUnitLabel(l10nEn.kcalLabel)}, ${l10nEn.fatLabel}',
          ),
        ),
        findsOneWidget,
      );
      expect(find.text(l10nEn.bulkAddSubmitLabel(1)), findsOneWidget);

      await tester.tap(_submitButton());
      await tester.pumpAndSettle();
      expect(_mealDetailBloc.writes.map((w) => w.mealName), ['Toast']);
    });

    testWidgets('names energy in kJ for someone who reads kJ', (tester) async {
      await _register({
        'stew': [_meal('Stew', nutriments: noEnergyNoFat)],
      });
      await tester.pumpWidget(_app(kilojoules: true));
      await _parse(tester, '200g stew');

      expect(
        find.textContaining(l10nEn.energyInUnitLabel(l10nEn.kjLabel)),
        findsOneWidget,
      );
    });

    testWidgets('leaves nothing to log when it is the only one', (
      tester,
    ) async {
      await _register({
        'stew': [_meal('Stew', nutriments: noEnergyNoFat)],
        'eggs': [_meal('Egg', nutriments: noEnergyNoFat)],
      });
      await tester.pumpWidget(_app());
      await _parse(tester, '200g stew, 2 eggs');

      expect(reason, findsNWidgets(2));
      // Naming a unit would not include the eggs.
      expect(find.text(l10nEn.bulkAddLeftOutLabel), findsNothing);
      expect(tester.widget<FilledButton>(_submitButton()).onPressed, isNull);
    });

    testWidgets('stays off the list too', (tester) async {
      await _register({
        'toast': [_meal('Toast')],
        'stew': [_meal('Stew', nutriments: noEnergyNoFat)],
      });
      final tray = LogTray();
      addTearDown(tray.dispose);
      await tester.pumpWidget(_app(logTray: tray));
      await _parse(tester, '100g toast, 200g stew');
      await tester.tap(_submitButton());
      await tester.pumpAndSettle();

      expect(tray.items.map((i) => i.meal.name), ['Toast']);
    });

    testWidgets('can be opened, and the rows are still there after', (
      tester,
    ) async {
      final pushed = <RouteSettings>[];
      await _register({
        'toast': [_meal('Toast')],
        'stew': [_meal('Stew', nutriments: noEnergyNoFat)],
      });
      await tester.pumpWidget(_app(pushed: pushed));
      await _parse(tester, '100g toast, 200g stew');

      // Only on the row that needs it.
      expect(openFood, findsOneWidget);
      await tester.ensureVisible(openFood);
      await tester.pumpAndSettle();
      await tester.tap(openFood);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('meal-detail-stub')), findsOneWidget);
      final arguments = pushed.last.arguments! as MealDetailScreenArguments;
      expect(arguments.mealEntity.name, 'Stew');
      expect(arguments.intakeTypeEntity, IntakeTypeEntity.breakfast);
      expect(arguments.day, DateTime(2026, 8, 10));

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Toast'), findsOneWidget);
      expect(find.text(l10nEn.bulkAddSubmitLabel(1)), findsOneWidget);
    });

    testWidgets('is opened for the day picked before', (tester) async {
      final logTime = LogTime(DateTime(2026, 8, 10));
      addTearDown(logTime.dispose);
      final pushed = <RouteSettings>[];
      await _register({
        'stew': [_meal('Stew', nutriments: noEnergyNoFat)],
      });
      await tester.pumpWidget(_app(pushed: pushed, logTime: logTime));
      await _parse(tester, '200g stew');
      logTime.value = DateTime(2026, 8, 8, 20);
      await tester.ensureVisible(openFood);
      await tester.pumpAndSettle();
      await tester.tap(openFood);
      await tester.pumpAndSettle();

      final arguments = pushed.last.arguments! as MealDetailScreenArguments;
      expect(arguments.day, DateTime(2026, 8, 8, 20));
      expect(arguments.logTime, same(logTime));
    });

    testWidgets('is logged once another match is chosen', (tester) async {
      await _register({
        'stew': [
          _meal('Stew', nutriments: noEnergyNoFat),
          _meal('Stew, canned'),
        ],
      });
      await tester.pumpWidget(_app());
      await _parse(tester, '200g stew');
      expect(reason, findsOneWidget);

      await tester.tap(find.text('Stew'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stew, canned').last);
      await tester.pumpAndSettle();
      expect(reason, findsNothing);
      expect(openFood, findsNothing);

      await tester.tap(_submitButton());
      await tester.pumpAndSettle();
      expect(_mealDetailBloc.writes.single.mealName, 'Stew, canned');
    });

    testWidgets('says nothing while skipped, and again when included', (
      tester,
    ) async {
      await _register({
        'stew': [_meal('Stew', nutriments: noEnergyNoFat)],
      });
      await tester.pumpWidget(_app());
      await _parse(tester, '200g stew');

      await tester.tap(find.text(l10nEn.bulkAddSkipLabel));
      await tester.pumpAndSettle();
      expect(reason, findsNothing);
      expect(openFood, findsNothing);

      await tester.tap(find.text(l10nEn.bulkAddIncludeLabel));
      await tester.pumpAndSettle();
      expect(reason, findsOneWidget);
      expect(openFood, findsOneWidget);
      expect(find.text(l10nEn.bulkAddSubmitLabel(1)), findsNothing);
    });

    testWidgets('fits at 2x on a narrow phone, in German', (tester) async {
      tester.view.physicalSize = const Size(320 * 3, 1200 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await _register({
        'toast': [_meal('Toast')],
        'stew': [_meal('Stew', nutriments: noEnergyNoFat)],
      });
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
          child: _app(locale: const Locale('de')),
        ),
      );
      await _parse(tester, '100g toast, 200g stew');

      final de = lookupS(const Locale('de'));
      expect(find.text(de.nutritionInfoLabel), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('parse errors render in the app locale, not English', (
    tester,
  ) async {
    // #631. These were built as English literals inside the parser, so a
    // German user saw "Item 2: not a valid food name" in an otherwise
    // translated screen. The parser now reports a kind and an index and the
    // screen builds the sentence, so this asserts the German text.
    await _register({
      'toast': [_meal('Toast')],
    });
    await tester.pumpWidget(_app(locale: const Locale('de')));
    await _parse(tester, '100g toast, 123');

    final de = lookupS(const Locale('de'));
    expect(find.text(de.bulkAddErrorInvalidName(2)), findsOneWidget);
    expect(find.text('Item 2: not a valid food name'), findsNothing);
  });

  testWidgets('a rejected bound is reported with its number', (tester) async {
    await _register({});
    await tester.pumpWidget(_app());
    await _parse(tester, '15kg flour');

    expect(
      find.text(l10nEn.bulkAddErrorQuantityTooLarge(1, 10000)),
      findsOneWidget,
    );
  });

  testWidgets('the camera is hidden with no credential at all', (tester) async {
    // The other half of the gate, and the one a destination-only check let
    // through: an install that has never opened settings resolves a
    // destination anyway, because nothing stored reads as Anthropic (#688)
    // and an absent model id falls back to the list's first entry. Every
    // such user was offered a camera whose sheet names Anthropic and whose
    // request cannot be signed.
    await _register(const {});

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed('/bulk');
    await tester.pumpAndSettle();

    expect(await getIt<AiCredentialStorage>().isEnabled(), isFalse);
    expect(find.byIcon(Icons.photo_camera_rounded), findsNothing);
  });

  testWidgets('the camera is hidden once the user switches the feature off', (
    tester,
  ) async {
    // Pausing is the cheap act `setEnabled` exists for, and it has to reach
    // the camera as well as the text path — a destination stays perfectly
    // resolvable while the user is telling the app not to use it.
    await _register(const {});
    getIt.unregister<AiCredentialStorage>();
    final storage = AiCredentialStorage(
      _MapStorage({
        'AiProviderTag': 'anthropic',
        'AiApiKeyTag.anthropic': 'sk-test',
        'AiAssistEnabledTag': 'false',
      }),
    );
    getIt.registerLazySingleton<AiCredentialStorage>(() => storage);

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed('/bulk');
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.photo_camera_rounded), findsNothing);
  });

  testWidgets('the camera is hidden for a server nobody has probed', (
    tester,
  ) async {
    // Found on a Pixel 6, not here. With an address configured the feature
    // *is* enabled, so gating the icon on `isEnabled()` alone put a camera in
    // the app bar that did nothing. #735 settled what stands in for the
    // behavioural screen the project cannot run against a machine it has
    // never seen — a setup-time self-test — and until one has passed, nothing
    // has established that the model on the other end can see. The photo path
    // has no deterministic fallback, so offering it is offering a dead end.
    await _register(const {});
    getIt.unregister<AiCredentialStorage>();
    // Seeded rather than written, so the assertion is about what the screen
    // does with stored state and does not depend on the writer.
    final storage = AiCredentialStorage(
      _MapStorage({
        'AiProviderTag': 'ownServer',
        'AiEndpointTag.ownServer': 'http://192.168.1.5:11434',
        'AiModelTag.ownServer': 'gemma3:4b',
      }),
    );
    getIt.registerLazySingleton<AiCredentialStorage>(() => storage);

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed('/bulk');
    await tester.pumpAndSettle();

    expect(
      await storage.isEnabled(),
      isTrue,
      reason: 'the feature is on; only the photo path is unproven',
    );
    expect(
      (await storage.readProbe()).photo,
      AiCapability.unknown,
      reason: 'guard against asserting on a state the seed did not create',
    );
    expect(find.byIcon(Icons.photo_camera_rounded), findsNothing);
  });

  testWidgets('the camera is hidden when the photo probe failed', (
    tester,
  ) async {
    // The gate is the *photo* half and only that half. This seed passes the
    // text probe, which is the state a text-only model on the user's own
    // hardware produces — the commonest thing they will have pulled. #735
    // made the two consequences deliberately asymmetric: a failed text probe
    // only warns, because the deterministic parser is still underneath it,
    // and a failed photo probe takes the camera away, because nothing is.
    await _register(const {});
    getIt.unregister<AiCredentialStorage>();
    final storage = AiCredentialStorage(
      _MapStorage({
        'AiProviderTag': 'ownServer',
        'AiEndpointTag.ownServer': 'http://192.168.1.5:11434',
        'AiModelTag.ownServer': 'gemma3:4b',
        // `text` first, `photo` second — see `AiEndpointProbe.encode`.
        'AiProbeTag.ownServer': 'pf',
      }),
    );
    getIt.registerLazySingleton<AiCredentialStorage>(() => storage);

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed('/bulk');
    await tester.pumpAndSettle();

    expect(
      (await storage.readProbe()).text,
      AiCapability.passed,
      reason: 'the text half passed, so this is the photo half being read',
    );
    expect(find.byIcon(Icons.photo_camera_rounded), findsNothing);
  });

  testWidgets('the camera appears once the photo probe has passed', (
    tester,
  ) async {
    // #781. The strongest privacy story the feature has, and the only
    // destination the app can name exactly rather than by company — but the
    // stored pass is the whole gate, and nothing else opens it.
    await _register(const {});
    getIt.unregister<AiCredentialStorage>();
    final storage = AiCredentialStorage(
      _MapStorage({
        'AiProviderTag': 'ownServer',
        'AiEndpointTag.ownServer': 'http://192.168.1.5:11434',
        'AiModelTag.ownServer': 'gemma3:4b',
        // Photo passed, text never established. The photo half is what this
        // screen reads, and it does not need the other one.
        'AiProbeTag.ownServer': '-p',
      }),
    );
    getIt.registerLazySingleton<AiCredentialStorage>(() => storage);

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed('/bulk');
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.photo_camera_rounded), findsOneWidget);
  });

  testWidgets('the photo sheet names the address and no company', (
    tester,
  ) async {
    // The address is the whole of what the app knows about this destination,
    // and #736 settled that it is also the whole of what the sheet may claim.
    // Not "no third party receives it", however tempting: a self-hosted proxy
    // forwarding to OpenAI looks identical from here.
    await _register(const {});
    getIt.unregister<AiCredentialStorage>();
    getIt.registerLazySingleton<AiCredentialStorage>(
      () => AiCredentialStorage(
        _MapStorage({
          'AiProviderTag': 'ownServer',
          // Stored as `writeEndpoint` really stores it — resolved, with the
          // chat route on the end — so this also pins that the sheet shows
          // the host and drops a path that distinguishes nothing.
          'AiEndpointTag.ownServer':
              'http://192.168.1.5:11434/v1/chat/completions',
          'AiModelTag.ownServer': 'gemma3:4b',
          'AiProbeTag.ownServer': '-p',
        }),
      ),
    );

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed('/bulk');
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.photo_camera_rounded).first);
    await tester.pumpAndSettle();

    expect(
      find.textContaining(
        l10nEn.bulkAddPhotoDisclosureOwnServer('192.168.1.5:11434'),
      ),
      findsOneWidget,
    );
    // Every company this app has ever sent a photograph to. None of them is
    // known to be involved here, and saying one would be a false statement
    // at exactly the moment the statement matters.
    for (final company in ['Anthropic', 'OpenAI', 'OpenRouter']) {
      expect(
        find.textContaining(company),
        findsNothing,
        reason: 'the sheet names $company for a machine it knows nothing about',
      );
    }
    // The app's own no-copy sentence is about this app, so it survives
    // unchanged — and appears once, not twice.
    expect(
      find.textContaining(l10nEn.bulkAddPhotoDisclosureCommon),
      findsOneWidget,
    );
  });

  testWidgets('the same harness does show the camera for a hosted provider', (
    tester,
  ) async {
    await _register(const {});
    getIt.unregister<AiCredentialStorage>();
    final storage = AiCredentialStorage(
      _MapStorage({
        'AiProviderTag': 'anthropic',
        'AiApiKeyTag.anthropic': 'sk-test',
      }),
    );
    getIt.registerLazySingleton<AiCredentialStorage>(() => storage);

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed('/bulk');
    await tester.pumpAndSettle();

    expect(await storage.isEnabled(), isTrue);
    expect(find.byIcon(Icons.photo_camera_rounded), findsOneWidget);
  });

  group('telling a user a model could read this (#844)', () {
    Future<void> openBulkAdd(WidgetTester tester) async {
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.pushNamed('/bulk');
      await tester.pumpAndSettle();
    }

    Future<void> useStorage(Map<String, String> stored) async {
      await _register(const {});
      getIt.unregister<AiCredentialStorage>();
      final storage = AiCredentialStorage(_MapStorage(stored));
      getIt.registerLazySingleton<AiCredentialStorage>(() => storage);
    }

    testWidgets('offered to someone who has configured nothing', (
      tester,
    ) async {
      await useStorage(const {});
      await openBulkAdd(tester);

      expect(find.bySemanticsIdentifier('bulk-add-model-hint'), findsOneWidget);
      // The qualifier keeps a standing offer from being a bait: this app
      // ships no model, and the tap leads to a third-party signup.
      expect(find.text(l10nEn.bulkAddModelHintKeyLabel), findsOneWidget);
      expect(
        find.textContaining(l10nEn.aiAssistExperimentalLabel),
        findsWidgets,
      );
    });

    testWidgets('not offered to someone already configured', (tester) async {
      await useStorage(const {'AiApiKeyTag.anthropic': 'sk-test'});
      await openBulkAdd(tester);

      expect(find.bySemanticsIdentifier('bulk-add-model-hint'), findsNothing);
    });

    testWidgets('not offered to someone who paused it', (tester) async {
      // Pausing is deliberate, and this line exists for discovery. Someone
      // who switched it off has not failed to discover it.
      await useStorage(const {
        'AiApiKeyTag.anthropic': 'sk-test',
        'AiAssistEnabledTag': 'false',
      });
      await openBulkAdd(tester);

      expect(find.bySemanticsIdentifier('bulk-add-model-hint'), findsNothing);
    });

    testWidgets('not offered to someone who hid the AI features (#1518)', (
      tester,
    ) async {
      // They have found it, and asked not to be offered it.
      await useStorage(const {'AiAssistHiddenTag': 'true'});
      await openBulkAdd(tester);

      expect(find.bySemanticsIdentifier('bulk-add-model-hint'), findsNothing);
    });

    testWidgets('not offered for a key held by a provider that is not active', (
      tester,
    ) async {
      // The trap `readSummary().configured` would fall into: it speaks for
      // the active provider alone, so this user would be invited to set up
      // what they set up already.
      await useStorage(const {
        'AiProviderTag': 'anthropic',
        'AiApiKeyTag.openai': 'sk-oai',
      });
      await openBulkAdd(tester);

      expect(find.bySemanticsIdentifier('bulk-add-model-hint'), findsNothing);
    });

    testWidgets('it claims nothing about where the numbers come from', (
      tester,
    ) async {
      // A model may never produce a nutrition value, so the line selling the
      // model must not imply otherwise.
      await useStorage(const {});
      await openBulkAdd(tester);

      final hint = find.bySemanticsIdentifier('bulk-add-model-hint');
      expect(
        find.descendant(of: hint, matching: find.textContaining('kcal')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: hint,
          matching: find.textContaining(l10nEn.aiAssistDisclosureShared),
        ),
        findsNothing,
      );
    });
  });

  // #992. The likeliest first run of the flagship feature ended with the
  // feature apparently absent: the screen resolved its AI setup once, so a
  // user who followed the hint into settings, configured a provider and came
  // back found the camera still hidden — with nothing to suggest it had ever
  // been there, or that anything they had just done had taken effect.
  group('coming back from settings with a provider now configured', () {
    testWidgets('the camera appears without leaving the screen', (
      tester,
    ) async {
      await _register(const {});
      getIt.unregister<AiCredentialStorage>();
      // Held rather than passed by value: writing into it partway through is
      // this test's stand-in for the user configuring a provider over in
      // settings, and the screen reads the same instance throughout.
      final stored = _MapStorage(const {});
      getIt.registerLazySingleton<AiCredentialStorage>(
        () => AiCredentialStorage(stored),
      );

      final pushed = <RouteSettings>[];
      await tester.pumpWidget(_app(pushed: pushed));
      await tester.pumpAndSettle();
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.pushNamed('/bulk');
      await tester.pumpAndSettle();

      final camera = find.bySemanticsIdentifier('bulk-add-photo');
      final hint = find.bySemanticsIdentifier('bulk-add-model-hint');
      expect(camera, findsNothing, reason: 'nothing is configured yet');
      expect(hint, findsOneWidget);

      await tester.tap(hint);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings-stub')), findsOneWidget);

      // #992: the hint asks for the AI dialog by name, as the failure notice
      // has since #852. Of this screen's two audiences the one reading this
      // line knows least about where it is going, and it used to get the
      // longer way round — the top of a long Settings list.
      expect(
        pushed
            .lastWhere((route) => route.name == NavigationOptions.settingsRoute)
            .arguments,
        isA<SettingsScreenArguments>().having(
          (arguments) => arguments.openAiAssist,
          'openAiAssist',
          isTrue,
        ),
      );

      stored.values['AiProviderTag'] = 'anthropic';
      stored.values['AiApiKeyTag.anthropic'] = 'sk-test';

      navigator.pop();
      await tester.pumpAndSettle();

      expect(
        camera,
        findsOneWidget,
        reason:
            'the answers are re-resolved when settings pops, so the camera '
            'appears without leaving and re-entering the screen',
      );
      // And the line inviting them to set one up has done its job.
      expect(hint, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('and from the failure notice, which lands in the same place', (
      tester,
    ) async {
      // The other route out of this screen (#852). Both call sites now carry
      // the same arguments, so this asserts the second one keeps them when it
      // goes through the re-resolving helper.
      await _registerWithFailingReader(
        {
          'toast': [_meal('Toast')],
        },
        const MealInterpreterException(
          'rejected',
          failure: MealInterpreterFailure.auth,
        ),
      );
      getIt.unregister<AiCredentialStorage>();
      final stored = _MapStorage(const {});
      getIt.registerLazySingleton<AiCredentialStorage>(
        () => AiCredentialStorage(stored),
      );

      final pushed = <RouteSettings>[];
      await tester.pumpWidget(_app(pushed: pushed));
      await tester.pumpAndSettle();
      await _parse(tester, '100g toast');

      expect(find.bySemanticsIdentifier('bulk-add-photo'), findsNothing);

      await tester.tap(find.bySemanticsIdentifier('bulk-add-notice-action'));
      await tester.pumpAndSettle();

      // The arguments the action carries are the point of #852 and must
      // survive the call going through the re-resolving helper.
      expect(
        pushed
            .lastWhere((route) => route.name == NavigationOptions.settingsRoute)
            .arguments,
        isA<SettingsScreenArguments>().having(
          (arguments) => arguments.openAiAssist,
          'openAiAssist',
          isTrue,
        ),
      );

      stored.values['AiProviderTag'] = 'anthropic';
      stored.values['AiApiKeyTag.anthropic'] = 'sk-test';

      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();

      expect(find.bySemanticsIdentifier('bulk-add-photo'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('an own-server probe that lands after the user is back (#1089)', () {
    /// Nothing configured, so the discovery hint is on screen and the route
    /// out of it is the one this exercises.
    Future<
      ({_MapStorage stored, _GatedProber prober, AiEndpointProbeRunner runner})
    >
    arrange(WidgetTester tester, AiCapability photo) async {
      await _register(const {});
      getIt.unregister<AiCredentialStorage>();
      final stored = _MapStorage(const {});
      final storage = AiCredentialStorage(stored);
      getIt.registerLazySingleton<AiCredentialStorage>(() => storage);

      final prober = _GatedProber(
        AiEndpointProbe(text: AiCapability.passed, photo: photo, checked: true),
      );
      final runner = AiEndpointProbeRunner(storage, prober);
      getIt.registerLazySingleton<AiEndpointProbeRunner>(() => runner);
      return (stored: stored, prober: prober, runner: runner);
    }

    /// What the user does over in settings: saves an address, which starts a
    /// probe the dialog deliberately does not await (#780).
    void configureOwnServerAndStartProbe(
      _MapStorage stored,
      AiEndpointProbeRunner runner,
    ) {
      stored.values['AiProviderTag'] = 'ownServer';
      stored.values['AiEndpointTag.ownServer'] = 'http://192.168.1.5:11434';
      stored.values['AiModelTag.ownServer'] = 'gemma3:4b';
      unawaited(runner.start(AiProvider.ownServer));
    }

    testWidgets('the camera appears when the verdict arrives', (tester) async {
      final it = await arrange(tester, AiCapability.passed);

      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.pushNamed('/bulk');
      await tester.pumpAndSettle();

      final camera = find.bySemanticsIdentifier('bulk-add-photo');
      expect(camera, findsNothing, reason: 'nothing is configured yet');

      await tester.tap(find.bySemanticsIdentifier('bulk-add-model-hint'));
      await tester.pumpAndSettle();
      configureOwnServerAndStartProbe(it.stored, it.runner);
      await tester.pump();

      navigator.pop();
      await tester.pumpAndSettle();
      expect(
        camera,
        findsNothing,
        reason: 'the probe has not landed, so the verdict is still unknown',
      );

      it.prober.gate.complete();
      await tester.pumpAndSettle();

      expect(
        camera,
        findsOneWidget,
        reason: 'the screen hears the verdict land without being re-entered',
      );
    });

    testWidgets('a probe that finds no photo capability leaves it hidden', (
      tester,
    ) async {
      // Text works, photographs do not — a real llama.cpp answer, and the
      // reason the camera waits on a probe at all.
      final it = await arrange(tester, AiCapability.failed);

      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.pushNamed('/bulk');
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsIdentifier('bulk-add-model-hint'));
      await tester.pumpAndSettle();
      configureOwnServerAndStartProbe(it.stored, it.runner);
      await tester.pump();
      navigator.pop();
      await tester.pumpAndSettle();

      it.prober.gate.complete();
      await tester.pumpAndSettle();

      expect(
        find.bySemanticsIdentifier('bulk-add-photo'),
        findsNothing,
        reason: 'a landed verdict is not the same as a passing one',
      );
    });
  });

  group('waiting on a server the user runs (#1148)', () {
    // The wait is legitimately long — #774 measured 22–24 s from cold on
    // good hardware, and #776 gave it 120 s — and the screen used to spend
    // all of it on a bare spinner. These pin the three things that make it
    // read as waiting rather than stuck, and that none of them leak onto the
    // hosted providers, which answer in seconds.
    final threshold = OwnServerWaitIndicator.hintAfter;

    testWidgets('the seconds count up, and the hint waits for the threshold', (
      tester,
    ) async {
      await _registerWithGatedReader(const {}, _ownServerStored);
      await _startWaiting(tester, 'an apple');

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text(l10nEn.bulkAddWaitElapsedLabel(0)), findsOneWidget);
      expect(
        _modelLoadingHint(),
        findsNothing,
        reason: 'a warm model answers in 8–17 s; the sentence would be noise',
      );

      await tester.pump(const Duration(seconds: 3));
      expect(
        find.text(l10nEn.bulkAddWaitElapsedLabel(3)),
        findsOneWidget,
        reason: 'something on screen has to change with time',
      );
      expect(_modelLoadingHint(), findsNothing);

      await tester.pump(threshold - const Duration(seconds: 3));
      expect(
        find.text(l10nEn.bulkAddWaitElapsedLabel(threshold.inSeconds)),
        findsOneWidget,
      );
      expect(
        _modelLoadingHint(),
        findsOneWidget,
        reason: 'the point of the ticket: the user has no other way to know',
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('the hint is readable at 2x on a narrow screen, in German', (
      tester,
    ) async {
      // The region this draws into takes a tight height from the `Expanded`
      // above it, and the sentence is body copy meant to wrap. #777 settled
      // that scrolling, not clipping, is the answer — and the cancel button
      // is the last child, so a clipped column would lose the one control.
      tester.view.physicalSize = const Size(640, 1136);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      await _registerWithGatedReader(const {}, _ownServerStored);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
          child: _app(locale: const Locale('de')),
        ),
      );
      await tester.pumpAndSettle();
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.pushNamed('/bulk');
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'ein Apfel');
      await tester.tap(find.widgetWithIcon(FilledButton, Icons.search));
      await tester.pump();
      await tester.pump(threshold);

      expect(tester.takeException(), isNull);
      expect(_waitCancel(), findsOneWidget);
      await tester.ensureVisible(_waitCancel());
      expect(tester.takeException(), isNull);
    });

    testWidgets('cancel leaves the wait, and a late answer is discarded', (
      tester,
    ) async {
      // Neither interpreter can abort a request it has sent, so cancel means
      // "stop waiting and drop whatever lands". The second half is the one
      // worth pinning: rows from a request the user gave up on must not
      // appear later under whatever they typed next.
      final interpreter = await _registerWithGatedReader({
        'apple': [_meal('Apple')],
      }, _ownServerStored);
      await _startWaiting(tester, 'an apple');
      expect(_waitCancel(), findsOneWidget);

      await tester.tap(_waitCancel());
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(_waitCancel(), findsNothing);
      expect(
        find.byType(TextField).first,
        findsOneWidget,
        reason: 'the line typed is still there to try again',
      );
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller?.text,
        'an apple',
      );

      // The server answers after all. Nothing on screen may change.
      interpreter.gate.complete(
        MealTextParseResult(
          items: const [ParsedMealItem(query: 'apple', quantity: 1)],
          errors: const [],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Apple'), findsNothing);
      expect(_submitButton(), findsNothing);
    });

    testWidgets('a hosted provider keeps the bare spinner', (tester) async {
      // Hosted providers answer in seconds; a wait dressed for a model
      // loading on somebody's desk would be noise for everyone else.
      final interpreter = await _registerWithGatedReader({
        'apple': [_meal('Apple')],
      }, _hostedStored);
      await _startWaiting(tester, 'an apple');

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.pump(threshold + const Duration(seconds: 5));

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(_modelLoadingHint(), findsNothing);
      expect(_waitCancel(), findsNothing);
      expect(find.textContaining(l10nEn.bulkAddWaitCancelLabel), findsNothing);

      // And the plain path still lands its rows.
      interpreter.gate.complete(
        MealTextParseResult(
          items: const [ParsedMealItem(query: 'apple', quantity: 1)],
          errors: const [],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Apple'), findsOneWidget);
    });
  });
  group('opened from the add-food screen', () {
    testWidgets('the rows are logged on the day picked there', (tester) async {
      final logTime = LogTime(DateTime(2026, 8, 8, 20));
      addTearDown(logTime.dispose);
      await _register({
        'toast': [_meal('Toast')],
      });
      await tester.pumpWidget(_app(logTime: logTime));
      await _parse(tester, '100g toast');
      await tester.tap(_submitButton());
      await tester.pumpAndSettle();

      expect(_mealDetailBloc.days, [DateTime(2026, 8, 8, 20)]);
    });

    testWidgets('Quick add shows and changes the day picked there', (
      tester,
    ) async {
      final logTime = LogTime(DateTime(2026, 8, 8, 20));
      addTearDown(logTime.dispose);
      await _register({});
      await tester.pumpWidget(_app(logTime: logTime));
      await _parse(tester, '1 mystery stew');
      await tester.tap(
        find.widgetWithText(TextButton, l10nEn.quickAddCardLabel),
      );
      await tester.pumpAndSettle();

      final sheet = tester.widget<QuickAddBottomSheet>(
        find.byType(QuickAddBottomSheet),
      );
      expect(sheet.day, DateTime(2026, 8, 8, 20));
      expect(sheet.logTime, same(logTime));
    });

    testWidgets('a description is matched on arrival and reviewed', (
      tester,
    ) async {
      await _register({
        'toast': [_meal('Toast')],
      });
      await tester.pumpWidget(_app(initialText: '100g toast'));
      await tester.pumpAndSettle();
      tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('/bulk');
      await tester.pumpAndSettle();

      // No second tap on Find foods: the rows are already there, the title
      // says what the screen is for now, and the same button re-reads.
      // Without a list it logs on its own, so the title names the meal too.
      expect(find.text('Toast'), findsOneWidget);
      expect(
        find.text('Breakfast · ${l10nEn.bulkAddReviewTitle}'),
        findsOneWidget,
      );
      expect(find.text(l10nEn.bulkAddUpdateMatchesLabel), findsOneWidget);
      expect(find.text(l10nEn.bulkAddSubmitLabel(1)), findsOneWidget);
    });

    testWidgets('with a list, the rows go on it and nothing is logged', (
      tester,
    ) async {
      await _register({
        'toast': [_meal('Toast')],
        'banana': [_meal('Banana')],
      });
      final tray = LogTray();
      addTearDown(tray.dispose);
      await tester.pumpWidget(
        _app(initialText: '200g toast, 50g banana', logTray: tray),
      );
      await tester.pumpAndSettle();
      tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('/bulk');
      await tester.pumpAndSettle();

      expect(find.text(l10nEn.bulkAddToListLabel(2)), findsOneWidget);
      await tester.tap(find.bySemanticsIdentifier('bulk-add-submit'));
      await tester.pumpAndSettle();

      expect(_mealDetailBloc.writes, isEmpty);
      expect(tray.items.map((i) => i.meal.name), ['Toast', 'Banana']);
      expect(tray.items.map((i) => i.amount), [200, 50]);
      expect(tray.items.first.amountLabel, '200 ${l10nEn.gramUnit}');
      // What tapping the row reopens the detail screen with.
      expect(tray.items.map((i) => i.quantity), [200, 50]);
      expect(tray.items.map((i) => i.selectedUnit), ['g', 'g']);
      // Back where the list lives.
      expect(find.byType(BulkAddScreen), findsNothing);
    });

    testWidgets(
      'Quick add on an unmatched row joins the empty list and keeps the '
      'review open',
      (tester) async {
        await _register({
          'toast': [_meal('Toast')],
        });
        final tray = LogTray();
        addTearDown(tray.dispose);
        await tester.pumpWidget(
          _app(initialText: '200g toast, 1 mystery stew', logTray: tray),
        );
        await tester.pumpAndSettle();
        tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('/bulk');
        await tester.pumpAndSettle();

        await tester.tap(
          find.widgetWithText(TextButton, l10nEn.quickAddCardLabel),
        );
        await tester.pumpAndSettle();
        Finder field(String id) => find.descendant(
          of: find.bySemanticsIdentifier(id),
          matching: find.byType(TextField),
        );
        await tester.enterText(field('quick-add-title'), 'Stew');
        await tester.enterText(field('quick-add-energy'), '420');
        await tester.pumpAndSettle();
        // The list is empty, yet Add must not log on its own: that leaves
        // for home, and the reviewed Toast is not on the list yet.
        expect(
          find.bySemanticsIdentifier('quick-add-add-to-list'),
          findsNothing,
        );
        // The form, with its weight field and extra section, is taller than
        // the test screen.
        final submit = find.bySemanticsIdentifier('quick-add-submit');
        await tester.ensureVisible(submit);
        await tester.pumpAndSettle();
        await tester.tap(submit);
        await tester.pumpAndSettle();

        expect(tray.items.map((i) => i.meal.name), ['Stew']);
        expect(find.byType(BulkAddScreen), findsOneWidget);
        expect(find.text('Toast'), findsOneWidget);
        expect(_mealDetailBloc.writes, isEmpty);
      },
    );

    testWidgets('Snap meal with no model set up opens the AI setup', (
      tester,
    ) async {
      await _register(const {});
      final pushed = <RouteSettings>[];
      await tester.pumpWidget(_app(pushed: pushed, startWithPhoto: true));
      await tester.pumpAndSettle();
      tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('/bulk');
      await tester.pumpAndSettle();

      final settings = pushed
          .where((route) => route.name == NavigationOptions.settingsRoute)
          .toList();
      expect(settings, hasLength(1));
      expect(
        settings.single.arguments,
        isA<SettingsScreenArguments>().having(
          (arguments) => arguments.openAiAssist,
          'openAiAssist',
          isTrue,
        ),
      );

      // Backing out without configuring anything leaves the user on the
      // screen, where the meal can still be typed.
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      expect(find.bySemanticsIdentifier('bulk-add-input'), findsOneWidget);
      expect(
        pushed.where((r) => r.name == NavigationOptions.settingsRoute),
        hasLength(1),
      );
    });

    group('closing the AI setup lands back here (#1471)', () {
      // The stub above pops when told to, so it could not see the bug: the
      // real Settings route, pushed only to host the dialog, stayed up after
      // the dialog closed, and the user needed a second Back to get here.
      Future<void> arrange(WidgetTester tester) async {
        await _register(const {});
        getIt.unregister<AiCredentialStorage>();
        // One store for both screens, so a key saved in the dialog is the
        // key this screen reads when the route pops.
        final storage = AiCredentialStorage(_MapStorage(const {}));
        getIt.registerSingleton<AiCredentialStorage>(storage);
        getIt.registerSingleton<AiEndpointProbeRunner>(
          AiEndpointProbeRunner(storage, _FakeProber()),
        );
        getIt.registerSingleton<DailyTotalsService>(FakeDailyTotalsService());
        getIt.registerSingleton<SettingsBloc>(_FakeSettingsBloc());
        getIt.registerSingleton<ProfileBloc>(_FakeProfileBloc());
        getIt.registerSingleton<TrendsBloc>(_FakeTrendsBloc());

        await tester.pumpWidget(_app(startWithPhoto: true, realSettings: true));
        await tester.pumpAndSettle();
        tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('/bulk');
        await tester.pumpAndSettle();
        expect(find.byType(AiAssistDialog), findsOneWidget);
      }

      // Offstage too: a Settings route covered by this one is the bug.
      final settings = find.byType(SettingsScreen, skipOffstage: false);

      testWidgets('Cancel', (tester) async {
        await arrange(tester);

        await tester.tap(find.bySemanticsIdentifier('ai-assist-cancel'));
        await tester.pumpAndSettle();

        expect(find.byType(AiAssistDialog), findsNothing);
        expect(settings, findsNothing);
        expect(
          ModalRoute.of(tester.element(find.byType(BulkAddScreen)))!.isCurrent,
          isTrue,
        );
        // Where the meal can still be typed, as `_startWithPhoto` promises.
        expect(find.bySemanticsIdentifier('bulk-add-input'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('OK after saving a key, and the camera path carries on', (
        tester,
      ) async {
        await arrange(tester);

        final key = find.bySemanticsIdentifier('ai-assist-key-field');
        await tester.ensureVisible(key);
        await tester.enterText(
          find.descendant(of: key, matching: find.byType(TextField)),
          'sk-test',
        );
        final ok = find.bySemanticsIdentifier('ai-assist-save-key');
        await tester.ensureVisible(ok);
        await tester.pumpAndSettle();
        await tester.tap(ok);
        await tester.pumpAndSettle();

        expect(find.byType(AiAssistDialog), findsNothing);
        expect(settings, findsNothing);
        // The keystore is re-read on the pop (#992), so the photo path goes
        // on to the disclosure sheet over this screen.
        expect(
          find.bySemanticsIdentifier('bulk-add-photo-camera'),
          findsOneWidget,
        );
        expect(
          find.textContaining(l10nEn.bulkAddPhotoDisclosureAnthropic),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });
    });
  });
}

/// Returns a fixed reading without touching a credential or a network.
class _StubPhotoReader implements ReadMealPhotoUseCase {
  final MealPhotoReadResult reading;

  _StubPhotoReader(this.reading);

  @override
  Future<MealPhotoReadResult> read(
    MealPhoto photo, {
    String? localeCode,
    String? note,
  }) async {
    sawNote = note;
    return reading;
  }

  String? sawNote;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A keystore with nothing in it, so the read use case always takes the
/// deterministic path.
class _EmptyStorage implements FlutterSecureStorage {
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
