import 'package:flutter/material.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/health_sync_screen.dart'
    show healthPlatformName, healthStoreReadsBodyFat;
import 'package:opennutritracker/generated/l10n.dart';

/// Says what the health import will read, and what for, before the platform is
/// ever asked for permission (#926).
///
/// Play's User Data policy wants a disclosure inside the app, ahead of the
/// system prompt, resolved by an affirmative action. The system prompt is not
/// a substitute: it names the data types and nothing else — not what they are
/// used for, not that nothing is written back, not that none of it leaves the
/// device. Those are the parts a person actually needs, and until now the app
/// never said them anywhere the user would look before deciding.
///
/// Returns true only on the confirm action. A dismissal returns null and the
/// caller treats that as a refusal, so nothing is ever asked for by accident —
/// which is why the barrier is not dismissible and there is no default.
///
/// Shown on iOS too. `NSHealthShareUsageDescription` already carries the same
/// sentences into Apple's prompt, so this is not required there, but a
/// disclosure that appeared on one platform and not the other would be a
/// strange thing to explain and a worse thing to maintain.
class HealthDisclosureDialog extends StatelessWidget {
  final _Disclosure _about;

  const HealthDisclosureDialog({super.key}) : _about = _Disclosure.workouts;

  /// The nutrition export's disclosure: what is written rather than read, and
  /// that the health store holds it from then on.
  const HealthDisclosureDialog.export({super.key})
    : _about = _Disclosure.export;

  /// The calorie goal from active energy (#1756): also what it does to the
  /// goal, which the system prompt has no room for.
  const HealthDisclosureDialog.activeEnergy({super.key})
    : _about = _Disclosure.activeEnergy;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return AlertDialog(
      // Four paragraphs, five where body fat is read, and German runs longest
      // of the nine languages — the dialog's own column is what overflows on a
      // short viewport, so the whole thing scrolls rather than just the
      // content (see PolicyChangeDialog, which had exactly this bug).
      scrollable: true,
      title: Text(switch (_about) {
        _Disclosure.workouts => s.healthSyncDisclosureTitle(healthPlatformName),
        _Disclosure.export => s.healthSyncExportDisclosureTitle(
          healthPlatformName,
        ),
        _Disclosure.activeEnergy => s.healthSyncActiveEnergyDisclosureTitle,
      }),
      content: Text(switch (_about) {
        _Disclosure.workouts => _body(s),
        _Disclosure.export => _exportBody(s),
        _Disclosure.activeEnergy => _activeEnergyBody(s),
      }),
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
  }

  /// The disclosure is assembled rather than stored as one string because the
  /// body-fat paragraph belongs only where body fat is actually read (see
  /// [healthStoreReadsBodyFat]). It goes between what is read and the closing
  /// guarantees, which is where those sentences sat when the two platforms
  /// still read the same things — a paragraph about what is collected reads
  /// as an afterthought once it follows the line about turning the feature
  /// off.
  String _body(S s) => [
    s.healthSyncDisclosureBody(healthPlatformName),
    if (healthStoreReadsBodyFat)
      s.healthSyncDisclosureBodyFatAddendum(healthPlatformName),
    s.healthSyncImportDisclosureFooter(healthPlatformName),
  ].join('\n\n');

  String _exportBody(S s) => [
    s.healthSyncExportDisclosureBody(healthPlatformName),
    s.healthSyncExportDisclosureFooter(healthPlatformName),
  ].join('\n\n');

  String _activeEnergyBody(S s) => [
    s.healthSyncActiveEnergyDisclosureBody(healthPlatformName),
    s.healthSyncActiveEnergyDisclosureFooter(healthPlatformName),
  ].join('\n\n');
}

enum _Disclosure { workouts, export, activeEnergy }
