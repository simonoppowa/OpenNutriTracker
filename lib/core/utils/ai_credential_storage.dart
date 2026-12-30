import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:opennutritracker/core/utils/api_key_input.dart';
import 'package:opennutritracker/core/utils/gemini_endpoint.dart';
import 'package:opennutritracker/core/utils/mistral_endpoint.dart';
import 'package:opennutritracker/core/utils/secure_app_storage_provider.dart';
import 'package:synchronized/synchronized.dart';

/// A model provider the user can point the AI features at.
///
/// The name is persisted, so these identifiers are storage format: renaming
/// one silently orphans every key stored under the old spelling.
enum AiProvider {
  anthropic,
  openrouter,
  openai,

  /// A server the user runs — Ollama, LM Studio, llama.cpp, vLLM — reached at
  /// an address they supply.
  ///
  /// The odd one out in this store: its credential is an **address**, not a
  /// key, and a key is optional. Everything below that treats "has a key" as
  /// the test of usability had to learn a broader question. #755.
  ownServer;

  /// **Nothing stored** reads as Anthropic; **a name this build does not
  /// know** reads as null.
  ///
  /// The first half is what makes an existing install valid without writing
  /// to it: before providers existed every key was an Anthropic key, so the
  /// absence of a pointer already means the right thing and no migration has
  /// to run.
  ///
  /// The second half used to be the same as the first, and that was the
  /// defect #688 resolved and #753 fixed. A newer build writes a provider
  /// name, the user downgrades, and this build reads a word it does not know
  /// — reading that as Anthropic **silently redirects their requests to a
  /// company they did not choose**, which in an app that enumerates its
  /// destinations and names the serving vendor as a guarantee is the one
  /// failure that cannot be quiet. It sends for real, too: the person most
  /// likely to be here tried a hosted provider first and moved away from it,
  /// so their Anthropic key is still in the slot.
  ///
  /// Null makes the feature quietly unavailable instead, which is not a new
  /// state to design — it is what a provider with no key already does.
  static AiProvider? fromTag(String? value) {
    if (value == null || value.isEmpty) return AiProvider.anthropic;
    for (final provider in AiProvider.values) {
      if (provider.name == value) return provider;
    }
    return null;
  }
}

/// Everything one request needs in order to be addressed: who is answering,
/// with which credential, using which model.
///
/// Read as a unit rather than field by field, so a provider switch that
/// lands between two reads cannot produce a request that sends one
/// provider's key to another provider's endpoint.
class AiSelection {
  final AiProvider provider;

  /// Null for a destination that wants no credential, which is the normal
  /// state for a server the user runs. #755.
  final String? apiKey;

  /// Where the request goes, for the one provider whose address the user
  /// supplies. Null for the three reached at a compiled-in endpoint.
  final String? endpoint;

  /// Null means "this provider's default". Resolved by `AiModelCatalogue`
  /// rather than here, so retiring a model is a change in one file.
  final String? modelId;

  const AiSelection({
    required this.provider,
    this.apiKey,
    this.endpoint,
    this.modelId,
  });
}

/// What a probe established about one capability of one destination.
///
/// More than a bool, because "we asked and it cannot" and "we never got an
/// answer" call for different words in front of the user, and collapsing them
/// would make a sleeping server read as a broken model.
enum AiCapability {
  /// The endpoint answered with a parseable tool call carrying at least one
  /// item. The only state that opens a capability up.
  passed,

  /// The endpoint answered, and the answer was not usable — refused the
  /// request, would not call the tool, or reported nothing at all in a
  /// picture of food. Will not change on its own.
  failed,

  /// The model reached the cap on its reply before it answered (#1723).
  ///
  /// As inconclusive as [unknown], and opens nothing up. It is a value of its
  /// own because the advice differs: the server is awake, so trying again does
  /// not help and another model might. A build that does not know it reads it
  /// as [unknown].
  cutOff,

  /// Nothing conclusive. Never probed, or probed and the answer said more
  /// about the network than about the model.
  ///
  /// **The default in every ambiguous case**, on purpose: recording a
  /// verdict that cannot be justified is worse than recording none, because
  /// a wrong `failed` hides a working camera and a wrong `passed` offers a
  /// dead end.
  unknown,
}

/// What the last probe found for a destination.
///
/// Stored per `(endpoint, model)` by construction rather than by carrying a
/// composite key: [AiCredentialStorage.writeEndpoint] and
/// [AiCredentialStorage.writeModel] each discard it when their value changes,
/// so a stored record can only ever describe the pair currently configured.
class AiEndpointProbe {
  /// Whether a meal line came back as usable items.
  final AiCapability text;

  /// Whether a photograph did. This is the one that gates a camera.
  final AiCapability photo;

  /// Whether a check has ever actually run against this destination.
  ///
  /// **A fact about history, where [text] and [photo] are facts about
  /// knowledge.** #850 is what happens when the two are collapsed: both legs
  /// of a probe ran to their timeout, both capabilities stayed
  /// [AiCapability.unknown] — correctly, because a timeout earns no verdict —
  /// and the dialog then told a user who had just waited four minutes that
  /// the check had never happened.
  ///
  /// Set by [AiEndpointProber.probe] and by nothing else. A use-time
  /// retraction learns something about the model without a setup check having
  /// run, so it leaves this alone and the merge in `_writeProbe` keeps
  /// whatever was already recorded.
  final bool checked;

  const AiEndpointProbe({
    required this.text,
    required this.photo,
    this.checked = false,
  });

  static const unknown = AiEndpointProbe(
    text: AiCapability.unknown,
    photo: AiCapability.unknown,
  );

  /// A check that ran and established nothing — the #850 state.
  static const nothingLearned = AiEndpointProbe(
    text: AiCapability.unknown,
    photo: AiCapability.unknown,
    checked: true,
  );

  /// `text` and `photo` as one character each — `p`, `f`, `l` for a reply that
  /// hit its length limit, or absent as `-` —
  /// followed by `c` if a check has run, or `-` if none has.
  ///
  /// A fixed three-character form rather than JSON. This is a *storage format*
  /// like [AiProvider] is, so it is worth being explicit that widening it
  /// later means handling what an older build wrote; positions with a
  /// documented alphabet make that obvious, where a JSON blob invites fields
  /// to be added as though nothing were reading the old ones. [decode] still
  /// reads the two-character form #850 widened, which is the exercise this
  /// comment was promising.
  String encode() => '${_code(text)}${_code(photo)}${checked ? 'c' : '-'}';

  static String _code(AiCapability capability) => switch (capability) {
    AiCapability.passed => 'p',
    AiCapability.failed => 'f',
    AiCapability.cutOff => 'l',
    AiCapability.unknown => '-',
  };

  /// Anything unrecognised reads as [unknown] rather than raising. A keystore
  /// value the app cannot parse is not worth failing a settings screen over,
  /// and the safe reading of "I do not know what this says" is "I do not
  /// know what this endpoint can do".
  static AiEndpointProbe decode(String? value) {
    if (value == null) return unknown;
    // Two characters is what every build before #850 wrote, and those builds
    // only wrote at all once something conclusive had been established — so
    // the record existing *is* the run. Reading it back as unchecked would
    // demote a real check to "nobody has asked" on the upgrade.
    if (value.length == 2) {
      final text = _capability(value[0]);
      final photo = _capability(value[1]);
      return AiEndpointProbe(
        text: text,
        photo: photo,
        checked: text != AiCapability.unknown || photo != AiCapability.unknown,
      );
    }
    if (value.length != 3) return unknown;
    // Strict where the first two positions are lenient. `'ppp'` is not this
    // format, and reading it as two passes would offer a camera on the
    // strength of a value nothing here wrote.
    final checked = switch (value[2]) {
      'c' => true,
      '-' => false,
      _ => null,
    };
    if (checked == null) return unknown;
    return AiEndpointProbe(
      text: _capability(value[0]),
      photo: _capability(value[1]),
      checked: checked,
    );
  }

