import 'package:flutter/material.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Tells the user how an edit or a delete of a logged entry ended: [done]
/// when it was [stored], and otherwise why nothing changed. [startedOn] is
/// the profile the entry was shown for.
SnackBar entryChangeSnackBar(
  S s, {
  required bool stored,
  required ProfileStamp startedOn,
  required String done,
}) {
  final notStored = startedOn.isCurrent
      ? s.infoEntryNotChangedLabel
      : s.infoEntryProfileChangedLabel;
  return SnackBar(content: Text(stored ? done : notStored));
}
