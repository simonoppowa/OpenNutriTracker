import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:opennutritracker/core/data/repository/kept_barcode_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/presentation/scanner_orientation_mixin.dart';
import 'package:opennutritracker/core/presentation/widgets/error_dialog.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/app_settings.dart';
import 'package:opennutritracker/core/utils/barcode_validator.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/shared_payload_router.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_time.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/create_custom_food_dialog.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/features/home/presentation/screens/import_activity_scanner_screen.dart';
import 'package:opennutritracker/features/home/presentation/screens/import_meal_scanner_screen.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/import_recipe_scanner_screen.dart';
import 'package:opennutritracker/features/scanner/presentation/scanner_bloc.dart';
import 'package:opennutritracker/features/scanner/presentation/widgets/camera_denied_view.dart';
import 'package:opennutritracker/features/scanner/presentation/widgets/keep_for_later_panel.dart';
import 'package:opennutritracker/features/scanner/presentation/widgets/scanner_loading_view.dart';
import 'package:opennutritracker/features/scanner/util/barcode_check_digit.dart';
import 'package:opennutritracker/generated/l10n.dart';

class ScannerScreen extends StatefulWidget {
  /// Opens the system settings and reports whether that worked; replaceable in
  /// tests.
  final Future<bool> Function() openSettings;

