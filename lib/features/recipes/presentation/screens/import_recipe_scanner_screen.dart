import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/presentation/scanner_orientation_mixin.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/try_camera.dart';
import 'package:opennutritracker/features/recipes/domain/entity/shared_recipe_payload.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

class ImportRecipeScannerArguments {
  /// QR text already captured by the standard barcode scanner. When set,
  /// the import screen skips its own camera and goes straight to the
  /// confirm dialog so the user doesn't have to point the camera twice.
  final String? initialCode;

  const ImportRecipeScannerArguments({this.initialCode});
}

class ImportRecipeScannerScreen extends StatefulWidget {
  const ImportRecipeScannerScreen({super.key});

  @override
  State<ImportRecipeScannerScreen> createState() =>
      _ImportRecipeScannerScreenState();
}

class _ImportRecipeScannerScreenState extends State<ImportRecipeScannerScreen>
    with WidgetsBindingObserver, ScannerOrientationMixin {
  static final _log = Logger('ImportRecipeScannerScreen');

  bool _isProcessing = false;
  bool _handledInitialCode = false;
  late final MobileScannerController _cameraController;

  @override
  void initState() {
    super.initState();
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
        args is ImportRecipeScannerArguments &&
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
        title: Text(S.of(context).importRecipeLabel),
        actions: [
          IconButton(
            icon: const Icon(Icons.keyboard_outlined),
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
    // onDetect call queued by mobile_scanner while the QR is still
    // in frame can't pass the gate. Without this, two detections
    // fired in the same microtask window both reach the dialog.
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
        title: Text(S.of(ctx).pasteCodeLabel),
        content: TextField(
          controller: controller,
          maxLines: 5,
          decoration: InputDecoration(
            hintText: S.of(ctx).pasteCodeHint,
            border: const OutlineInputBorder(),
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
            child: Text(S.of(ctx).importRecipeLabel),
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
      final payload = SharedRecipePayload.fromJsonString(raw);
      if (!mounted) return;
      final confirmed = await _showConfirmDialog(payload);
      if (confirmed == true && mounted) {
        await locator<SaveRecipeUseCase>().save(
          payload.toRecipeEntity(),
          totalWeightOverridden: payload.totalWeightOverridden,
        );
        locator<RecipesBloc>().add(const LoadRecipesEvent());
        if (mounted) {
          // Back during the save has left this screen already, and it stays
          // mounted while it slides out: another pop would close the screen
          // below it.
          if (ModalRoute.of(context)?.isCurrent != false) {
            Navigator.of(context).pop();
          }
          didPop = true;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(S.of(context).importRecipeSuccessLabel)),
          );
        }
      }
    } on SharedRecipeParseException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.of(context).importRecipeErrorLabel)),
        );
      }
    } finally {
      // Don't reset the flag on the success-and-pop path. Navigator.pop
      // schedules the pop for the next frame, so a buffered onDetect
      // that mobile_scanner emits in the same microtask would otherwise
      // pass the gate and show a second confirm dialog — except by
      // then the scanner has popped, so the dialog appears on the
      // recipes screen.
      if (mounted && !didPop) {
        setState(() => _isProcessing = false);
      }
    }
  }

  Future<bool?> _showConfirmDialog(SharedRecipePayload payload) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(payload.name),
        content: Text(
          S.of(ctx).importRecipeConfirmContent(payload.ingredients.length),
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
}
