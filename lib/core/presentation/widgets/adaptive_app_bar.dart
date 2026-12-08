import 'package:flutter/material.dart';
import 'package:opennutritracker/core/presentation/adaptive/device_layout.dart';
import 'package:opennutritracker/core/presentation/adaptive/vertical_bar.dart';

/// Marks an app bar action that moves into iPhone Duo's vertical bar strip.
///
/// [child] is what the horizontal app bar shows. In the strip, [stripChild]
/// replaces it when given: the HIG keeps text-labelled buttons in a
/// horizontal bar, so a text action such as Save passes an icon button
/// (with a tooltip, which VoiceOver reads) for the strip. Unmarked actions
/// stay in the horizontal bar.
///
/// The strip lists Back or Close, then [prominent] actions (Done, Save), then
/// the rest, each group in the order of the app bar's actions.
class StripAction extends StatelessWidget {
  final Widget child;
  final Widget? stripChild;
  final bool prominent;

  const StripAction({
    super.key,
    required this.child,
    this.stripChild,
    this.prominent = false,
  });

  @override
  Widget build(BuildContext context) => child;
}

/// The page's Back or Close button and its [StripAction]s, for the strip; or
/// null when the page has nothing to move there or no strip to move it to.
class _StripSplit {
  final List<Widget> strip;
  final Widget? leading;
  final List<Widget>? actions;

  const _StripSplit(this.strip, this.leading, this.actions);

  static _StripSplit? of(
    BuildContext context, {
    required Widget? leading,
    required bool automaticallyImplyLeading,
    required List<Widget>? actions,
  }) {
    final route = ModalRoute.of(context);
    // Only a page's toolbar goes into the strip; an app bar in a dialog or
    // sheet keeps its own buttons.
    if (VerticalBarScope.geometryOf(context) == null || route is! PageRoute) {
      return null;
    }
    // The same rule as AppBar's for an implied Back or Close button.
    Widget? navigation;
    if (leading is StripAction) {
      navigation = leading.stripChild ?? leading.child;
    } else if (leading == null &&
        automaticallyImplyLeading &&
        route.impliesAppBarDismissal) {
      navigation = route.fullscreenDialog
          ? const CloseButton()
          : const BackButton();
    }
    final marked = [...?actions?.whereType<StripAction>()];
    final moved = [
      for (final prominent in [true, false])
        for (final action in marked)
          if (action.prominent == prominent) action.stripChild ?? action.child,
    ];
    if (navigation == null && moved.isEmpty) return null;
    return _StripSplit(
      [?navigation, ...moved],
      navigation == null ? leading : null,
      actions == null
          ? null
          : [
              for (final action in actions)
                if (action is! StripAction) action,
            ],
    );
  }
}

/// An [AppBar] that, beside iPhone Duo's vertical bar strip, moves its Back
/// or Close button and [StripAction]s into the strip, top first, as the HIG
/// asks of toolbars there. The title and any other actions stay in the bar.
/// Anywhere else it is exactly the [AppBar] these arguments describe.
class AdaptiveAppBar extends StatelessWidget implements PreferredSizeWidget {
  final Widget? leading;
  final bool automaticallyImplyLeading;
  final Widget? title;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final Color? surfaceTintColor;
  final double? elevation;
  final double? scrolledUnderElevation;
  final bool? centerTitle;
  final double? titleSpacing;
  final double? toolbarHeight;

  const AdaptiveAppBar({
    super.key,
    this.leading,
    this.automaticallyImplyLeading = true,
    this.title,
    this.actions,
    this.bottom,
    this.backgroundColor,
    this.foregroundColor,
    this.surfaceTintColor,
    this.elevation,
    this.scrolledUnderElevation,
    this.centerTitle,
    this.titleSpacing,
    this.toolbarHeight,
  });

  @override
  Size get preferredSize => Size.fromHeight(
    (toolbarHeight ?? kToolbarHeight) + (bottom?.preferredSize.height ?? 0),
  );

