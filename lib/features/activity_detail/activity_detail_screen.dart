import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/custom_activity_template_entity.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/duration_display.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/navigation_predicates.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/activity_detail/presentation/widget/activity_detail_bottom_sheet.dart';
import 'package:opennutritracker/features/activity_detail/presentation/widget/activity_info_button.dart';
import 'package:opennutritracker/features/activity_detail/presentation/widget/activity_title_expanded.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/add_weight_prompt.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

class ActivityDetailScreen extends StatefulWidget {
  const ActivityDetailScreen({super.key});

  @override
  State<ActivityDetailScreen> createState() => _ActivityDetailScreenState();
}

class _ActivityDetailScreenState extends State<ActivityDetailScreen> {
  static const _containerSize = 250.0;

  final log = Logger('ItemDetailScreen');
  final _scrollController = ScrollController();

  late PhysicalActivityEntity activityEntity;
  late DateTime _day;
  late TextEditingController quantityTextController;

  late ActivityDetailBloc _activityDetailBloc;

  /// The energy a template filled in, and the text it filled in. The field
  /// shows it rounded: read back, 300 kcal as 349 Wh would log 300.3 kcal.
  (String, double)? _templateEnergy;

  late double totalQuantity;
  late double totalKcal;

  @override
  void initState() {
    _activityDetailBloc = locator<ActivityDetailBloc>();
    quantityTextController = TextEditingController();
    quantityTextController.text = "0";
    quantityTextController.addListener(_onQuantityChanged);
    totalQuantity = 0; // TODO change to 60
    totalKcal = 0;
    super.initState();
  }

  @override
  void didChangeDependencies() {
    final args =
        ModalRoute.of(context)?.settings.arguments
            as ActivityDetailScreenArguments;
    activityEntity = args.activityEntity;
    _day = args.day;
    super.didChangeDependencies();
  }

  @override
  void dispose() {
    quantityTextController.removeListener(_onQuantityChanged);
    quantityTextController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    // Built here rather than inside the Builder below, so the frames of the
    // keyboard animation reuse them instead of rebuilding the whole page.
    final body = SafeArea(
      top: false,
      child: BlocConsumer<ActivityDetailBloc, ActivityDetailState>(
        bloc: _activityDetailBloc,
        // Loaded again after a weight was added: the amount may be typed.
        listenWhen: (_, state) => state is ActivityDetailLoadedState,
        listener: (_, _) => _updateTotals(),
        builder: (context, state) {
          if (state is ActivityDetailInitial) {
            _activityDetailBloc.add(LoadActivityDetailEvent(activityEntity));
            return getLoadingContent();
          } else if (state is ActivityDetailLoadingState) {
            return getLoadingContent();
          } else if (state is ActivityDetailLoadedState) {
            return getLoadedContent(
              needsWeight:
                  !activityEntity.isCustom && state.userEntity.weightKG == null,
            );
          } else {
            return const SizedBox();
          }
        },
      ),
    );
    final sheet = ActivityDetailBottomSheet(
      onAddButtonPressed: onAddButtonPressed,
      quantityTextController: quantityTextController,
      activityEntity: activityEntity,
      activityDetailBloc: _activityDetailBloc,
      onTemplateEnergy: (text, kcal) => _templateEnergy = (text, kcal),
    );
    // The Scaffold fills the screen so its canvas colour paints behind the
    // status bar and the home indicator. A SafeArea around it left those
    // insets unpainted, and they showed black. The pinned SliverAppBar clears
    // the status bar, and the SafeArea on the body keeps the content clear of
    // the side insets in landscape.
    //
    // The Builder takes the MediaQuery dependency the bottom sheet needs, so
    // the insets of a moving keyboard do not rebuild this State.
    return Builder(
      builder: (context) => Scaffold(
        backgroundColor: palette.canvas,
        body: body,
        // Scaffold strips the bottom padding from the bottom sheet's
        // MediaQuery, so the sheet's BottomSheetSafeArea would see none and
        // leave Add behind the home indicator. Hand it the screen's insets
        // back: its surface still paints behind the indicator, its content
        // sits above it.
        bottomSheet: MediaQuery(data: MediaQuery.of(context), child: sheet),
      ),
    );
  }

  Widget getLoadingContent() {
    return const Center(child: CircularProgressIndicator());
  }

  /// Asks for the weight that the calories of this activity take (#1754), and
  /// works them out from it.
  Future<void> _addWeight() async {
    if (await addMissingWeight(context) && mounted) {
      _activityDetailBloc.add(LoadActivityDetailEvent(activityEntity));
    }
  }

