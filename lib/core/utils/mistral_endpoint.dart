import 'package:opennutritracker/core/utils/gemini_endpoint.dart';

/// The hosts Mistral documents for its hosted API, which people reach through
/// "your own server" (#1723): the global one and its two regional ones.
/// https://docs.mistral.ai/inference/regional-inference.md
const _mistralHosts = {
  'api.mistral.ai',
  'api.eu.mistral.ai',
  'api.us.mistral.ai',
};

/// Whether [endpoint] is Mistral's hosted API rather than a server the user
/// runs.
///
/// One check for both places that depend on it: how long a reply the request
/// allows, and which stored setup checks were made with the shorter one.
///
/// Exact hosts and not the domain, so neither a look-alike such as
/// `api.mistral.ai.example.org` nor another service under `mistral.ai` is
/// taken for it.
bool isMistralEndpoint(Uri endpoint) =>
    _mistralHosts.contains(canonicalHost(endpoint));
