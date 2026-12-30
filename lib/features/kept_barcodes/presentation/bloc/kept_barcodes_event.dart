part of 'kept_barcodes_bloc.dart';

sealed class KeptBarcodesEvent {
  const KeptBarcodesEvent();
}

/// The list was opened, the user asked again, or the app came back to the
/// front with the list on screen. The only event that makes requests.
class LookUpKeptBarcodesEvent extends KeptBarcodesEvent {
  /// Asks again about codes that were not found or could not be read.
  final bool retry;

  const LookUpKeptBarcodesEvent({this.retry = false});
}

/// The rows, or what the device has stored for them, may have changed.
class RefreshKeptBarcodesEvent extends KeptBarcodesEvent {
  const RefreshKeptBarcodesEvent();
}
