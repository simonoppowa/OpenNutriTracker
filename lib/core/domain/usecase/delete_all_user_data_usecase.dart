import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/daily_reminder_scheduler.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/tracked_day_reconciler.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// Wipes the **active profile's** data, returning that profile to a
/// fresh, un-onboarded state. Used by the Settings "delete all my data"
/// tile. Other profiles and the shared Open Food Facts cache are left
/// untouched — clearing the cache would needlessly slow down food lookups
/// for everyone else sharing the device.
///
/// After this completes, `UserDataSource.hasUserData()` returns false for
/// the active profile, so the next launch (or the explicit navigation back
/// to the onboarding route the caller performs) will land on onboarding.
///
/// One thing it clears is **not** per-profile: the AI credential store, which
/// is keyed by provider and shared by every profile on the device. That is a
/// deliberate exception rather than an oversight — see [deleteAll] — and the
/// confirmation dialog says so. The Support page's "you left a tip" line is
/// the other device-wide flag it clears (#1536).
///
/// The demo wipes its profile through this class too, and next to other
/// profiles it leaves the device-wide part out: see [clearActiveProfile].
class DeleteAllUserDataUsecase {
  final _log = Logger('DeleteAllUserDataUsecase');
  final HiveDBProvider _hiveDBProvider;
  final DailyReminderScheduler _reminders;
  final AiCredentialStorage _aiCredentials;
  final CalorieWidgetStore _calorieWidgetStore;

  /// Tells the running tip jar its record is gone, so a save it is still
  /// retrying does not write the flag back (#1536). A callback rather than
  /// the tip jar itself, which lives in a feature this core class must not
  /// depend on.
  final void Function()? _forgetTipRecord;

  /// Switches off the profile's automatic export and gives up its folder,
  /// leaving the exported file alone (#1356). Must not throw.
  final Future<void> Function()? _stopAutoExport;
  /// Stops sending the profile's daily totals and removes the address and
  /// the secret from the platform keystore (#1674). Safe to call twice.
  final Future<void> Function()? _forgetDailyTotals;

  /// Removes what the profile of this id exported to the health store and
  /// says whether all of it is gone. A callback, like the tip record: the
  /// export reads the diary this class wipes, and most of its tests have
  /// neither a health store nor an export.
  final Future<bool> Function(String profileId)? _clearHealthExport;

  /// Drops what was logged for the profile of this id on the water widget and
  /// is not in its diary yet (#532).
  final Future<void> Function(String profileId)? _clearQueuedWater;

  DeleteAllUserDataUsecase(
    this._hiveDBProvider,
    this._reminders,
    this._aiCredentials, {
    CalorieWidgetStore? calorieWidgetStore,
    void Function()? forgetTipRecord,
    Future<void> Function()? stopAutoExport,
    Future<void> Function()? forgetDailyTotals,
    Future<bool> Function(String profileId)? clearHealthExport,
    Future<void> Function(String profileId)? clearQueuedWater,
  }) : _calorieWidgetStore =
           calorieWidgetStore ?? HomeWidgetCalorieStore(),
       _forgetTipRecord = forgetTipRecord,
       _stopAutoExport = stopAutoExport,
       _forgetDailyTotals = forgetDailyTotals,
       _clearHealthExport = clearHealthExport,
       _clearQueuedWater = clearQueuedWater;

  /// Returns false when meals and water this profile exported may still be in
  /// the health store, which the user then has to remove there. That never
  /// stops the wipe.
  Future<bool> deleteAll() => _wipe(keepShared: false);

  /// Clears what belongs to the active profile alone, and leaves the AI
  /// credentials, the daily reminder and the "you left a tip" line to the
  /// other profiles. Returns what [deleteAll] does.
  ///
  /// Only for a profile that has others beside it. The credentials are then in
  /// use, and whoever is added to such a device shares them anyway, so none is
  /// inherited that would not have been. With no other profile, #892 holds:
  /// use [deleteAll].
  Future<bool> clearActiveProfile() => _wipe(keepShared: true);