  static AiCapability _capability(String code) => switch (code) {
    'p' => AiCapability.passed,
    'f' => AiCapability.failed,
    'l' => AiCapability.cutOff,
    _ => AiCapability.unknown,
  };
}

/// What a row needs to describe the feature without opening it: who would
/// answer, whether a credential exists for them, and whether the user
/// currently wants it used.
///
/// Deliberately carries no key. Three screens show this and none of them
/// sends a request, so the credential is read to test its existence and
/// dropped — the same thing [AiCredentialStorage.hasApiKey] has always done,
/// kept that way now that the read is shared.
class AiAssistSummary {
  /// Null when the stored provider name is one this build does not know, so
  /// a row can report the feature unavailable without naming a company that
  /// was never chosen. #753.
  final AiProvider? provider;

  /// Whether this provider has what it needs — a key for the hosted three, an
  /// address for a server the user runs. Named for the question rather than
  /// for one provider's answer to it. #755.
  final bool configured;

  /// False whenever [configured] is false, so a caller never has to check
  /// both.
  final bool enabled;

  /// The address, for the one provider whose destination has no brand name to
  /// print. #736 settled that this row must name where the data goes, and for
  /// a server the user runs the only honest answer is the host they typed.
  final String? endpoint;

  const AiAssistSummary({
    required this.provider,
    required this.configured,
    required this.enabled,
    this.endpoint,
  });
}

/// Holds the user's own model-provider API keys, which one is in use, and
/// whether they currently want it used.
///
/// The keys are credentials the project never sees, never proxies and never
/// pays for, so they live in the platform keystore rather than Hive or
/// preferences — reusing the hardened options on
/// [SecureAppStorageProvider.secureAppStorage], including `resetOnError:
/// false`, so a keystore hiccup cannot silently wipe them.
///
/// **A slot per provider, not one slot reassigned.** Switching provider is
/// the same act [setEnabled] already exists to make cheap: pausing and then
/// hunting for an API key again is friction worth engineering around, and
/// comparing two providers — the whole reason to offer a second one — means
/// switching repeatedly. The cost is accepted knowingly: the app now holds
/// two billing credentials at rest instead of one, in the same hardened
/// store, but a larger prize inside it.
///
/// The active provider and the enabled flag are stored beside the keys
/// rather than in `ConfigDBO`. Neither is a secret, but keeping all of it in
/// one place means they cannot disagree: there is no state where the app
/// believes the feature is on while the credential it would actually use has
/// been cleared, and no state where it points at a provider whose slot was
/// emptied by something that did not update the pointer. It also avoids a
/// Hive schema migration for a bool and a string.
class AiCredentialStorage {
  /// The single tag every key used before providers existed. Still read as
  /// the Anthropic slot's fallback — see [readApiKey] — so an existing
  /// install is bit-for-bit untouched until the user does something.
  static const _legacyApiKeyTag = 'AiApiKeyTag';

  static const _enabledTag = 'AiAssistEnabledTag';
  static const _termsAcceptedTag = 'AiTermsAcceptedTag';

  /// The agreement was given over the paragraph that names **Google** — the
  /// one an own-server address at Google's Gemini API shows (#1257).
  ///
  /// Separate from [_termsAcceptedTag] because that one can predate it. An
  /// install that saved Google's address under an older build agreed to
  /// "a server you run … No third party receives it", and the read-side
  /// completion of that stored address is what first makes it reach Google.
  /// A yes to a paragraph that named nobody is not a yes to Google.
  static const _googleTermsAcceptedTag = 'AiGoogleTermsAcceptedTag';

  /// Where the user agreed to send activities they describe (#1757), in a
  /// slot per provider.
  ///
  /// Not covered by [_termsAcceptedTag]: that agreement was given over a
  /// screen about meals. The value names the destination, so a yes for one
  /// server is no yes for the next.
  static const _activityTermsTag = 'AiActivityTermsTag';
  static const _providerTag = 'AiProviderTag';
  static const _modelTag = 'AiModelTag';

  /// Where [AiProvider.ownServer] points. Slot-shaped like the others for
  /// consistency, though only one provider will ever hold one.
  static const _endpointTag = 'AiEndpointTag';

  /// What a setup-time probe found this destination could do (#735).
  static const _probeTag = 'AiProbeTag';

  /// Whether the user has hidden the AI features altogether (#1518).
  static const _hiddenTag = 'AiAssistHiddenTag';

  /// The last value [isHidden] read or [setHidden] wrote, so a screen can lay
  /// out its first frame without waiting on the keystore; see
  /// [hiddenIfKnown].
  bool? _hidden;

  static String _slotTag(AiProvider provider) =>
      '$_legacyApiKeyTag.${provider.name}';

  static String _modelSlotTag(AiProvider provider) =>
      '$_modelTag.${provider.name}';

  static String _endpointSlotTag(AiProvider provider) =>
      '$_endpointTag.${provider.name}';

  static String _probeSlotTag(AiProvider provider) =>
      '$_probeTag.${provider.name}';

  static String _activityTermsSlotTag(AiProvider provider) =>
      '$_activityTermsTag.${provider.name}';

  final FlutterSecureStorage _storage;
  final _probeConfigurationLock = Lock();

  AiCredentialStorage([FlutterSecureStorage? storage])
    : _storage = storage ?? SecureAppStorageProvider.secureAppStorage;

  /// Which provider the AI features currently use, or **null when the stored
  /// name is one this build does not know** — see [AiProvider.fromTag].
  ///
  /// Null is not "none selected". It is "a selection this build cannot
  /// honour", and every read below treats it as unusable rather than
  /// substituting a default.
  Future<AiProvider?> activeProvider() async =>
      AiProvider.fromTag(await _storage.read(key: _providerTag));

  /// Points the AI features at [provider].
  ///
  /// Selecting one with no key stored is allowed, and the feature simply
  /// goes quietly unavailable — the camera action hides itself and the text
  /// path falls back to the deterministic parser, which is the state
  /// `MealPhotoUnavailable` already describes and already handles. Gating
  /// the choice to providers that hold a key would make the state
  /// unrepresentable rather than merely handled, but it collapses "switch
  /// provider" and "enter a key" into one action to prevent something that
  /// is not a fault.
  Future<void> setActiveProvider(AiProvider provider) =>
      _storage.write(key: _providerTag, value: provider.name);

  /// The stored name **exactly as it is held** — including one this build does
  /// not know, and including nothing at all.
  ///
  /// [activeProvider] answers the question the app asks at runtime, and to do
  /// that it folds both of those onto values it can act on: nothing stored
  /// reads as Anthropic, an unrecognised name reads as null (see
  /// [AiProvider.fromTag]). Neither folded answer can be written back, so a
  /// caller that means to put the selection back exactly where it found it
  /// cannot go through the enum. #848.
  Future<String?> readActiveProviderTag() => _storage.read(key: _providerTag);

  /// Puts back what [readActiveProviderTag] returned.
  ///
  /// Null **deletes** rather than writing a default. An install that has never
  /// chosen a provider is a different state from one that chose Anthropic —
  /// the first is every install that predates providers existing, and it is
  /// valid precisely because nothing was ever written to it — and undoing a
  /// change nobody confirmed must not be what turns the one into the other.
  Future<void> restoreActiveProviderTag(String? tag) => tag == null
      ? _storage.delete(key: _providerTag)
      : _storage.write(key: _providerTag, value: tag);

