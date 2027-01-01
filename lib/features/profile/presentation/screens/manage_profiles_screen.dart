import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/mix_in_shared_recent_foods_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/blocking_progress.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/profile/presentation/screens/profile_editor_screen.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_display_name.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_switch_coordinator.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/profile_avatar.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/profile_switcher_sheet.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/health_sync_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

class ManageProfilesScreen extends StatefulWidget {
  const ManageProfilesScreen({super.key});

  @override
  State<ManageProfilesScreen> createState() => _ManageProfilesScreenState();
}

class _ManageProfilesScreenState extends State<ManageProfilesScreen> {
  static const double _addButtonClearance =
      56 + 2 * kFloatingActionButtonMargin;

  final _log = Logger('ManageProfilesScreen');
  late List<ProfileEntity> _profiles;
  late String _activeId;
  late ProfileStamp _shownProfile;

  /// The active profile's choice to share recent foods, or null until read.
  bool? _sharesRecentFoods;

  @override
  void initState() {
    super.initState();
    _reload();
    _loadSharesRecentFoods();
  }

  Future<void> _loadSharesRecentFoods() async {
    bool? shares;
    try {
      shares = (await locator<GetConfigUsecase>().getConfig()).shareRecentFoods;
    } catch (error) {
      // Such as a profile switch in progress. No switch is shown then.
      _log.warning('Could not read the sharing choice: ${error.runtimeType}');
    }
    if (mounted) setState(() => _sharesRecentFoods = shares);
  }

  Future<void> _setSharesRecentFoods(bool value) async {
    try {
      // Dropped when the profile named on this screen is no longer active:
      // one profile's choice must never land in another.
      await withTrackedDayLockOnProfile(
        () => locator<AddConfigUsecase>().setConfigShareRecentFoods(value),
        startedOn: _shownProfile,
      );
    } catch (error) {
      _log.warning('Could not save the sharing choice: ${error.runtimeType}');
    }
    // The stored value, so a failed save never shows as done.
    await _loadSharesRecentFoods();
  }

  void _reload() {
    final getProfiles = locator<GetProfilesUsecase>();
    _profiles = getProfiles.getProfiles();
    _activeId = getProfiles.activeProfileId;
    _shownProfile = ProfileStamp.now();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final active = _profiles.where((p) => p.id == _activeId).firstOrNull;
    final sharesRecentFoods = _sharesRecentFoods;
    return Scaffold(
      appBar: AppBar(title: Text(s.manageProfilesLabel)),
      floatingActionButton: Semantics(
        identifier: 'manage-profiles-add',
        child: FloatingActionButton.extended(
          onPressed: () async {
            await showAddProfileDialog(context);
            if (mounted) setState(_reload);
          },
          icon: const Icon(Icons.add),
          label: Text(s.addProfileLabel),
        ),
      ),
      body: ListView(
        children: [
          for (final profile in _profiles)
            ListTile(
              leading: ProfileAvatar(profile: profile),
              title: Text(profileDisplayName(context, profile)),
              subtitle: profile.id == _activeId
                  ? Text(s.profileActiveLabel)
                  : null,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    identifier: 'manage-profiles-edit',
                    child: IconButton(
                      tooltip:
                          '${s.editProfileTitle}: '
                          '${profileDisplayName(context, profile)}',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _onEdit(profile),
                    ),
                  ),
                  if (_profiles.length > 1)
                    Semantics(
                      identifier: 'manage-profiles-delete',
                      child: IconButton(
                        tooltip:
                            '${s.dialogDeleteLabel}: '
                            '${profileDisplayName(context, profile)}',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _deleteOrExplain(profile),
                      ),
                    ),
                ],
              ),
            ),
          // Each profile decides for itself, so this is the active one's
          // choice, and with a single profile there is nobody to share with.
          if (_profiles.length > 1 &&
              active != null &&
              sharesRecentFoods != null) ...[
            const Divider(),
            Semantics(
              identifier: 'manage-profiles-share-recent-foods',
              child: SwitchListTile(
                title: Text(s.shareRecentFoodsTitle),
                subtitle: Text(
                  s.shareRecentFoodsSubtitle(
                    profileDisplayName(context, active),
                    MixInSharedRecentFoodsUsecase.maxFoodsPerProfile,
                  ),
                ),
                value: sharesRecentFoods,
                onChanged: _setSharesRecentFoods,
              ),
            ),
            // Room to scroll the text clear of the add button.
            const SizedBox(height: _addButtonClearance),
          ],
        ],
      ),
    );
  }

  Future<void> _onEdit(ProfileEntity profile) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ProfileEditorScreen(
          profile: profile,
          // Not the editor's result: Back during the save closes the editor
          // before the new name is stored.
          onSaved: () {
            if (mounted) setState(_reload);
          },
        ),
      ),
    );
  }

  /// Deleting the active profile first switches to another one. When that
  /// fails, nothing was deleted, and the message says so.
  Future<void> _deleteOrExplain(ProfileEntity profile) async {
    final messenger = ScaffoldMessenger.of(context);
    final wasActive = profile.id == _activeId;
    try {
      await _onDelete(profile);
    } catch (_) {
      final activeId = locator<GetProfilesUsecase>().activeProfileId;
      if (!wasActive || activeId != profile.id) rethrow;
      ProfileSwitchCoordinator.reloadShownTabs();
      if (messenger.mounted) {
        ProfileSwitchCoordinator.showSwitchFailed(messenger);
      }
    }
  }

  Future<void> _onDelete(ProfileEntity profile) async {
    final s = S.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.deleteProfileConfirmTitle),
        // Its text would be cut off at a large font on a small screen.
        scrollable: true,
        content: Text(
          '${profileDisplayName(context, profile)}\n\n'
          '${s.deleteProfileConfirmContent}',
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
    if (confirmed != true || !mounted) return;
    await ProfileSwitchCoordinator.whileSwitching(() => _delete(profile));
  }

  Future<void> _delete(ProfileEntity profile) async {
    final s = S.of(context);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    // Deleting the active profile switches to another first. The coordinator
    // moves the tabs onto it, also when the deletion fails after that or this
    // screen is gone: they would go on showing the deleted profile.
    final wasActive = profile.id == _activeId;
    try {
      final exportCleared = await runBehindProgress(
        navigator,
        () => locator<DeleteProfileUsecase>().deleteProfile(profile),
      );
      if (!exportCleared) showHealthEntriesRemain(messenger, s);
    } finally {
      final active = locator<GetProfilesUsecase>().getActiveProfile();
      if (wasActive &&
          active != null &&
          active.id != profile.id &&
          navigator.mounted) {
        await locator<ProfileSwitchCoordinator>().switchTo(
          navigator.context,
          active,
        );
      } else if (mounted) {
        setState(_reload);
      }
    }
  }
}
