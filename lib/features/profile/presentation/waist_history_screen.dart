import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/waist_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_waist_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_waist_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_waist_log_usecase.dart';
import 'package:opennutritracker/core/utils/bounds/ranges_const.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/circumference_entry_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/circumference_history_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The optional waist log (#1629).
class WaistHistoryScreen extends StatelessWidget {
  const WaistHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return CircumferenceHistoryScreen(
      identifier: 'waist',
      title: s.waistHistoryTitle,
      emptyText: s.waistNoEntries,
      fieldLabel: s.waistLabel,
      minCm: Ranges.minWaistCm,
      maxCm: Ranges.maxWaistCm,
      load: () async => [
        for (final entry in await locator<GetWaistLogUsecase>().getAllEntries())
          (day: entry.day, cm: entry.waistCm),
      ],
      save: (measurement) =>
          locator<AddWaistLogUsecase>().addEntry(_toEntity(measurement)),
      delete: (measurement) =>
          locator<DeleteWaistLogUsecase>().deleteEntry(_toEntity(measurement)),
    );
  }

  WaistLogEntity _toEntity(Circumference measurement) =>
      WaistLogEntity(day: measurement.day, waistCm: measurement.cm);
}
