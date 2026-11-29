import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_toggle_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The ☆ that adds [meal] to the Favourites list or takes it off (#1307).
/// Starring does not log anything.
class FavouriteToggleButton extends StatefulWidget {
  final MealEntity meal;

  /// Locale-independent handle for UI drivers, e.g. `meal-detail-favourite`.
  /// Left out on a list row: the list surface carries the identifier and a
  /// driver finds the row by its text (AGENTS.md, "Dynamic lists").
  final String? semanticsIdentifier;

  /// A smaller star for the corner of a food tile, where the full-size
  /// button would crowd the thumbnail.
  final bool compact;

  const FavouriteToggleButton({
    super.key,
    required this.meal,
    this.semanticsIdentifier,
    this.compact = false,
  });

  @override
  State<FavouriteToggleButton> createState() => _FavouriteToggleButtonState();
}

class _FavouriteToggleButtonState extends State<FavouriteToggleButton> {
  late final FavouriteToggleBloc _bloc;

  @override
  void initState() {
    super.initState();
    _bloc = locator<FavouriteToggleBloc>()
      ..add(LoadFavouriteStatusEvent(widget.meal));
  }

  @override
  void didUpdateWidget(FavouriteToggleButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A recycled list row hands this state a different food. Compared by
    // favourite key, not MealEntity ==, which ignores the source: the same
    // digits from Open Food Facts and the backend are two favourites.
    if (FavouriteMealRepository.keyOf(oldWidget.meal) !=
        FavouriteMealRepository.keyOf(widget.meal)) {
      _bloc.add(LoadFavouriteStatusEvent(widget.meal));
    } else if (widget.meal.detailed && !oldWidget.meal.detailed) {
      // The detail page hydrated this food: keep the full record on a
      // favourite of it.
      _bloc.add(FavouriteMealHydratedEvent(widget.meal));
    }
  }

  @override
  void dispose() {
    _bloc.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<FavouriteToggleBloc, FavouriteToggleState>(
      bloc: _bloc,
      builder: (context, state) {
        final button = IconButton(
          isSelected: state.isFavourite,
          iconSize: widget.compact ? 20 : null,
          visualDensity: widget.compact ? VisualDensity.compact : null,
          icon: const Icon(Icons.star_outline_rounded),
          selectedIcon: Icon(
            Icons.star_rounded,
            color: Theme.of(context).colorScheme.primary,
          ),
          tooltip: state.isFavourite
              ? S.of(context).favouriteRemoveTooltip
              : S.of(context).favouriteAddTooltip,
          // The use case reads the stored state itself, so a tap before
          // the first read still lands the right way round.
          onPressed: () => _bloc.add(ToggleFavouriteEvent(widget.meal)),
        );
        final identifier = widget.semanticsIdentifier;
        if (identifier == null) return button;
        return Semantics(identifier: identifier, child: button);
      },
    );
  }
}
