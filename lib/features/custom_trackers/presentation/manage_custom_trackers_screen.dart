import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/empty_hint.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/custom_trackers/presentation/bloc/manage_custom_trackers_bloc.dart';
import 'package:opennutritracker/features/custom_trackers/presentation/widgets/custom_tracker_dialog.dart';
import 'package:opennutritracker/features/custom_trackers/presentation/widgets/custom_tracker_icon_display.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Creates, renames and deletes the active profile's custom trackers (#1304).
class ManageCustomTrackersScreen extends StatefulWidget {
  const ManageCustomTrackersScreen({super.key});

  @override
  State<ManageCustomTrackersScreen> createState() =>
      _ManageCustomTrackersScreenState();
}

class _ManageCustomTrackersScreenState
    extends State<ManageCustomTrackersScreen> {
  static final _log = Logger('ManageCustomTrackersScreen');

  late final ManageCustomTrackersBloc _bloc =
      locator<ManageCustomTrackersBloc>()..add(const LoadCustomTrackersEvent());

  @override
  void dispose() {
    _bloc.close();
    super.dispose();
  }

  Future<void> _openEditor([CustomTrackerEntity? existing]) => showDialog<void>(
    context: context,
    builder: (_) => CustomTrackerDialog(
      existing: existing,
      onSave: (name, icon) =>
          _bloc.save(name: name, icon: icon, existing: existing),
    ),
  );

  Future<void> _delete(CustomTrackerEntity tracker, int eventCount) async {
    final s = S.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (eventCount > 0) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(s.customTrackerDeleteConfirmTitle),
          content: SingleChildScrollView(
            child: Text(
              s.customTrackerDeleteConfirmContent(tracker.name, eventCount),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(s.dialogCancelLabel),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(s.dialogDeleteLabel),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    try {
      await _bloc.delete(tracker);
    } catch (error, stackTrace) {
      _log.severe('Could not delete a custom tracker', error, stackTrace);
      messenger.showSnackBar(
        SnackBar(content: Text(s.customTrackerSaveErrorLabel)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.manageCustomTrackersLabel)),
      floatingActionButton: Semantics(
        identifier: 'custom-trackers-add',
        child: FloatingActionButton.extended(
          onPressed: _openEditor,
          icon: const Icon(Icons.add_rounded),
          label: Text(s.customTrackerAddLabel),
        ),
      ),
      body: BlocBuilder<ManageCustomTrackersBloc, ManageCustomTrackersState>(
        bloc: _bloc,
        builder: (context, state) {
          if (state is! ManageCustomTrackersLoaded) return const SizedBox();
          if (state.trackers.isEmpty) {
            return Center(
              child: EmptyHint(
                icon: Icons.add_task_rounded,
                title: s.customTrackersEmptyLabel,
              ),
            );
          }
          return Semantics(
            identifier: 'custom-trackers-list',
            child: ListView.builder(
              // Clears the button that floats over the end of the list.
              padding: const EdgeInsets.only(bottom: 96),
              itemCount: state.trackers.length,
              itemBuilder: (context, index) {
                final tracker = state.trackers[index];
                return _tile(tracker, state.eventCounts[tracker.id] ?? 0);
              },
            ),
          );
        },
      ),
    );
  }

  Widget _tile(CustomTrackerEntity tracker, int eventCount) {
    final s = S.of(context);
    return ListTile(
      leading: Icon(
        tracker.icon.iconData,
        color: Theme.of(context).colorScheme.primary,
      ),
      title: AutoSizeText(
        tracker.name,
        maxLines: 1,
        minFontSize: 12,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(s.customTrackerEntryCountLabel(eventCount)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: s.customTrackerEditLabel(tracker.name),
            onPressed: () => _openEditor(tracker),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: s.customTrackerDeleteLabel(tracker.name),
            onPressed: () => _delete(tracker, eventCount),
          ),
        ],
      ),
    );
  }
}
