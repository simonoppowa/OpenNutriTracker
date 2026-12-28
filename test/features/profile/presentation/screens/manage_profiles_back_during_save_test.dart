import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_profile_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/profile/presentation/screens/manage_profiles_screen.dart';
import 'package:opennutritracker/features/profile/presentation/screens/profile_editor_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/test_l10n.dart';

/// Behaves like the Hive box: a write can be read back at once, and is taken
/// back when it fails. Each save waits until the test ends it.
class _Store extends Fake implements GetProfilesUsecase, UpdateProfileUsecase {
  ProfileEntity _profile = ProfileEntity(
    id: 'a',
    name: 'Old name',
    createdAt: DateTime(2026),
    boxSuffix: 'a',
  );
  final List<Completer<void>> saves = [];

  @override
  List<ProfileEntity> getProfiles() => [_profile];

  @override
  String get activeProfileId => 'a';

  @override
  Future<void> updateProfile(ProfileEntity profile) async {
    final before = _profile;
    _profile = profile;
    saves.add(Completer<void>());
    try {
      await saves.last.future;
    } catch (_) {
      _profile = before;
      rethrow;
    }
  }
}

const _below = 'Screen below';

void main() {
  late _Store store;

  setUp(() {
    store = _Store();
    locator
      ..registerSingleton<GetProfilesUsecase>(store)
      ..registerSingleton<UpdateProfileUsecase>(store);
  });

  tearDown(() async => locator.reset());

  /// Opens Manage profiles over another screen, and the editor over that.
  Future<void> openEditor(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: [Locale('en')],
        home: Text(_below),
      ),
    );
    await tester.pumpAndSettle();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => const ManageProfilesScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Old name'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileEditorScreen), findsOneWidget);
  }

  Future<void> rename(WidgetTester tester) =>
      tester.enterText(find.byType(TextField), 'New name');

  Future<void> tapSave(WidgetTester tester) =>
      tester.tap(find.text(l10nEn.buttonSaveLabel));

  Future<void> goBack(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  void expectListShows(String name) {
    expect(find.byType(ProfileEditorScreen), findsNothing);
    expect(find.byType(ManageProfilesScreen), findsOneWidget);
    expect(find.widgetWithText(ListTile, name), findsOneWidget);
  }

  testWidgets('a normal save shows the new name', (tester) async {
    await openEditor(tester);
    await rename(tester);
    await tapSave(tester);
    store.saves.single.complete();
    await tester.pumpAndSettle();

    expectListShows('New name');
  });

  testWidgets('Back during a slow save shows the new name once it is stored', (
    tester,
  ) async {
    await openEditor(tester);
    await rename(tester);
    await tapSave(tester);
    await goBack(tester);
    expectListShows('Old name');

    store.saves.single.complete();
    await tester.pumpAndSettle();

    expectListShows('New name');
  });

  testWidgets('a save that ends while the editor slides out shows the new '
      'name', (tester) async {
    await openEditor(tester);
    await rename(tester);
    await tapSave(tester);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(ProfileEditorScreen), findsOneWidget);

    store.saves.single.complete();
    await tester.pumpAndSettle();

    expectListShows('New name');
  });

  testWidgets('Back during a save that then fails keeps the old name', (
    tester,
  ) async {
    await openEditor(tester);
    await rename(tester);
    final errors = <Object>[];
    await runZonedGuarded(
      () => tapSave(tester),
      (error, _) => errors.add(error),
    );
    await goBack(tester);
    // Not stored yet, so not shown yet either.
    expectListShows('Old name');

    store.saves.single.completeError(StateError('disk full'));
    await tester.pumpAndSettle();

    expect(errors, [isA<StateError>()]);
    expectListShows('Old name');
  });

  testWidgets('Back without saving keeps the old name', (tester) async {
    await openEditor(tester);
    await goBack(tester);

    expect(store.saves, isEmpty);
    expectListShows('Old name');
  });

  testWidgets('leaving Manage profiles as well before the save ends is safe', (
    tester,
  ) async {
    await openEditor(tester);
    await rename(tester);
    await tapSave(tester);
    await goBack(tester);
    await goBack(tester);
    expect(
      find.byType(ManageProfilesScreen, skipOffstage: false),
      findsNothing,
    );

    store.saves.single.complete();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text(_below), findsOneWidget);
    expect(store.getProfiles().single.name, 'New name');
  });
}
