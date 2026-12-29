import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Whether a product lookup failed because no answer arrived: offline, a
/// connection that dropped or could not be secured, or one so slow that the
/// request timed out. A connection that bad looks the same to the user as
/// having none.
bool isConnectionFailure(Object error) =>
    error is SocketException ||
    error is TlsException ||
    error is http.ClientException ||
    error is TimeoutException;

/// Whether Open Food Facts answered with an HTTP error, its rate limit
/// included. `OFFDataSource` throws those as a plain `Exception` with this
/// text.
bool isServerFailure(Object error) =>
    error is Exception && error.toString().contains('OFF HTTP ');
