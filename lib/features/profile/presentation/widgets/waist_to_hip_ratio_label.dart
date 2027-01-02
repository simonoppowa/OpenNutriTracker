import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/utils/calc/waist_to_hip_calc.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_display_format.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/body_ratio_label.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The waist-to-hip ratio (#1629), with the day both measurements are from: a
/// later waist or hip measurement on its own does not change it.
class WaistToHipRatioLabel extends StatelessWidget {
  final WaistToHipRatio value;

  const WaistToHipRatioLabel({super.key, required this.value});

  @override
  Widget build(BuildContext context) {
    final localeTag = Localizations.localeOf(context).toLanguageTag();
    return BodyRatioLabel(
      S
          .of(context)
          .waistToHipRatioLabel(
            formatBodyRatio(value.ratio, localeTag),
            DateFormat.yMMMd(localeTag).format(value.day),
          ),
    );
  }
}
