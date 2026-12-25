import 'package:equatable/equatable.dart';

/// Preset intermittent fasting plan (e.g. 16:8, 14:10, 18:6, 20:4, 12:12, 36h).
class FastingPlanEntity extends Equatable {
  final String id;
  final int fastHours;
  final int eatHours;
  final FastingPlanLevel level;
  final bool isPopular;

  const FastingPlanEntity({
    required this.id,
    required this.fastHours,
    required this.eatHours,
    required this.level,
    this.isPopular = false,
  });

  String get ratioLabel =>
      eatHours > 0 ? '$fastHours:$eatHours' : '${fastHours}h';

  int get targetMinutes => fastHours * 60;

  static const List<FastingPlanEntity> presets = [
    FastingPlanEntity(
      id: '12_12',
      fastHours: 12,
      eatHours: 12,
      level: FastingPlanLevel.beginner,
    ),
    FastingPlanEntity(
      id: '14_10',
      fastHours: 14,
      eatHours: 10,
      level: FastingPlanLevel.beginner,
    ),
    FastingPlanEntity(
      id: '16_8',
      fastHours: 16,
      eatHours: 8,
      level: FastingPlanLevel.popular,
      isPopular: true,
    ),
    FastingPlanEntity(
      id: '18_6',
      fastHours: 18,
      eatHours: 6,
      level: FastingPlanLevel.advanced,
    ),
    FastingPlanEntity(
      id: '20_4',
      fastHours: 20,
      eatHours: 4,
      level: FastingPlanLevel.advanced,
    ),
    FastingPlanEntity(
      id: '36h',
      fastHours: 36,
      eatHours: 0,
      level: FastingPlanLevel.extended,
    ),
  ];

  static FastingPlanEntity? byId(String? id) {
    if (id == null) return null;
    for (final p in presets) {
      if (p.id == id) return p;
    }
    return null;
  }

  @override
  List<Object?> get props => [id, fastHours, eatHours, level, isPopular];
}

enum FastingPlanLevel { beginner, popular, advanced, extended }
