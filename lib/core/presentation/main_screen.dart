import 'dart:async';

import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/presentation/app_shortcut_opener.dart';
import 'package:opennutritracker/core/presentation/quick_action_opener.dart';
import 'package:opennutritracker/core/presentation/widgets/add_item_bottom_sheet.dart';
import 'package:opennutritracker/core/presentation/widgets/demo_mode_banner.dart';
import 'package:opennutritracker/core/presentation/widgets/glass_bottom_bar.dart';
import 'package:opennutritracker/core/presentation/widgets/main_destination.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/utils/app_shortcut/app_shortcut_channel.dart';
import 'package:opennutritracker/core/utils/health_rationale_service.dart';
import 'package:opennutritracker/core/utils/liquid_glass_support.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/meal_type_suggester.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/diary/diary_page.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/core/presentation/widgets/home_appbar.dart';
import 'package:opennutritracker/features/home/home_page.dart';
import 'package:opennutritracker/core/presentation/widgets/main_appbar.dart';
import 'package:opennutritracker/features/profile/profile_page.dart';
import 'package:opennutritracker/features/quick_snack/presentation/widgets/quick_snack_long_press.dart';
import 'package:opennutritracker/features/settings/presentation/opened_file_dialogs.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/log_weight.dart';
import 'package:opennutritracker/features/trends/presentation/trends_page.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> with WidgetsBindingObserver {
  int _selectedPageIndex = 0;
  bool _isDemoData = false;

  static const _diaryPageIndex = 1;

  /// The day picked in the Diary, null while it is on "today".
  final _diaryPickedDay = ValueNotifier<DateTime?>(null);

  /// Guards against two lifecycle events asking the platform at once. The
  /// platform side clears the flag on read, so a race would not open the
  /// screen twice — but it would spend two channel round trips finding out.
  bool _checkingHealthRationale = false;

  final _quickActionOpener = QuickActionOpener();

  /// Files other apps open with this one (#621).
  late final _openedFileDialogs = OpenedFileDialogs(this);

  /// Shortcuts and Siri actions that run while the app is open (#1414).
  late final StreamSubscription<void> _shortcutArrivals;

  late List<Widget> _bodyPages;
  late List<PreferredSizeWidget> _appbarPages;

  late final StreamSubscription<DiaryState> _diaryReloads;

  @override
  void initState() {
    super.initState();
    // Trends stays mounted in the stack below and loads only once by itself.
    // Whatever changes a day has to reload the Diary, and a resume does too,
    // so Trends follows the Diary (#1689).
    _diaryReloads = locator<DiaryBloc>().stream.listen((state) {
      if (state is DiaryLoadedState) {
        locator<TrendsBloc>().add(const RefreshTrendsEvent());
      }
    });
    WidgetsBinding.instance.addObserver(this);
    _shortcutArrivals = AppShortcutChannel.arrivals.listen((_) {
      if (mounted) AppShortcutOpener.openPending(context);
    });
    _loadConfigDrivenUi();
    _openedFileDialogs.start();
  }

  @override
  void dispose() {
    _openedFileDialogs.stop();
    _shortcutArrivals.cancel();
    _diaryReloads.cancel();
    _diaryPickedDay.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    // The activity is singleTask, so Health Connect reaching a process that is
    // already running never rebuilds this screen — a resume is the only signal
    // that an intent arrived.
    if (state == AppLifecycleState.resumed) {
      _maybeOpenHealthRationale();
      _quickActionOpener.openIfRequested(context);
    }
  }

  // Checked once per screen instance rather than kept live — leaving demo mode
  // always replaces this whole screen with the onboarding route (see
  // DemoModeBanner), so there is no in-place transition to react to.
  //
  // The policy-change notice #887 specified is deliberately **not** shown for
  // revision 1. #887's reasoning stands on the record and was not refuted —
  // the corrections name recipients that were always receiving data, so users
  // were under-informed for the whole time rather than recently — but the call
  // was made not to spend a first-launch dialog on it. The mechanism itself is
  // kept, not deleted: `URLConst.policyRevision`, the seeding in
  // `OnboardingBloc.saveOnboardingData` and `PolicyChangeDialog` are all still
  // live and tested, so a future revision that does warrant telling people can
  // restore this by calling the dialog again. What is gone is one call, not
  // the ability to notify.
  Future<void> _loadConfigDrivenUi() async {
    final config = await locator<GetConfigUsecase>().getConfig();
    if (!mounted) return;
    setState(() => _isDemoData = config.isDemoData);
    await _maybeOpenHealthRationale();
    if (mounted) await _quickActionOpener.openIfRequested(context);
    // One that started the app, or ran while no main screen was there.
    if (mounted) await AppShortcutOpener.openPending(context);
  }

  /// Opens the health-sync screen when Health Connect asked the app to explain
  /// what it wants health data for (#927).
  ///
  /// Health Connect starts the app rather than rendering anything itself, so
  /// without this the user is dropped on the diary having asked a question
  /// nothing answered. The screen names the data, says what it is used for,
  /// and links the privacy policy.
  Future<void> _maybeOpenHealthRationale() async {
    if (_checkingHealthRationale) return;
    _checkingHealthRationale = true;
    final bool requested;
    try {
      requested = await HealthRationaleService.consumePendingRequest();
    } finally {
      _checkingHealthRationale = false;
    }
    if (!requested || !mounted) return;
    // The link in Health Connect's grant dialog brings the user back to the
    // health-sync screen they opened that dialog from. Returning true at once
    // makes popUntil look at the top route without popping it.
    final navigator = Navigator.of(context);
    var alreadyOpen = false;
    navigator.popUntil((route) {
      alreadyOpen = route.settings.name == NavigationOptions.healthSyncRoute;
      return true;
    });
    if (alreadyOpen) return;
    await navigator.pushNamed(NavigationOptions.healthSyncRoute);
  }

  @override
  void didChangeDependencies() {
    _bodyPages = [
      const HomePage(),
      DiaryPage(pickedDay: _diaryPickedDay),
      const TrendsPage(),
      const ProfilePage(),
    ];
    _appbarPages = [
      const HomeAppbar(),
      MainAppbar(title: S.of(context).diaryLabel, iconData: Icons.book),
      MainAppbar(title: S.of(context).trendsLabel, iconData: Icons.insights),
      MainAppbar(title: S.of(context).youLabel, iconData: Icons.account_circle),
    ];
    super.didChangeDependencies();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final usesGlass = LiquidGlassSupport.isEnabledOf(context);
    return Scaffold(
      appBar: _appbarPages[_selectedPageIndex],
      // The glass bar floats over the pages, which read its height from
      // MediaQuery.padding. Under the Material bar that padding is zero.
      extendBody: usesGlass,
      body: Column(
        children: [
          if (_isDemoData) const DemoModeBanner(),
          Expanded(
            child: IndexedStack(
              index: _selectedPageIndex,
              children: _bodyPages,
            ),
          ),
        ],
      ),
      floatingActionButton: usesGlass
          ? null
          : QuickSnackLongPress(
              pickedDay: () => _pickedDayInView,
              child: Semantics(
                identifier: 'fab-add-item',
                child: FloatingActionButton(
                  onPressed: () => _onFabPressed(context),
                  tooltip: S.of(context).addLabel,
                  child: const Icon(Icons.add, size: 30),
                ),
              ),
            ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: usesGlass
          ? GlassBottomBar(
              destinations: _destinations,
              selectedIndex: _selectedPageIndex,
              onDestinationSelected: _setPage,
              onAddPressed: () => _onFabPressed(context),
              pickedDay: () => _pickedDayInView,
            )
          : BottomAppBar(
              color: palette.surface,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              height: 78,
              padding: EdgeInsets.zero,
              shape: const CircularNotchedRectangle(),
              notchMargin: 8,
              child: Row(
                children: [
                  for (final (index, destination) in _destinations.indexed) ...[
                    // Notch gap for the centre Add FAB.
                    if (index == 2) const SizedBox(width: 64),
                    _NavItem(
                      destination: destination,
                      index: index,
                      selectedIndex: _selectedPageIndex,
                      palette: palette,
                      onTap: _setPage,
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  List<MainDestination> get _destinations => [
    MainDestination(
      id: 'nav-home',
      icon: Icons.home_outlined,
      selectedIcon: Icons.home_rounded,
      label: S.of(context).homeLabel,
    ),
    MainDestination(
      id: 'nav-diary',
      icon: Icons.book_outlined,
      selectedIcon: Icons.book_rounded,
      label: S.of(context).diaryLabel,
    ),
    MainDestination(
      id: 'nav-trends',
      icon: Icons.insights_outlined,
      selectedIcon: Icons.insights_rounded,
      label: S.of(context).trendsLabel,
    ),
    MainDestination(
      id: 'nav-you',
      icon: Icons.account_circle_outlined,
      selectedIcon: Icons.account_circle_rounded,
      label: S.of(context).youLabel,
    ),
  ];

  void _setPage(int selectedIndex) {
    setState(() {
      _selectedPageIndex = selectedIndex;
    });
  }

  /// A day picked in the Diary while that tab is open. Null means now, which
  /// keeps the time of day.
  DateTime? get _pickedDayInView =>
      _selectedPageIndex == _diaryPageIndex ? _diaryPickedDay.value : null;

  Future<void> _onFabPressed(BuildContext context) async {
    final day = _pickedDayInView ?? DateTime.now();
    final ConfigEntity config;
    try {
      config = await locator<GetConfigUsecase>().getConfig();
    } catch (error, stackTrace) {
      Logger(
        'MainScreen',
      ).severe('Reading the settings for + failed', error, stackTrace);
      Sentry.captureException(error, stackTrace: stackTrace);
      // The sheet's own defaults: activities shown, metric, and no suggested
      // meal, which could be one the user has switched off (#1305).
      if (context.mounted) showAddItemBottomSheet(context, day: day);
      return;
    }
    if (!context.mounted) return;
    final onTrends = _bodyPages[_selectedPageIndex] is TrendsPage;
    showAddItemBottomSheet(
      context,
      day: day,
      showActivityTracking: config.showActivityTracking,
      usesImperialUnits: config.usesImperialFoodUnits,
      suggestedType: MealTypeSuggester.suggestFromTime(
        DateTime.now(),
        mealSharesPct: config.mealKcalSharesPct,
      ),
      // #531: on Trends the weight leads the sheet, food stays below it.
      onAddWeight: onTrends
          ? () => logWeightFromTrends(context, config.bodyWeightUnit)
          : null,
      extraMeals: config.extraMeals,
    );
  }
}

/// The bar has a fixed height, so a large font is scaled down to what fits.
/// The group gives the four labels one size.
final _navLabelSizes = AutoSizeGroup();

class _NavItem extends StatelessWidget {
  final MainDestination destination;
  final int index;
  final int selectedIndex;
  final AppPalette palette;
  final void Function(int) onTap;

  const _NavItem({
    required this.destination,
    required this.index,
    required this.selectedIndex,
    required this.palette,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final selected = index == selectedIndex;
    final color = selected
        ? Theme.of(context).colorScheme.primary
        : palette.textMuted;
    return Expanded(
      child: Semantics(
        identifier: destination.id,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => onTap(index),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  selected ? destination.selectedIcon : destination.icon,
                  color: color,
                  size: 26,
                ),
                const SizedBox(height: 3),
                Flexible(
                  child: AutoSizeText(
                    destination.label,
                    group: _navLabelSizes,
                    maxLines: 2,
                    minFontSize: 3,
                    wrapWords: false,
                    style: Theme.of(
                      context,
                    ).textTheme.labelSmall?.copyWith(color: color),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
