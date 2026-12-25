import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_weight_dialog.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';

/// Logs a weight entry from the Trends tab (the weight card's add button and
/// the + button), reusing the same dialog and persistence path as the home
/// weight chip, then reloads the trend so the chart reflects the new point.
/// Keeping weight editable here means it no longer lives only behind the home
/// widget.
Future<void> logWeightFromTrends(
  BuildContext context,
  BodyWeightUnit bodyWeightUnit,
) async {
  final trendsBloc = locator<TrendsBloc>();
  final rangeDays = trendsBloc.state is TrendsLoaded
      ? (trendsBloc.state as TrendsLoaded).rangeDays
      : 7;
  final user = await locator<GetUserUsecase>().getUserData();
  if (!context.mounted) return;
  final entered = await showDialog<({double weight, DateTime date})>(
    context: context,
    builder: (_) => SetWeightDialog(
      initialKg: user.weightKG,
      unit: bodyWeightUnit,
      allowDateSelection: true,
    ),
  );
  if (entered == null) return;
  // The dialog now always returns kg in the weight slot.
  final kg = entered.weight;
  final d = entered.date;
  await locator<AddWeightLogUsecase>().addEntry(
    WeightLogEntity(date: DateTime(d.year, d.month, d.day), weightKg: kg),
  );
  final updated = await locator<GetUserUsecase>().getUserData();
  await locator<ProfileBloc>().updateUser(updated);
  trendsBloc.add(LoadTrendsEvent(rangeDays: rangeDays));
}
