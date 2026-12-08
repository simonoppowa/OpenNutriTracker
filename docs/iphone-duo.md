# iPhone Duo

How the app adapts to iPhone Duo's two displays, following Apple's
[Designing for iPhone Duo](https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo).

## What changes on the device

| Pose | Layout |
| --- | --- |
| Closed (outer display), either orientation | The tab bar and Add move into the strip iOS reserves on the side, below or above the status bar and camera, as icon-only buttons. Page content stays clear of the strip. |
| Open like a book (inner display, landscape) | Same strip. Home puts today's totals on one side of the fold and the day's activity and meals on the other; Diary puts the calendar on one side and the picked day on the other. The split does not move when the device folds or unfolds. |
| Partly folded like a book | As above. Dialogs and other popups that honour `MediaQuery.displayFeatures` open on one side of the fold instead of across it. |
| Open in portrait | The phone layout, with horizontal bars (iOS keeps the status bar on top here). |

Every pushed screen is kept clear of the strip; only the main screen draws
into it. Trends and You lay out as on a phone, just wider. All four tabs
and the Add button are the same in every pose.

Nothing changes on any other iPhone, on iPad or on Android:
`DeviceLayoutService` reports nothing outside iOS, and the iOS code reports
no strip or fold on hardware without them.

## How it works

- `ios/Runner/DeviceLayoutChannel.m` sends Dart the vertical bar's side
  (`UITraitCollection.verticalBarEdge`), the fold
  (`UIView` reserved regions of kind *division*) and the status bar and
  camera (kind *occlusion*), on `com.opennutritracker/device_layout`. It
  sends again when the view resizes, its traits change or the hinge moves.
- `lib/core/presentation/adaptive/`:
  - `device_layout.dart`: the values, the channel listener, and the
    `DeviceLayoutScope` above the Navigator. While a fold runs top to bottom
    and the device is partly folded, the scope adds it to
    `MediaQuery.displayFeatures` so Flutter's own dialogs avoid it.
  - `vertical_bar.dart`: the strip's geometry, and the page transitions
    builder (iOS only, set in `app_theme.dart`) that keeps every pushed page
    beside it. `VerticalBarShell` keeps the main screen's tree the same shape
    with or without the strip, so tabs keep their state when the device
    turns or opens.
  - `fold_split.dart`: the two-column list Home and Diary use.
- `lib/core/presentation/widgets/vertical_nav_bar.dart`: the strip's buttons.
  When the free height is short (closed, landscape) they shrink to 44 pt
  with no gaps.

## Known gaps

Left for later, to keep this change small:

- The main screen keeps its horizontal app bar on the outer display, and
  pushed pages keep Back in their top bar with the strip left empty.
- Trends, You and pushed pages lay content straight across the fold band.
- Bottom sheets that don't ask for a safe area can reach under the strip.
  Quick add activity and the ingredient quantity sheet now ask for one; most
  others already have their own `SafeArea`.

## Building and testing

The iPhone Duo APIs exist from the iOS 27.1 SDK on, so the layout needs
**Xcode 27.1 or later**. The native code is behind
`__IPHONE_OS_VERSION_MAX_ALLOWED >= __IPHONE_27_1`: an older Xcode (CI
currently builds with Xcode 26) still compiles the app, which then runs in
iPhone Duo's compatibility mode, centred with empty space around it, just as
it did before.

Xcode 27 also rejects the Flutter pod's iOS 13.0 deployment target. Until the
Podfile raises it, add this inside `post_install` locally:

```ruby
target.build_configurations.each do |config|
  if config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'].to_f < 15.5
    config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.5'
  end
end
```

To try it, run `just dev_seed` on the **iPhone Duo** simulator and change
the pose from Xcode's Device Hub. The Dart side is covered by
`test/core/presentation/adaptive/`, which uses values measured on the
simulator.
