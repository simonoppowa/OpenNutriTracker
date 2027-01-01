import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/log_user_activity_usecase.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/navigation_predicates.dart';
import 'package:opennutritracker/core/utils/reload_diary_and_trends.dart';
import 'package:opennutritracker/core/utils/sheet_bottom_inset.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// Fast path for logging an activity by typing the time spent and the
/// calories burned directly, for people whose tracker (a step counter,
/// a watch) already gives them a kcal figure that the MET-based presets
/// don't match (#472). Mirrors the food Quick Add sheet: the burned
/// energy is required, the duration is an optional note, and the activity
/// is stored as a Custom one so the entered kcal is used verbatim rather
/// than recomputed.
class QuickAddActivityBottomSheet extends StatefulWidget {
  final DateTime day;

  const QuickAddActivityBottomSheet({super.key, required this.day});

  @override
  State<QuickAddActivityBottomSheet> createState() =>
      _QuickAddActivityBottomSheetState();
}

class _QuickAddActivityBottomSheetState
    extends State<QuickAddActivityBottomSheet> {
  final _log = Logger('QuickAddActivityBottomSheet');

  final _nameController = TextEditingController();
  final _durationController = TextEditingController();
  final _energyController = TextEditingController();

  bool _saving = false;

  /// Why the last attempt stored nothing, shown above the button.
  String? _notAddedMessage;

  @override
  void initState() {
    super.initState();
    _energyController.addListener(_onRequiredFieldChanged);
  }

  @override
  void dispose() {
    _energyController.removeListener(_onRequiredFieldChanged);
    _nameController.dispose();
    _durationController.dispose();
    _energyController.dispose();
    super.dispose();
  }

  void _onRequiredFieldChanged() => setState(() {});

  double? _parsed(TextEditingController c) {
    final raw = c.text.trim().replaceAll(',', '.');
    if (raw.isEmpty) return null;
    final value = double.tryParse(raw);
    if (value == null || value < 0) return null;
    return value;
  }

  bool get _canSubmit {
    final energy = _parsed(_energyController);
    return !_saving && energy != null && energy > 0;
  }

  Future<void> _onSubmit() async {
    if (!_canSubmit) return;
    setState(() {
      _saving = true;
      _notAddedMessage = null;
    });

    final energyUnit = context.read<EnergyUnitProvider>().energyUnit;
    final enteredEnergy = _parsed(_energyController)!;
    final kcal = energyUnit.toKcal(enteredEnergy);
    final duration = _parsed(_durationController) ?? 0;
    final name = _nameController.text.trim();
    // Resolved now: the sheet can be closed while the save runs.
    final messenger = ScaffoldMessenger.of(context);
    final s = S.of(context);

    final bool? saved;
    try {
      final activity = UserActivityEntity(
        IdGenerator.getUniqueID(),
        duration,
        kcal,
        widget.day,
        name.isEmpty
            ? PhysicalActivityEntity.custom
            : PhysicalActivityEntity.customNamed(name),
        userKcal: kcal,
      );
      // `logActivity` alone would store it in the profile a switch opened
      // while it waited for the lock.
      saved = await withTrackedDayLockOnProfile(() async {
        await locator<LogUserActivityUsecase>().logActivity(
          activity,
          day: widget.day,
        );
        return true;
      });
    } catch (e, st) {
      _log.severe('Quick Add activity save failed', e, st);
      Sentry.captureException(e, stackTrace: st);
      _showNotAdded(messenger, s.infoIntakeNotSavedLabel);
      return;
    }
    if (saved != true) {
      _showNotAdded(messenger, s.infoIntakeProfileChangedLabel);
      return;
    }

    // Outside the try: the activity is stored, so an error from here on must
    // not read as "Not added".
    locator<HomeBloc>().add(const LoadItemsEvent());
    reloadDiaryAndTrends();

    if (mounted && _isOpen) {
      // Back to the main screen that is there, not a new one: the Diary page
      // on it holds the day the user picked.
      Navigator.of(
        context,
        rootNavigator: true,
      ).popUntil(namedRouteOrFirst(NavigationOptions.mainRoute));
    }
    messenger.showSnackBar(
      SnackBar(content: Text(s.quickAddActivityAddedSnack)),
    );
  }

  /// False once the sheet was closed, also while it still slides out.
  bool get _isOpen => mounted && ModalRoute.of(context)?.isActive != false;

  /// Says in the sheet that nothing was added, so the user can try again. A
  /// snackbar would lie behind the sheet and the keyboard; it is for a sheet
  /// that was closed while the save was running.
  void _showNotAdded(ScaffoldMessengerState messenger, String message) {
    if (_isOpen) {
      setState(() {
        _saving = false;
        _notAddedMessage = message;
      });
      return;
    }
    messenger
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final energyUnit = context.watch<EnergyUnitProvider>().energyUnit;
    final s = S.of(context);
    final notAddedMessage = _notAddedMessage;

    return Padding(
      padding: EdgeInsets.only(bottom: sheetBottomInset(context)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          Dimens.spacing24,
          Dimens.spacing8,
          Dimens.spacing24,
          Dimens.spacing24,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: Dimens.spacing16),
              child: Text(
                s.quickAddActivityTitleLabel,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                textAlign: TextAlign.center,
              ),
            ),
            _field(
              controller: _nameController,
              identifier: 'quick-add-activity-name',
              label: s.quickAddActivityNameLabel,
              isRequired: false,
              numeric: false,
              autofocus: true,
            ),
            _field(
              controller: _energyController,
              identifier: 'quick-add-activity-energy',
              label: switch (energyUnit) {
                EnergyUnit.kcal => s.quickAddActivityEnergyLabelKcal,
                EnergyUnit.kJ => s.quickAddActivityEnergyLabelKj,
                EnergyUnit.wh => s.quickAddActivityEnergyLabelWh,
              },
              isRequired: true,
            ),
            _field(
              controller: _durationController,
              identifier: 'quick-add-activity-duration',
              label: s.quickAddActivityDurationLabel,
              isRequired: false,
            ),
            if (notAddedMessage != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  notAddedMessage,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            const SizedBox(height: Dimens.spacing16),
            Semantics(
              identifier: 'quick-add-activity-submit',
              child: FilledButton(
                style: FilledButton.styleFrom(
                  shape: Dimens.shapeM,
                  padding: const EdgeInsets.symmetric(vertical: Dimens.spacing16),
                ),
                onPressed: _canSubmit ? _onSubmit : null,
                child: _saving
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(s.quickAddSubmitLabel),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String identifier,
    required String label,
    required bool isRequired,
    bool numeric = true,
    bool autofocus = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final accent = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.only(bottom: Dimens.spacing12),
      child: Semantics(
        identifier: identifier,
        child: TextField(
          controller: controller,
          autofocus: autofocus,
          textCapitalization:
              numeric ? TextCapitalization.none : TextCapitalization.sentences,
          keyboardType: numeric
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          inputFormatters: numeric
              ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))]
              : null,
          decoration: InputDecoration(
            labelText: isRequired ? '$label *' : label,
            filled: true,
            fillColor: palette.surfaceMuted,
            border: OutlineInputBorder(
              borderRadius: Dimens.borderRadiusM,
              borderSide: BorderSide(color: palette.border, width: Dimens.hairline),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: Dimens.borderRadiusM,
              borderSide: BorderSide(color: palette.border, width: Dimens.hairline),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: Dimens.borderRadiusM,
              borderSide: BorderSide(color: accent, width: 1.5),
            ),
          ),
        ),
      ),
    );
  }
}
