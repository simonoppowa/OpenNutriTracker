part of 'profile_bloc.dart';

abstract class ProfileState extends Equatable {
  const ProfileState();
}

class ProfileInitial extends ProfileState {
  @override
  List<Object> get props => [];
}

class ProfileLoadingState extends ProfileState {
  @override
  List<Object?> get props => [];
}

/// The data could not be read. Nothing from an earlier load is kept.
class ProfileFailedState extends ProfileState {
  @override
  List<Object?> get props => [];
}

class ProfileLoadedState extends ProfileState {
  final UserBMIEntity userBMI;
  final UserEntity userEntity;

  // Granular unit preferences. Height (cm/ft) and body weight (kg/lb/st) are
  // chosen independently of the food unit preference.
  final BodyWeightUnit bodyWeightUnit;
  final bool usesImperialHeightUnits;
  // #1306: water amounts follow the food unit preference (ml / fl oz).
  final bool usesImperialFoodUnits;
  // #32: resolved daily water goal in millilitres, with the user's
  // override applied (or the gendered seed if none is stored yet). The
  // profile entry subtitle shows this so the user sees the value the
  // home chip is using without opening the dialog.
  final int effectiveWaterGoalMl;
  final bool showBmiCard; // #1753
  // #1629: from the latest waist measurement; null without one, which hides
  // the ratio.
  final double? waistToHeightRatio;
  // #1629: null without a day that has both measurements, which hides it.
  final WaistToHipRatio? waistToHipRatio;

  const ProfileLoadedState({
    required this.userBMI,
    required this.userEntity,
    required this.bodyWeightUnit,
    required this.usesImperialHeightUnits,
    this.usesImperialFoodUnits = false,
    required this.effectiveWaterGoalMl,
    this.showBmiCard = true,
    this.waistToHeightRatio,
    this.waistToHipRatio,
  });

  @override
  List<Object?> get props => [
        userBMI,
        userEntity,
        bodyWeightUnit,
        usesImperialHeightUnits,
        usesImperialFoodUnits,
        effectiveWaterGoalMl,
        showBmiCard,
        waistToHeightRatio,
        waistToHipRatio,
      ];
}