  /// Resolves the active provider **once** and answers everything that hangs
  /// off it, for the callers that want more than one of these values.
  ///
  /// The public getters are each other's dependencies — [isEnabled] begins by
  /// calling [hasApiKey], which resolves [activeProvider] before it can name a
  /// slot — so asking all three separately resolved the provider three times
  /// and re-read the key slot twice, for 6-8 platform-channel round trips
  /// against four distinct keys. Nothing was wrong with any answer; the cost
  /// was simply invisible from the call site, because each method reads like
  /// one lookup. #730.
  ///
  /// Not fixable by running the three concurrently: they are not independent,
  /// so overlapping them hides the duplicate reads rather than removing them.
  /// A null provider short-circuits the whole thing: there is no slot to read
  /// a key from, so there is nothing to enable. #753.
  ///
  /// Naming a [provider] skips the resolution and answers about that one
  /// instead. The pause flag is not per provider, so it still applies.
  Future<
    ({
      AiProvider? provider,
      String? apiKey,
      String? endpoint,
      String? modelId,
      bool enabled,
    })
  >
  _readState({AiProvider? provider}) async {
    provider ??= await activeProvider();
    if (provider == null) {
      return (
        provider: null,
        apiKey: null,
        endpoint: null,
        modelId: null,
        enabled: false,
      );
    }
    final target = provider;
    // **Read as one act, because it is written as one act.** Each line below
    // is a platform-channel round trip, and `writeOwnServerConfiguration`
    // commits an endpoint and a model together under this same lock — so
    // without it a save landing between two of these reads hands back
    // `(endpoint A, model B)`, a pair the user never configured and no
    // machine was ever asked about. That is not a verdict written against the
    // wrong destination, which the conditional writes already catch; it is a
    // *request sent* to one, and by then the photograph has left. #813.
    //
    // Nothing reachable from in here may take the lock again — it is not
    // reentrant. These are all plain reads, and `activeProvider` is resolved
    // above rather than inside.
    return _probeConfigurationLock.synchronized(() async {
      final apiKey = await readApiKey(provider: target);
      final endpoint = await readEndpoint(provider: target);
      // Read here rather than only in `readSelection`, because usability now
      // depends on it for one provider. That call gets no more expensive — it
      // was reading the model separately anyway — and a summary costs one
      // more round trip than it did, which is the price of the row and the
      // request agreeing about whether this provider can answer.
      final modelId = await readModel(provider: target);
      // The invariant, stated here once: the flag alone never means "on" — a
      // provider that is not usable is off whatever the tag says, and so is
      // one the user has not agreed to send anything to, and so is every
      // provider while the user has hidden the feature (#1518).
      //
      // The agreement belongs in this expression rather than only in the
      // dialog that asks for it. A credential reaching storage without one is
      // not reachable through that dialog, but "not reachable through the UI"
      // is a weaker promise than the one #836 makes, and this is the layer
      // that owns the state the promise is about.
      final enabled =
          _isUsable(
            target,
            apiKey: apiKey,
            endpoint: endpoint,
            modelId: modelId,
          ) &&
          await _storage.read(key: _termsAcceptedTag) == 'true' &&
          await _googleTermsHold(target, endpoint) &&
          await _storage.read(key: _enabledTag) != 'false' &&
          await _storage.read(key: _hiddenTag) != 'true';
      return (
        provider: target,
        apiKey: apiKey,
        endpoint: endpoint,
        modelId: modelId,
        enabled: enabled,
      );
    });
  }

  /// The route every OpenAI-compatible runtime answers on. Fixed by the
  /// protocol this provider is named for, not chosen by the app.
  static const _chatCompletionsPath = '/v1$_chatCompletionsSuffix';

  /// What [endpoint] will actually be requested as, or **null when what was
  /// typed cannot be requested at all**.
  ///
  /// Public so the dialog validates against exactly what the store accepts,
  /// rather than keeping a second opinion about what a usable address is.
  ///
  /// **Rejects** anything without an `http`/`https` scheme and a host. A bare
  /// `192.168.1.5:11434` is the form Ollama's own documentation shows and is
  /// not a URL: `Uri.parse` throws on it, and that landed as a
  /// `FormatException` inside the request builder, where the use case's
  /// catch-all swallowed it — so the row said the feature was on while every
  /// meal quietly went to the parser instead. The scheme is deliberately
  /// **not** guessed on the user's behalf: the disclosure derives its
  /// encryption clause from it (#736), and picking plaintext for someone is
  /// the one thing that sentence must never say without them having said it.
  ///
  /// **Completes** a base address to the chat route. Ollama, llama.cpp, vLLM
  /// and LM Studio all answer at [_chatCompletionsPath] and 404 at the root,
  /// and a base URL plus a fixed route is the OpenAI-compatible contract
  /// itself — so this is the protocol rather than a guess about it, which is
  /// what separates it from the scheme above. The field's own hint is a base
  /// address, and it has to work. A path the user typed is kept as typed.
  ///
  /// **The model-list route names a base too.** `…/v1/models` is the URL these
  /// runtimes print in their own docs and the one a user checking their server
  /// is alive has in the clipboard, so it is an easy thing to paste into a
  /// field asking for an address — and it is not a chat route. Left as typed
  /// it was stored as the destination every meal request would be POSTed to,
  /// and #757's Load models then appended a second `/models` to it and asked
  /// `…/v1/models/models`. Both halves of that come from the same wrong
  /// premise, and both are fixed by reading the segment for what it is: the
  /// list route, sitting on the base this address really names.
  static Uri? resolveEndpoint(String endpoint) {
    final uri = Uri.tryParse(endpoint.trim());
    if (uri == null) return null;
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    if (uri.host.isEmpty) return null;

    final typed = uri.path.endsWith('/')
        ? uri.path.substring(0, uri.path.length - 1)
        : uri.path;
    // Safe to strip before anything else looks at the path: `/models` is
    // fixed by the protocol as the list route, so no OpenAI-compatible server
    // serves chat on a path ending in it.
    final path = typed.endsWith(_modelsSuffix)
        ? typed.substring(0, typed.length - _modelsSuffix.length)
        : typed;
    if (path.isEmpty) return uri.replace(path: _chatCompletionsPath);
    // `http://host:11434/v1` is what LM Studio prints and what the OpenAI
    // SDKs call the base URL, so it is a base rather than a route.
    if (path.endsWith('/v1')) {
      return uri.replace(path: '$path/chat/completions');
    }
    // Google documents its OpenAI-compatible base as `…/v1beta/openai/`, so
    // that is what a Gemini user pastes, and left as typed every meal was
    // POSTed to the base (#1257). Read as a base on that host only: on a
    // server the user runs, a path ending in `/openai` is still theirs.
    if (isGeminiEndpoint(uri) && path.endsWith('/openai')) {
      return uri.replace(path: '$path$_chatCompletionsSuffix');
    }
    return uri.replace(path: path);
  }

  /// The suffix [resolveEndpoint] completes a base address to.
  static const _chatCompletionsSuffix = '/chat/completions';

  /// The other half of the OpenAI-compatible pair, and the segment
  /// [resolveEndpoint] reads as naming a base rather than a route.
  static const _modelsSuffix = '/models';

  /// Where to ask [endpoint] what models it serves, or null when what was
  /// typed cannot be requested at all.
  ///
  /// Derived from [resolveEndpoint] rather than resolved a second time, so the
  /// two routes can never disagree about what the user typed. Whatever
  /// completion, trimming or pass-through that function applied has already
  /// happened; this only swaps the last segment of the OpenAI-compatible pair.
  ///
  /// `/v1/models` is fixed by the protocol in the same way `/v1/chat/
  /// completions` is — Ollama, LM Studio, llama.cpp and vLLM all answer on
  /// it — so this is the contract rather than a guess about it.
  ///
  /// An address whose path is neither the chat route nor a base gets `/models`
  /// appended. That is a best effort over something already unusual, and the
  /// worst case is the same 404 the user would get from typing it themselves —
  /// reported as `AiModelListFailure.rejected`, which says the server answered
  /// with something else rather than that it could not be reached.
  static Uri? resolveModelsEndpoint(String endpoint) {
    final chat = resolveEndpoint(endpoint);
    if (chat == null) return null;
    final path = chat.path;
    return chat.replace(
      path: path.endsWith(_chatCompletionsSuffix)
          ? '${path.substring(0, path.length - _chatCompletionsSuffix.length)}'
                '$_modelsSuffix'
          : '$path$_modelsSuffix',
    );
  }

