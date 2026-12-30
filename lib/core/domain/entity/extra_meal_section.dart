import 'package:equatable/equatable.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/utils/extra_meal_name.dart';

/// One extra meal (#1562) and its entries on one day, as Home and the Diary
/// list it.
class ExtraMealSection extends Equatable {
  final IntakeTypeEntity type;
  final List<IntakeEntity> intakes;

  const ExtraMealSection(this.type, this.intakes);

  String get name => type.extraMeal!;

  /// A section for every meal in [configured], in that order, empty or not,
  /// then one for each other extra meal [dayIntakes] has entries in.
  ///
  /// Those others are meals taken off the list, or that came with a backup or
  /// from another profile. Their entries count toward the day, so they have
  /// to be visible to be edited or deleted.
  static List<ExtraMealSection> build({
    required List<String> configured,
    required List<IntakeEntity> dayIntakes,
  }) {
    final names = ExtraMealName.cleanAll([
      ...configured,
      for (final intake in dayIntakes) ?intake.type.extraMeal,
    ]);
    return [
      for (final type in names.map(IntakeTypeEntity.extra))
        ExtraMealSection(type, [
          for (final intake in dayIntakes)
            if (intake.type == type) intake,
        ]),
    ];
  }

  /// The meals to list on a day: [meals], and after them each other meal
  /// with one of [sections], which [build] made.
  static List<IntakeTypeEntity> mealsOfDay(
    List<IntakeTypeEntity> meals,
    List<ExtraMealSection> sections,
  ) => {...meals, for (final section in sections) section.type}.toList();

  @override
  List<Object?> get props => [type, name, intakes];
}
