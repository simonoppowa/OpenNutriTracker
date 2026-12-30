part of 'diary_bloc.dart';

abstract class DiaryEvent extends Equatable {
  const DiaryEvent();
}

/// Rereads only the custom trackers (#1304) into the loaded calendar. A tap on
/// a tracker is too small a change for the spinner of [LoadDiaryYearEvent].
class RefreshDiaryTrackersEvent extends DiaryEvent {
  const RefreshDiaryTrackersEvent();

  @override
  List<Object?> get props => [];
}

class LoadDiaryYearEvent extends DiaryEvent {
  const LoadDiaryYearEvent();

  @override
  List<Object?> get props => [];
}
