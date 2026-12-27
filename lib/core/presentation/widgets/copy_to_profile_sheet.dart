import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/send_intake_to_profiles_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_display_name.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/profile_avatar.dart';
import 'package:opennutritracker/generated/l10n.dart';

final _log = Logger('CopyToProfileSheet');

/// Bottom sheet that lets the user pick one or more *other* profiles and
/// copy the given intakes into each. Only profiles other than the active
/// one are listed. A snackbar on the calling screen confirms the copy, or
/// names the profiles that got nothing, or says that the copy failed.
Future<void> showCopyToProfileSheet(
  BuildContext context,
  List<IntakeEntity> intakes,
) async {
  final getProfiles = locator<GetProfilesUsecase>();
  final activeId = getProfiles.activeProfileId;
  final otherProfiles =
      getProfiles.getProfiles().where((p) => p.id != activeId).toList();
  if (otherProfiles.isEmpty) return;

  final messenger = ScaffoldMessenger.of(context);
  final outcome = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) =>
        _CopyToProfileSheet(intakes: intakes, otherProfiles: otherProfiles),
  );

  if (outcome != null) {
    messenger.showSnackBar(SnackBar(content: Text(outcome)));
  }
}

class _CopyToProfileSheet extends StatefulWidget {
  final List<IntakeEntity> intakes;
  final List<ProfileEntity> otherProfiles;

  const _CopyToProfileSheet({
    required this.intakes,
    required this.otherProfiles,
  });

  @override
  State<_CopyToProfileSheet> createState() => _CopyToProfileSheetState();
}

class _CopyToProfileSheetState extends State<_CopyToProfileSheet> {
  final _selectedIds = <String>{};
  bool _copying = false;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              s.copyToProfileLabel,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final profile in widget.otherProfiles)
                  Semantics(
                    identifier: 'copy-to-profile-item',
                    child: CheckboxListTile(
                      value: _selectedIds.contains(profile.id),
                      onChanged: _copying
                          ? null
                          : (checked) => setState(() {
                                if (checked == true) {
                                  _selectedIds.add(profile.id);
                                } else {
                                  _selectedIds.remove(profile.id);
                                }
                              }),
                      secondary: ProfileAvatar(profile: profile),
                      title: Text(profileDisplayName(context, profile)),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Semantics(
              identifier: 'copy-to-profile-confirm',
              child: FilledButton(
                onPressed:
                    _selectedIds.isEmpty || _copying ? null : _onConfirm,
                child: _copying
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(s.copyActionLabel),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _onConfirm() async {
    // Checked here, not only through the disabled button: a second tap can
    // land before the rebuild that disables it.
    if (_copying) return;
    setState(() => _copying = true);
    final targets = widget.otherProfiles
        .where((p) => _selectedIds.contains(p.id))
        .toList();
    List<ProfileEntity>? skipped;
    try {
      skipped = await locator<SendIntakeToProfilesUsecase>()
          .copyToProfiles(widget.intakes, targets);
    } catch (error, stackTrace) {
      _log.severe('Could not copy to every profile', error, stackTrace);
    }
    // Closed during the copy, the sheet stays mounted while it slides out:
    // another pop would close the main screen below it.
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
    final s = S.of(context);
    // Closes after a failure too: copying again from here would give the
    // profiles that were copied to before it a second entry.
    Navigator.of(context).pop(switch (skipped) {
      null => s.copyToProfileFailedSnackbar,
      [] => s.copiedToProfileSnackbar,
      final skipped => s.copyToProfileSkippedSnackbar(
        skipped.map((p) => profileDisplayName(context, p)).join(', '),
      ),
    });
  }
}
