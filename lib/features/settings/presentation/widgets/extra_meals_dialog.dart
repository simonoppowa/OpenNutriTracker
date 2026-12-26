import 'package:flutter/material.dart';
import 'package:opennutritracker/core/utils/extra_meal_name.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// #1562: the meals the user has next to breakfast, lunch, dinner and snack.
/// The list starts empty, which is the feature being off.
///
/// Edits a copy that OK saves. Taking a meal off the list leaves its entries
/// alone: they keep its name, and the days that have some keep its section.
class ExtraMealsDialog extends StatefulWidget {
  final SettingsBloc settingsBloc;
  final HomeBloc homeBloc;
  final CalendarDayBloc calendarDayBloc;

  const ExtraMealsDialog({
    super.key,
    required this.settingsBloc,
    required this.homeBloc,
    required this.calendarDayBloc,
  });

  @override
  State<ExtraMealsDialog> createState() => _ExtraMealsDialogState();
}

class _ExtraMealsDialogState extends State<ExtraMealsDialog> {
  final _nameController = TextEditingController();
  List<String> _names = const [];
  bool _loaded = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final names = await widget.settingsBloc.getExtraMeals();
    if (!mounted) return;
    setState(() {
      _names = names;
      _loaded = true;
    });
  }

  /// Moves the typed name onto the list. False when it is the name of a meal
  /// there already is, which the field then says; a blank name is no error.
  bool _addTypedName() {
    final name = ExtraMealName.clean(_nameController.text);
    if (name == null) {
      _nameController.clear();
      return true;
    }
    final taken = [
      for (final type in AddMealType.values) type.getTypeName(context),
      ..._names,
    ].map(ExtraMealName.keyOf);
    if (taken.contains(ExtraMealName.keyOf(name))) {
      setState(() => _error = S.of(context).settingsExtraMealsDuplicateError);
      return false;
    }
    setState(() {
      _names = [..._names, name];
      _error = null;
    });
    _nameController.clear();
    return true;
  }

  Future<void> _save() async {
    // A name typed but not added yet is meant to be saved too.
    if (!_addTypedName()) return;
    await widget.settingsBloc.setExtraMeals(_names);
    widget.homeBloc.add(const LoadItemsEvent());
    widget.calendarDayBloc.add(const RefreshCalendarDayEvent());
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return AlertDialog(
      title: Text(s.settingsExtraMealsLabel),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.settingsExtraMealsHint),
            const SizedBox(height: 8),
            for (final (index, name) in _names.indexed)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  Semantics(
                    identifier: 'extra-meals-remove-${index + 1}',
                    child: IconButton(
                      tooltip: s.settingsExtraMealsRemoveLabel(name),
                      icon: const Icon(Icons.delete_outline_rounded),
                      onPressed: () => setState(() {
                        _names = [..._names]..removeAt(index);
                        _error = null;
                      }),
                    ),
                  ),
                ],
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Semantics(
                    identifier: 'extra-meals-name',
                    container: true,
                    child: TextField(
                      controller: _nameController,
                      enabled: _loaded,
                      maxLength: ExtraMealName.maxLength,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        labelText: s.mealNameLabel,
                        errorText: _error,
                        errorMaxLines: 3,
                      ),
                      onChanged: (_) {
                        if (_error != null) setState(() => _error = null);
                      },
                      onSubmitted: (_) => _addTypedName(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Semantics(
                  identifier: 'extra-meals-add',
                  child: IconButton(
                    tooltip: s.addLabel,
                    icon: const Icon(Icons.add_rounded),
                    onPressed: _loaded ? _addTypedName : null,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.dialogCancelLabel),
        ),
        Semantics(
          identifier: 'extra-meals-save',
          child: TextButton(
            onPressed: _loaded ? _save : null,
            child: Text(s.dialogOKLabel),
          ),
        ),
      ],
    );
  }
}
