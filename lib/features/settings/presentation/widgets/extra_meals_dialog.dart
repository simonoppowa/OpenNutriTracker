import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/meal_list_draft.dart';
import 'package:opennutritracker/core/domain/usecase/edit_meals_usecase.dart';
import 'package:opennutritracker/core/utils/extra_meal_name.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

List<String> _usualNames(BuildContext context) => [
  for (final type in AddMealType.values) type.getTypeName(context),
];

String _problemText(S s, ExtraMealNameProblem problem) => switch (problem) {
  ExtraMealNameProblem.empty => s.customTrackerNameRequiredLabel,
  ExtraMealNameProblem.taken => s.settingsExtraMealsDuplicateError,
  ExtraMealNameProblem.inDiary => s.settingsExtraMealsInDiaryError,
};

/// #1562: the meals the user has next to breakfast, lunch, dinner and snack,
/// their names and their place among those four. The list starts empty, which
/// is the feature being off.
///
/// Edits a draft that OK saves. Taking a meal off the list leaves its entries
/// alone: they keep its name, and the days that have some keep its section.
class ExtraMealsDialog extends StatefulWidget {
  final EditMealsUsecase editMeals;
  final HomeBloc homeBloc;
  final CalendarDayBloc calendarDayBloc;

  const ExtraMealsDialog({
    super.key,
    required this.editMeals,
    required this.homeBloc,
    required this.calendarDayBloc,
  });

  @override
  State<ExtraMealsDialog> createState() => _ExtraMealsDialogState();
}

class _ExtraMealsDialogState extends State<ExtraMealsDialog> {
  static final _log = Logger('ExtraMealsDialog');

  final _nameController = TextEditingController();
  final _startedOn = ProfileStamp.now();
  MealListDraft? _draft;
  bool _saving = false;
  bool _saveFailed = false;
  ExtraMealNameProblem? _problem;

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
    final draft = await widget.editMeals.load();
    if (!mounted) return;
    setState(() => _draft = draft);
  }

  /// Moves the typed name onto the list. False when it is the name of a meal
  /// there already is, which the field then says; a blank name is no error.
  bool _addTypedName() {
    final problem = _draft!.add(_nameController.text, _usualNames(context));
    final isTaken = problem == ExtraMealNameProblem.taken;
    setState(() => _problem = isTaken ? problem : null);
    if (!isTaken) _nameController.clear();
    return !isTaken;
  }

  Future<void> _rename(IntakeTypeEntity meal) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _RenameMealDialog(draft: _draft!, meal: meal),
    );
    if (mounted) setState(() => _problem = null);
  }

  void _edit(void Function(MealListDraft draft) change) => setState(() {
    change(_draft!);
    _problem = null;
  });

  void _move(IntakeTypeEntity meal, {required bool up}) {
    _edit((draft) => draft.move(meal, up: up));
    // The row moves away under the finger; say where it went.
    SemanticsService.sendAnnouncement(
      View.of(context),
      _positionLabel(meal),
      Directionality.of(context),
    );
  }

  String _positionLabel(IntakeTypeEntity meal) {
    final meals = _draft!.meals;
    return S
        .of(context)
        .trendsChartOrderPosition(
          meal.extraMeal!,
          meals.indexOf(meal) + 1,
          meals.length,
        );
  }

  Future<void> _save() async {
    // A name typed but not added yet is meant to be saved too.
    if (!_addTypedName()) return;
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    final draft = _draft!;
    var saved = false;
    try {
      saved = await widget.editMeals.save(
        draft.meals,
        renames: draft.renames,
        startedOn: _startedOn,
      );
    } catch (e, stackTrace) {
      _log.severe('Could not save the extra meals', e, stackTrace);
    }
    if (saved) {
      widget.homeBloc.add(const LoadItemsEvent());
      widget.calendarDayBloc.add(const RefreshCalendarDayEvent());
    }
    if (!mounted) return;
    if (saved) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _saving = false;
        _saveFailed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final draft = _draft;
    final ready = draft != null && !_saving;
    final extraMeals = [
      for (final meal in draft?.meals ?? const <IntakeTypeEntity>[])
        if (meal.isExtra) meal,
    ];
    return AlertDialog(
      title: Text(s.settingsExtraMealsLabel),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.settingsExtraMealsHint),
            const SizedBox(height: 8),
            // The four usual meals only show where the others are.
            if (draft != null && draft.hasExtraMeals)
              for (final meal in draft.meals)
                if (meal.isExtra)
                  _ExtraMealRow(
                    key: ValueKey(meal),
                    number: extraMeals.indexOf(meal) + 1,
                    name: meal.extraMeal!,
                    positionLabel: _positionLabel(meal),
                    onMoveUp: ready && draft.canMove(meal, up: true)
                        ? () => _move(meal, up: true)
                        : null,
                    onMoveDown: ready && draft.canMove(meal, up: false)
                        ? () => _move(meal, up: false)
                        : null,
                    onRename: () => _rename(meal),
                    onRemove: () => _edit((draft) => draft.remove(meal)),
                    enabled: ready,
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      AddMealType(meal).getTypeName(context),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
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
                      enabled: ready,
                      maxLength: ExtraMealName.maxLength,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        labelText: s.mealNameLabel,
                        errorText: switch (_problem) {
                          null => null,
                          final problem => _problemText(s, problem),
                        },
                        errorMaxLines: 3,
                      ),
                      onChanged: (_) {
                        if (_problem != null) setState(() => _problem = null);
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
                    onPressed: ready ? _addTypedName : null,
                  ),
                ),
              ],
            ),
            if (_saveFailed)
              Semantics(
                liveRegion: true,
                child: Text(
                  s.preparedFoodSaveErrorLabel,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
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
            onPressed: ready ? _save : null,
            child: Text(s.dialogOKLabel),
          ),
        ),
      ],
    );
  }
}

