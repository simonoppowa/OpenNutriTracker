import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_or_null.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/quick_snack/domain/usecase/undo_intake_usecase.dart';
import 'package:opennutritracker/features/quick_snack/util/package_share.dart';
import 'package:opennutritracker/features/scanner/scanner_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

final _log = Logger('QuickSnack');

/// Long enough to read the food and the amount and still reach Undo.
const _undoDuration = Duration(seconds: 8);

/// Scans a barcode and logs [eighths] of that package as a snack (#1677).
///
/// The scanner runs in pick mode, so it hands the food back and logs nothing
/// itself: a barcode that is not found, a failed lookup, a refused camera and
/// going back all end here without a food. A food whose package weight is not
/// known opens on its own screen, where the user enters the amount.
///
/// It goes to [pickedDay], or to the time of the scan when that is null.
Future<void> startQuickSnack(
  BuildContext context,
  int eighths, {
  DateTime? pickedDay,
}) async {
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final s = S.of(context);

  final meal = await navigator.pushNamed(
    NavigationOptions.scannerRoute,
    arguments: ScannerScreenArguments.pick(),
  );
  if (meal is! MealEntity) return;
  final config = await locator<GetConfigUsecase>().getConfigOrNull();
  if (!context.mounted) return;

  // Only for how the amount reads; what is logged does not depend on it.
  final usesImperialUnits = config?.usesImperialFoodUnits ?? false;
  final day = pickedDay ?? DateTime.now();
  final amount = snackAmountOf(meal, eighths);
  if (amount == null) {
    // In place of an earlier snack's confirmation, not queued behind it.
    _show(messenger, s.quickSnackEnterAmountSnackbar);
    navigator.pushNamed(
      NavigationOptions.mealDetailRoute,
      arguments: MealDetailScreenArguments(
        meal,
        IntakeTypeEntity.snack,
        day,
        usesImperialUnits,
      ),
    );
    return;
  }

  final intake = IntakeEntity(
    id: IdGenerator.getUniqueID(),
    unit: meal.mealUnit!,
    amount: amount,
    type: IntakeTypeEntity.snack,
    meal: meal,
    dateTime: day,
  );
  final loggedOn = ProfileStamp.now();
  final bool written;
  try {
    written = await locator<MealDetailBloc>().storeIntake(intake);
  } catch (error, stackTrace) {
    _log.severe('Logging the quick snack failed', error, stackTrace);
    Sentry.captureException(error, stackTrace: stackTrace);
    _show(messenger, s.infoIntakeNotSavedLabel);
    return;
  }
  if (!written) {
    _show(messenger, s.infoIntakeProfileChangedLabel);
    return;
  }
  _reloadDay();

  messenger
    ..removeCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          s.quickSnackAddedSnackbar(
            s.snackLabel,
            _amountLabel(s, meal, amount, usesImperialUnits),
            meal.name ?? '?',
          ),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        duration: _undoDuration,
        // A bar with an action stays until it is dismissed by default. With a
        // screen reader or switch control it still should.
        persist: context.mounted && MediaQuery.accessibleNavigationOf(context),
        action: _UndoAction(
          label: s.undoLabel,
          onPressed: () => _undo(messenger, s, intake, loggedOn),
        ),
      ),
    );
}

Future<void> _undo(
  ScaffoldMessengerState messenger,
  S s,
  IntakeEntity intake,
  ProfileStamp loggedOn,
) async {
  final bool undone;
  try {
    undone = await locator<UndoIntakeUsecase>().undoIntake(
      intake.id,
      intake.dateTime,
      loggedOn: loggedOn,
    );
  } catch (error, stackTrace) {
    _log.severe('Undoing the quick snack failed', error, stackTrace);
    Sentry.captureException(error, stackTrace: stackTrace);
    _reloadDay();
    _show(messenger, s.quickSnackUndoFailedSnackbar);
    return;
  }
  _reloadDay();
  _show(
    messenger,
    undone ? s.itemDeletedSnackbar : s.logWaterNothingToUndoLabel,
  );
}

void _show(ScaffoldMessengerState messenger, String message) {
  if (!messenger.mounted) return;
  messenger
    ..removeCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Trends follows the Diary (#1689).
void _reloadDay() {
  locator<HomeBloc>().add(const LoadItemsEvent());
  locator<DiaryBloc>().add(const LoadDiaryYearEvent());
  locator<CalendarDayBloc>().add(const RefreshCalendarDayEvent());
}

String _amountLabel(
  S s,
  MealEntity meal,
  double amount,
  bool usesImperialUnits,
) {
  final (value, unit) = switch ((meal.isLiquid, usesImperialUnits)) {
    (true, true) => (UnitCalc.mlToFlOz(amount), s.flOzUnit),
    (true, false) => (amount, s.milliliterUnit),
    (false, true) => (UnitCalc.gToOz(amount), s.ozUnit),
    (false, false) => (amount, s.gramUnit),
  };
  return '${value.toQuantityText()} $unit';
}

/// [SnackBar.action] takes nothing but a [SnackBarAction], so the identifier
/// goes around the button from the inside.
class _UndoAction extends SnackBarAction {
  const _UndoAction({required super.label, required super.onPressed});

  @override
  State<SnackBarAction> createState() => _UndoActionState();
}

class _UndoActionState extends State<SnackBarAction> {
  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'quick-snack-undo',
    child: SnackBarAction(label: widget.label, onPressed: widget.onPressed),
  );
}
