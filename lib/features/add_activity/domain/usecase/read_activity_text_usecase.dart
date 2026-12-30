import 'package:equatable/equatable.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/features/add_activity/domain/activity_tool.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_interpreter_exception.dart';

/// The longest text sent to a model. The reply is capped at 1024 tokens by
/// the clients, so a longer description would come back cut off.
const maxAiActivityTextLength = 1000;

/// Who would receive the text, and whether the user agreed to that.
class ActivityAiDestination extends Equatable {
  final AiProvider provider;

  /// Set for a server of the user's own only.
  final String? endpoint;
  final bool hasAgreed;

  const ActivityAiDestination({
    required this.provider,
    this.endpoint,
    this.hasAgreed = false,
  });

  @override
  List<Object?> get props => [provider, endpoint, hasAgreed];
}

/// Why the model did not read a description. The render site localizes it.
enum ActivityAiFailure {
  /// Longer than [maxAiActivityTextLength]. Nothing was sent.
  tooLong,

  /// AI was switched off, or the agreement is missing. Nothing was sent.
  unavailable,

  /// The address is public and unencrypted. Nothing was sent.
  insecureServer,

  /// No connection, or no answer in time from a hosted provider.
  noAnswer,

  /// The user's own server used up its much longer time.
  serverTimeout,
  rateLimited,
  keyRejected,
  noCredit,
  modelUnsupported,

  /// The provider would not serve this request.
  refused,
  cutOff,
  unusableAnswer,

  /// The model answered that the text names no activity.
  nothingFound,
}

/// What the model made of a text: [items], or why there are none.
class ActivityTextReading {
  final List<InterpretedActivity> items;
  final ActivityAiFailure? failure;

  const ActivityTextReading(this.items) : failure = null;

  const ActivityTextReading.failed(ActivityAiFailure this.failure)
    : items = const [];
}

/// Has the configured model read described activities (#1757).
///
/// The last gate before the text leaves the device. Whatever a screen
/// believed, nothing is sent unless AI features are shown and on, a provider
/// is set up, and the user agreed to send **activities** to exactly that
/// destination.
class ReadActivityTextUseCase {
  static final _log = Logger('ReadActivityTextUseCase');

  final AiCredentialStorage _credentials;

  /// Built per call, so a key is never held for the life of a singleton.
  /// `stillWanted` is for the client: a rate-limited request is sent a second
  /// time only while it says true.
  final ActivityTextInterpreter Function(
    AiSelection selection,
    Future<bool> Function() stillWanted,
  )
  _interpreterFactory;

  ReadActivityTextUseCase(this._credentials, this._interpreterFactory);

  /// Where a text would go, or null when AI must not be offered: hidden,
  /// paused, not set up, or its own agreement missing.
  Future<ActivityAiDestination?> destination() async {
    try {
      final selection = await _credentials.readSelection();
      if (selection == null) return null;
      return ActivityAiDestination(
        provider: selection.provider,
        endpoint: _endpointOf(selection),
        hasAgreed: await _hasAgreed(selection),
      );
    } catch (e) {
      // The type alone: this read carries the key.
      _log.severe('Could not read the AI settings: ${e.runtimeType}');
      return null;
    }
  }

  Future<void> agree(ActivityAiDestination destination) =>
      _credentials.acceptActivityTerms(
        destination.provider,
        endpoint: destination.endpoint,
      );

  /// [isWanted] turns false once the user cancelled or left. From then on
  /// nothing is sent.
  Future<ActivityTextReading> read(
    String text,
    List<PhysicalActivityEntity> activities, {
    bool Function()? isWanted,
  }) async {
    if (text.length > maxAiActivityTextLength) {
      return const ActivityTextReading.failed(ActivityAiFailure.tooLong);
    }
    try {
      final selection = await _credentials.readSelection();
      if (selection == null || !await _hasAgreed(selection)) {
        return const ActivityTextReading.failed(ActivityAiFailure.unavailable);
      }
      bool isStillAsked() => isWanted?.call() ?? true;
      if (!isStillAsked()) {
        return const ActivityTextReading.failed(ActivityAiFailure.unavailable);
      }
      final items = await _interpreterFactory(
        selection,
        () async => await _mayStillSend(selection) && isStillAsked(),
      ).interpret(text, activities);
      return items.isEmpty
          ? const ActivityTextReading.failed(ActivityAiFailure.nothingFound)
          : ActivityTextReading(items);
    } on MealInterpreterException catch (e) {
      _log.info('No activities read: ${e.reason}');
      return ActivityTextReading.failed(_failureOf(e));
    } catch (e, stackTrace) {
      // The type alone: a message could quote what the user typed.
      _log.severe(
        'Reading activities failed: ${e.runtimeType}',
        null,
        stackTrace,
      );
      return const ActivityTextReading.failed(ActivityAiFailure.unusableAnswer);
    }
  }

  /// Whether a request built from [selection] may go out again: AI is still
  /// on, for the same destination and key, and the agreement still stands.
  Future<bool> _mayStillSend(AiSelection selection) async {
    final now = await _credentials.readSelection();
    return now != null &&
        now.provider == selection.provider &&
        now.endpoint == selection.endpoint &&
        now.apiKey == selection.apiKey &&
        await _hasAgreed(now);
  }

  Future<bool> _hasAgreed(AiSelection selection) =>
      _credentials.hasAcceptedActivityTerms(
        selection.provider,
        endpoint: _endpointOf(selection),
      );

  /// An address left in a hosted provider's slot is not where it goes.
  static String? _endpointOf(AiSelection selection) =>
      selection.provider == AiProvider.ownServer ? selection.endpoint : null;

  static ActivityAiFailure _failureOf(MealInterpreterException e) =>
      switch (e.failure) {
        MealInterpreterFailure.auth => ActivityAiFailure.keyRejected,
        MealInterpreterFailure.billing => ActivityAiFailure.noCredit,
        MealInterpreterFailure.unsupported =>
          ActivityAiFailure.modelUnsupported,
        MealInterpreterFailure.rejected ||
        MealInterpreterFailure.forbidden => ActivityAiFailure.refused,
        MealInterpreterFailure.timeout => ActivityAiFailure.serverTimeout,
        MealInterpreterFailure.cutOff => ActivityAiFailure.cutOff,
        MealInterpreterFailure.insecureDestination =>
          ActivityAiFailure.insecureServer,
        MealInterpreterFailure.transient => switch (e.transientCause) {
          MealTransientCause.noAnswer => ActivityAiFailure.noAnswer,
          MealTransientCause.rateLimited => ActivityAiFailure.rateLimited,
          MealTransientCause.unusableAnswer => ActivityAiFailure.unusableAnswer,
        },
      };
}
