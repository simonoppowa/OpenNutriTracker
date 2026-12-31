import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/generated/l10n.dart';

class CopyDialog extends StatefulWidget {
  final AddMealType initialValue;

  /// The extra meals (#1562) offered below the four usual ones.
  final List<AddMealType> extraMealTypes;

  /// The day the copy goes to, when the dialog is to name it.
  final DateTime? destinationDay;

  const CopyDialog({
    super.key,
    required this.initialValue,
    this.extraMealTypes = const [],
    this.destinationDay,
  });
  @override
  State<StatefulWidget> createState() {
    return CopyDialogState();
  }
}

class CopyDialogState extends State<CopyDialog> {
  late AddMealType _selectedValue;

  AddMealType get selectedMealType => _selectedValue;

  bool get _offersExtraMeals =>
      widget.extraMealTypes.isNotEmpty ||
      widget.initialValue.getIntakeType().isExtra;

  @override
  void initState() {
    super.initState();
    _selectedValue = widget.initialValue;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text(S.of(context).copyDialogTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.destinationDay case final day?)
            Text(
              S
                  .of(context)
                  .copyToDateLabel(
                    DateFormat.yMMMMEEEEd(
                      Localizations.localeOf(context).toLanguageTag(),
                    ).format(day),
                  ),
            ),
          Semantics(
            identifier: 'copy-destination-meal',
            child: DropdownButton<AddMealType>(
              value: _selectedValue,
              itemHeight: null,
              onChanged: (AddMealType? addMealType) {
                if (addMealType != null) {
                  setState(() {
                    _selectedValue = addMealType;
                  });
                }
              },
              // Lets a long name end in an ellipsis instead of overflowing.
              isExpanded: _offersExtraMeals || widget.destinationDay != null,
              // A set with the initial value in it: the button needs exactly
              // one item with its value.
              items:
                  {
                    ...AddMealType.values,
                    ...widget.extraMealTypes,
                    widget.initialValue,
                  }.map((AddMealType addMealType) {
                    return DropdownMenuItem(
                      value: addMealType,
                      child: Text(
                        addMealType.getTypeName(context),
                        maxLines: addMealType.getIntakeType().isExtra
                            ? 1
                            : null,
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.of(context).pop(_selectedValue);
          },
          child: Text(S.of(context).dialogOKLabel),
        ),
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
          },
          child: Text(S.of(context).dialogCancelLabel),
        ),
      ],
    );
  }
}