  const ScannerScreen({super.key, this.openSettings = openAppSettings});

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen>
    with WidgetsBindingObserver, ScannerOrientationMixin {
  final log = Logger('ScannerScreen');

  String? _scannedBarcode;
  IntakeTypeEntity? _intakeTypeEntity;
  LogTray? _logTray;
  LogTime? _logTime;
  DateTime? _day;
  bool _pickMode = false;
  // BlocBuilder can rebuild for [ScannerLoadedState] more than once before
  // the scanner route is fully unmounted (e.g. the route-transition's
  // parent rebuild propagates down). Without this latch, the second
  // microtask races against the now-removed scanner and ends up popping
  // whichever route is on top — in the recipe ingredient flow that's the
  // quantity-dialog bottom sheet, which then crashes with a result-type
  // mismatch. The latch makes the post-load navigation idempotent.
  bool _navigatedAfterLoad = false;

  /// Whether the user is in the system settings to allow the camera. Set only
  /// by the button for it: closing the system's permission prompt resumes the
  /// app too, and must not bring up the next prompt.
  bool _openedSettings = false;

  final _keptAmountController = TextEditingController();

  late ScannerBloc _scannerBloc;
  // MobileScanner stops but doesn't dispose externally-owned controllers.
  late final MobileScannerController _cameraController;

  @override
  void initState() {
    super.initState();
    _scannerBloc = locator<ScannerBloc>();
    _cameraController = MobileScannerController();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_cameraController.dispose());
    _keptAmountController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _openedSettings) {
      _openedSettings = false;
      unawaited(_tryCamera(_cameraController.start));
      return;
    }
    if (!_cameraController.value.hasCameraPermission) return;
    switch (state) {
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        unawaited(_tryCamera(_cameraController.stop));
      case AppLifecycleState.resumed:
        unawaited(_tryCamera(_cameraController.start));
      case AppLifecycleState.inactive:
        break;
    }
  }

  Future<void> _openSettings() async {
    // A second quick tap would open them twice.
    if (_openedSettings) return;
    _openedSettings = true;
    final messenger = ScaffoldMessenger.of(context);
    final errorText = S.of(context).scannerOpenSettingsFailed;
    if (await widget.openSettings()) return;
    _openedSettings = false;
    if (!mounted) return;
    messenger.showSnackBar(SnackBar(content: Text(errorText)));
  }

  /// For camera calls that nobody awaits. The controller throws when it is
  /// used while the camera is still starting, for example when the app comes
  /// back during a restart. The camera carries on, so there is nothing to show.
  Future<void> _tryCamera(Future<void> Function() call) async {
    try {
      await call();
    } on Exception catch (error, stackTrace) {
      log.warning('The camera call failed', error, stackTrace);
    }
  }

  @override
  void didChangeDependencies() {
    final args =
        ModalRoute.of(context)?.settings.arguments as ScannerScreenArguments;
    _intakeTypeEntity = args.intakeTypeEntity;
    _logTime = args.logTime;
    _day = args.logTime?.value ?? args.day;
    _logTray = args.logTray;
    _pickMode = args.pickMode;
    if (args.initialBarcode != null && _scannedBarcode == null) {
      _scannedBarcode = args.initialBarcode;
      _scannerBloc.add(ScannerLoadProductEvent(barcode: args.initialBarcode!));
    }
    super.didChangeDependencies();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    return BlocBuilder<ScannerBloc, ScannerState>(
      bloc: _scannerBloc,
      builder: (context, state) {
        if (state is ScannerInitial) {
          if (_scannedBarcode != null) {
            return Scaffold(
              backgroundColor: palette.canvas,
              appBar: AppBar(backgroundColor: palette.canvas),
              body: const Center(child: CircularProgressIndicator()),
            );
          }
          return _getScannerContent(context);
        } else if (state is ScannerLoadingState) {
          return Scaffold(
            backgroundColor: palette.canvas,
            appBar: AppBar(backgroundColor: palette.canvas),
            body: ScannerLoadingView(
              keepForLater: _pickMode
                  ? null
                  : KeepForLaterPanel(
                      hint: S.of(context).keepForLaterSlowHint,
                      amountController: _keptAmountController,
                      usesImperialUnits: state.usesImperialUnits,
                      onKeep: _keepForLater,
                    ),
            ),
          );
        } else if (state is ScannerLoadedState) {
          // Push new route after build
          if (!_navigatedAfterLoad) {
            _navigatedAfterLoad = true;
            Future.microtask(() {
              if (!context.mounted || !_returnToScanner()) return;
              if (_pickMode) {
                // Recipe ingredient picker — hand the loaded MealEntity back
                // to whoever pushed us instead of routing into the meal-detail
                // logging flow.
                Navigator.of(context).pop(state.product);
                return;
              }
              // Typed while the lookup was still running.
              final amount = KeepForLaterPanel.parseAmount(
                _keptAmountController.text,
              );
              Navigator.of(context).pushReplacementNamed(
                NavigationOptions.mealDetailRoute,
                arguments: MealDetailScreenArguments(
                  state.product,
                  _intakeTypeEntity!,
                  _day!,
                  state.usesImperialUnits,
                  logTray: _logTray,
                  typedAmount: amount == null
                      ? null
                      : (value: amount, inOunces: state.usesImperialUnits),
                  logTime: _logTime,
                ),
              );
            });
          }
        } else if (state is ScannerFailedState) {
          return Scaffold(
            backgroundColor: palette.canvas,
            appBar: AppBar(backgroundColor: palette.canvas),
            body: Center(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ErrorDialog(
                      errorText: switch (state.type) {
                        ScannerFailedStateType.productNotFound =>
                          S.of(context).errorProductNotFound,
                        ScannerFailedStateType.offDisabled =>
                          S.of(context).errorProductNotFoundOffDisabled,
                        ScannerFailedStateType.offline =>
                          S.of(context).scannerOfflineLabel,
                        ScannerFailedStateType.error =>
                          S.of(context).errorFetchingProductData,
                      },
                      onRefreshPressed: _onRefreshButtonPressed,
                    ),
                    if (_offersCustomFood(state.type))
                      _createCustomFoodButton(state.usesImperialUnits),
                    if (_keepHintFor(context, state.type) case final hint?)
                      KeepForLaterPanel(
                        hint: hint,
                        amountController: _keptAmountController,
                        usesImperialUnits: state.usesImperialUnits,
                        onKeep: _keepForLater,
                      ),
                  ],
                ),
              ),
            ),
          );
        }
        return const SizedBox();
      },
    );
  }

  Scaffold _getScannerContent(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: AppBar(
        backgroundColor: palette.canvas,
        toolbarHeight: MediaQuery.textScalerOf(context).scale(kToolbarHeight),
        title: Text(
          S.of(context).scanProductLabel,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          ValueListenableBuilder(
            valueListenable: _cameraController,
            builder: (context, state, child) {
              final hasTorch =
                  state.isRunning && state.torchState != TorchState.unavailable;
              final isOn =
                  state.torchState == TorchState.on ||
                  state.torchState == TorchState.auto;
              return IconButton(
                icon: Icon(
                  isOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                  // Null leaves a disabled button its own colour.
                  color: isOn || !hasTorch ? null : palette.textMuted,
                ),
                onPressed: hasTorch
                    ? () => _tryCamera(_cameraController.toggleTorch)
                    : null,
              );
            },
          ),
          ValueListenableBuilder(
            valueListenable: _cameraController,
            builder: (context, state, child) => IconButton(
              icon: const Icon(Icons.flip_camera_android_rounded),
              onPressed: state.isRunning
                  ? () => _tryCamera(_cameraController.switchCamera)
                  : null,
            ),
          ),
          buildPortraitLockAction(context),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              // The scanner keeps the constraints it has without the stack.
              fit: StackFit.passthrough,
              children: [
                MobileScanner(
                  controller: _cameraController,
                  onDetect: (capture) {
                    if (_scannedBarcode != null) return;
                    final List<Barcode> barcodes = capture.barcodes;
                    for (final barcode in barcodes) {
                      final raw = barcode.rawValue;
                      if (raw == null) continue;

                      // Shared-QR codes generated by the app's share dialog
                      // arrive as plain text/url (not BarcodeType.product). If
                      // one of these is recognised, hand off to the matching
                      // import screen with the already-scanned code so the
                      // user doesn't have to scan a second time. In pick mode
                      // (recipe ingredient picker) we ignore these — handing
                      // off would silently abandon the recipe builder mid-edit,
                      // and a shared meal/recipe/activity isn't a single
                      // ingredient anyway.
                      if (!_pickMode) {
                        final kind = classifySharedPayload(raw);
                        if (kind != null) {
                          _scannedBarcode = raw;
                          log.fine('Shared payload found: $kind');
                          _routeToSharedImport(kind, raw);
                          return;
                        }
                      }

                      if (barcode.type == BarcodeType.product) {
                        _scannedBarcode = raw;
                        log.fine('Barcode found: $raw');
                        _scannerBloc.add(ScannerLoadProductEvent(barcode: raw));
                      }
                    }
                  },
                ),
                // Beside the scanner, not around it: the scanner starts the
                // camera, and so changes the controller, while it is built.
                Positioned.fill(
                  child: ValueListenableBuilder(
                    valueListenable: _cameraController,
                    builder: (context, state, child) =>
                        state.error?.errorCode ==
                            MobileScannerErrorCode.permissionDenied
                        // The scanner has its own message behind the view.
                        ? BlockSemantics(
                            child: CameraDeniedView(
                              onOpenSettings: _openSettings,
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            // The app draws edge to edge, so the button clears the
            // navigation bar itself.
            padding: EdgeInsets.fromLTRB(
              Dimens.spacing16,
              Dimens.spacing16,
              Dimens.spacing16,
              Dimens.spacing16 + MediaQuery.paddingOf(context).bottom,
            ),
            child: Semantics(
              identifier: 'scanner-manual-entry-open',
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  shape: Dimens.shapeM,
                  side: BorderSide(color: palette.border, width: Dimens.hairline),
                  padding: const EdgeInsets.symmetric(vertical: Dimens.spacing16),
                ),
                icon: const Icon(Icons.keyboard_rounded),
                label: Text(S.of(context).scannerManualEntryButton),
                onPressed: () => _showManualEntryDialog(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showManualEntryDialog(BuildContext context) async {
    final controller = TextEditingController();
    final rootMessenger = ScaffoldMessenger.of(context);
    final invalidMessage = S.of(context).scannerManualEntryInvalid;

    final submitted = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          shape: Dimens.shapeL,
          title: Text(S.of(dialogContext).scannerManualEntryDialogTitle),
          content: Semantics(
            identifier: 'scanner-manual-entry-field',
            child: TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(14),
              ],
              decoration: InputDecoration(
                hintText: S.of(dialogContext).scannerManualEntryFieldHint,
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(S.of(dialogContext).scannerManualEntryCancel),
            ),
            Semantics(
              identifier: 'scanner-manual-entry-submit',
              child: TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(controller.text.trim()),
                child: Text(S.of(dialogContext).scannerManualEntrySubmit),
              ),
            ),
          ],
        );
      },
    );

    if (!mounted) return;
    if (submitted == null || submitted.isEmpty) return;

    if (!isValidBarcodeCheckDigit(submitted)) {
      rootMessenger.showSnackBar(SnackBar(content: Text(invalidMessage)));
      return;
    }

    _scannedBarcode = submitted;
    log.fine('Manual barcode entered: $submitted');
    _scannerBloc.add(ScannerLoadProductEvent(barcode: submitted));
  }

  /// Whether the scanner may still be left for what the camera found, with the
  /// manual entry dialog closed if it lay on top: the camera also finds things
  /// behind it, and pop and pushReplacement act on the top route.
  ///
  /// False once Back has left the scanner, which stays mounted while it slides
  /// out.
  bool _returnToScanner() {
    if (!mounted) return false;
    final scanner = ModalRoute.of(context);
    if (scanner == null || !scanner.isActive) return false;
    Navigator.of(context).popUntil((route) => route == scanner);
    return true;
  }

  void _routeToSharedImport(SharedPayloadKind kind, String code) {
    // Pick-mode skips shared-payload handling entirely (see onDetect), so
    // by the time we land here `_intakeTypeEntity` and `_day` were set from
    // the logging-flow args.
    final intakeType = _intakeTypeEntity!;
    final day = _day!;
    final navigator = Navigator.of(context);
    Future.microtask(() {
      if (!_returnToScanner()) return;
      switch (kind) {
        case SharedPayloadKind.meal:
          navigator.pushReplacementNamed(
            NavigationOptions.importMealScannerRoute,
            arguments: ImportMealScannerArguments(
              intakeType,
              AddMealExtension.fromIntakeTypeEntity(intakeType),
              day,
              initialCode: code,
            ),
          );
        case SharedPayloadKind.activity:
          navigator.pushReplacementNamed(
            NavigationOptions.importActivityScannerRoute,
            arguments: ImportActivityScannerArguments(initialCode: code),
          );
        case SharedPayloadKind.recipe:
          navigator.pushReplacementNamed(
            NavigationOptions.importRecipeScannerRoute,
            arguments: ImportRecipeScannerArguments(initialCode: code),
          );
      }
    });
  }

  /// What to say above the "keep for later" offer, or null for none. A
  /// server error makes no offer: a retry is the answer to that. Neither
  /// does pick mode, which has no day or meal to keep the barcode for.
  String? _keepHintFor(BuildContext context, ScannerFailedStateType type) {
    if (_pickMode) return null;
    return switch (type) {
      ScannerFailedStateType.productNotFound =>
        S.of(context).keepForLaterNotFoundHint,
      ScannerFailedStateType.offline => S.of(context).keepForLaterOfflineHint,
      // Later would not find it either while the source is switched off.
      ScannerFailedStateType.offDisabled ||
      ScannerFailedStateType.error => null,
    };
  }

  Future<void> _keepForLater(double? amount, bool amountInOunces) async {
    // The lookup may still be running: from here on its answer must not
    // open the detail screen over this one.
    if (_navigatedAfterLoad) return;
    _navigatedAfterLoad = true;
    final messenger = ScaffoldMessenger.of(context);
    final l10n = S.of(context);
    try {
      await locator<KeptBarcodeRepository>().keep(
        barcode: _scannedBarcode!,
        day: _day!,
        intakeType: _intakeTypeEntity!,
        amount: amount,
        amountInOunces: amountInOunces,
      );
    } catch (error, stackTrace) {
      log.severe('Could not keep a barcode', error, stackTrace);
      messenger.showSnackBar(SnackBar(content: Text(l10n.keepForLaterFailed)));
      // Rebuilt, so that an answer that came in meanwhile is used after all.
      if (mounted) setState(() => _navigatedAfterLoad = false);
      return;
    }
    messenger.showSnackBar(SnackBar(content: Text(l10n.keepForLaterSaved)));
    if (mounted) Navigator.of(context).pop();
  }

  void _onRefreshButtonPressed() {
    final barcode = _scannedBarcode;
    if (barcode != null) {
      _scannerBloc.add(ScannerLoadProductEvent(barcode: barcode));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.of(context).errorFetchingProductData)),
      );
    }
  }

  /// Whether a failed scan can go on to a custom food: only where the lookup
  /// answered that nothing has the code. Pick mode (the recipe ingredient
  /// picker) offers none: the editor logs or saves the meal and never hands
  /// it back to the picker.
  bool _offersCustomFood(ScannerFailedStateType type) =>
      !_pickMode &&
      (type == ScannerFailedStateType.productNotFound ||
          type == ScannerFailedStateType.offDisabled);

  Widget _createCustomFoodButton(bool usesImperialUnits) => Padding(
    padding: const EdgeInsets.fromLTRB(
      Dimens.spacing24,
      Dimens.spacing8,
      Dimens.spacing24,
      0,
    ),
    child: Semantics(
      identifier: 'scanner-not-found-create-custom-food',
      child: FilledButton.tonalIcon(
        onPressed: () => _onCreateCustomFoodPressed(usesImperialUnits),
        icon: const Icon(Icons.add_circle_outline),
        label: Text(S.of(context).noResultsCreateCustomFood),
      ),
    ),
  );

  void _onCreateCustomFoodPressed(bool usesImperialUnits) {
    showCreateCustomFoodDialog(
      context,
      onConfirm: () => _openEditMealScreen(usesImperialUnits),
    );
  }

  /// Replaces the scanner with the custom-meal editor, the scanned barcode
  /// in its Barcode field. Saved, the meal is what the next scan of that
  /// code finds first (SearchProductByBarcodeUseCase).
  void _openEditMealScreen(bool usesImperialUnits) {
    final barcode = _scannedBarcode;
    // The editor only shows a code shaped like a retail barcode; any other
    // would be kept hidden on the meal, so it gets an internal id instead.
    final code = barcode != null && isBarcodeFormatValid(barcode)
        ? barcode
        : null;
    Navigator.of(context).pushReplacementNamed(
      NavigationOptions.editMealRoute,
      arguments: EditMealScreenArguments(
        _day!,
        MealEntity.empty(code: code),
        _intakeTypeEntity!,
        usesImperialUnits,
        logTray: _logTray,
        logTime: _logTime,
      ),
    );
  }
}