  Widget getLoadedContent({required bool needsWeight}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final accent = Theme.of(context).colorScheme.primary;
    final showEnergy = showsEnergyAndMacros(context);
    final text = Theme.of(context).textTheme;
    return CustomScrollView(
      controller: _scrollController,
      slivers: [
        SliverAppBar(
          pinned: true,
          backgroundColor: palette.canvas,
          expandedHeight: 200,
          flexibleSpace: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final top = constraints.biggest.height;
              final barsHeight =
                  MediaQuery.of(context).padding.top + kToolbarHeight;
              const offset = 10;
              return FlexibleSpaceBar(
                expandedTitleScale: 1, // don't scale title
                background: ActivityTitleExpanded(activity: activityEntity),
                title: AnimatedOpacity(
                  opacity: 1.0,
                  duration: const Duration(milliseconds: 300),
                  child: top > barsHeight - offset && top < barsHeight + offset
                      ? Text(
                          activityEntity.getName(context),
                          // A named Custom activity re-opened from Recents
                          // can carry a long user-typed name (#512).
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                        )
                      : const SizedBox(),
                ),
              );
            },
          ),
        ),
        SliverList(
          delegate: SliverChildListDelegate([
            Center(
              child: Container(
                width: _containerSize,
                height: _containerSize,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  activityEntity.displayIcon,
                  size: 64,
                  color: accent,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(Dimens.spacing16),
              child: Column(
                children: [
                  if (needsWeight)
                    AddWeightPrompt(onPressed: _addWeight)
                  // A Custom activity has only its energy to show here.
                  else if (showEnergy || !activityEntity.isCustom)
                    AppCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Dimens.spacing20,
                        vertical: Dimens.spacing16,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          // set Focus
                          if (showEnergy)
                            Text(
                              // For Custom activities the user enters kcal/kJ directly,
                              // so the leading tilde (which implies an estimate) is
                              // dropped: the figure on screen is exactly what they
                              // typed in.
                              activityEntity.isCustom
                                  ? EnergyDisplay.formatWithUnit(context, totalKcal)
                                  : '~${EnergyDisplay.formatWithUnit(context, totalKcal)}',
                              style: text.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: palette.textStrong,
                              ),
                            ),
                          // For Custom activities the duration line would just
                          // mirror the kcal figure, which is confusing — so we
                          // hide it.
                          if (!activityEntity.isCustom)
                            Text(
                              '${showEnergy ? ' / ' : ''}'
                              '${formatMinutes(S.of(context), totalQuantity)}',
                              style: text.titleMedium?.copyWith(
                                color: palette.textMuted,
                              ),
                            ),
                        ],
                      ),
                    ),
                  const SizedBox(height: Dimens.spacing32),
                  // The Compendium attribution only makes sense for the
                  // built-in activities it actually sourced. Custom activities
                  // are user-entered, so the citation would be misleading.
                  if (!activityEntity.isCustom) const ActivityInfoButton(),
                  const SizedBox(height: 200.0), // height added to scroll
                ],
              ),
            ),
          ]),
        ),
      ],
    );
  }

  /// For a Custom activity the typed value is read in whichever unit the
  /// user is currently displaying (kcal, kJ or Wh) and converted back to kcal
  /// before it reaches the bloc. Everything stored on UserActivityDBO
  /// stays in kcal regardless of the display setting, so toggling units
  /// later just re-renders the same underlying energy.
  double _convertTypedToKcal(double typed) {
    if (!activityEntity.isCustom) return typed;
    if (_templateEnergy case (
      final text,
      final kcal,
    ) when text == quantityTextController.text) {
      return kcal;
    }
    return Provider.of<EnergyUnitProvider>(
      context,
      listen: false,
    ).energyUnit.toKcal(typed);
  }

  void _onQuantityChanged() {
    if (_updateTotals()) scrollToCalorieText();
  }

  /// Works out what the card shows for the amount in the field. Returns
  /// whether it could.
  bool _updateTotals() {
    final state = _activityDetailBloc.state;
    if (state is! ActivityDetailLoadedState) return false;
    try {
      final newQuantity = double.parse(quantityTextController.text);
      // For custom: the quantity field IS the energy figure; convert it
      // to kcal up front so the bloc only ever sees stored units.
      final quantityInKcal = _convertTypedToKcal(newQuantity);
      final newTotalKcal = _activityDetailBloc.getTotalKcalBurned(
        state.userEntity,
        activityEntity,
        quantityInKcal,
      );
      // Too large to show; Add refuses it. Null without a weight, which the
      // prompt in place of the calories asks for.
      if (newTotalKcal == null || !newTotalKcal.isFinite) return false;
      setState(() {
        totalQuantity = newQuantity;
        totalKcal = newTotalKcal;
      });
      return true;
    } on FormatException catch (_) {
      log.warning("Error while parsing: \"${quantityTextController.text}\"");
      return false;
    }
  }

  void scrollToCalorieText() {
    _scrollController.animateTo(
      _containerSize,
      duration: const Duration(seconds: 1),
      curve: Curves.easeInOut,
    );
  }

  Future<void> onAddButtonPressed(
    BuildContext context, {
    String? customName,
    bool saveAsTemplate = false,
  }) async {
    // Null for text that is no finite number, as on the food page (#209).
    final typed = quantityTextController.text.toLenientDoubleOrNull();
    // The bloc treats `persistActivity`'s first argument as a kcal value
    // for Custom activities (and as minutes for compendium activities),
    // so when the user typed in kJ or Wh we hand over the converted figure
    // here rather than the raw text. Compendium activities pass through
    // unchanged.
    final quantity = typed == null ? 0.0 : _convertTypedToKcal(typed);
    final state = _activityDetailBloc.state;
    // Worked out from this very amount: [totalKcal] keeps the last one that
    // could be shown.
    final burnedKcal = state is ActivityDetailLoadedState
        ? _activityDetailBloc.getTotalKcalBurned(
            state.userEntity,
            activityEntity,
            quantity,
          )
        : totalKcal;
    if (burnedKcal == null) return _addWeight();
    if (quantity <= 0 || !burnedKcal.isFinite) {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(S.of(context).bulkAddRowQuantityTooSmall)),
        );
      return;
    }
    // #512: the name typed for a Custom activity labels the logged entry
    // too, not only the optional template; a blank name keeps the
    // generic "Custom activity" label.
    final loggedActivity = activityEntity.withCustomName(customName);
    final persisted = _activityDetailBloc.persistActivity(
      quantity.toString(),
      burnedKcal,
      loggedActivity,
      _day,
    );

    // The refreshes below only see the activity once it is stored. As on
    // the food page, a write that failed or that a profile switch dropped
    // says so and stays on the page, so the user can try again.
    final messenger = ScaffoldMessenger.of(context);
    final s = S.of(context);
    String? message;
    var stored = true;
    try {
      stored = await persisted;
      if (!stored) message = s.infoIntakeProfileChangedLabel;
    } catch (error, stackTrace) {
      log.severe('Adding the activity failed', error, stackTrace);
      // Caught here, it no longer reaches crash reports on its own.
      Sentry.captureException(error, stackTrace: stackTrace);
      stored = error is ActivityNotUndoneException;
      message = stored
          ? s.copyToProfileFailedSnackbar
          : s.infoIntakeNotSavedLabel;
    }
    if (message != null) {
      messenger
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
    if (!stored) return;

    // #70 follow-up: optionally remember the Custom activity as a
    // template the user can recall next time. The checkbox is off by
    // default so we only persist when the user has explicitly opted in
    // and there is a name to find it by later: the one just typed, or the
    // one an entry re-logged from Recents already has.
    // Only now that the activity is stored: a template replaces the saved
    // one of the same name.
    final templateName = customName ?? loggedActivity.customName;
    if (saveAsTemplate &&
        activityEntity.isCustom &&
        templateName != null &&
        templateName.isNotEmpty) {
      _activityDetailBloc.saveCustomActivityTemplate(
        CustomActivityTemplateEntity(name: templateName, typicalKcal: quantity),
      );
    }

    // Refresh Home Page
    locator<HomeBloc>().add(const LoadItemsEvent());

    // Refresh Diary Page
    locator<DiaryBloc>().add(const LoadDiaryYearEvent());
    locator<CalendarDayBloc>().add(RefreshCalendarDayEvent());

    if (message != null || !context.mounted) return;
    // Show snackbar and return to dashboard
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(S.of(context).infoAddedActivityLabel)),
    );
    Navigator.of(
      context,
    ).popUntil(namedRouteOrFirst(NavigationOptions.mainRoute));
  }
}

class ActivityDetailScreenArguments {
  final PhysicalActivityEntity activityEntity;
  final DateTime day;

  ActivityDetailScreenArguments(this.activityEntity, this.day);
}
