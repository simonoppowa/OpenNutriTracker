import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_photo_interpreter.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_text_interpreter.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/read_meal_photo_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/read_meal_text_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/search_products_usecase.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/bulk_add_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/screens/bulk_add_screen.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/failing_secure_storage.dart';
import '../../../helpers/test_l10n.dart';

/// Finds nothing: these tests are about what happens before the search.
class _EmptySearch extends Fake implements SearchProductsUseCase {
  @override
  Future<SearchProductsResult> searchOFFProductsByString(
    String searchString, {
    bool skipRemote = false,
  }) async => const SearchProductsResult(meals: [], remoteSourceEmpty: false);

  @override
  Future<SearchProductsResult> searchFDCFoodByString(
    String searchString, {
    bool skipRemote = false,
    bool forResolution = false,
  }) async => const SearchProductsResult(meals: [], remoteSourceEmpty: false);
}

const _modelAnswer = MealTextParseResult(
  items: [ParsedMealItem(query: 'read by the model')],
  errors: [],
);

class _TextModel implements MealTextInterpreter {
  @override
  Future<MealTextParseResult> interpret(
    String input, {
    String? localeCode,
  }) async => _modelAnswer;
}

class _PhotoModel implements MealPhotoInterpreter {
  @override
  Future<MealTextParseResult> interpret(
    MealPhoto photo, {
    String? localeCode,
    String? note,
  }) async => _modelAnswer;
}

const _parse = ParseBulkTextEvent(text: '100g toast', usesImperialUnits: false);

final _readPhoto = ReadMealPhotoEvent(
  photo: MealPhoto(
    bytes: Uint8List.fromList([1, 2, 3]),
    mediaType: 'image/webp',
  ),
  usesImperialUnits: false,
);

BulkAddBloc _blocOver(FailingSecureStorage storage) {
  final credentials = AiCredentialStorage(storage);
  return BulkAddBloc(
    ResolveParsedMealsUseCase(_EmptySearch()),
    ReadMealTextUseCase(credentials, (_) => _TextModel()),
    ReadMealPhotoUseCase(credentials, (_) => _PhotoModel()),
  );
}

/// The state [bloc] is in once it has stopped loading.
Future<BulkAddState> _settled(BulkAddBloc bloc) => bloc.stream
    .firstWhere((state) => state is! BulkAddLoadingState)
    .timeout(const Duration(seconds: 2));

