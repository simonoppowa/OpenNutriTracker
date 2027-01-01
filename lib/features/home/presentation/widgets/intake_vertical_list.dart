import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/split_recipe_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/step_intake_serving_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/copy_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/copy_to_meal_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/copy_to_profile_sheet.dart';
import 'package:opennutritracker/core/presentation/widgets/delete_all_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/delete_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/intake_card.dart';
import 'package:opennutritracker/core/presentation/widgets/placeholder_card.dart';
import 'package:opennutritracker/core/presentation/widgets/share_qr_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/split_recipe_dialog.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/day_spacing.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/reload_diary_and_trends.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/vertical_list_popup_menu_selections.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_sort_type.dart';
import 'package:opennutritracker/features/home/domain/entity/shared_meal_payload.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/home/presentation/screens/import_meal_scanner_screen.dart';
import 'package:opennutritracker/features/home/presentation/widgets/shared_meal_import_dialogs.dart';
import 'package:opennutritracker/features/home/presentation/widgets/shared_meal_importer.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_builder_screen.dart';
import 'package:opennutritracker/features/recipes/util/recipe_ingredient_from_intake.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

class IntakeVerticalList extends StatefulWidget {
  final DateTime day;
  final String title;
  final IconData listIcon;
  final AddMealType addMealType;
  final List<IntakeEntity> intakeList;
  final bool usesImperialUnits;
  final bool showMealMacros;

  /// Deletes the whole section, as one step. The stamp is the profile the
  /// entries belong to: a switch can land while the question is open.
  final Function(List<IntakeEntity> intakes, ProfileStamp startedOn)
  onDeleteIntakeCallback;
  final Function(BuildContext, IntakeEntity)? onItemLongPressedCallback;
  final Function(bool)? onItemDragCallback;
  final Function(BuildContext, IntakeEntity, bool)? onItemTappedCallback;

  /// Copies the whole section to today, into the meal picked from its menu.
  /// The stamp is the profile the entries belong to: a switch can land while
  /// the meal is being picked.
  final Function(List<IntakeEntity> intakes, AddMealType type,
      ProfileStamp startedOn)? onCopyIntakeCallback;
  /// The extra meals (#1562) a copy can go to, besides the four usual ones.
  final List<AddMealType> extraMealTypes;
  final TrackedDayEntity? trackedDayEntity;
  // #150: optional recommended kcal target for this meal section. When
  // supplied and > 0, the section header shows "consumed / target kcal" so
  // someone scanning the day can see at a glance whether breakfast (or any
  // other meal) sat inside the share they had planned for it.
  final double? mealKcalTarget;

  /// Current sort applied to [intakeList]. When non-null (and
  /// [onSortTypeChanged] is also provided), a small sort menu is rendered in
  /// the section header. Callers are responsible for sorting [intakeList]
  /// before it reaches the widget — this field only drives the menu's
  /// highlighted selection.
  final DiarySortType? sortType;

  /// Called when the user picks a new sort option from the section header.
  /// When null, the sort menu is hidden.
  final ValueChanged<DiarySortType>? onSortTypeChanged;

  /// The ids of the selected entries while the Diary selects entries to
  /// delete together (#546), and null otherwise. While selecting, a tap on
  /// an entry only selects it.
  final Set<String>? selectedIds;

  final ValueChanged<IntakeEntity>? onToggleSelected;

  /// Starts selecting. When null, the section menu does not offer it.
  final VoidCallback? onStartSelecting;

  const IntakeVerticalList({
    super.key,
    required this.day,
    required this.title,
    required this.listIcon,
    required this.addMealType,
    required this.intakeList,
    required this.usesImperialUnits,
    this.showMealMacros = true,
    required this.onDeleteIntakeCallback,
    this.onItemLongPressedCallback,
    this.onItemDragCallback,
    this.onItemTappedCallback,
    this.onCopyIntakeCallback,
    this.extraMealTypes = const [],
    this.trackedDayEntity,
    this.mealKcalTarget,
    this.sortType,
    this.onSortTypeChanged,
    this.selectedIds,
    this.onToggleSelected,
    this.onStartSelecting,
  });