  /// The profile wiped is the one active when this is called. Clearing the
  /// health store can take seconds, and boxes are resolved through the
  /// active profile, so a switch meanwhile would otherwise turn the wipe on
  /// a profile nobody asked to wipe.
  Future<bool> _wipe({required bool keepShared}) async {
    final profileId = _hiveDBProvider.activeProfileId;
    final boxSuffix = _hiveDBProvider.activeBoxSuffix;
    _log.info('Clearing the active profile\'s Hive boxes on user request');

    // Before the boxes, not after, and in two halves — either alone leaves
    // the reminder alive. #764 watched an 08:00 ping survive a delete-all,
    // where only uninstalling the app removed it.
    if (!keepShared) await _stopScheduledNotifications();

    // Before the boxes too, or the emptied diary would replace the last
    // export, which may be the only copy left.
    await _stopAutoExport?.call();

    // Before the boxes as well, or the emptied days would still be sent. A
    // failure may not keep the data; it is reported at the end.
    (Object, StackTrace)? stillSending;
    try {
      await _forgetDailyTotals?.call();
    } catch (error, stackTrace) {
      stillSending = (error, stackTrace);
      _log.severe(
        'Could not fully stop sending daily totals (${error.runtimeType})',
        null,
        stackTrace,
      );
    }

    // Closing Sentry before the clear stops any in-flight queue from
    // referencing boxes mid-clear. The user can re-enable crash reporting later from
    // Settings; nothing here re-opens the SDK on its own.
    await Sentry.close();

    // While the record of which days were exported can still be told apart
    // by profile, and before the opt-in goes with the config box.
    final exportCleared = await _clearHealthExport?.call(profileId) ?? true;

    // Only the active profile's own data is cleared. The shared content
    // libraries (custom meals, recipes, activity templates) and the shared
    // app settings belong to every profile, so they're deliberately left
    // alone — wiping them here would take them from the other profiles too.
    //
    // The day boundary is one of those shared settings, so the emptied
    // profile records it straight away, in the same locked step as the
    // clear: rows it writes from here on are keyed by it, not by the
    // midnight an unrecorded history is assumed to use (#1317).
    //
    // Every switch takes the same lock, so which profile is active cannot
    // change between the check and the clear.
    (Object, StackTrace)? stillQueued;
    final stillActive = await withTrackedDayLock(() async {
      stillQueued = await _dropQueuedWater(profileId);
      if (_hiveDBProvider.activeProfileId != profileId) {
        // Its boxes are closed. Without them it is as a new profile is,
        // which records its boundary when it is next switched to.
        await _hiveDBProvider.deleteProfileBoxes(boxSuffix);
        return false;
      }
      await Future.wait([
        _hiveDBProvider.configBox.clear(),
        _hiveDBProvider.intakeBox.clear(),
        _hiveDBProvider.userActivityBox.clear(),
        _hiveDBProvider.userBox.clear(),
        _hiveDBProvider.trackedDayBox.clear(),
        _hiveDBProvider.weightLogBox.clear(),
        _hiveDBProvider.waistLogBox.clear(),
        _hiveDBProvider.bodyFatLogBox.clear(),
        _hiveDBProvider.waterIntakeBox.clear(),
        _hiveDBProvider.fastingBox.clear(),
        _hiveDBProvider.favouriteMealBox.clear(),
        _hiveDBProvider.hiddenRecentBox.clear(),
        _hiveDBProvider.preparedFoodBox.clear(),
        _hiveDBProvider.keptBarcodeBox.clear(),
        _hiveDBProvider.customTrackerBox.clear(),
        _hiveDBProvider.customTrackerEventBox.clear(),
      ]);
      await recordTrackedDayBoundary(ConfigDataSource(_hiveDBProvider));

      // The iOS widget reads its own copy of today's figures from the App
      // Group, not from Hive, so it would keep showing the deleted profile
      // until the next day boundary. Best effort for the same reason as the
      // reminder: a widget plugin failing must not keep the data. After a
      // switch it shows the profile switched to, which clears it itself.
      try {
        await _calorieWidgetStore.clear();
      } catch (error, stackTrace) {
        _log.severe(
          'Could not clear the home-screen widget; it may show the deleted '
          'figures until the day ends',
          error,
          stackTrace,
        );
      }

      // Until the widget was cleared, its button could still be tapped. Under
      // the lock the booking takes as well, or it could put such a tap into
      // the emptied diary first.
      stillQueued = await _dropQueuedWater(profileId);
      return true;
    });

    // Nothing to do unless the call above failed. Not caught here: a reset
    // may not report success while the address and the secret are still
    // stored. The AI credentials next go all the same. After a switch the
    // call would stop the totals of the profile switched to, so the first
    // failure is reported instead.
    try {
      if (stillActive) {
        await _forgetDailyTotals?.call();
      } else if (stillSending case (final error, final stackTrace)) {
        Error.throwWithStackTrace(error, stackTrace);
      }
    } finally {
      if (!keepShared) await _clearShared();
    }
    // The next booking would put that water into the emptied diary.
    if (stillQueued case (final error, final stackTrace)) {
      Error.throwWithStackTrace(error, stackTrace);
    }
    return exportCleared;
  }

