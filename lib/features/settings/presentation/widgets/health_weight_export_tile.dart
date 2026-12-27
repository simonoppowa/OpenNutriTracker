import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/usecase/export_weights_to_health_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/health_sync_screen.dart'
    show healthPlatformName;
import 'package:opennutritracker/generated/l10n.dart';

/// Settings → Health sync: the switch for writing logged weights to Health
/// Connect / Apple Health (#1639).
///
/// Keeps its own state, apart from the workout import above it: the two are
/// separate opt-ins with separate permissions.
class HealthWeightExportTile extends StatefulWidget {
  const HealthWeightExportTile({super.key});

  @override
  State<HealthWeightExportTile> createState() => _HealthWeightExportTileState();
}

class _HealthWeightExportTileState extends State<HealthWeightExportTile>
    with WidgetsBindingObserver {
  final _log = Logger('HealthWeightExportTile');
  final _export = locator<ExportWeightsToHealthUsecase>();

  /// Null until the first answer.
  HealthWeightExportStatus? _status;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// The user may be back from allowing or withdrawing access.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    var status = await _export.getStatus();
    if (!mounted) return;
    setState(() => _status = status);
    if (!status.isEnabled || status.pendingCount == 0) return;
    await _export.writePending();
    status = await _export.getStatus();
    if (mounted) setState(() => _status = status);
  }

  Future<void> _onChanged(bool enabled) async {
    // As with the workout import (#926): what is written is disclosed, and
    // agreed to, before the platform is asked. Any other way out of the
    // dialog leaves the switch off.
    if (enabled && !await _confirmDisclosure()) return;
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      if (!enabled) {
        await _export.disable();
      } else if (!await _export.enable()) {
        _showNotAllowed();
      }
    } catch (error, stackTrace) {
      _log.warning('Switching the weight export failed', error, stackTrace);
      if (enabled) _showNotAllowed();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await _refresh();
  }

  void _showNotAllowed() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          S.of(context).healthWeightExportNotAllowedLabel(healthPlatformName),
        ),
      ),
    );
  }

  Future<bool> _confirmDisclosure() async {
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        final s = S.of(context);
        return AlertDialog(
          scrollable: true,
          title: Text(s.healthWeightExportDisclosureTitle(healthPlatformName)),
          content: Text(s.healthWeightExportDisclosureBody(healthPlatformName)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(s.dialogCancelLabel),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(s.healthSyncDisclosureContinueAction),
            ),
          ],
        );
      },
    );
    return accepted ?? false;
  }

  String _subtitle(S s, HealthWeightExportStatus? status) {
    if (status != null && status.isEnabled) {
      if (!status.isPermitted) {
        return s.healthWeightExportAccessLostLabel(healthPlatformName);
      }
      if (status.pendingCount > 0) {
        return s.healthWeightExportPendingLabel(status.pendingCount);
      }
    }
    return s.healthWeightExportSubtitle;
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final status = _status;
    final isEnabled = status?.isEnabled ?? false;
    // Switching off must stay possible when the health store is gone.
    final canChange =
        status != null && !_busy && (status.isAvailable || isEnabled);
    return Semantics(
      identifier: 'health-sync-weight-export',
      child: SwitchListTile(
        secondary: const Icon(Icons.monitor_weight_outlined),
        title: Text(s.healthWeightExportLabel(healthPlatformName)),
        subtitle: Text(_subtitle(s, status)),
        value: isEnabled,
        onChanged: canChange ? _onChanged : null,
      ),
    );
  }
}