  /// Whether a meal section is rendered on Home and in the Diary. A 0 % share
  /// hides an empty section the user opted out of (OMAD, two-meal), but one
  /// that already holds intakes always shows: otherwise those entries count
  /// toward the day's totals with no way to see, edit or delete them (#1305).
  static bool isShown({
    required int sharePct,
    required List<IntakeEntity> intakes,
  }) =>
      sharePct > 0 || intakes.isNotEmpty;

  @override
  State<IntakeVerticalList> createState() => _IntakeVerticalListState();
}

class _IntakeVerticalListState extends State<IntakeVerticalList> {
  static final _log = Logger('IntakeVerticalList');
  late HomeBloc _homeBloc;

  /// The ids of the rows in the order they had when a serving was stepped.
  ///
  /// Sorted by energy or a macro, a stepped row would move, and the next of
  /// a few quick taps would land on another food. So the rows stay where
  /// they are until the list is sorted anew, lists other entries, or one of
  /// them is opened for editing.
  List<String>? _heldOrder;

  @override
  void initState() {
    _homeBloc = locator<HomeBloc>();
    super.initState();
  }

  /// What a food added from this section is logged with. Home passes the
  /// moment it was last built as [IntakeVerticalList.day], which can be long
  /// ago by the time a food is added, and the row shows the time (#1218). The
  /// Diary passes a day without a time, which stays one.
  DateTime get _logDateTime =>
      DayBoundaryCalc.isDayLabel(widget.day) ? widget.day : DateTime.now();

  @override
  void didUpdateWidget(IntakeVerticalList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final held = _heldOrder;
    if (held == null) return;
    final ids = {for (final intake in widget.intakeList) intake.id};
    if (oldWidget.sortType != widget.sortType ||
        held.length != widget.intakeList.length ||
        !held.every(ids.contains)) {
      _heldOrder = null;
    }
  }

  /// The entries in the order they are listed.
  List<IntakeEntity> get _rows {
    final held = _heldOrder;
    if (held == null) return widget.intakeList;
    final byId = {for (final intake in widget.intakeList) intake.id: intake};
    return [for (final id in held) byId[id]!];
  }

  double get totalKcal {
    return widget.intakeList
        .fold(0, (previousValue, element) => previousValue + element.totalKcal);
  }

  double get totalCarbsGram {
    return widget.intakeList
        .fold(0, (previousValue, element) => previousValue + element.totalCarbsGram);
  }

  double get totalFatsGram {
    return widget.intakeList
        .fold(0, (previousValue, element) => previousValue + element.totalFatsGram);
  }

  double get totalProteinsGram {
    return widget.intakeList
        .fold(0, (previousValue, element) => previousValue + element.totalProteinsGram);
  }

  // #150: only show a header when we have something to say — either some
  // food was logged, or a recommended target exists so the section can read
  // "0 / 600 kcal" before anything is logged.
  bool get _hasMealKcalTarget =>
      widget.mealKcalTarget != null && widget.mealKcalTarget! > 0;

  bool get _shouldShowHeaderSummary {
    final shown = shownNutrients(context);
    return shown.energy
        ? widget.intakeList.isNotEmpty || _hasMealKcalTarget
        : shown.showsAnyMacro &&
              widget.showMealMacros &&
              widget.intakeList.isNotEmpty;
  }

  /// The meal's macros that are shown, in words: "20 g carbs".
  List<String> _macrosInWords(BuildContext context) {
    final s = S.of(context);
    final shown = shownNutrients(context);
    return [
      if (shown.carbs) '${totalCarbsGram.toInt()} ${s.gramUnit} ${s.carbsLabel}',
      if (shown.fat) '${totalFatsGram.toInt()} ${s.gramUnit} ${s.fatLabel}',
      if (shown.protein)
        '${totalProteinsGram.toInt()} ${s.gramUnit} ${s.proteinLabel}',
    ];
  }

