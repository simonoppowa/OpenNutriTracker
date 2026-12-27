import 'package:equatable/equatable.dart';
import 'package:opennutritracker/core/data/dbo/custom_tracker_dbo.dart';

/// The fixed set of icons a custom tracker can have. Stored by name, so a
/// value must not be renamed.
enum CustomTrackerIcon {
  star,
  cup,
  pill,
  bolt,
  moon,
  smile,
  frown,
  bandage,
  heart,
  book,
  cookie,
  flag;

  /// The icon stored as [name], or [star] for one this build does not have.
  static CustomTrackerIcon ofName(String name) =>
      values.asNameMap()[name] ?? star;
}

/// Something the user counts under a name of their own (#1304).
///
/// A record only: nothing else in the app reads it, and nothing is concluded
/// from it (#1081).
class CustomTrackerEntity extends Equatable {
  /// What the name field accepts. A longer name can still arrive in a backup.
  static const maxNameLength = 40;

  final String id;
  final String name;
  final CustomTrackerIcon icon;
  final DateTime createdAt;

  const CustomTrackerEntity({
    required this.id,
    required this.name,
    required this.icon,
    required this.createdAt,
  });

  factory CustomTrackerEntity.fromDBO(CustomTrackerDBO dbo) =>
      CustomTrackerEntity(
        id: dbo.id,
        name: dbo.name,
        icon: CustomTrackerIcon.ofName(dbo.icon),
        createdAt: dbo.createdAt,
      );

  /// Whether [a] and [b] are one name: "Tea" and " tea " are.
  static bool isSameName(String a, String b) =>
      a.trim().toLowerCase() == b.trim().toLowerCase();

  @override
  List<Object?> get props => [id, name, icon, createdAt];
}