  /// The part of [endpoint] that names the destination, and **nothing else** —
  /// or null when there is no host in it to name.
  ///
  /// Host and port, deliberately not `Uri.authority`. Authority carries
  /// `userInfo`, so a reverse-proxied server entered as
  /// `http://ollama:hunter2@192.168.1.5:11434` printed the password: in the
  /// disclosure paragraph the user is agreeing to, and on the settings row,
  /// in an app that masks the API key precisely so a stored credential is not
  /// readable off a screen someone else can see. Naming where the data goes
  /// never needed the credential that gets it in.
  ///
  /// The path is dropped too. `/v1/chat/completions` is on every one of these
  /// addresses and distinguishes none of them, and the row and the disclosure
  /// exist to be read at a glance.
  ///
  /// Null rather than a best effort when nothing parses: a caller showing
  /// this is naming a destination, and text that is not yet an address names
  /// none — echoing it back is how a half-typed credential would reach the
  /// screen anyway.
  ///
  /// **An IPv6 literal is bracketed once a port is shown.** `Uri.host` hands
  /// back `2001:db8::1` with the brackets stripped, so pasting a port onto it
  /// produced `2001:db8::1:11434` — an address a reader cannot separate into
  /// host and port and cannot type back in. This is not a hypothetical shape
  /// in a dual-stack home network: #758 measured `example-server.home.arpa`
  /// resolving to a ULA `fd00:1234:5678:…` alongside a private v4, and the
  /// plaintext guard deliberately accepts whichever private answer it finds,
  /// v6 included. A string whose whole job is to name the destination at the
  /// moment the user decides whether to send a photograph fails at it if the
  /// address cannot be read back.
  ///
  /// Bracketed **only** when there is a port, because that is the only case
  /// that is ambiguous — the brackets exist in a URI to separate the address
  /// from the port colon, and with no port there is nothing to separate. A
  /// bare `fd00:1234:5678::22` reads better in a sentence than a bracketed one.
  ///
  /// Not `Uri.authority`, which brackets correctly and would have been the
  /// short way to fix this: it also carries the `userInfo` this function
  /// exists to strip.
  static String? displayHost(String endpoint) {
    final uri = Uri.tryParse(endpoint.trim());
    if (uri == null || uri.host.isEmpty) return null;
    // `Uri` canonicalizes an explicitly typed scheme-default port (`:80` for
    // http, `:443` for https), so `hasPort` is false and the redundant port is
    // omitted here too. Non-default ports remain explicit.
    if (!uri.hasPort) return uri.host;
    // A registered name can never contain a colon, so this identifies an
    // IPv6 literal without a second parse of it.
    final host = uri.host.contains(':') ? '[${uri.host}]' : uri.host;
    return '$host:${uri.port}';
  }

  /// Whether [a] and [b] reach the same server: the same host on the same
  /// port, whatever the route.
  ///
  /// What a key stored for this provider is bound to. It was typed for one
  /// server, and handing it to another — a request for the model list, a
  /// setup check, a meal — sends someone's credential to a machine it was
  /// never meant for (#1257). Unparseable means "not the same", so the doubt
  /// falls on the side of withholding the key. Hosts are compared by
  /// [canonicalHost], so the absolute form of a name is the same server.
  static bool sameServer(String a, String b) {
    final x = Uri.tryParse(a.trim());
    final y = Uri.tryParse(b.trim());
    if (x == null || y == null || x.host.isEmpty) return false;
    return canonicalHost(x) == canonicalHost(y) && x.port == y.port;
  }

  /// [provider]'s stored key, but only while [endpoint] names the server it
  /// was stored with; null for any other address.
  ///
  /// **One read under the configuration lock**, as [_readState] is. Read as
  /// two calls, a save landing between them paired one server's address with
  /// the next server's key, and the model-list request then carried that key
  /// to the first server. [writeApiKey] takes the same lock, so neither half
  /// of a save can land inside this.
  Future<String?> apiKeyForServer(
    String endpoint, {
    required AiProvider provider,
  }) => _probeConfigurationLock.synchronized(() async {
    final stored = await readEndpoint(provider: provider);
    if (stored == null || !sameServer(stored, endpoint)) return null;
    return readApiKey(provider: provider);
  });

  /// Whether [provider] has what it needs to be used at all.
  ///
  /// The generalisation #755 exists for. The rule was never really about
  /// keys — it is *a provider that is not usable is off whatever the flag
  /// says* — and what makes one usable differs: a key for the three hosted
  /// ones, an **address** for a server the user runs, whose key is optional
  /// and usually absent.
  ///
  /// Exhaustive on purpose. A fifth provider must answer this question
  /// deliberately rather than inherit "has a key" by default.
  static bool _isUsable(
    AiProvider provider, {
    required String? apiKey,
    required String? endpoint,
    required String? modelId,
  }) => switch (provider) {
    AiProvider.anthropic ||
    AiProvider.openrouter ||
    AiProvider.openai => apiKey != null,
    // **And the model**, which is where #738's "the model is part of what
    // configured means here" is finally enforced rather than asserted. The
    // three hosted providers fall back to a curated default; this one has no
    // list, so a missing id leaves the request builder with nothing to name
    // and it throws — silently, one layer below anything the user can see.
    AiProvider.ownServer =>
      endpoint != null && resolveEndpoint(endpoint) != null && modelId != null,
  };

  /// Where [AiProvider.ownServer] points, or null when nothing is stored.
  Future<String?> readEndpoint({AiProvider? provider}) async {
    final target = await _target(provider);
    if (target == null) return null;
    final value = await _storage.read(key: _endpointSlotTag(target));
    if (value == null || value.isEmpty) return null;
    return _completeStoredGemini(value);
  }

