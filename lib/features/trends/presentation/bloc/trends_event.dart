part of 'trends_bloc.dart';

abstract class TrendsEvent extends Equatable {
  const TrendsEvent();

  @override
  List<Object?> get props => [];
}

class LoadTrendsEvent extends TrendsEvent {
  /// Window for the trend charts, in days (7, 30 or 90), or 0 for "All". The
  /// streak does not depend on it.
  final int rangeDays;

  const LoadTrendsEvent({this.rangeDays = 7});

  @override
  List<Object?> get props => [rangeDays];
}

/// Reloads with the range of the last [LoadTrendsEvent]. For callers outside
/// the page that changed something Trends reads — a goal, a setting, a
/// weight entry. Does nothing before the page's first load, which reads
/// fresh data anyway.
class RefreshTrendsEvent extends TrendsEvent {
  const RefreshTrendsEvent();
}
