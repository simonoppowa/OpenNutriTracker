import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/profile/presentation/screens/manage_profiles_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/test_l10n.dart';

/// #1250: the switch that lets a profile share its recent foods.
class _Config extends Fake implements GetConfigUsecase, AddConfigUsecase {
  bool shares = false;
  bool failToSave = false;
  bool failToRead = false;

  @override
  Future<ConfigEntity> getConfig() async {
    if (failToRead) throw StateError('switching');
    return ConfigEntity(
      true,
      true,
      false,
      AppThemeEntity.system,
      shareRecentFoods: shares,
    );
  }

  @override
  Future<void> setConfigShareRecentFoods(bool value) async {
    if (failToSave) throw StateError('disk full');
    shares = value;
  }
}

class _Profiles extends Fake implements GetProfilesUsecase {
  _Profiles(this.names);

  final List<String> names;

  @override
  String get activeProfileId => names.first;

  @override
  List<ProfileEntity> getProfiles() => [
    for (final name in names)
      ProfileEntity(
        id: name,
        name: name,
        createdAt: DateTime(2026),
        boxSuffix: name,
      ),
  ];
}

void main() {
  late _Config config;

  setUp(() {
    config = _Config();
    locator.registerSingleton<GetConfigUsecase>(config);
    locator.registerSingleton<AddConfigUsecase>(config);
  });
  tearDown(() async => locator.reset());

  Future<void> open(
    WidgetTester tester,
    List<String> names, {
    double textScale = 1,
  }) async {
    locator.registerSingleton<GetProfilesUsecase>(_Profiles(names));
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const ManageProfilesScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  bool switchValue(WidgetTester tester) =>
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value;

  testWidgets('with one profile there is nothing to switch on', (tester) async {
    await open(tester, ['Anna']);
    expect(find.byType(SwitchListTile), findsNothing);
  });

  testWidgets('starts off, names the profile it is for, and saves', (
    tester,
  ) async {
    await open(tester, ['Anna', 'Ben']);
    expect(switchValue(tester), isFalse);
    expect(
      find.text(l10nEn.shareRecentFoodsSubtitle('Anna', 50)),
      findsOneWidget,
    );

    await tester.tap(find.text(l10nEn.shareRecentFoodsTitle));
    await tester.pumpAndSettle();
    expect(config.shares, isTrue);
    expect(switchValue(tester), isTrue);

    await tester.tap(find.text(l10nEn.shareRecentFoodsTitle));
    await tester.pumpAndSettle();
    expect(config.shares, isFalse);
    expect(switchValue(tester), isFalse);
  });

  testWidgets('a save that fails leaves the switch where it was', (
    tester,
  ) async {
    config.failToSave = true;
    await open(tester, ['Anna', 'Ben']);
    await tester.tap(find.text(l10nEn.shareRecentFoodsTitle));
    await tester.pumpAndSettle();
    expect(switchValue(tester), isFalse);
  });

  testWidgets('a tap after the profile changed does not opt in the new one', (
    tester,
  ) async {
    await open(tester, ['Anna', 'Ben']);
    // The screen still names Anna, as while Anna is being deleted.
    await withProfileSwitchLock(() async {});
    await tester.tap(find.text(l10nEn.shareRecentFoodsTitle));
    await tester.pumpAndSettle();
    expect(config.shares, isFalse);
    expect(switchValue(tester), isFalse);
  });

  testWidgets('a choice that cannot be read shows no switch', (tester) async {
    config.failToRead = true;
    await open(tester, ['Anna', 'Ben']);
    expect(find.byType(SwitchListTile), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fits a small screen with large text and a long name', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester, ['A very long profile name ' * 3, 'Ben'], textScale: 2);
    await tester.scrollUntilVisible(find.byType(SwitchListTile), 100);
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
