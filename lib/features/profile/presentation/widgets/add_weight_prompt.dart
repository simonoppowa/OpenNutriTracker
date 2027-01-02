import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/home/presentation/widgets/quick_weight_widget.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Opens the weight dialog for someone who has no weight yet, and logs what
/// they enter as today's. Returns whether there is a weight afterwards.
Future<bool> addMissingWeight(BuildContext context) async {
  final config = await locator<GetConfigUsecase>().getConfig();
  if (!context.mounted) return false;
  await QuickWeightWidget.logWeight(
    context,
    weightKg: null,
    bodyWeightUnit: config.bodyWeightUnit,
  );
  return (await locator<GetUserUsecase>().getUserData()).weightKG != null;
}

/// Shown where the calories of an activity would stand, for someone who
/// hasn't entered a weight (#1754): they are worked out from it.
class AddWeightPrompt extends StatelessWidget {
  final VoidCallback onPressed;

  const AddWeightPrompt({super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            s.activityNeedsWeightLabel,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: Dimens.spacing8),
          Semantics(
            identifier: 'activity-add-weight',
            child: FilledButton.tonalIcon(
              onPressed: onPressed,
              icon: const Icon(Icons.monitor_weight_rounded, size: 18),
              label: Text(s.addWeightLabel),
            ),
          ),
        ],
      ),
    );
  }
}
