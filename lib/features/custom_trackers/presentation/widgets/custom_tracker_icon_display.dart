import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_entity.dart';
import 'package:opennutritracker/generated/l10n.dart';

extension CustomTrackerIconDisplay on CustomTrackerIcon {
  IconData get iconData => switch (this) {
    CustomTrackerIcon.star => Icons.star_rounded,
    CustomTrackerIcon.cup => Icons.local_cafe_rounded,
    CustomTrackerIcon.pill => Icons.medication_rounded,
    CustomTrackerIcon.bolt => Icons.bolt_rounded,
    CustomTrackerIcon.moon => Icons.bedtime_rounded,
    CustomTrackerIcon.smile => Icons.sentiment_satisfied_rounded,
    CustomTrackerIcon.frown => Icons.sentiment_dissatisfied_rounded,
    CustomTrackerIcon.bandage => Icons.healing_rounded,
    CustomTrackerIcon.heart => Icons.favorite_rounded,
    CustomTrackerIcon.book => Icons.menu_book_rounded,
    CustomTrackerIcon.cookie => Icons.cookie_rounded,
    CustomTrackerIcon.flag => Icons.flag_rounded,
  };

  /// What the icon shows, for screen readers.
  String label(S s) => switch (this) {
    CustomTrackerIcon.star => s.customTrackerIconStar,
    CustomTrackerIcon.cup => s.customTrackerIconCup,
    CustomTrackerIcon.pill => s.customTrackerIconPill,
    CustomTrackerIcon.bolt => s.customTrackerIconBolt,
    CustomTrackerIcon.moon => s.customTrackerIconMoon,
    CustomTrackerIcon.smile => s.customTrackerIconSmile,
    CustomTrackerIcon.frown => s.customTrackerIconFrown,
    CustomTrackerIcon.bandage => s.customTrackerIconBandage,
    CustomTrackerIcon.heart => s.customTrackerIconHeart,
    CustomTrackerIcon.book => s.customTrackerIconBook,
    CustomTrackerIcon.cookie => s.customTrackerIconCookie,
    CustomTrackerIcon.flag => s.customTrackerIconFlag,
  };
}
