import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/profile_data_source.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/domain/entity/shown_nutrients.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/features/settings/data/daily_totals_sender.dart';
import 'package:opennutritracker/features/settings/data/daily_totals_target_storage.dart';
import 'package:opennutritracker/features/settings/domain/daily_totals_service.dart';
import 'package:opennutritracker/features/settings/domain/entity/daily_totals_status_entity.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/daily_totals_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/fake_hive_db_provider.dart';
import '../../../helpers/shown_text.dart';
import 'daily_totals_harness.dart';

/// Only what the page reads and calls; the work behind it is covered by
/// daily_totals_service_test.dart.
class _FakeService extends DailyTotalsService {
  _FakeService(FakeHiveDBProvider db)
    : super(
        db,
        ConfigDataSource(db),
        ProfileRepository(ProfileDataSource(db)),
        DailyTotalsTargetStorage(MemoryKeystore()),
        DailyTotalsSender(),
        () => throw UnimplementedError(),
      );

  DailyTotalsStatusEntity current = const DailyTotalsStatusEntity();
  DailyTotalsTarget? saved;
  bool allowed = true;
  bool broken = false;
  int sends = 0;
  String payload = '{\n  "energy_kcal": 1840\n}';

  @override
  DailyTotalsStatusEntity get state => current;

  void show(DailyTotalsStatusEntity state) {
    current = state;
    notifyListeners();
  }

  @override
  Future<String> example() async => payload;

  @override
  Future<bool> isAllowed(Uri url) async => allowed;

  @override
  Future<DailyTotalsTarget?> readTarget() async => saved;

  @override
  Future<void> turnOn(DailyTotalsTarget target) async {
    if (broken) throw Exception('keystore');
    saved = target;
    show(const DailyTotalsStatusEntity(enabled: true));
  }

  @override
  Future<void> turnOff() async {
    if (broken) throw Exception('keystore');
    saved = null;
    show(const DailyTotalsStatusEntity());
  }

  @override
  Future<void> sendNow() async => sends++;
}