class ScannerScreenArguments {
  // `day` and `intakeTypeEntity` are required for the normal logging flow
  // (the scanner routes into MealDetailScreen, which needs both). In
  // [ScannerScreenArguments.pick] they're left null because the screen
  // simply pops the scanned [MealEntity] back to its caller — the recipe
  // ingredient picker doesn't yet know which day or intake the user will
  // attach it to.
  final DateTime? day;
  final IntakeTypeEntity? intakeTypeEntity;
  final String? initialBarcode;
  final bool pickMode;

  /// The add-food screen's "To log" list, passed on to the detail screen a
  /// scan opens so that it adds there instead of logging.
  final LogTray? logTray;

  /// The add-food screen's date and time, passed on to the detail screen a
  /// scan opens, where it takes the place of [day].
  final LogTime? logTime;

  ScannerScreenArguments(
    DateTime forDay,
    IntakeTypeEntity forIntakeType, {
    this.initialBarcode,
    this.logTray,
    this.logTime,
  })  : day = forDay,
        intakeTypeEntity = forIntakeType,
        pickMode = false;

  /// Opens the scanner in "pick" mode: on a successful product load it pops
  /// the resulting [MealEntity] back to the caller instead of routing into
  /// the meal-detail logging screen. Used by the recipe ingredient picker.
  ScannerScreenArguments.pick({this.initialBarcode})
      : day = null,
        logTray = null,
        logTime = null,
        intakeTypeEntity = null,
        pickMode = true;
}
