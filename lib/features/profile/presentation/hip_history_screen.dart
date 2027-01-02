import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/hip_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_hip_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_hip_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_hip_log_usecase.dart';
import 'package:opennutritracker/core/utils/bounds/ranges_const.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/circumference_entry_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/circumference_history_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The optional hip log (#1629).
class HipHistoryScreen extends StatelessWidget {
  const HipHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return CircumferenceHistoryScreen(
      identifier: 'hip',
      title: s.hipHistoryTitle,
      emptyText: s.hipNoEntries,
      note: s.hipRatioNote,
      fieldLabel: s.hipLabel,
      minCm: Ranges.minHipCm,
      maxCm: Ranges.maxHipCm,
      load: () async => [
        for (final entry in await locator<GetHipLogUsecase>().getAllEntries())
          (day: entry.day, cm: entry.hipCm),
      ],
      save: (measurement) =>
          locator<AddHipLogUsecase>().addEntry(_toEntity(measurement)),
      delete: (measurement) =>
          locator<DeleteHipLogUsecase>().deleteEntry(_toEntity(measurement)),
    );
  }

  HipLogEntity _toEntity(Circumference measurement) =>
      HipLogEntity(day: measurement.day, hipCm: measurement.cm);
}
