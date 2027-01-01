import 'package:opennutritracker/core/domain/entity/hip_log_entity.dart';
import 'package:opennutritracker/core/domain/entity/waist_log_entity.dart';

/// A waist-to-hip ratio and the day both measurements are from.
typedef WaistToHipRatio = ({DateTime day, double ratio});

class WaistToHipCalc {
  /// Waist divided by hip circumference on the latest day that has both
  /// (#1629), or null when no day has.
  ///
  /// Measurements of different days are never combined: the body may have
  /// changed in between, and the number would look as sound as any other.
  static WaistToHipRatio? latestRatio(
    Iterable<WaistLogEntity> waistLog,
    Iterable<HipLogEntity> hipLog,
  ) {
    final hipCmByDay = {for (final entry in hipLog) entry.day: entry.hipCm};
    WaistToHipRatio? latest;
    for (final WaistLogEntity(:day, :waistCm) in waistLog) {
      final hipCm = hipCmByDay[day];
      if (hipCm == null || (latest != null && !day.isAfter(latest.day))) {
        continue;
      }
      final ratio = waistCm / hipCm;
      if (ratio.isFinite && ratio > 0) latest = (day: day, ratio: ratio);
    }
    return latest;
  }
}