void main() {
  late _FakeService service;

  setUp(() => service = _FakeService(FakeHiveDBProvider()));

  Future<S> pump(WidgetTester tester, {Widget? child}) async {
    final page = child ?? DailyTotalsScreen(service: service);
    // Tall enough for the whole page, whose list builds only what is seen.
    tester.view.physicalSize = const Size(500, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en')],
        home: page,
      ),
    );
    await tester.pumpAndSettle();
    return S.of(tester.element(find.byWidget(page)));
  }

  final address = find.byType(TextField).first;
  final secret = find.byType(TextField).last;

  Future<void> submit(WidgetTester tester, String url, {String? key}) async {
    await tester.enterText(address, url);
    if (key != null) await tester.enterText(secret, key);
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
  }

  testWidgets('turns on only after the example was confirmed', (tester) async {
    final s = await pump(tester);
    expect(find.textContaining('"energy_kcal": 1840'), findsOneWidget);

    await submit(tester, 'https://dash.example/hook/abc', key: 's3cret');
    expect(
      find.text(s.dailyTotalsConfirmTitle('dash.example')),
      findsOneWidget,
    );
    expect(find.text(s.dailyTotalsEncryptedNote), findsOneWidget);
    expect(find.textContaining('"energy_kcal": 1840'), findsNWidgets(2));
    await tester.tap(find.text(s.dialogCancelLabel));
    await tester.pumpAndSettle();
    expect(service.saved, isNull);

    await submit(tester, 'https://dash.example/hook/abc');
    await tester.tap(find.widgetWithText(TextButton, s.dailyTotalsTurnOnLabel));
    await tester.pumpAndSettle();
    expect('${service.saved!.url}', 'https://dash.example/hook/abc');
    expect(service.saved!.secret, 's3cret');
    expect(find.text(s.dailyTotalsNeverSentLabel), findsOneWidget);
    // Not shown again, not even hidden behind dots.
    expect(tester.widget<TextField>(secret).controller!.text, isEmpty);
  });

  group('with calories and macros hidden (#1312)', () {
    // Every field of the real payload, see daily_totals_payload.dart.
    String payload({required bool hidden}) {
      String figure(Object value) => hidden ? '…' : '$value';
      return '{\n'
          '  "version": 1,\n'
          '  "date": "2026-12-30",\n'
          '  "day_starts_at": "00:00",\n'
          '  "energy_kcal": ${figure(777)},\n'
          '  "energy_goal_kcal": ${figure('null')},\n'
          '  "carbs_g": ${figure(88.5)},\n'
          '  "carbs_goal_g": ${figure(176.0)},\n'
          '  "fat_g": ${figure(44.0)},\n'
          '  "fat_goal_g": ${figure(66.0)},\n'
          '  "protein_g": 11.0,\n'
          '  "protein_goal_g": 99.0,\n'
          '  "water_ml": 250\n'
          '}';
    }

    Future<S> pumpWith(WidgetTester tester, {required bool shown}) async {
      service.payload = payload(hidden: false);
      tester.view.physicalSize = const Size(500, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        appShowingEnergyAndMacros(
          DailyTotalsScreen(service: service),
          shown: shown,
        ),
      );
      await tester.pumpAndSettle();
      return S.of(tester.element(find.byType(DailyTotalsScreen)));
    }

    testWidgets('names the fields without their figures and says they are '
        'sent', (tester) async {
      final s = await pumpWith(tester, shown: false);
      expect(find.text(payload(hidden: true)), findsOneWidget);
      expect(find.text(s.dailyTotalsHiddenFiguresNote), findsOneWidget);

      await submit(tester, 'https://dash.example/hook/abc');
      expect(find.text(payload(hidden: true)), findsNWidgets(2));
      expect(find.text(s.dailyTotalsHiddenFiguresNote), findsNWidgets(2));
      expect(
        shownStrings(tester).where(RegExp('777|88|44|176|66').hasMatch),
        isEmpty,
      );
    });

    testWidgets('leaves out the one that is hidden and no other', (
      tester,
    ) async {
      service.payload = payload(hidden: false);
      await tester.pumpWidget(
        appShowingEnergyAndMacros(
          DailyTotalsScreen(service: service),
          nutrients: const ShownNutrients(protein: false),
        ),
      );
      await tester.pumpAndSettle();
      final s = S.of(tester.element(find.byType(DailyTotalsScreen)));
      final text = payload(hidden: false)
          .replaceFirst('"protein_g": 11.0', '"protein_g": …')
          .replaceFirst('"protein_goal_g": 99.0', '"protein_goal_g": …');
      expect(find.text(text, skipOffstage: false), findsOneWidget);
      expect(
        find.text(s.dailyTotalsHiddenFiguresNote, skipOffstage: false),
        findsOneWidget,
      );
    });

    testWidgets('shows them all when they are not hidden', (tester) async {
      final s = await pumpWith(tester, shown: true);
      expect(find.text(payload(hidden: false)), findsOneWidget);
      expect(find.text(s.dailyTotalsHiddenFiguresNote), findsNothing);
    });
  });

  testWidgets('says that http is not encrypted', (tester) async {
    final s = await pump(tester);
    await submit(tester, 'http://192.168.1.5:8080/x');
    expect(find.text(s.dailyTotalsPlaintextNote), findsOneWidget);
  });

  testWidgets('refuses what the app cannot or will not send to', (
    tester,
  ) async {
    final s = await pump(tester);
    for (final (typed, error) in [
      ('', s.aiAssistEndpointInvalidLabel),
      ('192.168.1.5', s.aiAssistEndpointInvalidLabel),
      ('https://me:pw@dash.example', s.dailyTotalsAddressPasswordLabel),
    ]) {
      await submit(tester, typed);
      expect(find.text(error), findsOneWidget, reason: typed);
    }
    await submit(tester, 'https://dash.example', key: 'two words');
    expect(find.text(s.dailyTotalsSecretInvalidLabel), findsOneWidget);

    service.allowed = false;
    await submit(tester, 'http://dash.example', key: 'ok');
    expect(find.text(s.aiAssistEndpointPublicPlaintextLabel), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(service.saved, isNull);
  });

  testWidgets('keeps the secret for the same server only', (tester) async {
    Future<String?> secretAfter(String url) async {
      service
        ..saved = DailyTotalsTarget(
          url: Uri.parse('https://dash.example:8443/a'),
          secret: 's3cret',
        )
        ..current = const DailyTotalsStatusEntity(enabled: true);
      await tester.pumpWidget(const SizedBox());
      final s = await pump(tester);
      expect(find.text(s.dailyTotalsSecretKeepHelper), findsOneWidget);
      expect(find.textContaining('s3cret'), findsNothing);
      await submit(tester, url);
      await tester.tap(
        find.widgetWithText(TextButton, s.dailyTotalsTurnOnLabel),
      );
      await tester.pumpAndSettle();
      return service.saved!.secret;
    }

    expect(await secretAfter('https://dash.example:8443/b'), 's3cret');
    expect(await secretAfter('https://other.example:8443/a'), isNull);
    expect(await secretAfter('https://dash.example/a'), isNull);
    expect(await secretAfter('http://dash.example:8443/a'), isNull);
  });

  testWidgets('reports a keystore that fails', (tester) async {
    service.broken = true;
    final s = await pump(tester);
    await submit(tester, 'https://dash.example');
    await tester.tap(find.widgetWithText(TextButton, s.dailyTotalsTurnOnLabel));
    await tester.pumpAndSettle();
    expect(find.text(s.dailyTotalsSaveFailed), findsOneWidget);

    service.show(const DailyTotalsStatusEntity(enabled: true));
    await tester.pumpAndSettle(const Duration(seconds: 5));
    await tester.tap(find.text(s.dailyTotalsTurnOffLabel));
    await tester.pumpAndSettle();
    expect(find.text(s.dailyTotalsTurnOffFailed), findsOneWidget);
  });

  testWidgets('shows the last success next to the last error', (tester) async {
    service.current = DailyTotalsStatusEntity(
      enabled: true,
      lastSuccess: DateTime(2026, 12, 24, 18, 30),
      lastError: DailyTotalsError.redirected,
    );
    final s = await pump(tester);
    expect(find.textContaining('Dec 24, 2026'), findsOneWidget);
    expect(find.text(s.dailyTotalsErrorRedirected), findsOneWidget);

    await tester.tap(find.text(s.dailyTotalsSendNowLabel));
    expect(service.sends, 1);
    await tester.tap(find.text(s.dailyTotalsTurnOffLabel));
    await tester.pumpAndSettle();
    expect(find.text(s.dailyTotalsSendNowLabel), findsNothing);
    expect(tester.widget<TextField>(address).controller!.text, isEmpty);
  });

  testWidgets('has a text for every error, and fits a large font', (
    tester,
  ) async {
    await pump(tester);
    tester.view.physicalSize = const Size(320, 6000);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    for (final error in DailyTotalsError.values) {
      service.show(DailyTotalsStatusEntity(enabled: true, lastError: error));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    await submit(tester, 'http://192.168.1.5/x');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Settings row tells off, sent and failed apart', (
    tester,
  ) async {
    final s = await pump(
      tester,
      child: Scaffold(
        body: DailyTotalsTile(service: service, palette: AppPalette.light),
      ),
    );
    expect(find.text(s.dailyTotalsOffLabel), findsOneWidget);
    service.show(
      DailyTotalsStatusEntity(
        enabled: true,
        lastSuccess: DateTime(2026, 12, 24),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Dec 24, 2026'), findsOneWidget);
    service.show(service.current.failed(DailyTotalsError.timeout));
    await tester.pumpAndSettle();
    expect(find.text(s.dailyTotalsFailedLabel), findsOneWidget);
  });
}