enum _MealAction { rename, remove }

class _ExtraMealRow extends StatelessWidget {
  /// Counts the extra meals from 1, for the identifiers.
  final int number;
  final String name;

  /// The name and the place in the list, for a screen reader.
  final String positionLabel;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback onRename;
  final VoidCallback onRemove;
  final bool enabled;

  const _ExtraMealRow({
    super.key,
    required this.number,
    required this.name,
    required this.positionLabel,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onRename,
    required this.onRemove,
    required this.enabled,
  });

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            name,
            semanticsLabel: positionLabel,
            // Two lines: the buttons leave a narrow phone little room.
            // AutoSizeText cannot shrink it, an AlertDialog has no place for
            // the LayoutBuilder inside.
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        Semantics(
          identifier: 'extra-meals-move-up-$number',
          child: IconButton(
            tooltip: s.trendsChartOrderMoveUp(name),
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.arrow_upward_rounded),
            onPressed: onMoveUp,
          ),
        ),
        Semantics(
          identifier: 'extra-meals-move-down-$number',
          child: IconButton(
            tooltip: s.trendsChartOrderMoveDown(name),
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.arrow_downward_rounded),
            onPressed: onMoveDown,
          ),
        ),
        Semantics(
          identifier: 'extra-meals-options-$number',
          child: PopupMenuButton<_MealAction>(
            tooltip: s.settingsExtraMealsOptionsLabel(name),
            enabled: enabled,
            onSelected: (action) => switch (action) {
              _MealAction.rename => onRename(),
              _MealAction.remove => onRemove(),
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: _MealAction.rename,
                child: Semantics(
                  identifier: 'extra-meals-rename-$number',
                  child: Text(s.settingsExtraMealsRenameLabel(name)),
                ),
              ),
              PopupMenuItem(
                value: _MealAction.remove,
                child: Semantics(
                  identifier: 'extra-meals-remove-$number',
                  child: Text(s.settingsExtraMealsRemoveLabel(name)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Renames [meal] in [draft]. Closes once the name is one it can have.
class _RenameMealDialog extends StatefulWidget {
  final MealListDraft draft;
  final IntakeTypeEntity meal;

  const _RenameMealDialog({required this.draft, required this.meal});

  @override
  State<_RenameMealDialog> createState() => _RenameMealDialogState();
}

class _RenameMealDialogState extends State<_RenameMealDialog> {
  late final _controller = TextEditingController(text: widget.meal.extraMeal);
  ExtraMealNameProblem? _problem;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final problem = widget.draft.rename(
      widget.meal,
      _controller.text,
      _usualNames(context),
    );
    if (problem == null) {
      Navigator.of(context).pop();
    } else {
      setState(() => _problem = problem);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return AlertDialog(
      scrollable: true,
      title: Text(
        s.settingsExtraMealsRenameLabel(widget.meal.extraMeal!),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      content: Semantics(
        identifier: 'extra-meals-rename-name',
        container: true,
        child: TextField(
          controller: _controller,
          autofocus: true,
          maxLength: ExtraMealName.maxLength,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: s.mealNameLabel,
            helperText: s.settingsExtraMealsRenameHint,
            helperMaxLines: 4,
            errorText: switch (_problem) {
              null => null,
              final problem => _problemText(s, problem),
            },
            errorMaxLines: 4,
          ),
          onChanged: (_) {
            if (_problem != null) setState(() => _problem = null);
          },
          onSubmitted: (_) => _submit(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.dialogCancelLabel),
        ),
        Semantics(
          identifier: 'extra-meals-rename-save',
          child: TextButton(onPressed: _submit, child: Text(s.dialogOKLabel)),
        ),
      ],
    );
  }
}
