import 'package:flutter/material.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_display_format.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/body_ratio_label.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The waist-to-height ratio of the latest waist measurement (#1629).
class WaistToHeightRatioLabel extends StatelessWidget {
  final double ratio;

  const WaistToHeightRatioLabel({super.key, required this.ratio});

  @override
  Widget build(BuildContext context) {
    final localeTag = Localizations.localeOf(context).toLanguageTag();
    return BodyRatioLabel(
      S.of(context).waistToHeightRatioLabel(formatBodyRatio(ratio, localeTag)),
    );
  }
}
