import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/kept_barcodes/presentation/bloc/kept_barcodes_bloc.dart';
import 'package:opennutritracker/features/kept_barcodes/util/look_up_pacer.dart';
import 'package:opennutritracker/features/scanner/data/product_not_found_exception.dart';

import '../../helpers/fake_kept_barcodes.dart';

void main() {
  late FakeKeptBarcodeRepository kept;
  late FakeBarcodeSearch search;
  late KeptBarcodesBloc bloc;

  KeptBarcodesBloc build({
    LookUpPacer? pacer,
    FakeGetConfig? config,
    Duration timeout = const Duration(seconds: 30),
  }) => KeptBarcodesBloc(
    kept,
    search,
    config ?? FakeGetConfig(),
    pacer ?? LookUpPacer(),
    lookUpTimeout: timeout,
  );

  setUp(() {
    kept = FakeKeptBarcodeRepository();
    search = FakeBarcodeSearch();
    bloc = build();
  });

  tearDown(() => bloc.close());

  Future<void> keep(String code) => kept.keep(
    barcode: code,
    day: DateTime(2026, 12, 24),
    intakeType: IntakeTypeEntity.lunch,
  );

  Future<void> lookUp({bool retry = false}) async {
    bloc.add(LookUpKeptBarcodesEvent(retry: retry));
    await pumpEventQueue();
  }

  KeptLookUpStatus? statusOf(String code) => bloc.state.lookUps[code]?.status;

  test('makes no request before the list is opened', () async {
    await keep('1');
    bloc.add(const RefreshKeptBarcodesEvent());
    await pumpEventQueue();

    expect(bloc.state.barcodes, hasLength(1));
    expect(statusOf('1'), KeptLookUpStatus.waiting);
    expect(search.requests, isEmpty);
  });

  test('a stored food that cannot be read leaves the list usable', () async {
    await keep('1');
    await keep('2');
    search.unreadable.add('1');
    search.stored['2'] = offProduct('2');
    bloc.add(const RefreshKeptBarcodesEvent());
    await pumpEventQueue();

    expect(bloc.state.isLoaded, isTrue);
    expect(statusOf('1'), KeptLookUpStatus.waiting);
    expect(statusOf('2'), KeptLookUpStatus.found);
  });

  test('an empty list loads and asks nothing', () async {
    await lookUp();

    expect(bloc.state.isLoaded, isTrue);
    expect(bloc.state.barcodes, isEmpty);
    expect(search.requests, isEmpty);
  });

  test('found and not found are told apart', () async {
    await keep('1');
    await keep('2');
    search.answers.addAll({
      '1': ProductNotFoundException(),
      '2': offProduct('2'),
    });
    await lookUp();

    expect(statusOf('1'), KeptLookUpStatus.notFound);
    expect(statusOf('2'), KeptLookUpStatus.found);
    expect(bloc.state.problem, isNull);
  });

  test('the same code twice is asked for once', () async {
    await keep('1');
    await keep('1');
    search.answers['1'] = ProductNotFoundException();
    await lookUp();

    expect(search.requests, ['1']);
    expect(bloc.state.barcodes, hasLength(2));
  });

  test('a product the device already has needs no request', () async {
    await keep('1');
    search.stored['1'] = offProduct('1');
    await lookUp();

    expect(statusOf('1'), KeptLookUpStatus.found);
    expect(search.requests, isEmpty);
  });

  test('offline ends the run after one request and keeps every row', () async {
    await keep('1');
    await keep('2');
    await keep('3');
    search.stored['3'] = offProduct('3');
    search.answers['1'] = const SocketException('Failed host lookup');
    await lookUp();

    expect(search.requests, ['1']);
    expect(bloc.state.problem, KeptLookUpProblem.offline);
    expect(statusOf('1'), KeptLookUpStatus.waiting);
    expect(statusOf('2'), KeptLookUpStatus.waiting);
    expect(statusOf('3'), KeptLookUpStatus.found);
    expect(kept.getAll(), hasLength(3));

    // Back online.
    search.answers.addAll({'1': offProduct('1'), '2': offProduct('2')});
    await lookUp(retry: true);
    expect(bloc.state.problem, isNull);
    expect(statusOf('1'), KeptLookUpStatus.found);
    expect(statusOf('2'), KeptLookUpStatus.found);
  });

  test('a server error ends the run and is not called offline', () async {
    await keep('1');
    await keep('2');
    search.answers['1'] = Exception('OFF HTTP 503');
    await lookUp();

    expect(search.requests, ['1']);
    expect(bloc.state.problem, KeptLookUpProblem.server);
  });

  test('one unreadable product does not hold up the others', () async {
    await keep('1');
    await keep('2');
    search.answers.addAll({
      '1': const FormatException('bad record'),
      '2': offProduct('2'),
    });
    await lookUp();

    expect(statusOf('1'), KeptLookUpStatus.failed);
    expect(statusOf('2'), KeptLookUpStatus.found);
    expect(bloc.state.problem, isNull);
  });

  test('only a retry asks again about a code that was not found', () async {
    await keep('1');
    search.answers['1'] = ProductNotFoundException();
    await lookUp();
    await lookUp();
    expect(search.requests, ['1']);

    search.answers['1'] = offProduct('1');
    await lookUp(retry: true);
    expect(statusOf('1'), KeptLookUpStatus.found);
  });

  test('a food entered by hand turns its row into a found one', () async {
    await keep('1');
    search.answers['1'] = ProductNotFoundException();
    await lookUp();

    search.stored['1'] = offProduct('1', name: 'Mine');
    bloc.add(const RefreshKeptBarcodesEvent());
    await pumpEventQueue();

    expect(bloc.state.lookUps['1']!.meal!.name, 'Mine');
    expect(search.requests, ['1']);
  });

  test('a row removed while its request is out does not come back', () async {
    await keep('1');
    final answer = Completer<MealEntity>();
    search.answers['1'] = answer.future;
    await lookUp();
    expect(statusOf('1'), KeptLookUpStatus.lookingUp);

    await bloc.remove(bloc.state.barcodes.single);
    answer.complete(offProduct('1'));
    await pumpEventQueue();

    expect(bloc.state.barcodes, isEmpty);
    expect(bloc.state.lookUps, isEmpty);
  });

  test('a food corrected after it was found is shown corrected', () async {
    await keep('1');
    await keep('1');
    search.answers['1'] = offProduct('1', name: 'First');
    await lookUp();
    expect(bloc.state.lookUps['1']!.meal!.name, 'First');

    search.stored['1'] = offProduct('1', name: 'Corrected');
    bloc.add(const RefreshKeptBarcodesEvent());
    await pumpEventQueue();

    expect(bloc.state.lookUps['1']!.meal!.name, 'Corrected');
    expect(search.requests, ['1']);
  });

  test('a lookup that hangs ends the run like a missing connection, and its '
      'late answer is found on the next look', () async {
    await bloc.close();
    bloc = build(timeout: const Duration(milliseconds: 50));
    await keep('1');
    await keep('2');
    final answer = Completer<MealEntity>();
    search.answers['1'] = answer.future;
    final stopped = bloc.stream.firstWhere((state) => state.problem != null);
    bloc.add(const LookUpKeptBarcodesEvent());
    await stopped.timeout(const Duration(seconds: 10));

    expect(bloc.state.problem, KeptLookUpProblem.offline);
    expect(statusOf('1'), KeptLookUpStatus.waiting);
    expect(search.requests, ['1']);

    search.stored['1'] = offProduct('1');
    answer.complete(offProduct('1'));
    search.answers['2'] = offProduct('2');
    await lookUp(retry: true);
    expect(statusOf('1'), KeptLookUpStatus.found);
    expect(statusOf('2'), KeptLookUpStatus.found);
    expect(search.requests, ['1', '2']);
  });

  test('the retries behind a failed lookup count towards the limit', () async {
    await bloc.close();
    bloc = build(pacer: LookUpPacer(perMinute: 6));
    for (final code in ['1', '2', '3']) {
      await keep(code);
      search.answers[code] = const FormatException('not JSON');
    }
    await lookUp();

    expect(search.requests, ['1', '2']);
    expect(bloc.state.isPaced, isTrue);
  });

  test('leaving the list stops the run', () async {
    await keep('1');
    await keep('2');
    final answer = Completer<MealEntity>();
    search.answers['1'] = answer.future;
    await lookUp();

    unawaited(bloc.close());
    answer.complete(offProduct('1'));
    await pumpEventQueue();

    expect(search.requests, ['1']);
  });

  test('nothing is requested in the background, and coming back takes the '
      'run up again', () async {
    await keep('1');
    await keep('2');
    final answer = Completer<MealEntity>();
    search.answers.addAll({'1': answer.future, '2': offProduct('2')});
    await lookUp();

    bloc.isAppInFront = false;
    answer.complete(offProduct('1'));
    await pumpEventQueue();
    expect(search.requests, ['1']);

    bloc.isAppInFront = true;
    await lookUp();
    expect(search.requests, ['1', '2']);
  });

  test('settings that cannot be read do not cost the list', () async {
    await bloc.close();
    bloc = build(config: FakeGetConfig(fails: true));
    await keep('1');
    search.answers['1'] = offProduct('1');
    await lookUp();

    expect(statusOf('1'), KeptLookUpStatus.found);
  });

  test('a long list waits for the request limit and then goes on', () async {
    const window = Duration(milliseconds: 300);
    await bloc.close();
    bloc = build(pacer: LookUpPacer(perMinute: 2, window: window));
    for (final code in ['1', '2', '3']) {
      await keep(code);
      search.answers[code] = offProduct(code);
    }
    final paced = bloc.stream.firstWhere((state) => state.isPaced);
    bloc.add(const LookUpKeptBarcodesEvent());
    await paced;
    expect(search.requests, ['1', '2']);

    await bloc.stream
        .firstWhere(
          (state) => state.lookUps['3']!.status == KeptLookUpStatus.found,
        )
        .timeout(const Duration(seconds: 10));
    expect(search.requests, ['1', '2', '3']);
    expect(bloc.state.isPaced, isFalse);
  });
}
