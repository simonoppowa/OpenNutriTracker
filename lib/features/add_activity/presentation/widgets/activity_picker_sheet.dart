import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/sheet_bottom_inset.dart';
import 'package:opennutritracker/features/add_activity/util/activity_matcher.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/no_results_widget.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Lets the user pick one of [activities]; [first] are listed on top. Pops
/// with the chosen [PhysicalActivityEntity].
class ActivityPickerSheet extends StatefulWidget {
  final List<NamedActivity> activities;
  final List<PhysicalActivityEntity> first;

  const ActivityPickerSheet({
    super.key,
    required this.activities,
    this.first = const [],
  });

  @override
  State<ActivityPickerSheet> createState() => _ActivityPickerSheetState();
}

class _ActivityPickerSheetState extends State<ActivityPickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    bool isFirst(NamedActivity a) => widget.first.contains(a.activity);
    final query = _query.trim();
    final found =
        [
              ...widget.activities.where(isFirst),
              ...widget.activities.where((a) => !isFirst(a)),
            ]
            .where((a) => activityMatchesSearch(query, a.name, a.description))
            .toList();

    return Padding(
      padding: EdgeInsets.only(bottom: sheetBottomInset(context)),
      child: FractionallySizedBox(
        heightFactor: 0.9,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Dimens.spacing16),
              child: Semantics(
                identifier: 'activity-picker-search',
                child: TextField(
                  decoration: InputDecoration(
                    hintText: S.of(context).searchLabel,
                    prefixIcon: const Icon(Icons.search_rounded),
                  ),
                  onChanged: (text) => setState(() => _query = text),
                ),
              ),
            ),
            Expanded(
              child: found.isEmpty
                  ? const SingleChildScrollView(child: NoResultsWidget())
                  : Semantics(
                      identifier: 'activity-picker-list',
                      container: true,
                      child: ListView.builder(
                        itemCount: found.length,
                        itemBuilder: (context, index) => ListTile(
                          leading: Icon(found[index].activity.displayIcon),
                          title: Text(
                            found[index].name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            found[index].description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () =>
                              Navigator.of(context).pop(found[index].activity),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
