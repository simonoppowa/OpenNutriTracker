import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_physical_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/presentation/scanner_orientation_mixin.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/calc/met_calc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/try_camera.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/domain/entity/shared_activity_payload.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/add_weight_prompt.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// How an import ended. `failed` leaves something to try again; after
/// `profileChanged` the switch is about to replace the screen; `allSkipped`
/// is a workout with nothing this app can store.
enum _ImportOutcome { stored, allSkipped, profileChanged, failed }

class ImportActivityScannerArguments {
  /// QR text already captured by the standard barcode scanner. When set,
  /// the import screen skips its own camera and goes straight to the
  /// confirm dialog so the user doesn't have to point the camera twice.
  final String? initialCode;

  const ImportActivityScannerArguments({this.initialCode});
}

class ImportActivityScannerScreen extends StatefulWidget {
  const ImportActivityScannerScreen({super.key});

  @override
  State<ImportActivityScannerScreen> createState() =>
      _ImportActivityScannerScreenState();
}

class _ImportActivityScannerScreenState
    extends State<ImportActivityScannerScreen>
    with WidgetsBindingObserver, ScannerOrientationMixin {
  static final _log = Logger('ImportActivityScannerScreen');

  late ActivityDetailBloc _activityDetailBloc;
  late GetPhysicalActivityUsecase _getPhysicalActivityUsecase;
  late GetUserUsecase _getUserUsecase;
  bool _isProcessing = false;
  bool _handledInitialCode = false;
  late final MobileScannerController _cameraController;

  @override
  void initState() {
    super.initState();
    _activityDetailBloc = locator<ActivityDetailBloc>();
    _getPhysicalActivityUsecase = locator<GetPhysicalActivityUsecase>();
    _getUserUsecase = locator<GetUserUsecase>();
    _cameraController = MobileScannerController(
      formats: const [BarcodeFormat.qrCode],
    );
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(tryCamera(_cameraController.dispose, _log));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_cameraController.value.hasCameraPermission) return;
    switch (state) {
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        unawaited(tryCamera(_cameraController.stop, _log));
      case AppLifecycleState.resumed:
        // Not a screen that is already closing, for example after a scan.
        if (ModalRoute.of(context)?.isActive != false) {
          unawaited(tryCamera(_cameraController.start, _log));
        }
      case AppLifecycleState.inactive:
        break;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final args = ModalRoute.of(context)?.settings.arguments;
    if (!_handledInitialCode &&
        args is ImportActivityScannerArguments &&
        args.initialCode != null) {
      _handledInitialCode = true;
      _isProcessing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _processCode(args.initialCode!);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(S.of(context).importActivityLabel),
        actions: [
          IconButton(
            icon: const Icon(Icons.keyboard_rounded),
            tooltip: S.of(context).pasteCodeLabel,
            onPressed: _showPasteCodeDialog,
          ),
          buildPortraitLockAction(context),
        ],
      ),
      body: MobileScanner(
        controller: _cameraController,
        onDetect: _onDetect,
      ),
    );
  }

  void _onDetect(BarcodeCapture capture) async {
    if (_isProcessing) return;
    // Back has left this screen, but the camera runs until it has slid out:
    // a dialog would open over the screen below.
    if (ModalRoute.of(context)?.isActive == false) return;
    final raw = capture.barcodes.firstOrNull?.rawValue;
    if (raw == null) return;
    // Flip the flag synchronously, before any await, so a second
    // onDetect call that mobile_scanner queues up while the camera
    // still has the QR in frame can't pass the gate. The flag was
    // previously only flipped inside _processCode, leaving a brief
    // microtask window where two detections could both reach the
    // dialog.
    _isProcessing = true;
    await _processCode(raw);
  }

  Future<void> _showPasteCodeDialog() async {
    if (_isProcessing) return;
    // The camera keeps running behind the dialog, so what it sees there must
    // not open a second one on top.
    setState(() => _isProcessing = true);
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: Dimens.shapeL,
        title: Text(S.of(ctx).pasteCodeLabel),
        content: TextField(
          controller: controller,
          maxLines: 5,
          decoration: InputDecoration(
            hintText: S.of(ctx).pasteCodeHint,
            border: const OutlineInputBorder(borderRadius: Dimens.borderRadiusS),
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(S.of(ctx).dialogCancelLabel),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: Text(S.of(ctx).importActivityLabel),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (code == null || code.isEmpty) {
      setState(() => _isProcessing = false);
      return;
    }
    await _processCode(code);
  }

  Future<void> _processCode(String raw) async {
    var didPop = false;
    try {
      var payload = SharedActivityPayload.fromJsonString(raw);
      String? notice;
      if (!await _hasWeightFor(payload) || !mounted) return;
      // Again after a failure, with only the activities that were not
      // stored, so trying again cannot log the others twice.
      while (mounted) {
        final confirmed = await _showConfirmDialog(payload, notice);
        if (confirmed != true || !mounted) return;
        final messenger = ScaffoldMessenger.of(context);
        final s = S.of(context);
        final stored = <SharedActivityItem>[];
        final outcome = await _importItems(payload, stored);
        if (stored.isNotEmpty) _refreshPages();
        // Back during the save has left this screen already: a dialog would
        // open over the screen below it.
        final left = !mounted || ModalRoute.of(context)?.isCurrent == false;
        if (outcome == _ImportOutcome.failed && !left) {
          payload = SharedActivityPayload(
            version: payload.version,
            items: [
              for (final item in payload.items)
                if (!stored.any((done) => identical(done, item))) item,
            ],
          );
          notice = s.infoIntakeNotSavedLabel;
          continue;
        }
        if (outcome == _ImportOutcome.failed ||
            outcome == _ImportOutcome.profileChanged) {
          messenger
            ..removeCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(
                  outcome == _ImportOutcome.failed
                      ? s.infoIntakeNotSavedLabel
                      : s.infoIntakeProfileChangedLabel,
                ),
              ),
            );
          return;
        }
        if (mounted) {
          // Back during the save has left this screen already, and it stays
          // mounted while it slides out: another pop would close the screen
          // below it.
          if (ModalRoute.of(context)?.isCurrent != false) {
            Navigator.of(context).pop();
          }
          didPop = true;
          if (outcome == _ImportOutcome.stored) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                  content: Text(S.of(context).importActivitySuccessLabel)),
            );
          }
        }
        return;
      }
    } on SharedActivityParseException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.of(context).importMealErrorLabel)),
        );
      }
    } finally {
      // Don't reset the flag on the success-and-pop path. Navigator.pop
      // schedules the pop for the next frame, so `mounted` stays true
      // for the rest of this microtask. If we reset _isProcessing to
      // false here, a buffered onDetect that mobile_scanner emits in
      // the same microtask passes the gate and shows a second confirm
      // dialog — except by then the scanner has popped, so
      // showDialog walks up to the home navigator and the dialog
      // appears on the home screen.
      if (mounted && !didPop) {
        setState(() => _isProcessing = false);
      }
    }
  }

  /// Asks for the weight that the calories of [payload] take, if it holds an
  /// activity that needs one and there is none yet (#1754). Without it those
  /// activities would be left out. Returns whether the import can go on.
  Future<bool> _hasWeightFor(SharedActivityPayload payload) async {
    if (payload.items.every((item) => item.isCustom)) return true;
    try {
      if ((await _getUserUsecase.getUserData()).weightKG != null) return true;
    } catch (error, stackTrace) {
      // The import reads the profile again and says so if that fails too.
      _log.warning('Reading the weight failed', error, stackTrace);
      return true;
    }
    if (!mounted) return false;
    final wantsToAdd = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: Dimens.shapeL,
        content: Text(S.of(ctx).activityNeedsWeightLabel),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(S.of(ctx).dialogCancelLabel),
          ),
          Semantics(
            identifier: 'import-activity-add-weight',
            child: TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(S.of(ctx).addWeightLabel),
            ),
          ),
        ],
      ),
    );
    if (wantsToAdd != true || !mounted) return false;
    return addMissingWeight(context);
  }

  /// [notice] says why [payload] is offered again: the last try did not
  /// store it.
  Future<bool?> _showConfirmDialog(
    SharedActivityPayload payload,
    String? notice,
  ) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: Dimens.shapeL,
        title: Text(
          S.of(ctx).importActivityConfirmTitle(payload.totalCount),
        ),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (notice != null) ...[
              Text(
                notice,
                style: TextStyle(color: Theme.of(ctx).colorScheme.error),
              ),
              const SizedBox(height: Dimens.spacing8),
            ],
            Text(S.of(ctx).importActivityConfirmContent),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(S.of(ctx).dialogCancelLabel),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(S.of(ctx).dialogOKLabel),
          ),
        ],
      ),
    );
  }

  /// Writes the activities of [payload] in order, adding each one to
  /// [stored] once it is in the diary.
  Future<_ImportOutcome> _importItems(
    SharedActivityPayload payload,
    List<SharedActivityItem> stored,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final s = S.of(context);
    // One stamp for the whole workout: `persistActivity` takes its own per
    // activity, so after a switch the rest would go to the other profile.
    final startedOn = ProfileStamp.now();
    var skipped = 0;
    try {
      final user = await _getUserUsecase.getUserData();
      final allActivities = await _getPhysicalActivityUsecase
          .getAllPhysicalActivities();

      final today = DateTime.now();

      for (final item in payload.items) {
        // The list leaves Custom out on purpose, so [item] says what it is.
        final activity = item.isCustom
            ? PhysicalActivityEntity.custom.withCustomName(item.name)
            : allActivities.firstWhereOrNull((a) => a.code == item.code);
        final burnedKcal = switch (activity) {
          null => null,
          _ when item.isCustom => item.kcal,
          _ => SharedActivityItem.validKcal(
            METCalc.getTotalBurnedKcal(user, activity, item.duration),
          ),
        };
        if (activity == null || burnedKcal == null) {
          skipped++;
          continue;
        }
        try {
          if (!startedOn.isCurrent ||
              !await _activityDetailBloc.persistActivity(
                // A Custom activity is stored by its kcal, not its minutes.
                (item.isCustom ? burnedKcal : item.duration).toString(),
                burnedKcal,
                activity,
                today,
              )) {
            return _ImportOutcome.profileChanged;
          }
        } on ActivityNotUndoneException catch (error, stackTrace) {
          // It is in the diary all the same, with its goal credit: offering
          // it again would log it twice.
          _log.severe('An activity could not be undone', error, stackTrace);
          Sentry.captureException(error, stackTrace: stackTrace);
        }
        stored.add(item);
      }
    } catch (error, stackTrace) {
      _log.severe('Importing a shared workout failed', error, stackTrace);
      // Caught here, it no longer reaches crash reports on its own.
      Sentry.captureException(error, stackTrace: stackTrace);
      return _ImportOutcome.failed;
    }

    if (skipped > 0) {
      messenger.showSnackBar(
        SnackBar(content: Text(s.importActivitySkippedLabel(skipped))),
      );
    }
    return stored.isEmpty ? _ImportOutcome.allSkipped : _ImportOutcome.stored;
  }

  void _refreshPages() {
    locator<HomeBloc>().add(const LoadItemsEvent());
    locator<DiaryBloc>().add(const LoadDiaryYearEvent());
    locator<CalendarDayBloc>().add(RefreshCalendarDayEvent());
  }
}
