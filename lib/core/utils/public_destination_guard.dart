import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:opennutritracker/core/utils/plaintext_destination_guard.dart';

typedef HostLookup = Future<List<InternetAddress>> Function(String host);

/// Raised when an address that came from outside the app — a link in an
/// imported file, or a redirect from one — leads to a machine that is not on
/// the public internet.
class PrivateDestinationException implements Exception {
  final String host;

  const PrivateDestinationException(this.host);

  @override
  String toString() => 'PrivateDestinationException($host)';
}

/// Whether [address] is an ordinary public internet address.
///
/// The counterpart of [isPrivateDestination], and not its negation. That one
/// asks "does plaintext sent here stay private?" and leaves out everything it
/// is unsure of, such as carrier-grade NAT. This one asks "may a link somebody
/// else wrote make this device connect here?", so everything it is unsure of
/// is refused: shared, reserved, documentation, multicast and tunnel ranges
/// as well as the private ones.
bool isPublicDestination(InternetAddress address) {
  if (isPrivateDestination(address)) return false;

  final raw = address.rawAddress;
  if (raw.length == 4) return _isPublicV4(raw);
  if (raw.length != 16) return false;

  // Addresses that carry an IPv4 one are judged by it: `::ffff:a.b.c.d`, and
  // `64:ff9b::a.b.c.d`, which is what DNS64 answers for an IPv4-only server
  // on an IPv6-only mobile network.
  if (_startsWith(raw, const [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xFF, 0xFF]) ||
      _startsWith(raw, const [0, 0x64, 0xFF, 0x9B, 0, 0, 0, 0, 0, 0, 0, 0])) {
    return _isPublicV4(raw.sublist(12));
  }

  // Only `2000::/3` is handed out as global unicast. Inside it, `2001::/23`
  // (Teredo and other protocol ranges), `2002::/16` (6to4), `2001:db8::/32`
  // and `3fff::/20` (documentation) are not ordinary servers.
  if ((raw[0] & 0xE0) != 0x20) return false;
  if (raw[0] == 0x20 && raw[1] == 0x01 && raw[2] < 0x02) return false;
  if (_startsWith(raw, const [0x20, 0x01, 0x0D, 0xB8])) return false;
  if (raw[0] == 0x20 && raw[1] == 0x02) return false;
  if (raw[0] == 0x3F && raw[1] == 0xFF && raw[2] < 0x10) return false;
  return true;
}

bool _isPublicV4(List<int> raw) {
  final a = raw[0], b = raw[1], c = raw[2];
  return !(a == 0 ||
      a == 10 ||
      a == 127 ||
      a >= 224 || // multicast, reserved, broadcast
      (a == 100 && b >= 64 && b <= 127) || // carrier-grade NAT
      (a == 169 && b == 254) ||
      (a == 172 && b >= 16 && b <= 31) ||
      (a == 192 && b == 168) ||
      (a == 192 && b == 0 && (c == 0 || c == 2)) ||
      (a == 192 && b == 88 && c == 99) ||
      (a == 198 && (b == 18 || b == 19)) ||
      (a == 198 && b == 51 && c == 100) ||
      (a == 203 && b == 0 && c == 113));
}

bool _startsWith(List<int> raw, List<int> prefix) {
  for (var i = 0; i < prefix.length; i++) {
    if (raw[i] != prefix[i]) return false;
  }
  return true;
}

/// Looks [host] up and returns its addresses, or throws
/// [PrivateDestinationException] when any of them is not public.
///
/// One private answer refuses the host outright. A public name that also
/// points into the local network has no innocent reason to be in a file.
Future<List<InternetAddress>> resolvePublicAddresses(
  String host, {
  HostLookup lookup = InternetAddress.lookup,
}) async {
  final literal = InternetAddress.tryParse(host);
  final addresses = literal != null ? [literal] : await lookup(host);
  if (addresses.isEmpty) {
    throw const SocketException('No address found');
  }
  if (!addresses.every(isPublicDestination)) {
    throw PrivateDestinationException(host);
  }
  return addresses;
}

/// An HTTP client that can open connections to public addresses over
/// `https://` only.
///
/// The check sits where the socket is opened and connects to the very address
/// that was checked. Checking the name first and letting the socket layer look
/// it up again would leave room for a second, different DNS answer.
http.Client publicHttpsClient({HostLookup lookup = InternetAddress.lookup}) {
  final client = HttpClient()
    // `HttpClient` reads proxy settings from the environment unless told not
    // to, and a proxy would do its own, unchecked lookup.
    ..findProxy = null
    ..connectionFactory = (url, _, _) => _connect(url, lookup);
  return IOClient(client);
}

const _connectTimeout = Duration(seconds: 5);

Future<ConnectionTask<Socket>> _connect(Uri url, HostLookup lookup) async {
  if (!url.isScheme('https')) {
    throw ArgumentError.value(url.scheme, 'scheme', 'Only https is allowed');
  }

  Socket? open;
  var cancelled = false;

  // The lookup belongs to the task. Before there is one, closing the client
  // has nothing to cancel, and a slow answer would still be connected to.
  Future<Socket> connect() async {
    final addresses = await resolvePublicAddresses(url.host, lookup: lookup);
    Object? lastError;
    for (final address in addresses) {
      if (cancelled) break;
      try {
        final raw = await Socket.connect(
          address,
          url.port,
          timeout: _connectTimeout,
        );
        open = raw;
        if (cancelled) {
          raw.destroy();
          break;
        }
        // The certificate is checked against the name, not the address.
        return await SecureSocket.secure(raw, host: url.host);
      } on IOException catch (error) {
        open?.destroy();
        lastError = error;
      }
    }
    throw lastError ?? const SocketException('Connection attempt cancelled');
  }

  // A refused address fails before `HttpClient` listens. It still gets the
  // error; `ignore` only keeps it from being reported as unhandled as well.
  return ConnectionTask.fromSocket(connect()..ignore(), () {
    cancelled = true;
    open?.destroy();
  });
}
