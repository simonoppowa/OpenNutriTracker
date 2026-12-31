import 'package:flutter/widgets.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/quick_action/quick_action_base_route.dart';

/// Route predicates for the "unwind to a known screen" navigations.
///
/// [ModalRoute.withName] on its own is unsafe for this: when the named route
/// is not on the stack the predicate matches nothing, and both
/// `popUntil` and `pushNamedAndRemoveUntil` respond by removing *every*
/// route — leaving an empty navigator, which renders as a black screen.
///
/// A stack without the expected name is a normal situation, not a bug to
/// assert on: a screen reached through more than one entry point only has
/// the named route below it on some of those paths — Edit Meal sits under
/// `addMealRoute` when opened from Add Meal, and directly under the route
/// that pushed it otherwise. So this predicate stops at the first route as
/// well: after the splash screen replaces itself the first route is the
/// main screen, the floor these unwinds are aiming for. Landing there is a
/// worse-case outcome worth having — an empty navigator renders as a black
/// screen with nothing to navigate back to.
///
/// It also never goes past a [QuickActionBaseRoute], whatever the name: the
/// screens below that one belong to something the user had open before.
RoutePredicate namedRouteOrFirst(String routeName) =>
    (route) =>
        route.isFirst ||
        route.settings.name == routeName ||
        route is QuickActionBaseRoute;

/// [namedRouteOrFirst], but stops at the bulk-add review when a food was
/// opened from it. Its rows are not logged yet, and unwinding past the
/// screen would lose them.
RoutePredicate bulkReviewOrNamedRoute(String routeName) {
  final named = namedRouteOrFirst(routeName);
  return (route) =>
      route.settings.name == NavigationOptions.bulkAddRoute || named(route);
}

/// Closes the screen or sheet [context] is on, and only that one. A plain
/// `pop` would take a screen that was opened over it in the meantime.
void closeOwnRoute(BuildContext context) {
  final navigator = Navigator.of(context);
  final route = ModalRoute.of(context)!;
  route.isCurrent ? navigator.pop() : navigator.removeRoute(route);
}
