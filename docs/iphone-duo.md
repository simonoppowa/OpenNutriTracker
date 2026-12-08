# iPhone Duo

How the app adapts to iPhone Duo's two displays, following Apple's
[Designing for iPhone Duo](https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo).

## What changes on the device

| Pose | Layout |
| --- | --- |
| Closed (outer display), either orientation | Toolbars and the tab bar move into the strip iOS reserves on the side, below or above the status bar and camera, as icon-only buttons. On the main screen: Add at the top, the four tabs at the bottom. On every other screen: Back or Close at the top, then the screen's actions (Save first). Titles stay at the top of the page. |
| Open like a book (inner display, landscape) | Same strip. Every screen lays its content out either side of the fold and leaves the fold clear: e.g. Home has today's totals \| meals, Settings its first sections \| the rest, Add meal the search and what to log \| the results, Meal detail the summary \| the nutrients. The layout is the same flat and partly folded, so nothing moves as the device folds. |
| Partly folded like a book | As above. Dialogs, sheets and menus open on one side of the fold, flat or folded, so they don't jump as the device folds. |
| Open in portrait | The phone layout, with horizontal bars (iOS keeps the status bar on top here). Scrolling content passes the horizontal fold, as in Apple's apps. |

Functions and state are the same in every pose: the same tabs, actions and
form contents. Text-only buttons (Save, Log) become symbols in the strip,
with their label as the tooltip VoiceOver reads.

Nothing changes on any other iPhone, on iPad or on Android:
`DeviceLayoutService` reports nothing outside iOS, the strip host is only
built on iOS, and with no strip and no fold every widget builds what it
built before.

## How it works

- `ios/Runner/DeviceLayoutChannel.m` sends Dart the vertical bar's side
  (`UITraitCollection.verticalBarEdge`), the fold
  (`UIView` reserved regions of kind *division*) and the status bar and
  camera (kind *occlusion*), on `com.opennutritracker/device_layout`. It
  sends again when the view resizes, its traits change or the hinge moves.
- `lib/core/presentation/adaptive/`:
  - `device_layout.dart`: the values, the channel listener, and
    `DeviceLayoutScope`. While a fold runs top to bottom, the scope adds it
    to `MediaQuery.displayFeatures`, so Flutter's dialogs, sheets and menus
    avoid it.
  - `vertical_bar.dart`: `VerticalBarHost` sits above the Navigator (iOS
    only) and lays it out beside the strip, so every route, dialog, sheet and
    snack bar stays clear of it. Its tree has the same shape with or without
    a strip, so pages keep their state when the device turns or opens.
    `VerticalToolbar` puts a page's buttons into the strip through an
    `OverlayPortal`: shown only for the top page, and inert (tinted like the
    barrier) while a dialog or sheet is open. Each button takes touches
    across the strip's full width, and a long press presses it, as on iOS;
    the tooltip is its VoiceOver label, not a long-press popup.
  - `fold_split.dart`: `FoldSplit` (two scrolling lists either side of the
    fold, explicit groups) and `FoldColumnsBuilder` (anything else, e.g. a
    tab bar, a search field, or slivers with `FoldColumns.sliverRow`).
- `lib/core/presentation/widgets/adaptive_app_bar.dart`: `AdaptiveAppBar`
  and `AdaptiveSliverAppBar`, used by every screen in place of `AppBar`.
  Beside the strip, Back or Close and the actions marked `StripAction` move
  into it; anywhere else they are the plain `AppBar`.

### Choices

- Folds that run side to side (inner display in portrait) don't split
  content and aren't reported to dialogs: Flutter would put bottom sheets
  in the top half.
- Snack bars span the content width, fold included; they are brief and
  carry no more than a line or two.
- With the strip on the left (closed, landscape), the iOS back swipe starts
  at the strip's edge rather than the screen's.
- Onboarding pages slide across the fold while changing page, as any paged
  content does.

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

## Writing a screen

- Use `AdaptiveAppBar` (or `AdaptiveSliverAppBar`) instead of `AppBar`. Wrap
  each icon action in `StripAction`; give a text action a `stripChild`
  icon button with the same label as its tooltip, and mark Save or Done
  `prominent`. At most five strip items including Back (the closed device
  in landscape has room for five).
- Lay the body out with `FoldSplit` or `FoldColumnsBuilder` so nothing readable or tappable sits on the fold;
  keep controls in the column of the content they act on. With no fold,
  these build exactly the phone layout.
- Keep form values in controllers owned by the screen: content moves
  between columns when the device opens or turns.
- `test/helpers/book_pose_harness.dart` pumps a screen in the book pose and
  checks the fold band.