  String _buildHeaderSummary(BuildContext context) {
    final shown = shownNutrients(context);
    // Spelled out: a lone "20 p" would not say what it counts (#1312).
    if (!shown.energy) return _macrosInWords(context).join('\n');
    final consumed = EnergyDisplay.formatValue(context, totalKcal);
    final kcalLine = _hasMealKcalTarget
        ? S.of(context).diaryMealEnergyConsumedOfTarget(
              consumed,
              // The unit rides on the target, so it follows kcal/kJ (#1315).
              EnergyDisplay.formatWithUnit(context, widget.mealKcalTarget!),
            )
        : EnergyDisplay.formatWithUnit(context, totalKcal);
    if (widget.showMealMacros && totalKcal > 0 && shown.showsAnyMacro) {
      final s = S.of(context);
      final macros = [
        if (shown.carbs) '${totalCarbsGram.toInt()} ${s.carbsLabelShort}',
        if (shown.fat) '${totalFatsGram.toInt()} ${s.fatLabelShort}',
        if (shown.protein) '${totalProteinsGram.toInt()} ${s.proteinLabelShort}',
      ];
      return '$kcalLine\n${macros.join('  ')}';
    }
    return kcalLine;
  }

  /// The header summary in words, "20 g carbs" rather than "20 C".
  String _headerSummaryLabel(BuildContext context) {
    final macros = _macrosInWords(context);
    if (!shownNutrients(context).energy) return macros.join(', ');
    final s = S.of(context);
    final consumed = EnergyDisplay.formatValue(context, totalKcal);
    final kcalLine = _hasMealKcalTarget
        ? s.diaryMealEnergyConsumedOfTarget(
            consumed,
            EnergyDisplay.formatWithUnit(context, widget.mealKcalTarget!),
          )
        : EnergyDisplay.formatWithUnit(context, totalKcal);
    if (!widget.showMealMacros || totalKcal <= 0) return kcalLine;
    return [kcalLine, ...macros].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final accent = Theme.of(context).colorScheme.primary;
    final textTheme = Theme.of(context).textTheme;
    final spacing = DaySpacing.of(context);
    return Column(
      children: [
        Container(
          padding: EdgeInsets.fromLTRB(
            Dimens.spacing16,
            spacing.mealHeaderTop,
            Dimens.spacing12,
            spacing.headerBottom,
          ),
          alignment: Alignment.centerLeft,
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(Dimens.spacing8),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: Dimens.borderRadiusS,
                ),
                child: Icon(widget.listIcon, size: 20, color: accent),
              ),
              const SizedBox(width: Dimens.spacing12),
              Expanded(
                // A heading screen readers can jump between.
                child: Semantics(
                  header: true,
                  child: AutoSizeText(
                    widget.title,
                    maxLines: 1,
                    minFontSize: 14,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleLarge?.copyWith(
                      color: palette.textStrong,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: Dimens.spacing8),
              if (_shouldShowHeaderSummary)
                Flexible(
                  child: Text(
                    _buildHeaderSummary(context),
                    semanticsLabel: _headerSummaryLabel(context),
                    // No line limit: at a large font the macros wrap rather
                    // than being cut off (an ellipsis would keep one line).
                    style: textTheme.labelMedium?.copyWith(
                      color: palette.textMuted,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                    ),
                    textAlign: TextAlign.end,
                  ),
                ),
              if (widget.onSortTypeChanged != null &&
                  widget.intakeList.isNotEmpty)
                _buildSortMenu(context),
              if (widget.selectedIds == null)
                Semantics(
                  identifier: 'intake-section-menu',
                  // Tight bounds: without this the node inherits the flex
                  // Row's full-width box and coordinate taps miss the button.
                  container: true,
                  child: PopupMenuButton<VerticalListPopupMenuSelections>(
                    tooltip: S.of(context).sectionOptionsLabel(widget.title),
                    icon: Icon(Icons.more_vert_rounded, color: palette.textMuted),
                    shape: Dimens.shapeM,
                    onSelected:
                        (VerticalListPopupMenuSelections selection) async {
                      // The section as it was when the menu was used: the
                      // Diary can move on to another day while a dialog is
                      // open (#1360), rebuilding this list for that day.
                      final intakes = widget.intakeList;
                      final onDeleteIntakes = widget.onDeleteIntakeCallback;
                      final onCopyIntakes = widget.onCopyIntakeCallback;
                      final startedOn = ProfileStamp.now();
                      switch (selection) {
                        case VerticalListPopupMenuSelections.onCopy:
                          final copyDialog = CopyDialog(
                            initialValue: widget.addMealType,
                            extraMealTypes: widget.extraMealTypes,
                          );
                          final selectedMealType =
                              await showDialog<AddMealType>(
                                  context: context,
                                  builder: (context) => copyDialog);
                          if (selectedMealType != null) {
                            onCopyIntakes!(
                                intakes, selectedMealType, startedOn);
                          }
                          break;
                        case VerticalListPopupMenuSelections.onCopyToMeal:
                          await _copyToOtherMeal(intakes);
                        case VerticalListPopupMenuSelections.onDelete:
                          final shouldDeleteIntakes = await showDialog<bool>(
                              context: context,
                              builder: (context) => const DeleteAllDialog());
                          if (shouldDeleteIntakes != null) {
                            onDeleteIntakes(intakes, startedOn);
                            break;
                          }
                        case VerticalListPopupMenuSelections.onSelect:
                          widget.onStartSelecting?.call();
                        case VerticalListPopupMenuSelections.onShare:
                          if (context.mounted) {
                            await _shareIntakes(
                              intakes,
                              title: S.of(context).shareMealLabel,
                              fileBaseName: 'meal_qr',
                            );
                          }
                        case VerticalListPopupMenuSelections.onCreateRecipe:
                          if (context.mounted) {
                            Navigator.of(context).pushNamed(
                              NavigationOptions.recipeBuilderRoute,
                              arguments: RecipeBuilderArguments.withIngredients(
                                intakes
                                    .map(recipeIngredientFromIntake)
                                    .toList(),
                              ),
                            );
                          }
                        case VerticalListPopupMenuSelections.onImport:
                          if (context.mounted) {
                            Navigator.of(context).pushNamed(
                              NavigationOptions.importMealScannerRoute,
                              arguments: ImportMealScannerArguments(
                                widget.addMealType.getIntakeType(),
                                widget.addMealType,
                                _logDateTime,
                              ),
                            );
                          }
                        case VerticalListPopupMenuSelections.onImportCode:
                          final payload = await showDialog<SharedMealPayload>(
                            context: context,
                            builder: (_) => const SharedMealCodeDialog(),
                          );
                          if (payload != null && context.mounted) {
                            final imported = await SharedMealImporter(
                              context,
                              widget.addMealType.getIntakeType(),
                              widget.addMealType,
                              _logDateTime,
                            ).importPayload(payload);
                            if (imported && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    S.of(context).importMealSuccessLabel,
                                  ),
                                ),
                              );
                            }
                          }
                      }
                    },
                    itemBuilder: (BuildContext context) =>
                        <PopupMenuEntry<VerticalListPopupMenuSelections>>[
                          if (widget.onCopyIntakeCallback != null &&
                              widget.intakeList.isNotEmpty)
                            PopupMenuItem<VerticalListPopupMenuSelections>(
                                value: VerticalListPopupMenuSelections.onCopy,
                                child: Text(S.of(context).dialogCopyLabel)),
                          // #842: into another meal of the day shown, on
                          // any day, next to "Copy to today" on a past one.
                          if (widget.intakeList.isNotEmpty)
                            PopupMenuItem<VerticalListPopupMenuSelections>(
                              value:
                                  VerticalListPopupMenuSelections.onCopyToMeal,
                              child: Semantics(
                                identifier: 'intake-copy-to-other-meal',
                                child: Text(
                                  S.of(context).copyToOtherMealLabel,
                                ),
                              ),
                            ),
                          if (widget.intakeList.isNotEmpty)
                            PopupMenuItem<VerticalListPopupMenuSelections>(
                                value: VerticalListPopupMenuSelections.onDelete,
                                child: Text(S.of(context).deleteAllLabel)),
                          if (widget.onStartSelecting != null &&
                              widget.intakeList.isNotEmpty)
                            PopupMenuItem<VerticalListPopupMenuSelections>(
                              value: VerticalListPopupMenuSelections.onSelect,
                              child: Semantics(
                                identifier: 'intake-select-entries',
                                child: Text(
                                  S.of(context).diarySelectEntriesLabel,
                                ),
                              ),
                            ),
                          if (widget.intakeList.isNotEmpty)
                            PopupMenuItem<VerticalListPopupMenuSelections>(
                                value: VerticalListPopupMenuSelections.onShare,
                                child: Text(S.of(context).shareMealLabel)),
                          // Not with an AI estimate in it (#1640): a recipe is
                          // one food and cannot say that part of it was
                          // estimated.
                          if (widget.intakeList.isNotEmpty &&
                              !widget.intakeList.any(
                                (intake) => intake.meal.isAiEstimate,
                              ))
                            PopupMenuItem<VerticalListPopupMenuSelections>(
                              value: VerticalListPopupMenuSelections
                                  .onCreateRecipe,
                              child: Semantics(
                                identifier: 'intake-create-recipe',
                                child: Text(S.of(context).createRecipeTitle),
                              ),
                            ),
                          PopupMenuItem<VerticalListPopupMenuSelections>(
                              value: VerticalListPopupMenuSelections.onImport,
                              child: Text(S.of(context).importMealLabel)),
                          PopupMenuItem<VerticalListPopupMenuSelections>(
                            value: VerticalListPopupMenuSelections.onImportCode,
                            child: Semantics(
                              identifier: 'intake-import-meal-code',
                              child: Text(S.of(context).pasteCodeLabel),
                            ),
                          ),
                        ])),
            ],
          ),
        ),
        if (widget.selectedIds case final selectedIds?)
          for (final intakeEntity in widget.intakeList)
            _buildSelectableEntry(
              intakeEntity,
              isSelected: selectedIds.contains(intakeEntity.id),
            )
        else
          DragTarget<IntakeEntity>(
          onAcceptWithDetails: (intake) {
            _onItemDropped(intake.data);
          },
          builder: (context, candidateData, rejectedData) {
            return Column(
              children: [
                for (final intakeEntity in _rows)
                  LongPressDraggable<IntakeEntity>(
                    key: ValueKey(intakeEntity.id),
                    data: intakeEntity,
                    onDragStarted: () => widget.onItemDragCallback?.call(true),
                    onDragEnd: (_) => widget.onItemDragCallback?.call(false),
                    feedback: Material(
                      color: Colors.transparent,
                      child: SizedBox(
                        width: MediaQuery.of(context).size.width,
                        child: Opacity(
                          opacity: 0.85,
                          child: IntakeCard(
                            key: ValueKey('fb-${intakeEntity.id}'),
                            intake: intakeEntity,
                            firstListElement: false,
                            usesImperialUnits: widget.usesImperialUnits,
                            sortType: widget.sortType,
                          ),
                        ),
                      ),
                    ),
                    childWhenDragging: Padding(
                      padding: spacing.rowMargin,
                      child: Container(
                        height:
                            spacing.draggedRow +
                            (IntakeCard.showsServingStepper(intakeEntity)
                                ? IntakeCard.servingStepperExtent
                                : 0),
                        decoration: BoxDecoration(
                          color: palette.surfaceMuted,
                          borderRadius: Dimens.borderRadiusM,
                          border: Border.all(
                            color: palette.border,
                            width: Dimens.hairline,
                          ),
                        ),
                      ),
                    ),
                    child: IntakeCard(
                      key: ValueKey(intakeEntity.id),
                      intake: intakeEntity,
                      onItemLongPressed: widget.onItemLongPressedCallback,
                      onItemTapped: widget.onItemTappedCallback == null
                          ? null
                          : _onItemTapped,
                      onDelete: () => _confirmDeleteIntake(intakeEntity),
                      onShare: () => _shareIntakes(
                        [intakeEntity],
                        title: S.of(context).shareFoodLabel,
                        fileBaseName: 'food_qr',
                      ),
                      onServingStep: _onServingStep,
                      onSplitRecipe: _canSplit(intakeEntity)
                          ? () => _splitRecipe(intakeEntity)
                          : null,
                      firstListElement: false,
                      usesImperialUnits: widget.usesImperialUnits,
                      sortType: widget.sortType,
                    ),
                  ),
                PlaceholderCard(
                  day: widget.day,
                  onTap: () => _onPlaceholderCardTapped(context),
                  firstListElement: true,
                  semanticIdentifier: 'add-meal-placeholder',
                  label: S.of(context).addToSectionLabel(widget.title),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildSelectableEntry(
    IntakeEntity intake, {
    required bool isSelected,
  }) {
    void toggle() => widget.onToggleSelected?.call(intake);
    // No key: copies of an entry share an id (#1357).
    return MergeSemantics(
      child: Row(
        children: [
          const SizedBox(width: Dimens.spacing8),
          Semantics(
            identifier: 'intake-select-entry',
            child: Checkbox(value: isSelected, onChanged: (_) => toggle()),
          ),
          Expanded(
            child: IntakeCard(
              key: ValueKey(intake.id),
              intake: intake,
              onItemTapped: (_, _, _) => toggle(),
              firstListElement: false,
              usesImperialUnits: widget.usesImperialUnits,
              sortType: widget.sortType,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDeleteIntake(IntakeEntity intake) async {
    // The menu can outlive this list.
    if (!mounted) return;
    // The day and the profile the entry is listed under: both can change
    // while the question is open.
    final onDeleteIntakes = widget.onDeleteIntakeCallback;
    final startedOn = ProfileStamp.now();
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (_) => const DeleteDialog(),
    );
    if (shouldDelete == true) onDeleteIntakes([intake], startedOn);
  }

  Future<void> _shareIntakes(
    List<IntakeEntity> intakes, {
    required String title,
    required String fileBaseName,
  }) async {
    final code = SharedMealPayload.fromIntakeList(
      intakes,
      recipeRepository: locator<RecipeRepository>(),
      offProduct: (barcode) =>
          locator<RemoteSearchCacheDataSource>().getByBarcode(barcode),
    ).toJsonString();
    final hasOtherProfiles =
        locator<GetProfilesUsecase>().getProfiles().length > 1;
    await showDialog(
      context: context,
      builder: (_) => ShareQrDialog(
        title: title,
        code: code,
        fileBaseName: fileBaseName,
        onCopyToProfile: hasOtherProfiles
            ? () => showCopyToProfileSheet(context, intakes)
            : null,
      ),
    );
  }

  /// "Copy to other meal" (#842): copies [intakes] into a meal the user
  /// picks, on the day they are logged on, and says how many it copied.
  Future<void> _copyToOtherMeal(List<IntakeEntity> intakes) async {
    // The profile these entries belong to, before the picker gives a
    // profile switch the chance to land.
    final startedOn = ProfileStamp.now();
    final target = await showDialog<AddMealType>(
      context: context,
      builder: (_) => CopyToMealDialog(
        source: widget.addMealType,
        extraMealTypes: widget.extraMealTypes,
      ),
    );
    if (target == null || !mounted) return;
    // Read before the copy: the refresh after it can rebuild Home without
    // this section, taking its context along.
    final messenger = ScaffoldMessenger.of(context);
    final l10n = S.of(context);
    final targetName = target.getTypeName(context);
    String? message;
    try {
      final copied = await locator<MealDetailBloc>().copyIntakesToMeal(
        context,
        intakes,
        target.getIntakeType(),
        startedOn: startedOn,
      );
      // 0: a profile switch got there first and nothing was copied.
      if (copied > 0) message = l10n.copiedToMealSnackbar(copied, targetName);
    } on CopyIntakesToMealException catch (e) {
      _log.warning(
        'Copy to other meal stopped after ${e.copied}',
        e.cause,
        e.stackTrace,
      );
      message = l10n.copyToMealFailedSnackbar(targetName);
    }
    // Refreshed after a partial copy too, so what did land shows.
    _refreshPages();
    if (message != null) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  bool _canSplit(IntakeEntity intake) =>
      intake.meal.source == MealSourceEntity.recipe &&
      locator<SplitRecipeIntakeUsecase>().canSplit(intake);

  Future<void> _splitRecipe(IntakeEntity intake) async {
    // The Diary replaces this list while it reloads, so nothing after the
    // write may need its context.
    final messenger = ScaffoldMessenger.of(context);
    final s = S.of(context);
    void report(String message) =>
        messenger.showSnackBar(SnackBar(content: Text(message)));

    final usecase = locator<SplitRecipeIntakeUsecase>();
    // Read again: the recipe can be gone since the menu was built.
    final split = usecase.preview(intake);
    if (split == null) return report(s.splitRecipeErrorLabel);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => SplitRecipeDialog(split: split),
    );
    if (confirmed != true) return;

    String result;
    try {
      result = await usecase.split(split)
          ? s.itemUpdatedSnackbar
          : s.splitRecipeErrorLabel;
    } on RecipeSplitNotUndoneException {
      result = s.splitRecipeNotUndoneLabel;
    } catch (_) {
      // Undone and logged by the use case.
      result = s.splitRecipeErrorLabel;
    }
    _refreshPages();
    report(result);
  }

  Widget _buildSortMenu(BuildContext context) {
    final current = widget.sortType ?? DiarySortType.timeAdded;
    final shown = shownNutrients(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    return Semantics(
      identifier: 'diary-section-sort-menu',
      child: PopupMenuButton<DiarySortType>(
        tooltip: S.of(context).diarySortByLabel,
        icon: Icon(Icons.sort_rounded, color: palette.textMuted),
        shape: Dimens.shapeM,
        initialValue: current,
        onSelected: (sort) {
          // Picking the current sort again sorts the list again.
          setState(() => _heldOrder = null);
          widget.onSortTypeChanged?.call(sort);
        },
        itemBuilder: (context) => <PopupMenuEntry<DiarySortType>>[
          CheckedPopupMenuItem<DiarySortType>(
            value: DiarySortType.timeAdded,
            checked: current == DiarySortType.timeAdded,
            child: Text(S.of(context).diarySortByTime),
          ),
          if (shown.energy)
            CheckedPopupMenuItem<DiarySortType>(
              value: DiarySortType.kcal,
              checked: current == DiarySortType.kcal,
              child: Text(S.of(context).diarySortByKcal),
            ),
          if (shown.protein)
            CheckedPopupMenuItem<DiarySortType>(
              value: DiarySortType.protein,
              checked: current == DiarySortType.protein,
              child: Text(S.of(context).diarySortByProtein),
            ),
          if (shown.carbs)
            CheckedPopupMenuItem<DiarySortType>(
              value: DiarySortType.carbs,
              checked: current == DiarySortType.carbs,
              child: Text(S.of(context).diarySortByCarbs),
            ),
          if (shown.fat)
            CheckedPopupMenuItem<DiarySortType>(
              value: DiarySortType.fat,
              checked: current == DiarySortType.fat,
              child: Text(S.of(context).diarySortByFat),
            ),
        ],
      ),
    );
  }

  void _onPlaceholderCardTapped(BuildContext context) {
    Navigator.pushNamed(context, NavigationOptions.addMealRoute,
        arguments: AddMealScreenArguments(widget.addMealType, _logDateTime));
  }

  void _onItemTapped(BuildContext context, IntakeEntity intake, bool imperial) {
    // An edit moves the row to its place again, as it does without a hold.
    if (_heldOrder != null) setState(() => _heldOrder = null);
    widget.onItemTappedCallback?.call(context, intake, imperial);
  }

  Future<void> _onServingStep(IntakeEntity intake, {required bool add}) async {
    _heldOrder ??= [for (final row in widget.intakeList) row.id];
    try {
      await locator<StepIntakeServingUsecase>().step(intake.id, add: add);
    } catch (e, st) {
      Logger('IntakeVerticalList').severe('Serving step failed', e, st);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.of(context).intakeServingStepFailedLabel)),
        );
      }
    }
    locator<HomeBloc>().add(const LoadItemsEvent());
    reloadDiaryAndTrends();
  }

  Future<void> _onItemDropped(IntakeEntity entity) async {
    // One write (the meal is a field of the entry), so it is never in both
    // meals or in none, and keeps its id and all else.
    final type = widget.addMealType.getIntakeType();
    if (entity.type == type) return;
    // Looked up first: a reload during the write can take the section away.
    final messenger = ScaffoldMessenger.of(context);
    final s = S.of(context);
    try {
      await _homeBloc.moveIntakeItem(entity.id, type);
    } catch (error, stackTrace) {
      Logger('IntakeVerticalList')
          .severe('Moving a food to another meal failed', error, stackTrace);
      // Caught here, it no longer reaches crash reports on its own.
      Sentry.captureException(error, stackTrace: stackTrace);
      messenger
        ..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(s.customMealsChangeFailedSnackbar)),
        );
    }

    _refreshPages();
  }

  void _refreshPages() {
    // Refresh Home Page
    locator<HomeBloc>().add(const LoadItemsEvent());

    // Refresh Diary Page
    locator<DiaryBloc>().add(const LoadDiaryYearEvent());
    locator<CalendarDayBloc>().add(RefreshCalendarDayEvent());
  }
}