  @override
  Widget build(BuildContext context) {
    final split = _StripSplit.of(
      context,
      leading: leading,
      automaticallyImplyLeading: automaticallyImplyLeading,
      actions: actions,
    );
    final bar = AppBar(
      leading: split == null ? leading : split.leading,
      automaticallyImplyLeading: split == null && automaticallyImplyLeading,
      title: split == null
          ? title
          : _beforeFold(
              context,
              title,
              start: _titleStart(split, titleSpacing),
            ),
      actions: split == null ? actions : split.actions,
      bottom: bottom,
      backgroundColor: backgroundColor,
      foregroundColor: foregroundColor,
      surfaceTintColor: surfaceTintColor,
      elevation: elevation,
      scrolledUnderElevation: scrolledUnderElevation,
      centerTitle: split == null
          ? centerTitle
          : _centerTitle(context, centerTitle),
      titleSpacing: titleSpacing,
      toolbarHeight: toolbarHeight,
    );
    if (split == null) return bar;
    return VerticalToolbar(
      top: split.strip,
      stripColor: backgroundColor,
      foregroundColor: foregroundColor,
      child: bar,
    );
  }
}

/// Where an app bar lays its title out from, once Back has moved out.
double _titleStart(_StripSplit split, [double? titleSpacing]) =>
    (titleSpacing ?? NavigationToolbar.kMiddleSpacing) +
    (split.leading == null ? 0 : kToolbarHeight);

/// Null (the theme's choice), or false while a fold runs top to bottom: a
/// centred title would sit on the fold.
bool? _centerTitle(BuildContext context, [bool? centerTitle]) {
  final fold = DeviceLayoutScope.of(context).anyFold;
  return fold != null && fold.isVertical ? false : centerTitle;
}

/// [title] kept on the leading side of a fold running top to bottom (the
/// open book pose), so a long title ends before the fold instead of across
/// it. [start] is where the bar lays the title out from.
Widget? _beforeFold(
  BuildContext context,
  Widget? title, {
  required double start,
}) {
  final fold = DeviceLayoutScope.of(context).anyFold;
  if (title == null || fold == null || !fold.isVertical) return title;
  final isRtl = Directionality.of(context) == TextDirection.rtl;
  final width = MediaQuery.sizeOf(context).width;
  final room = isRtl
      ? width - fold.bounds.right - start
      : fold.bounds.left - start;
  if (room <= 0) return title;
  return ConstrainedBox(
    constraints: BoxConstraints(maxWidth: room),
    child: title,
  );
}

/// [AdaptiveAppBar] for a [CustomScrollView]: a [SliverAppBar] whose Back or
/// Close button and [StripAction]s move into iPhone Duo's strip.
class AdaptiveSliverAppBar extends StatelessWidget {
  final Widget? leading;
  final bool automaticallyImplyLeading;
  final Widget? title;
  final List<Widget>? actions;
  final Widget? flexibleSpace;
  final PreferredSizeWidget? bottom;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final Color? surfaceTintColor;
  final double? expandedHeight;
  final double? collapsedHeight;
  final double? toolbarHeight;
  final bool pinned;
  final bool floating;

  const AdaptiveSliverAppBar({
    super.key,
    this.leading,
    this.automaticallyImplyLeading = true,
    this.title,
    this.actions,
    this.flexibleSpace,
    this.bottom,
    this.backgroundColor,
    this.foregroundColor,
    this.surfaceTintColor,
    this.expandedHeight,
    this.collapsedHeight,
    this.toolbarHeight,
    this.pinned = false,
    this.floating = false,
  });

  @override
  Widget build(BuildContext context) {
    final split = _StripSplit.of(
      context,
      leading: leading,
      automaticallyImplyLeading: automaticallyImplyLeading,
      actions: actions,
    );
    // The toolbar has to sit in a box inside the sliver.
    Widget? withToolbar(Widget? child) => split == null
        ? child
        : VerticalToolbar(
            top: split.strip,
            stripColor: backgroundColor,
            foregroundColor: foregroundColor,
            child: child,
          );
    return SliverAppBar(
      leading: split == null ? leading : split.leading,
      automaticallyImplyLeading: split == null && automaticallyImplyLeading,
      title: split == null
          ? title
          : flexibleSpace == null
          ? withToolbar(
              _beforeFold(context, title, start: _titleStart(split)) ??
                  const SizedBox(),
            )
          : _beforeFold(context, title, start: _titleStart(split)),
      centerTitle: split == null ? null : _centerTitle(context),
      actions: split == null ? actions : split.actions,
      flexibleSpace: flexibleSpace == null ? null : withToolbar(flexibleSpace),
      bottom: bottom,
      backgroundColor: backgroundColor,
      foregroundColor: foregroundColor,
      surfaceTintColor: surfaceTintColor,
      expandedHeight: expandedHeight,
      collapsedHeight: collapsedHeight,
      toolbarHeight: toolbarHeight ?? kToolbarHeight,
      pinned: pinned,
      floating: floating,
    );
  }
}