  /// [value] as stored, except a Gemini base saved before #1257 taught
  /// [resolveEndpoint] to complete it.
  ///
  /// Those installs hold `…/v1beta/openai`, which every meal was POSTed to.
  /// Completed on read rather than rewritten in storage: [readEndpoint] runs
  /// inside the configuration lock, which is not reentrant, and a rewrite
  /// through [_writeEndpointLocked] would read as a new address and forget the
  /// model and the setup check. Every reader goes through here — the request,
  /// the row, the probe identity check — so they all see the one form, and
  /// the next save stores it.
  ///
  /// Gemini only, like the rule it mirrors: anything else is returned exactly
  /// as it was stored.
  static String _completeStoredGemini(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null || !isGeminiEndpoint(uri)) return value;
    return resolveEndpoint(value)?.toString() ?? value;
  }

  /// Points [provider] at [endpoint] with [model], **as one act**, and
  /// reports whether anything actually changed.
  ///
  /// An address and a model are one configuration for this provider rather
  /// than two settings that happen to sit together: neither is usable without
  /// the other ([_isUsable]), and writing a *changed* address deliberately
  /// forgets the stored model (#738). That makes the order load-bearing —
  /// model last, or it is wiped by the address it belongs to — and until this
  /// existed the order lived in the settings dialog, one caller away from
  /// somebody writing them the other way round and watching the model
  /// disappear.
  ///
  /// **Both or neither.** A pair that cannot be stored is refused here rather
  /// than half-written; the dialog checks the same two things first so it can
  /// name the field at fault, and this is the floor under that, not the
  /// message.
  ///
  /// **Nothing is written when nothing differs.** Supplying an address is how
  /// a user asks for the feature ([writeEndpoint] sets the flag), so an
  /// unconditional write would silently resume a provider they had just
  /// paused. The comparison is against the **resolved** form, because what
  /// they typed is a base and what is stored carries the chat route.
  Future<bool> writeOwnServerConfiguration({
    required String endpoint,
    required String model,
    AiProvider? provider,
  }) async {
    final target = await _target(provider);
    if (target == null) return false;

    final resolved = resolveEndpoint(endpoint);
    final trimmedModel = model.trim();
    if (resolved == null || trimmedModel.isEmpty) return false;

    // **One critical section for the pair.** Taking the lock once per write
    // let two overlapping saves interleave — endpoint A, endpoint B, model B,
    // model A — and land a server paired with another save's model. Worse
    // here than the general case: `_writeEndpointLocked` clears the model
    // when the address changes, so the older save's model write is what
    // repopulates it, and the identity check then reads that pair as the
    // configuration a verdict belongs to.
    //
    // The reads are inside too. Comparing outside and writing inside would
    // decide "unchanged" against a state another save could replace before
    // the write.
    return _probeConfigurationLock.synchronized(() async {
      var changed = false;
      if (resolved.toString() != await readEndpoint(provider: target)) {
        await _writeEndpointLocked(resolved.toString(), target);
        changed = true;
      }
      if (trimmedModel != await readModel(provider: target)) {
        await _writeModelLocked(trimmedModel, target);
        changed = true;
      }
      return changed;
    });
  }

  /// Points [provider] at [endpoint], and **forgets the stored model when the
  /// address changes**.
  ///
  /// The primitive under [writeOwnServerConfiguration], which is what a
  /// caller configuring this provider should reach for — this one on its own
  /// leaves it unusable until a model follows.
  ///
  /// A model id is a statement about a server: `llama3.2:8b` means something
  /// only relative to the machine answering, and this provider has no curated
  /// list to fall back to when the id names nothing there. Keeping it would
  /// carry a claim that is no longer known to be true into the next request —
  /// the same reason #688 refused to let an unknown provider tag keep meaning
  /// Anthropic.
  ///
  /// Per-endpoint model slots were the consistent-looking alternative and were
  /// refused: they accumulate one keystore entry per address the user ever
  /// typed, kept forever, which is a durable record of every machine on their
  /// network. #738.
  Future<void> writeEndpoint(String endpoint, {AiProvider? provider}) async {
    final target = await _target(provider);
    if (target == null) return;
    final trimmed = endpoint.trim();
    if (trimmed.isEmpty) {
      await clear(provider: target);
      return;
    }

    // Refused rather than stored, because the write below also turns the
    // feature on — keeping an address that can never be requested would leave
    // the flag set over a provider that cannot answer, which is the state
    // this class exists to make unrepresentable. The dialog checks the same
    // function first and says why; this is the floor under it, not the
    // message.
    final resolved = resolveEndpoint(trimmed);
    if (resolved == null) return;
    // Stored as it will be requested. The row and the dialog then show the
    // address the app will really use, which is the point of naming a
    // destination at all.
    final value = resolved.toString();

    await _probeConfigurationLock.synchronized(
      () => _writeEndpointLocked(value, target),
    );
  }

  /// [writeEndpoint]'s write, without taking the lock.
  ///
  /// Split out so [writeOwnServerConfiguration] can put the endpoint and the
  /// model in **one** critical section. Two overlapping saves that each took
  /// the lock twice could interleave as endpoint A, endpoint B, model B,
  /// model A — leaving one server paired with another save's model, which is
  /// the row-and-store-disagree failure this class exists to prevent. Raised
  /// by Copilot on #800.
  ///
  /// The lock is not reentrant, so nothing in here may call a method that
  /// takes it. That rules out `clear`, which is why the empty-address branch
  /// stays with the caller.
  Future<void> _writeEndpointLocked(String value, AiProvider target) async {
    final stored = await _storage.read(key: _endpointSlotTag(target));
    // Compared in the form it is read in, so storing the completed form of a
    // Gemini base saved before #1257 is not mistaken for a new address.
    final previous = stored == null ? null : _completeStoredGemini(stored);
    if (previous != value) {
      await _storage.delete(key: _modelSlotTag(target));
      // And what the probe found, for the same reason and one step further:
      // "photos work here" was a fact about a machine, and this is a
      // different machine. #779.
      await _storage.delete(key: _probeSlotTag(target));
    }
    // And the key, when the address names another machine. It is the
    // credential for the server it was typed for — a Gemini key is Google's —
    // and kept, every meal would carry it as a bearer to whatever answers at
    // the new address (#1257). A changed route on the same host and port is
    // the same server and keeps it.
    if (previous != null && !sameServer(previous, value)) {
      await _storage.delete(key: _slotTag(target));
    }
    await _storage.write(key: _endpointSlotTag(target), value: value);

    // Same reasoning as `writeApiKey`: supplying the thing that makes the
    // provider usable is the user asking for the feature.
    await _storage.write(key: _enabledTag, value: 'true');
  }

  /// The provider these per-provider methods should act on: the one named,
  /// or the active one — and **null when the active one is a name this build
  /// does not know**.
  ///
  /// Every read below then answers "nothing" rather than substituting a
  /// default, which is the whole point of #753: an unknown selection must not
  /// resolve to somebody. The writes answer nothing too, and that path is
  /// unreachable in practice — choosing a provider in the dialog passes one
  /// explicitly and clears the unknown state on the way.
  Future<AiProvider?> _target(AiProvider? provider) async =>
      provider ?? await activeProvider();

  /// What a row shows for the feature, in one read of the store.
  Future<AiAssistSummary> readSummary() async {
    final state = await _readState();
    final provider = state.provider;
    return AiAssistSummary(
      provider: provider,
      configured:
          provider != null &&
          _isUsable(
            provider,
            apiKey: state.apiKey,
            endpoint: state.endpoint,
            modelId: state.modelId,
          ),
      enabled: state.enabled,
      endpoint: state.endpoint,
    );
  }

  /// What the AI features should do right now, or null when they should do
  /// nothing — the feature is off, or the active provider has no key.
  ///
  /// One method rather than three calls at each site: both use cases used to
  /// ask `isEnabled()` then `readApiKey()`, and adding a provider and a model
  /// would have made that four questions asked separately in two places.
  Future<AiSelection?> readSelection() async =>
      _selectionFrom(await _readState());

  /// The same question asked about a **named** provider rather than whichever
  /// one is selected right now.
  ///
  /// For work that outlives the moment it was started: the setup check runs
  /// for about 66 seconds against a dialog whose provider selector stays
  /// live, and it is a check of the configuration it was started for. Asking
  /// [readSelection] instead made a two-tap switch during the run silently
  /// cancel it — the check would read back a provider nobody had asked it
  /// about and conclude there was nothing to do. #780.
  ///
  /// The pause flag is shared, so pausing still answers null here: pause
  /// means nothing is sent, and a check is a request like any other.
  Future<AiSelection?> selectionFor(AiProvider provider) async =>
      _selectionFrom(await _readState(provider: provider));

  AiSelection? _selectionFrom(
    ({
      AiProvider? provider,
      String? apiKey,
      String? endpoint,
      String? modelId,
      bool enabled,
    })
    state,
  ) {
    if (!state.enabled) return null;
    final provider = state.provider;
    // Implied by `enabled`, which is false without a usable provider. Stated
    // so the types carry it too. The **key** is no longer implied: a server
    // the user runs is usable without one.
    if (provider == null) return null;
    return AiSelection(
      provider: provider,
      apiKey: state.apiKey,
      endpoint: state.endpoint,
      modelId: state.modelId,
    );
  }

  /// Which model [provider] should use, or null for its default.
  ///
  /// Kept here rather than in `ConfigDBO` for the same reason as the provider
  /// tag: it is meaningless apart from the provider it belongs to, and one
  /// store means one place where the three can disagree instead of two. It
  /// is deliberately *not* validated on read — [AiModelCatalogue.resolve]
  /// decides what an unknown id means, so retiring a model is a change in
  /// one file rather than a migration here.
  Future<String?> readModel({AiProvider? provider}) async {
    final target = await _target(provider);
    if (target == null) return null;
    final value = await _storage.read(key: _modelSlotTag(target));
    return (value == null || value.isEmpty) ? null : value;
  }

  /// Stores the model, and **forgets what the probe found when the model
  /// changes**.
  ///
  /// The mirror of the rule in [writeEndpoint], and the other half of what
  /// makes a probe result a fact about `(endpoint, model)` rather than about
  /// an address. Without it, pulling a text-only model under the same tag
  /// leaves a camera that passed once and now fails on every photograph —
  /// the resurrection trap #688 closed, reopened under a different key.
  Future<void> writeModel(String modelId, {AiProvider? provider}) async {
    final target = await _target(provider);
    if (target == null) return;

    await _probeConfigurationLock.synchronized(
      () => _writeModelLocked(modelId, target),
    );
  }

  /// [writeModel]'s write, without taking the lock. See
  /// [_writeEndpointLocked] for why the pair needs one.
  Future<void> _writeModelLocked(String modelId, AiProvider target) async {
    final previous = await _storage.read(key: _modelSlotTag(target));
    if (previous != modelId) {
      await _storage.delete(key: _probeSlotTag(target));
    }
    await _storage.write(key: _modelSlotTag(target), value: modelId);
  }

  /// What the last probe found for [provider], or [AiEndpointProbe.unknown]
  /// when none has run against this `(endpoint, model)` pair.
  ///
  /// Never throws on a value it cannot read. A corrupt or unrecognised record
  /// reads as unknown, which is the same conservative direction as everything
  /// else here: an unproven capability is not offered.
  Future<AiEndpointProbe> readProbe({AiProvider? provider}) async {
    final target = await _target(provider);
    if (target == null) return AiEndpointProbe.unknown;
    return (await _storedProbe(target)).probe;
  }

  /// Appended to a verdict recorded against Google's Gemini host by a build
  /// that asks it the way #1257 does.
  ///
  /// Before #1257 the check reached Gemini with `tool_choice: "required"` and,
  /// from Google's documented base, at the base rather than the chat route.
  /// A `failed` from then is a fact about those requests, not about the
  /// model, and the camera stays hidden on it. A verdict without this mark on
  /// that host is from then.
  static const _geminiProbeMark = 'g';

  /// The same for Mistral's hosted API and #1723: before it, a reply was cut
  /// off at 1024 tokens, thinking included, and one cut off that way was
  /// recorded as `failed`.
  static const _mistralProbeMark = 'm';

  /// The mark a verdict against [endpoint] carries, or null for a destination
  /// whose request never changed under its verdicts.
  static String? _probeMarkFor(Uri endpoint) {
    if (isGeminiEndpoint(endpoint)) return _geminiProbeMark;
    if (isMistralEndpoint(endpoint)) return _mistralProbeMark;
    return null;
  }

  /// The verdict stored for [target], and the mark a new one there carries.
  ///
  /// Where there is a mark, an unmarked verdict keeps its passes — the new
  /// request only insists harder on the tool call, or leaves more room for it —
  /// and reads its failures as not yet known, so the next check decides them.
  /// Every other destination is read exactly as before: nothing here can
  /// discount a verdict they hold.
  Future<({AiEndpointProbe probe, String? mark})> _storedProbe(
    AiProvider target,
  ) async {
    final raw = await _storage.read(key: _probeSlotTag(target));
    final endpoint = target == AiProvider.ownServer
        ? await readEndpoint(provider: target)
        : null;
    final uri = endpoint == null ? null : Uri.tryParse(endpoint);
    final mark = uri == null ? null : _probeMarkFor(uri);
    if (mark == null) {
      return (probe: AiEndpointProbe.decode(raw), mark: null);
    }
    if (raw != null && raw.endsWith(mark)) {
      return (
        probe: AiEndpointProbe.decode(raw.substring(0, raw.length - 1)),
        mark: mark,
      );
    }
    final old = AiEndpointProbe.decode(raw);
    AiCapability kept(AiCapability c) =>
        c == AiCapability.failed ? AiCapability.unknown : c;
    return (
      probe: AiEndpointProbe(
        text: kept(old.text),
        photo: kept(old.photo),
        checked: old.checked,
      ),
      mark: mark,
    );
  }

  /// Records what a probe found. **Only conclusive verdicts are written.**
  ///
  /// An [AiCapability.unknown] result leaves whatever was already known
  /// alone, per capability. Without that, a retry against a sleeping server
  /// would revoke a pass that is still perfectly true: nothing about the
  /// `(endpoint, model)` changed, and the only thing that learned anything
  /// was the network. The rule this store already applies to a wrong
  /// `failed` — it hides a working camera — applies just as much to an
  /// inconclusive one overwriting a good answer.
  ///
  /// **A reply cut off at its length limit is inconclusive too, but it does
  /// replace a stored `failed`.** Builds before #1723 recorded that very
  /// outcome as `failed`, so on any server the old verdict may be the same
  /// thing under the wrong name, and keeping it would leave the dialog blaming
  /// the model for good. Two verdicts stay: a pass, because a model that once
  /// read the photo can, and a `failed` under [_mistralProbeMark], because
  /// that mark says it was recorded after the fix.
  ///
  /// A conclusive verdict does overwrite, in both directions, which is what
  /// lets a use-time capability refusal retract a stale pass (#782).
  ///
  /// With nothing conclusive on either side and no check ever having run, the
  /// slot is **deleted** rather than written as `"---"`: there is nothing to
  /// remember. A check that ran and established nothing does get written, as
  /// `"--c"`. That is #850 — it used to be deleted too, on the reasoning that
  /// "we could not tell" and "nobody has asked yet" are one state, and they
  /// are not: the first is worth four minutes of someone's afternoon and the
  /// second is not.
  Future<void> writeProbe(AiEndpointProbe probe, {AiProvider? provider}) async {
    final target = await _target(provider);
    if (target == null) return;

    await _probeConfigurationLock.synchronized(
      () => _writeProbe(probe, target),
    );
  }

  /// Records [probe] only while [endpoint] and [modelId] still identify
  /// [provider]'s current destination.
  ///
  /// The comparison and write share the same lock as [writeEndpoint] and
  /// [writeModel]. Keeping the check here is load-bearing: a request can
  /// finish after settings move, and a check in its caller leaves a window
  /// where the configuration write clears the slot before the stale result
  /// recreates it. The lock makes either ordering safe — an older verdict is
  /// written before the move and then cleared, or observes the move and is
  /// dropped.
  Future<bool> writeProbeIfConfigurationMatches(
    AiEndpointProbe probe, {
    required AiProvider provider,
    required String? endpoint,
    required String? modelId,
  }) => _probeConfigurationLock.synchronized(() async {
    final currentEndpoint = await readEndpoint(provider: provider);
    final currentModel = await readModel(provider: provider);
    if (currentEndpoint != endpoint || currentModel != modelId) return false;

    await _writeProbe(probe, provider);
    return true;
  });

  Future<void> _writeProbe(AiEndpointProbe probe, AiProvider target) async {
    // Merged against the verdict as it reads, so an old failure that
    // [_storedProbe] discounts and this check left unknown is not carried
    // forward under the mark.
    final (probe: stored, :mark) = await _storedProbe(target);
    AiCapability merge(AiCapability was, AiCapability now) => switch (now) {
      AiCapability.passed || AiCapability.failed => now,
      AiCapability.cutOff => switch (was) {
        AiCapability.passed => was,
        AiCapability.failed when mark == _mistralProbeMark => was,
        _ => now,
      },
      // A later check that got no answer replaces an earlier cut-off: neither
      // is a verdict, and the row describes the last check. A use-time
      // retraction is not a check, and has nothing to say about this one.
      AiCapability.unknown =>
        was == AiCapability.cutOff && probe.checked ? now : was,
    };
    final merged = AiEndpointProbe(
      text: merge(stored.text, probe.text),
      photo: merge(stored.photo, probe.photo),
      // A run cannot be un-run. Merged rather than overwritten so a use-time
      // retraction — which is a fact about the model, not a setup check —
      // does not erase the record of a check that did happen.
      checked: probe.checked || stored.checked,
    );

    if (merged.text == AiCapability.unknown &&
        merged.photo == AiCapability.unknown &&
        !merged.checked) {
      await _storage.delete(key: _probeSlotTag(target));
      return;
    }
    await _storage.write(
      key: _probeSlotTag(target),
      value: '${merged.encode()}${mark ?? ''}',
    );
  }

  /// The stored key for [provider], defaulting to the active one, or null
  /// when none is set. Read at call time rather than cached — nothing should
  /// hold a credential in memory longer than the request that needs it.
  ///
  /// The Anthropic slot falls back to [_legacyApiKeyTag]. That fallback is
  /// the whole migration strategy: nothing is ever copied, so there is no
  /// moment where a credential exists half-moved, and an older build rolled
  /// back onto the same device still finds the key where it expects it.
  Future<String?> readApiKey({AiProvider? provider}) async {
    final target = await _target(provider);
    if (target == null) return null;

    // Cleaned on the way out as well as on the way in: a build before #1253
    // only trimmed, so a key pasted with an invisible character in it is
    // still in the keystore that way, and still failing every request.
    final value = cleanApiKey(await _storage.read(key: _slotTag(target)) ?? '');
    if (value.isNotEmpty) return value;

    if (target != AiProvider.anthropic) return null;

    final legacy = cleanApiKey(
      await _storage.read(key: _legacyApiKeyTag) ?? '',
    );
    if (legacy.isEmpty) return null;
    return legacy;
  }

  /// Stores [apiKey] for [provider], defaulting to the active one. A blank
  /// value clears instead of writing an empty credential that would later
  /// fail as a puzzling 401. Stored as [cleanApiKey] leaves it, so what a
  /// paste added is not sent with every request (#1253).
  Future<void> writeApiKey(String apiKey, {AiProvider? provider}) async {
    final target = await _target(provider);
    if (target == null) return;
    final trimmed = cleanApiKey(apiKey);
    if (trimmed.isEmpty) {
      await clear(provider: target);
      return;
    }

    // Under the configuration lock, so [apiKeyForServer] never reads an
    // address and then a key written for another one.
    await _probeConfigurationLock.synchronized(() async {
      await _storage.write(key: _slotTag(target), value: trimmed);
      await _retireLegacyTagFor(target);

      // Saving a key is the user asking for the feature. Requiring a second
      // switch afterwards is a step that only exists to be forgotten.
      await _storage.write(key: _enabledTag, value: 'true');
    });
  }

  /// Forgets [provider]'s key, defaulting to the active one, and the intent
  /// along with it once no key is left anywhere.
  ///
  /// **The legacy deletion is load-bearing, not tidiness.** Because
  /// [readApiKey] falls back, a stale legacy value can resurrect: suppose a
  /// user replaces their Anthropic key, the new slot is written but the
  /// legacy delete fails on a keystore hiccup — the exact fault
  /// `resetOnError: false` exists for — and then they remove their
  /// credential. Without this, the next read falls back and hands back the
  /// key they just deleted. Pressing "remove key" and still having a working
  /// key afterwards is the worst failure this class can produce.
  Future<void> clear({AiProvider? provider}) async {
    final target = await _target(provider);
    if (target == null) return;

    await _probeConfigurationLock.synchronized(() async {
      await _storage.delete(key: _slotTag(target));
      await _storage.delete(key: _endpointSlotTag(target));
      await _storage.delete(key: _modelSlotTag(target));
      await _storage.delete(key: _probeSlotTag(target));
      await _storage.delete(key: _activityTermsSlotTag(target));
      await _retireLegacyTagFor(target);

      // Only once nothing is left: with four slots, clearing one credential
      // is often "I am dropping this provider", not "I am done with the
      // feature". The invariant that matters is narrower — neither flag may
      // stand with nothing behind it at all.
      //
      // The agreement goes with the switch (#836). A recorded yes that
      // outlives every credential it authorised is a stored answer to a
      // question nobody is asking any more, and the next credential deserves
      // to be asked about rather than covered by it.
      if (!await hasAnyUsableProvider()) {
        await _storage.delete(key: _enabledTag);
        await _storage.delete(key: _termsAcceptedTag);
        await _storage.delete(key: _googleTermsAcceptedTag);
      }
    });
  }

  /// Forgets **every** provider's credential and every device-wide tag,
  /// leaving this store as it was before the app was ever configured.
  ///
  /// Not [clear] in a loop. A single-slot clear deliberately keeps the
  /// selected provider and, unless nothing usable is left, the on/off switch
  /// and the agreement, because clearing one credential usually means "I am
  /// dropping this provider" rather than "I am done with the feature". A wipe
  /// means exactly the second thing, so it takes all three unconditionally —
  /// and the legacy tag too, which [_retireLegacyTagFor] guards behind
  /// Anthropic for a reason that stops applying once every slot is going.
  ///
  /// The agreement goes for the reason #836 gave: a recorded yes must not
  /// outlive the credential it authorised, and after this nothing survives to
  /// have authorised anything.
  ///
  /// The endpoint goes with the key rather than staying behind as a setting.
  /// #732 put a server the user runs in this store precisely so the two could
  /// not diverge here: the address of a machine on someone's own network is
  /// as much theirs as the credential that opens it.
  ///
  /// The one tag that stays is [setHidden]'s. It is how the app looks, not
  /// anything the user configured or agreed to, and someone who hid the AI
  /// features and then wiped their data has not asked to see them again.
  Future<void> clearAll() => _probeConfigurationLock.synchronized(() async {
    for (final provider in AiProvider.values) {
      await _storage.delete(key: _slotTag(provider));
      await _storage.delete(key: _endpointSlotTag(provider));
      await _storage.delete(key: _modelSlotTag(provider));
      await _storage.delete(key: _probeSlotTag(provider));
      await _storage.delete(key: _activityTermsSlotTag(provider));
    }
    await _storage.delete(key: _legacyApiKeyTag);
    await _storage.delete(key: _providerTag);
    await _storage.delete(key: _enabledTag);
    await _storage.delete(key: _termsAcceptedTag);
    await _storage.delete(key: _googleTermsAcceptedTag);
  });

  /// The legacy tag is the Anthropic slot under an older name, so it is
  /// retired only when Anthropic's own slot is written or cleared. Deleting
  /// it while acting on another provider would destroy an Anthropic
  /// credential the user never touched.
  Future<void> _retireLegacyTagFor(AiProvider provider) async {
    if (provider != AiProvider.anthropic) return;
    await _storage.delete(key: _legacyApiKeyTag);
  }

  /// Reads what [provider] has on file and asks whether that is enough to
  /// use it.
  ///
  /// The three reads and the question were written out at each call site,
  /// which is how [setEnabled] and `clear` came to disagree about what counts
  /// as configured — the narrow key-only test survived in one of them long
  /// after the other had learned better. One helper, one answer.
  ///
  /// Not for [_readState], which already holds these values and would pay
  /// three more round trips to ask through here.
  ///
  /// Takes no lock, so it is safe from inside a critical section.
  Future<bool> _isProviderUsable(AiProvider provider) async => _isUsable(
    provider,
    apiKey: await readApiKey(provider: provider),
    endpoint: await readEndpoint(provider: provider),
    modelId: await readModel(provider: provider),
  );

  /// Whether any provider has something usable behind it.
  ///
  /// Public because a caller asking "has this user set anything up at all?"
  /// wants exactly this and not [readSummary]'s `configured`, which speaks
  /// only for the *active* provider — a user holding a key for one of the
  /// other three would be told they had configured nothing.
  ///
  /// This asked only about keys until #836, which is the narrower question
  /// #755 retired everywhere else and [setEnabled] already says it learned:
  /// a server the user runs is configured by an address and a model, and its
  /// key is optional. So someone running that server *and* holding a hosted
  /// key lost the feature by removing the hosted key — switched off while a
  /// working provider was still configured, with nothing on screen to explain
  /// it.
  ///
  /// Safe inside [clear]'s critical section: every reader below goes straight
  /// to storage, and none of them take the lock that call already holds.
  Future<bool> hasAnyUsableProvider() async {
    for (final provider in AiProvider.values) {
      if (await _isProviderUsable(provider)) return true;
    }
    return false;
  }

  Future<bool> hasApiKey({AiProvider? provider}) async =>
      await readApiKey(provider: provider) != null;

  /// Whether the user has agreed to what leaving the device means.
  ///
  /// Kept beside the credentials rather than in the profile config, for the
  /// same reason the credentials are: it is a fact about this device, and a
  /// second profile must neither inherit an agreement it never gave nor be
  /// asked again for a decision already made on this phone.
  ///
  /// One flag for the feature rather than one per provider, decided in #835.
  /// It follows that agreeing while pointed at a server the user runs also
  /// covers a hosted provider chosen later — which is why the screen says so,
  /// and why the dialog keeps showing each provider's own terms.
  ///
  /// The one exception is Google's Gemini API reached as [AiProvider.ownServer]
  /// at [endpoint]: that needs an agreement given over the paragraph naming
  /// Google, which an older build never showed (#1257).
  Future<bool> hasAcceptedTerms({
    AiProvider? provider,
    String? endpoint,
  }) async =>
      await _storage.read(key: _termsAcceptedTag) == 'true' &&
      (provider == null || await _googleTermsHold(provider, endpoint));

  /// Recorded only after the agreement is actually given, and cleared when
  /// the last credential goes (#836) so a stored yes never outlives the thing
  /// it authorised.
  ///
  /// [endpoint] is the address the agreement was shown for. When it is
  /// Google's Gemini API the screen named Google, and that is recorded too.
  Future<void> setTermsAccepted(bool accepted, {String? endpoint}) async {
    await _storage.write(
      key: _termsAcceptedTag,
      value: accepted ? 'true' : 'false',
    );
    if (!accepted) {
      await _storage.delete(key: _googleTermsAcceptedTag);
    } else if (_isGeminiAddress(endpoint)) {
      await _storage.write(key: _googleTermsAcceptedTag, value: 'true');
    }
  }

  /// Whether the user agreed that activities they describe go to [provider],
  /// for a server of their own at [endpoint] (#1757).
  ///
  /// Asked beside [hasAcceptedTerms] and never instead of it. A fact about
  /// this device, like that one.
  Future<bool> hasAcceptedActivityTerms(
    AiProvider provider, {
    String? endpoint,
  }) async {
    final destination = _activityDestination(provider, endpoint);
    return destination != null &&
        await _storage.read(key: _activityTermsSlotTag(provider)) ==
            destination;
  }

  /// Records that agreement. [clear] forgets it with the credential.
  Future<void> acceptActivityTerms(
    AiProvider provider, {
    String? endpoint,
  }) async {
    final destination = _activityDestination(provider, endpoint);
    if (destination == null) return;
    await _storage.write(
      key: _activityTermsSlotTag(provider),
      value: destination,
    );
  }

  /// The scheme belongs to it: the agreement says whether the connection is
  /// encrypted. Null for an address that names no server.
  static String? _activityDestination(AiProvider provider, String? endpoint) {
    if (provider != AiProvider.ownServer) return provider.name;
    final host = displayHost(endpoint ?? '');
    return host == null
        ? null
        : '${Uri.parse(endpoint!.trim()).scheme}://$host';
  }

  /// False only for an own-server address at Google's Gemini API with no
  /// agreement on file that was given over the paragraph naming Google.
  ///
  /// Every other destination is untouched by this, so no agreement anyone
  /// gave for one of them can be withdrawn by it.
  Future<bool> _googleTermsHold(AiProvider provider, String? endpoint) async {
    if (provider != AiProvider.ownServer || !_isGeminiAddress(endpoint)) {
      return true;
    }
    return await _storage.read(key: _googleTermsAcceptedTag) == 'true';
  }

  static bool _isGeminiAddress(String? endpoint) {
    final uri = endpoint == null ? null : Uri.tryParse(endpoint.trim());
    return uri != null && isGeminiEndpoint(uri);
  }

  /// Whether the user currently wants the key used. False whenever the
  /// *active* provider has no key, so a caller never has to check both — the
  /// same invariant as before providers existed, restated for two slots.
  Future<bool> isEnabled() async => (await _readState()).enabled;

  /// Whether the user has hidden every AI feature (#1518): the Snap meal
  /// tile, the AI badges, the offer to set a model up and the AI meal
  /// assistance row.
  ///
  /// Hidden also means off, everywhere the feature could send something:
  /// [isEnabled], [readSelection] and [selectionFor] answer as if it were
  /// paused, so a typed meal goes to the offline parser even with a key
  /// saved. The keys and the pause switch are kept as they are, and showing
  /// the features again puts back exactly what was there.
  Future<bool> isHidden() async =>
      _hidden = await _storage.read(key: _hiddenTag) == 'true';

  /// What [isHidden] last answered, or null before it has been asked. For a
  /// screen's first frame only: it is not re-read, so anything that sends
  /// data asks [isEnabled] instead.
  bool? get hiddenIfKnown => _hidden;

  /// Hides or shows every AI feature; see [isHidden].
  Future<void> setHidden(bool hidden) async {
    if (hidden) {
      await _storage.write(key: _hiddenTag, value: 'true');
    } else {
      await _storage.delete(key: _hiddenTag);
    }
    _hidden = hidden;
  }

  /// Turns the feature off without forgetting the keys, so switching it back
  /// on does not mean finding a credential again. Enabling an **unusable**
  /// provider is a no-op rather than a state the UI would have to explain.
  ///
  /// The guard asks [_isUsable] rather than [hasApiKey], which is the same
  /// generalisation #755 made everywhere else and missed here. A server the
  /// user runs is usable on an address and a model, so the key test made the
  /// pause switch a one-way door: it turned off, and then refused to turn
  /// back on for the one provider whose credential is not a key.
  Future<void> setEnabled(bool enabled) async {
    if (enabled) {
      final provider = await activeProvider();
      if (provider == null) return;
      if (!await _isProviderUsable(provider)) return;
    }
    await _storage.write(key: _enabledTag, value: enabled ? 'true' : 'false');
  }

  /// A fixed-length stand-in for a stored key, for a UI that must never show
  /// the value. Fixed-length on purpose: rendering the real length would
  /// leak which provider's key format is in use.
  static const maskedPlaceholder = '••••••••••••';
}