void main() {
  group('Describe, when the key cannot be read', () {
    test('uses the built-in parser and leaves the key alone', () async {
      final storage = FailingSecureStorage(
        storedAnthropicKey,
        failingReads: -1,
      );
      final bloc = _blocOver(storage)..add(_parse);
      addTearDown(bloc.close);

      final state = await _settled(bloc) as BulkAddLoadedState;

      expect(state.source, BulkAddReadSource.parser);
      expect(state.modelFailure, isNull);
      expect(state.rows.single.resolved.parsed.query, 'toast');
      expect(storage.changes, isEmpty);
      expect(storage.store, storedAnthropicKey);
    });

    test('uses the model again once the key can be read', () async {
      final storage = FailingSecureStorage(storedAnthropicKey, failingReads: 1);
      final bloc = _blocOver(storage)..add(_parse);
      addTearDown(bloc.close);

      final first = await _settled(bloc) as BulkAddLoadedState;
      expect(first.source, BulkAddReadSource.parser);

      bloc.add(_parse);
      final second = await _settled(bloc) as BulkAddLoadedState;
      expect(second.source, BulkAddReadSource.model);
      expect(second.rows.single.resolved.parsed.query, 'read by the model');
    });
  });

  group('Snap meal, when the key cannot be read', () {
    test('shows the failed-reading error and leaves the key alone', () async {
      final storage = FailingSecureStorage(
        storedAnthropicKey,
        failingReads: -1,
      );
      final bloc = _blocOver(storage)..add(_readPhoto);
      addTearDown(bloc.close);

      final state = await _settled(bloc) as BulkAddPhotoErrorState;

      // Not `unavailable`: that says no provider is set up, and one is.
      expect(state.error, BulkAddPhotoError.transient);
      expect(storage.changes, isEmpty);
      expect(storage.store, storedAnthropicKey);
    });

    test('reads the next photo once the key can be read', () async {
      final storage = FailingSecureStorage(storedAnthropicKey, failingReads: 1);
      final bloc = _blocOver(storage)..add(_readPhoto);
      addTearDown(bloc.close);
      expect(await _settled(bloc), isA<BulkAddPhotoErrorState>());

      bloc.add(_readPhoto);
      final state = await _settled(bloc) as BulkAddLoadedState;
      expect(state.source, BulkAddReadSource.photo);
    });
  });

  for (final (name, event) in [
    ('Describe', _parse),
    ('Snap meal', _readPhoto),
  ]) {
    test('$name: a read that fails after Cancel changes nothing', () async {
      final storage = FailingSecureStorage(storedAnthropicKey, failingReads: -1)
        ..gate = Completer<void>();
      final bloc = _blocOver(storage);
      addTearDown(bloc.close);
      final states = <BulkAddState>[];
      bloc.stream.listen(states.add);

      bloc.add(event);
      await pumpEventQueue();
      bloc.add(const CancelBulkReadEvent());
      await pumpEventQueue();
      storage.gate!.complete();
      await pumpEventQueue();

      expect(states, [isA<BulkAddLoadingState>(), isA<BulkAddInitial>()]);
    });
  }

  test('nothing from the storage error reaches the log', () async {
    final logged = <String>[];
    final listener = Logger.root.onRecord.listen(
      (r) => logged.add('${r.message} ${r.error}'),
    );
    addTearDown(listener.cancel);
    final bloc = _blocOver(
      FailingSecureStorage(storedAnthropicKey, failingReads: -1),
    );
    addTearDown(bloc.close);

    bloc.add(_parse);
    await _settled(bloc);
    bloc.add(_readPhoto);
    await _settled(bloc);

    expect(logged, hasLength(2));
    expect(logged.join(), isNot(contains(FailingSecureStorage.errorText)));
  });

  group('without a failure nothing changes', () {
    test('no provider set up', () async {
      final bloc = _blocOver(FailingSecureStorage(const {}));
      addTearDown(bloc.close);

      bloc.add(_parse);
      final text = await _settled(bloc) as BulkAddLoadedState;
      expect(text.source, BulkAddReadSource.parser);

      bloc.add(_readPhoto);
      final photo = await _settled(bloc) as BulkAddPhotoErrorState;
      expect(photo.error, BulkAddPhotoError.unavailable);
    });

    test('a working provider', () async {
      final bloc = _blocOver(FailingSecureStorage(storedAnthropicKey));
      addTearDown(bloc.close);

      bloc.add(_parse);
      final text = await _settled(bloc) as BulkAddLoadedState;
      expect(text.source, BulkAddReadSource.model);

      bloc.add(_readPhoto);
      final photo = await _settled(bloc) as BulkAddLoadedState;
      expect(photo.source, BulkAddReadSource.photo);
    });
  });

  group('on the screen', () {
    late FailingSecureStorage storage;
    late BulkAddBloc bloc;

    tearDown(GetIt.instance.reset);

    Future<void> open(WidgetTester tester) async {
      // Made here and not in `setUp`, which runs outside the clock that
      // `pump` moves.
      storage = FailingSecureStorage(storedAnthropicKey, failingReads: -1);
      bloc = _blocOver(storage);
      GetIt.instance
        ..registerSingleton(AiCredentialStorage(storage))
        ..registerFactory<BulkAddBloc>(() => bloc);
      await tester.pumpWidget(
        ChangeNotifierProvider<EnergyUnitProvider>(
          create: (_) => EnergyUnitProvider(usesKilojoules: false),
          child: MaterialApp(
            localizationsDelegates: const [
              S.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: S.supportedLocales,
            home: const Scaffold(),
          ),
        ),
      );
      unawaited(
        tester
            .state<NavigatorState>(find.byType(Navigator))
            .push(
              MaterialPageRoute<void>(
                settings: RouteSettings(
                  arguments: BulkAddScreenArguments(
                    IntakeTypeEntity.breakfast,
                    DateTime(2026, 12, 29),
                    false,
                  ),
                ),
                builder: (_) => const BulkAddScreen(),
              ),
            ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('Find foods ends in rows and keeps the typed text', (
      tester,
    ) async {
      await open(tester);
      await tester.enterText(find.byType(TextField).first, '100g toast');
      await tester.tap(find.text(l10nEn.bulkAddParseLabel));
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(bloc.state, isA<BulkAddLoadedState>());
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        '100g toast',
      );
    });

    testWidgets('a photo ends in the error, with the text field to go on', (
      tester,
    ) async {
      await open(tester);
      await tester.enterText(find.byType(TextField).first, '100g toast');
      bloc.add(_readPhoto);
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text(l10nEn.bulkAddPhotoFailedLabel), findsOneWidget);
      expect(find.text('100g toast'), findsOneWidget);

      await tester.tap(find.text(l10nEn.bulkAddParseLabel));
      await tester.pumpAndSettle();
      expect(bloc.state, isA<BulkAddLoadedState>());
    });

    testWidgets('going back while the read is out is quiet', (tester) async {
      await open(tester);
      await tester.enterText(find.byType(TextField).first, '100g toast');
      storage.gate = Completer<void>();
      await tester.tap(find.text(l10nEn.bulkAddParseLabel));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      expect(find.byType(BulkAddScreen), findsNothing);

      storage.gate!.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
