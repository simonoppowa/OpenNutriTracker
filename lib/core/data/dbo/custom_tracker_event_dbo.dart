import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:opennutritracker/core/utils/calc/logged_time.dart';

part 'custom_tracker_event_dbo.g.dart';

/// One time a custom tracker was tapped (#1304).
@HiveType(typeId: 42)
@JsonSerializable()
class CustomTrackerEventDBO extends HiveObject {
  @HiveField(0)
  final String id;
  @HiveField(1)
  final String trackerId;
  @HiveField(2)
  @JsonKey(readValue: _loggedAtText, fromJson: LoggedTime.momentOfText)
  final DateTime dateTime;

  /// The UTC offset, in minutes, of the zone [dateTime] was logged in, so the
  /// event stays on its day after a change of zone (#1309); see [LoggedTime].
  /// In JSON it follows the rule of `IntakeDBO`'s.
  @HiveField(3)
  @JsonKey(
    readValue: _loggedAtText,
    fromJson: LoggedTime.offsetOfText,
    includeToJson: false,
  )
  final int? loggedUtcOffsetMinutes;

  CustomTrackerEventDBO({
    required this.id,
    required this.trackerId,
    required this.dateTime,
    required this.loggedUtcOffsetMinutes,
  });

  /// An event at [moment], which is recorded in the current zone.
  CustomTrackerEventDBO.at(
    DateTime moment, {
    required this.id,
    required this.trackerId,
  }) : dateTime = moment,
       loggedUtcOffsetMinutes = LoggedTime.offsetOf(moment);

  /// [dateTime] on the clock of the zone it was logged in, as a local time.
  DateTime get loggedDateTime =>
      LoggedTime.localWallClock(dateTime, loggedUtcOffsetMinutes);

  /// The same clock for day keys, without a lookup of the current zone.
  DateTime get loggedWallClock =>
      LoggedTime.wallClock(dateTime, loggedUtcOffsetMinutes);

  /// This event with its clock set to the date and time of day of [clock].
  ///
  /// The clock is the one of the zone the event was logged in: correcting
  /// 22:30 to 22:15 after a flight must not move the event to another day or
  /// past an event logged between the two.
  CustomTrackerEventDBO withClock(DateTime clock) {
    final offset = loggedUtcOffsetMinutes;
    if (offset == null || offset == dateTime.timeZoneOffset.inMinutes) {
      return CustomTrackerEventDBO.at(
        DateTime(clock.year, clock.month, clock.day, clock.hour, clock.minute),
        id: id,
        trackerId: trackerId,
      );
    }
    return CustomTrackerEventDBO(
      id: id,
      trackerId: trackerId,
      dateTime: DateTime.utc(
        clock.year,
        clock.month,
        clock.day,
        clock.hour,
        clock.minute,
      ).subtract(Duration(minutes: offset)).toLocal(),
      loggedUtcOffsetMinutes: offset,
    );
  }

  /// This event under the tracker [trackerId].
  CustomTrackerEventDBO withTracker(String trackerId) => CustomTrackerEventDBO(
    id: id,
    trackerId: trackerId,
    dateTime: dateTime,
    loggedUtcOffsetMinutes: loggedUtcOffsetMinutes,
  );

  static Object? _loggedAtText(Map<dynamic, dynamic> json, String _) =>
      LoggedTime.withOffset(
        json['dateTime'] as String,
        json['loggedUtcOffsetMinutes'],
      );

  /// Reads one backup row. A blank id, or a `dateTime` that is not a clock
  /// reading that exists, is a [FormatException], so the import rejects the
  /// file instead of storing an event on a day nobody logged it on.
  factory CustomTrackerEventDBO.fromJson(Map<String, dynamic> json) {
    final dbo = _$CustomTrackerEventDBOFromJson(json);
    if (dbo.id.trim().isEmpty || dbo.trackerId.trim().isEmpty) {
      throw const FormatException('An event needs an id and a tracker');
    }
    final text = json['dateTime'] as String;
    // `DateTime.parse` rolls 2026-02-31 over to March, hence the comparison.
    // Read as UTC, where no clock reading is skipped.
    final clock = DateTime.parse('${text}Z').toIso8601String();
    if (text.length < 16 || clock.substring(0, 16) != text.substring(0, 16)) {
      throw FormatException('Not a date and time of day', text);
    }
    return dbo;
  }

  Map<String, dynamic> toJson() => _$CustomTrackerEventDBOToJson(this)
    ..['dateTime'] = LoggedTime.exportText(dateTime, loggedUtcOffsetMinutes)
    ..['loggedUtcOffsetMinutes'] = LoggedTime.exportOffset(
      dateTime,
      loggedUtcOffsetMinutes,
    );
}
