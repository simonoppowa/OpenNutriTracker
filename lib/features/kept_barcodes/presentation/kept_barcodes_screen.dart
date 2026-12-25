import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/domain/entity/kept_barcode_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/delete_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/empty_hint.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/barcode_validator.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/features/kept_barcodes/presentation/bloc/kept_barcodes_bloc.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The barcodes kept while scanning without a connection (#1692). Opening it
/// looks them up; a found one is logged from the usual detail screen, and
/// one that is not found is entered by hand or removed.
class KeptBarcodesScreen extends StatefulWidget {
  const KeptBarcodesScreen({super.key});

  @override
  State<KeptBarcodesScreen> createState() => _KeptBarcodesScreenState();
}

class _KeptBarcodesScreenState extends State<KeptBarcodesScreen>
    with WidgetsBindingObserver {
  final _bloc = locator<KeptBarcodesBloc>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bloc.add(const LookUpKeptBarcodesEvent());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _bloc.close();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        _bloc.isAppInFront = false;
      case AppLifecycleState.resumed:
        // `inactive` alone, a pulled-down notification shade, stops nothing
        // and so has nothing to take up again.
        if (_bloc.isAppInFront) return;
        _bloc.isAppInFront = true;
        _bloc.add(const LookUpKeptBarcodesEvent());
      case AppLifecycleState.inactive:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: MediaQuery.textScalerOf(context).scale(kToolbarHeight),
        title: Text(
          S.of(context).keptBarcodesTitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: SafeArea(
        child: BlocBuilder<KeptBarcodesBloc, KeptBarcodesState>(
          bloc: _bloc,
          builder: (context, state) {
            if (!state.isLoaded) {
              return const Center(child: CircularProgressIndicator());
            }
            if (state.barcodes.isEmpty) {
              return Center(
                child: EmptyHint(
                  icon: Icons.schedule_rounded,
                  title: S.of(context).keptBarcodesEmpty,
                ),
              );
            }
            return Column(
              children: [
                _Status(
                  state: state,
                  onRetry: () =>
                      _bloc.add(const LookUpKeptBarcodesEvent(retry: true)),
                ),
                Expanded(
                  child: Semantics(
                    identifier: 'kept-barcodes-list',
                    container: true,
                    child: ListView.builder(
                      itemCount: state.barcodes.length,
                      itemBuilder: (context, index) =>
                          _buildRow(context, state, state.barcodes[index]),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildRow(
    BuildContext context,
    KeptBarcodesState state,
    KeptBarcodeEntity kept,
  ) {
    final l10n = S.of(context);
    final lookUp = state.lookUpOf(kept);
    final day = DateFormat.MMMEd(Localizations.localeOf(context).toString())
        .format(
          DayBoundaryCalc.logicalDayOfMinutes(
            kept.day,
            state.dayStartOffsetMinutes,
          ),
        );
    final meal = AddMealExtension.fromIntakeTypeEntity(
      kept.intakeType,
    ).getTypeName(context);
    final unit = kept.amountInOunces ? l10n.ozUnit : l10n.gramMilliliterUnit;
    final amount = kept.amount;
    final where = [
      day,
      meal,
      if (amount != null) '${NumberFormat('0.##').format(amount)} $unit',
    ].join(' · ');
    final name = lookUp.meal?.name?.trim();
    return ListTile(
      key: ValueKey(kept.id),
      leading: Icon(kept.intakeType.getIconData()),
      title: Text(
        name == null || name.isEmpty ? kept.barcode : name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text('$where\n${_statusText(l10n, lookUp.status)}'),
      isThreeLine: true,
      onTap: switch (lookUp.status) {
        KeptLookUpStatus.found => () => _open(
          NavigationOptions.mealDetailRoute,
          MealDetailScreenArguments(
            lookUp.meal!,
            kept.intakeType,
            kept.day,
            state.usesImperialUnits,
            keptBarcode: kept,
          ),
        ),
        KeptLookUpStatus.notFound => () => _open(
          NavigationOptions.editMealRoute,
          EditMealScreenArguments(
            kept.day,
            // The editor only shows a code shaped like a retail barcode; any
            // other would be kept hidden on the meal.
            MealEntity.empty(
              code: isBarcodeFormatValid(kept.barcode) ? kept.barcode : null,
            ),
            kept.intakeType,
            state.usesImperialUnits,
            keptBarcode: kept,
          ),
        ),
        _ => null,
      },
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (lookUp.status == KeptLookUpStatus.lookingUp)
            const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          IconButton(
            icon: const Icon(Icons.delete_outline_rounded),
            tooltip: l10n.logTrayRemoveLabel,
            onPressed: () => _confirmRemove(kept),
          ),
        ],
      ),
    );
  }

  String _statusText(S l10n, KeptLookUpStatus status) => switch (status) {
    KeptLookUpStatus.waiting ||
    KeptLookUpStatus.lookingUp => l10n.keptBarcodesWaitingLabel,
    KeptLookUpStatus.found => l10n.keptBarcodesFoundLabel,
    KeptLookUpStatus.notFound => l10n.keptBarcodesNotFoundLabel,
    KeptLookUpStatus.failed => l10n.errorFetchingProductData,
  };

  Future<void> _open(String route, Object arguments) async {
    await Navigator.of(context).pushNamed(route, arguments: arguments);
    // A food saved by hand but not logged is on the device now, and the row
    // can offer it.
    if (mounted) _bloc.add(const RefreshKeptBarcodesEvent());
  }

  Future<void> _confirmRemove(KeptBarcodeEntity kept) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const DeleteDialog(),
    );
    if (confirmed != true || !mounted) return;
    await _bloc.remove(kept);
  }
}

/// Above the list: why the lookups stopped or wait, and the retry.
class _Status extends StatelessWidget {
  final KeptBarcodesState state;
  final VoidCallback onRetry;

  const _Status({required this.state, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final l10n = S.of(context);
    final statuses = state.lookUps.values.map((lookUp) => lookUp.status);
    final isRunning =
        state.isPaced || statuses.contains(KeptLookUpStatus.lookingUp);
    final canRetry =
        !isRunning &&
        (state.problem != null ||
            statuses.contains(KeptLookUpStatus.notFound) ||
            statuses.contains(KeptLookUpStatus.failed));
    final message = state.isPaced
        ? l10n.keptBarcodesPacedLabel
        : switch (state.problem) {
            KeptLookUpProblem.offline => l10n.scannerOfflineLabel,
            KeptLookUpProblem.server => l10n.errorFetchingProductData,
            null => null,
          };
    if (message == null && !canRetry) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Dimens.spacing16,
        vertical: Dimens.spacing8,
      ),
      child: Row(
        children: [
          Expanded(child: Text(message ?? '')),
          if (canRetry)
            Semantics(
              identifier: 'kept-barcodes-retry',
              child: TextButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(l10n.retryLabel),
              ),
            ),
        ],
      ),
    );
  }
}
