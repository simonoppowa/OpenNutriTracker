import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_display_format.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_weight_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// #281: Quick weight update chip on the home screen.
///
/// Reads `weightKg` from `HomeLoadedState` (single source of truth) instead
/// of doing its own DB read; that read used to race with onboarding's user
/// write and silently displayed the dummy 80 kg fallback.
class QuickWeightWidget extends StatelessWidget {
  ///
  /// Null when there is no weight yet; the chip then offers to add one.
  final double? weightKg;
  final BodyWeightUnit bodyWeightUnit;

  const QuickWeightWidget({
    super.key,
    required this.weightKg,
    required this.bodyWeightUnit,
  });

  /// The chip, and the space it needs once the weight has a decimal, so that
  /// the water button beside it stays in its place from one weight to the next.
  @override
  Widget build(BuildContext context) {
    final weightKg = this.weightKg;
    if (weightKg == null) return _chip(context, null);
    return IndexedStack(
      alignment: AlignmentDirectional.centerStart,
      children: [
        _chip(context, weightKg),
        _chip(context, _longestWeightKg(weightKg)),
      ],
    );
  }

  /// A weight with as many digits as [weightKg] and a decimal. In stones the
  /// pounds have two digits as well.
  double _longestWeightKg(double weightKg) => switch (bodyWeightUnit) {
    BodyWeightUnit.kg => weightKg.floor() + 0.8,
    BodyWeightUnit.lb => UnitCalc.lbsToKg(
      UnitCalc.kgToLbs(weightKg).floor() + 0.8,
    ),
    BodyWeightUnit.st => UnitCalc.stLbToKg(
      UnitCalc.kgToStLb(weightKg).$1,
      13.8,
    ),
  };

  Widget _chip(BuildContext context, double? weightKg) {
    final displayStr = weightKg == null
        ? S.of(context).addWeightLabel
        : formatBodyWeight(
            weightKg,
            bodyWeightUnit,
            kgLabel: S.of(context).kgLabel,
            lbLabel: S.of(context).lbsLabel,
            stLabel: S.of(context).stLabel,
          );
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      identifier: 'home-weight-chip',
      child: Material(
        color: Colors.transparent,
        borderRadius: Dimens.borderRadiusM,
        child: InkWell(
          borderRadius: Dimens.borderRadiusM,
          onTap: () => logWeight(
            context,
            weightKg: weightKg,
            bodyWeightUnit: bodyWeightUnit,
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: Dimens.spacing12,
              vertical: Dimens.spacing8,
            ),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: Dimens.borderRadiusM,
              border: Border.all(color: palette.border, width: Dimens.hairline),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.monitor_weight_rounded,
                  size: 18,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: Dimens.spacing8),
                Text(
                  displayStr,
                  style: textTheme.labelLarge?.copyWith(
                    color: palette.textStrong,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: Dimens.spacing4),
                Icon(Icons.edit_rounded, size: 15, color: palette.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Asks for today's weight and logs it. Also behind the weight button of
  /// the Android widget (#832). [weightKg] is the current one, null when there
  /// is none.
  static Future<void> logWeight(
    BuildContext context, {
    required double? weightKg,
    required BodyWeightUnit bodyWeightUnit,
  }) async {
    final newKg = await showDialog<double>(
      context: context,
      builder: (context) => SetWeightDialog(
        initialKg: weightKg,
        unit: bodyWeightUnit,
      ),
    );

    if (newKg == null || !context.mounted) return;

    final now = DateTime.now();
    await locator<AddWeightLogUsecase>().changeWeight(
      DateTime(now.year, now.month, now.day),
      newKg,
    );

    // changeWeight already persisted today's weight onto the user record, so
    // re-load it and route through ProfileBloc.updateUser purely so the
    // profile screen, diary, and home all refresh in one go. Going through
    // AddUserUsecase directly would update Hive but leave the profile
    // screen showing the pre-edit weight until the next manual reload.
    final user = await locator<GetUserUsecase>().getUserData();
    await locator<ProfileBloc>().updateUser(user);
  }
}
