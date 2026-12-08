import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/presentation/adaptive/fold_split.dart';
import 'package:opennutritracker/core/presentation/widgets/adaptive_app_bar.dart';
import 'package:opennutritracker/core/presentation/widgets/error_dialog.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/activity_detail/activity_detail_screen.dart';
import 'package:opennutritracker/features/add_activity/presentation/bloc/activities_bloc.dart';
import 'package:opennutritracker/features/add_activity/presentation/bloc/recent_activities_bloc.dart';
import 'package:opennutritracker/features/add_activity/presentation/widgets/activity_item_card.dart';
import 'package:opennutritracker/features/add_activity/presentation/widgets/quick_add_activity_bottom_sheet.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/no_results_widget.dart';
import 'package:opennutritracker/generated/l10n.dart';

class AddActivityScreen extends StatefulWidget {
  const AddActivityScreen({super.key});

  @override
  State<AddActivityScreen> createState() => _AddActivityScreenState();
}

class _AddActivityScreenState extends State<AddActivityScreen>
    with SingleTickerProviderStateMixin {
  late DateTime _day;

  late ActivitiesBloc _activitiesBloc;
  late RecentActivitiesBloc _recentActivitiesBloc;

  late TabController _tabController;

  // The search and both lists move between the tab view and the fold
  // split when the device turns: owned and keyed here, the search keeps its
  // text, focus and keyboard, and the lists their scroll positions.
  final _searchController = TextEditingController();
  final _searchKey = GlobalKey();
  final _allActivitiesKey = GlobalKey();
  final _recentActivitiesKey = GlobalKey();

  @override
  void initState() {
    _activitiesBloc = locator<ActivitiesBloc>();
    _recentActivitiesBloc = locator<RecentActivitiesBloc>();
    _tabController = TabController(length: 2, vsync: this);
    super.initState();
  }

  @override
  void didChangeDependencies() {
    final args = ModalRoute.of(context)!.settings.arguments
        as AddActivityScreenArguments;
    _day = args.day;
    super.didChangeDependencies();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final accent = Theme.of(context).colorScheme.primary;
    final title = Text(
      S.of(context).activityLabel,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
    final searchField = TextField(
      key: _searchKey,
      controller: _searchController,
      decoration: InputDecoration(
        filled: true,
        fillColor: palette.surface,
        prefixIcon: Icon(Icons.search_rounded, color: palette.textMuted),
        hintText: S.of(context).searchLabel,
        border: OutlineInputBorder(
          borderRadius: Dimens.borderRadiusM,
          borderSide: BorderSide(color: palette.border, width: Dimens.hairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: Dimens.borderRadiusM,
          borderSide: BorderSide(color: palette.border, width: Dimens.hairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: Dimens.borderRadiusM,
          borderSide: BorderSide(color: accent, width: 1.5),
        ),
      ),
      onChanged: (String searchString) {
        _activitiesBloc.add(
          SearchActivitiesEvent(context: context, searchString: searchString),
        );
      },
    );
    final allActivities = Column(
      key: _allActivitiesKey,
      children: [
        BlocBuilder<ActivitiesBloc, ActivitiesState>(
          bloc: _activitiesBloc,
          builder: (context, state) {
            if (state is ActivitiesInitial) {
              _activitiesBloc.add(LoadActivitiesEvent(context: context));
              return const SizedBox();
            }
            if (state is ActivitiesLoadingState) {
              return const Padding(
                padding: EdgeInsets.only(top: 32),
                child: CircularProgressIndicator(),
              );
            }
            if (state is ActivitiesLoadedState) {
              final physicalActivities = state.activities;
              return Flexible(
                child: ListView.builder(
                  itemCount: physicalActivities.length,
                  itemBuilder: (context, index) {
                    return ActivityItemCard(
                      physicalActivityEntity: physicalActivities[index],
                      day: _day,
                    );
                  },
                ),
              );
            }
            if (state is ActivitiesFailedState) {
              return ErrorDialog(
                errorText: S.of(context).errorLoadingActivities,
                onRefreshPressed: _onActivitiesRefreshButtonPressed,
              );
            }
            return const SizedBox();
          },
        ),
      ],
    );
    final recentActivities = Column(
      key: _recentActivitiesKey,
      children: [
        BlocBuilder<RecentActivitiesBloc, RecentActivitiesState>(
          bloc: _recentActivitiesBloc,
          builder: (context, state) {
            if (state is RecentActivitiesInitial) {
              _recentActivitiesBloc.add(
                LoadRecentActivitiesEvent(context: context),
              );
              return const SizedBox();
            }
            if (state is RecentActivitiesLoadingState) {
              return const Padding(
                padding: EdgeInsets.only(top: 32),
                child: CircularProgressIndicator(),
              );
            }
            if (state is RecentActivitiesLoadedState) {
              final recentActivities = state.recentActivities;
              return state.recentActivities.isNotEmpty
                  ? Flexible(
                      child: ListView.builder(
                        itemCount: recentActivities.length,
                        itemBuilder: (context, index) {
                          return ActivityItemCard(
                            physicalActivityEntity: recentActivities[index],
                            day: _day,
                          );
                        },
                      ),
                    )
                  : const NoResultsWidget();
            }
            if (state is RecentActivitiesFailedState) {
              return ErrorDialog(
                errorText: S.of(context).errorLoadingActivities,
                onRefreshPressed: _onRecentActivitiesRefreshButtonPressed,
              );
            }
            return const SizedBox();
          },
        ),
      ],
    );
    return FoldColumnsBuilder(
      builder: (context, columns) => Scaffold(
        backgroundColor: palette.canvas,
        appBar: AdaptiveAppBar(
          backgroundColor: palette.canvas,
          toolbarHeight: MediaQuery.textScalerOf(context).scale(kToolbarHeight),
          // iPhone Duo held like a book: the actions move to the strip, and
          // the title stays at the start, ending before the fold.
          centerTitle: columns == null ? null : false,
          title: columns == null
              ? title
              : ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: _foldTitleMaxWidth(context, columns),
                  ),
                  child: title,
                ),
          actions: [
            StripAction(
              stripChild: Semantics(
                identifier: 'add-activity-quick-add',
                child: IconButton(
                  tooltip: S.of(context).quickAddCardLabel,
                  onPressed: _onQuickAddPressed,
                  icon: const Icon(Icons.bolt_rounded),
                ),
              ),
              child: Semantics(
                identifier: 'add-activity-quick-add',
                child: TextButton(
                  onPressed: _onQuickAddPressed,
                  child: Text(S.of(context).quickAddCardLabel),
                ),
              ),
            ),
            StripAction(
              child: Semantics(
                identifier: 'add-activity-custom',
                child: IconButton(
                  tooltip: S.of(context).customActivityName,
                  onPressed: _onCustomActivityPressed,
                  icon: const Icon(Icons.add_circle_outline_rounded),
                ),
              ),
            ),
          ],
        ),
        body: columns == null
            ? Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Dimens.spacing12,
                ),
                child: Column(
                  children: [
                    searchField,
                    const SizedBox(height: Dimens.spacing16),
                    TabBar(
                      tabs: [
                        Tab(text: S.of(context).allItemsLabel),
                        Tab(text: S.of(context).recentlyAddedLabel),
                      ],
                      controller: _tabController,
                      indicatorSize: TabBarIndicatorSize.tab,
                      dividerColor: Colors.transparent,
                    ),
                    const SizedBox(height: Dimens.spacing16),
                    Expanded(
                      child: TabBarView(
                        controller: _tabController,
                        children: [allActivities, recentActivities],
                      ),
                    ),
                  ],
                ),
              )
            // Held like a book, the two tabs sit side by side instead: all
            // activities under the search that filters them on the leading
            // side of the fold, the recently added ones on the trailing.
            : columns.row(
                context,
                leading: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Dimens.spacing12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      searchField,
                      const SizedBox(height: Dimens.spacing16),
                      _ColumnHeader(S.of(context).allItemsLabel),
                      const SizedBox(height: Dimens.spacing16),
                      Expanded(child: allActivities),
                    ],
                  ),
                ),
                trailing: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Dimens.spacing12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _ColumnHeader(S.of(context).recentlyAddedLabel),
                      const SizedBox(height: Dimens.spacing16),
                      Expanded(child: recentActivities),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  void _onQuickAddPressed() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => QuickAddActivityBottomSheet(day: _day),
    );
  }

  void _onCustomActivityPressed() {
    Navigator.of(context).pushNamed(
      NavigationOptions.activityDetailRoute,
      arguments: ActivityDetailScreenArguments(
        PhysicalActivityEntity.custom,
        _day,
      ),
    );
  }

  void _onActivitiesRefreshButtonPressed() {
    _activitiesBloc.add(LoadActivitiesEvent(context: context));
  }

  void _onRecentActivitiesRefreshButtonPressed() {
    _recentActivitiesBloc.add(LoadRecentActivitiesEvent(context: context));
  }
}

/// A column's title in the fold split, where the tab bar's labels would be.
class _ColumnHeader extends StatelessWidget {
  final String label;

  const _ColumnHeader(this.label);

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: kTextTabBarHeight,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleSmall,
        ),
      ),
    );
  }
}

/// The widest a toolbar title can be and still end before iPhone Duo's
/// fold: the leading column, less the toolbar's spacing either side of the
/// title and room for a Back button, for when Back stays in the bar.
double _foldTitleMaxWidth(BuildContext context, FoldColumns columns) {
  final leading = Directionality.of(context) == TextDirection.rtl
      ? columns.right
      : columns.left;
  return leading - kToolbarHeight - 2 * NavigationToolbar.kMiddleSpacing;
}

class AddActivityScreenArguments {
  final DateTime day;

  AddActivityScreenArguments({required this.day});
}
