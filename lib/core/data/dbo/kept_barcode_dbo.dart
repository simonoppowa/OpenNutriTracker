import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';

part 'kept_barcode_dbo.g.dart';

/// A scanned barcode the user kept to look up later (#1692): the code and
/// where it would be logged. What a lookup finds is not stored here; it goes
/// into the Open Food Facts cache like any other scan.
@HiveType(typeId: 37)
class KeptBarcodeDBO extends HiveObject {
  @HiveField(0)
  final String barcode;

  /// The moment the scanner was opened for, unchanged, the way an intake
  /// stores it, so the food lands on that day whenever it is logged.
  @HiveField(1)
  final DateTime day;

  @HiveField(2)
  final IntakeTypeDBO type;

  /// As typed, or null when the user left it out.
  @HiveField(3)
  final double? amount;

  /// Whether [amount] is in oz / fl oz rather than g / ml. Which of the two
  /// is only known once the food is.
  @HiveField(4)
  final bool? amountInOunces;

  /// The name of the extra meal (#1562) it would be logged in, as on an
  /// intake, or null for the meal in [type]. Rows from before it have none.
  @HiveField(5)
  final String? extraMeal;

  KeptBarcodeDBO({
    required this.barcode,
    required this.day,
    required this.type,
    this.amount,
    this.amountInOunces,
    this.extraMeal,
  });
}