  /// Returns what went wrong instead of throwing it: a queue that cannot be
  /// reached must not keep the data.
  Future<(Object, StackTrace)?> _dropQueuedWater(String profileId) async {
    try {
      await _clearQueuedWater?.call(profileId);
      return null;
    } catch (error, stackTrace) {
      _log.severe(
        'Could not clear the water queued on the widget',
        error,
        stackTrace,
      );
      return (error, stackTrace);
    }
  }

  Future<void> _clearShared() async {
    // The device-wide exception. This store is keyed by provider, not by
    // profile, so clearing it takes a credential the other profiles share —
    // which is why the confirmation dialog names it.
    //
    // Keeping it would be the worse trade. The caller lands on onboarding
    // straight after this, and onboarding reads this same store: the profile
    // would come back up already pointed at a provider, already enabled, so
    // whoever set it up next would inherit a working paid key and — for a
    // server the user runs — the address of a machine on someone's network.
    // #892.
    await _aiCredentials.clearAll();

    // The second device-wide exception: the Support page's "you left a tip"
    // line (#1536). It lives in the shared app box, which this wipe otherwise
    // leaves alone, but the tip jar's decision is that this reset clears it.
    // It unlocks nothing, so clearing it takes nothing from the user. The
    // running tip jar forgets it first, so it cannot save it back.
    _forgetTipRecord?.call();
    await ConfigDataSource(_hiveDBProvider).clearHasLeftTip();
  }

  /// Stops the reminder in both of the places that keep it alive.
  ///
  /// The OS holds the scheduled alarm, and it does not care that the data it
  /// was scheduled from is gone — so it has to be told. Switching the setting
  /// off matters just as much and is easier to miss: `notificationsEnabled`
  /// is a *shared* preference, kept in the app box that this wipe
  /// deliberately leaves alone so theme, language and units survive. Left
  /// standing, `main.dart` reschedules the reminder from it on the next cold
  /// start, and a cancel on its own would hold only until the user next quit
  /// the app.
  ///
  /// Both halves go through [DailyReminderScheduler], so a language refresh
  /// that already read "enabled" finishes first instead of scheduling the
  /// reminder again after this cancelled it.
  ///
  /// Neither half can stop the wipe, and the cancel is attempted even if
  /// switching the setting off failed. The user asked for their data to be
  /// gone, and refusing to delete it because a notification plugin was
  /// unavailable is the worse of the two failures: a surviving alarm can
  /// still be uninstalled — and with the setting off, the next start-up
  /// cancels the daily reminder again — while data kept against an explicit
  /// request is not what they asked for at all.
  Future<void> _stopScheduledNotifications() async {
    try {
      await _reminders.stopAll();
    } catch (error, stackTrace) {
      _log.severe(
        'Could not fully stop scheduled notifications; an alarm may outlive '
        'the data it was scheduled from',
        error,
        stackTrace,
      );
    }
  }
}
